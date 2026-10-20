//! Fixed Phone Display geometry (3840x2160 @ 375% scale), applied only to
//! the virtual Phone Display monitor via `gdctl`. Never mutates a physical
//! monitor's own fields -- every physical logical monitor is restated
//! verbatim from a freshly read topology, never cached or hardcoded.
//!
//! This is deliberately decoupled from `display.rs`: it does not touch
//! `DisplayService`/`DisplayBackend` or their ownership/restore logic.
use async_trait::async_trait;
use serde::Deserialize;
use std::{
    collections::HashSet,
    env, fs,
    io::{self, Write},
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    path::PathBuf,
    process::Stdio,
    sync::Arc,
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::{process::Command, sync::Mutex, time::sleep};

pub const PHONE_WIDTH: u32 = 3840;
pub const PHONE_HEIGHT: u32 = 2160;
pub const PHONE_SCALE: f64 = 3.75;

const DEFAULT_PROBE_SCRIPT: &str = "/usr/share/modebi/probe-display-topology.py";
const PYTHON: &str = "/usr/bin/python3";
const GDCTL: &str = "/usr/bin/gdctl";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GeometryMode {
    /// Zero behavior change: `fix_phone_display_geometry` returns immediately.
    Off,
    /// Runs discovery and the pre-flight gates, calls `gdctl set --verify`,
    /// but never a real (non-dry-run) apply.
    VerifyOnly,
    /// Runs the full verify-then-apply sequence.
    Apply,
}
impl GeometryMode {
    /// Unrecognized/unset values are `Off`, never `Apply` -- fail safe on typos.
    fn from_env() -> Self {
        match env::var("MODEBID_PHONE_GEOMETRY").as_deref() {
            Ok("verify-only") => Self::VerifyOnly,
            Ok("apply") => Self::Apply,
            _ => Self::Off,
        }
    }
}

#[derive(Debug, Clone, Deserialize)]
pub struct PhysicalMonitor {
    pub connector: String,
    pub current_mode: Option<String>,
    pub current_pixels: Option<(u32, u32)>,
    #[serde(default)]
    pub supported_scales: Vec<f64>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct LogicalMonitor {
    pub connectors: Vec<String>,
    pub origin: (i32, i32),
    pub scale: f64,
    pub transform: u32,
    pub primary: bool,
}

#[derive(Debug, Clone, Deserialize)]
pub struct Topology {
    pub monitors: Vec<PhysicalMonitor>,
    pub logical_monitors: Vec<LogicalMonitor>,
}

/// One `--logical-monitor` group for `gdctl set`. `mode`/`transform` are
/// always restated from a live topology read, never synthesized -- for a
/// physical monitor this is a verbatim passthrough of its current values;
/// for the virtual Phone Display monitor, only `scale` is overridden.
#[derive(Debug, Clone, PartialEq)]
pub struct LogicalMonitorRequest {
    pub connector: String,
    pub mode: String,
    pub scale: f64,
    pub transform: &'static str,
    pub primary: bool,
    pub x: i32,
    pub y: i32,
}

#[derive(Debug, Clone)]
pub struct GdctlResult {
    pub success: bool,
    pub stdout: String,
    pub stderr: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum GeometryOutcome {
    /// `GeometryMode::Off`.
    Skipped,
    /// A `fix_phone_display_geometry` call was already in flight.
    AlreadyRunning,
    /// No new connector appeared within the poll timeout.
    TimedOut,
    /// A pre-flight gate or discovery step failed; nothing was mutated.
    Aborted(String),
    VerifyFailed(String),
    /// `GeometryMode::VerifyOnly` and the dry-run succeeded.
    VerifyOk,
    /// `GeometryMode::Apply` and both the dry-run and the real apply succeeded.
    Applied,
    ApplyFailed(String),
}

/// Mutter's `MetaMonitorTransform` enum value, as reported by
/// `GetCurrentState`, mapped to the exact string `gdctl set --transform`
/// expects. Verified directly against `/usr/bin/gdctl`'s own
/// `Transform.enum_names()` table -- its string choices are NOT listed in
/// numeric order (`flipped-270`=6, `flipped-180`=7, swapped from what a
/// naive reading of `gdctl set --help`'s choices list would suggest).
fn transform_name(transform: u32) -> Result<&'static str, String> {
    match transform {
        0 => Ok("normal"),
        1 => Ok("90"),
        2 => Ok("180"),
        3 => Ok("270"),
        4 => Ok("flipped"),
        5 => Ok("flipped-90"),
        6 => Ok("flipped-270"),
        7 => Ok("flipped-180"),
        other => Err(format!("unknown Mutter transform value: {other}")),
    }
}

/// Pure, derives every field directly from `topology` -- never caches or
/// hardcodes a connector/mode/scale. Only the connector matching
/// `virtual_connector` gets an overridden scale; every other logical
/// monitor is a verbatim passthrough of its own current fields.
fn build_requests(
    topology: &Topology,
    virtual_connector: &str,
) -> Result<Vec<LogicalMonitorRequest>, String> {
    let mut requests = Vec::with_capacity(topology.logical_monitors.len());
    for logical in &topology.logical_monitors {
        if logical.connectors.len() != 1 {
            return Err(format!(
                "logical monitor with {} connectors is not supported",
                logical.connectors.len()
            ));
        }
        let connector = logical.connectors[0].clone();
        let physical = topology
            .monitors
            .iter()
            .find(|m| m.connector == connector)
            .ok_or_else(|| format!("no physical monitor entry for connector {connector}"))?;
        let mode = physical
            .current_mode
            .clone()
            .ok_or_else(|| format!("connector {connector} has no current mode"))?;
        let transform = transform_name(logical.transform)?;
        let scale = if connector == virtual_connector {
            PHONE_SCALE
        } else {
            logical.scale
        };
        requests.push(LogicalMonitorRequest {
            connector,
            mode,
            scale,
            transform,
            primary: logical.primary,
            x: logical.origin.0,
            y: logical.origin.1,
        });
    }
    Ok(requests)
}

/// Builds the exact `gdctl set` argv (minus the leading `gdctl` program
/// name) from already-resolved requests -- shared by the real backend (so
/// what's logged can never drift from what's actually run) and by its own
/// unit test.
fn gdctl_args(requests: &[LogicalMonitorRequest], verify_only: bool) -> Vec<String> {
    let mut args: Vec<String> = vec!["set".into()];
    if verify_only {
        args.push("--verify".into());
    }
    for request in requests {
        args.push("--logical-monitor".into());
        args.push("--monitor".into());
        args.push(request.connector.clone());
        args.push("--mode".into());
        args.push(request.mode.clone());
        args.push("--scale".into());
        args.push(request.scale.to_string());
        if request.primary {
            args.push("--primary".into());
        }
        args.push("--transform".into());
        args.push(request.transform.to_string());
        args.push("--x".into());
        args.push(request.x.to_string());
        args.push("--y".into());
        args.push(request.y.to_string());
    }
    args
}

#[async_trait]
pub trait GeometryBackend: Send + Sync {
    async fn topology(&self) -> Result<Topology, String>;
    /// `verify_only` maps to `gdctl set`'s `-V/--verify`. Never passes
    /// `--persistent` -- every call here is a temporary, session-only apply.
    async fn apply(
        &self,
        requests: &[LogicalMonitorRequest],
        verify_only: bool,
    ) -> Result<GdctlResult, String>;
}

pub struct GdctlGeometryBackend {
    probe_script: PathBuf,
}
impl GdctlGeometryBackend {
    pub fn detect() -> Self {
        let probe_script = env::var_os("MODEBID_PROBE_SCRIPT")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(DEFAULT_PROBE_SCRIPT));
        Self { probe_script }
    }
}
#[async_trait]
impl GeometryBackend for GdctlGeometryBackend {
    async fn topology(&self) -> Result<Topology, String> {
        let output = Command::new(PYTHON)
            .arg(&self.probe_script)
            .stdin(Stdio::null())
            .output()
            .await
            .map_err(|e| format!("probe script spawn failed: {e}"))?;
        if !output.status.success() {
            return Err(format!(
                "probe script exited {}: {}",
                output.status,
                String::from_utf8_lossy(&output.stderr)
            ));
        }
        serde_json::from_slice(&output.stdout)
            .map_err(|e| format!("probe script returned invalid JSON: {e}"))
    }

    async fn apply(
        &self,
        requests: &[LogicalMonitorRequest],
        verify_only: bool,
    ) -> Result<GdctlResult, String> {
        let args = gdctl_args(requests, verify_only);
        let output = Command::new(PYTHON)
            .arg(GDCTL)
            .args(&args)
            .stdin(Stdio::null())
            .output()
            .await
            .map_err(|e| format!("gdctl spawn failed: {e}"))?;
        Ok(GdctlResult {
            success: output.status.success(),
            stdout: String::from_utf8_lossy(&output.stdout).into_owned(),
            stderr: String::from_utf8_lossy(&output.stderr).into_owned(),
        })
    }
}

pub struct GeometryService {
    backend: Arc<dyn GeometryBackend>,
    mode: GeometryMode,
    log_path: PathBuf,
    poll_interval: Duration,
    poll_timeout: Duration,
    lock: Mutex<()>,
}

impl GeometryService {
    pub fn new(
        backend: Arc<dyn GeometryBackend>,
        mode: GeometryMode,
        log_path: PathBuf,
        poll_interval: Duration,
        poll_timeout: Duration,
    ) -> Self {
        Self {
            backend,
            mode,
            log_path,
            poll_interval,
            poll_timeout,
            lock: Mutex::new(()),
        }
    }

    pub fn detect() -> Self {
        let base = env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/state")))
            .unwrap_or_else(|| PathBuf::from("/nonexistent"));
        Self::new(
            Arc::new(GdctlGeometryBackend::detect()),
            GeometryMode::from_env(),
            base.join("modebi/geometry-apply.log"),
            Duration::from_millis(750),
            Duration::from_secs(20),
        )
    }

    /// Discovers the virtual Phone Display monitor (new relative to a
    /// baseline captured right now) and, once it has negotiated the fixed
    /// 3840x2160 resolution and advertises the 375% scale, applies that
    /// scale via a verify-then-apply `gdctl set`. Never retries beyond this
    /// one bounded attempt; a concurrent call is a safe no-op.
    pub async fn fix_phone_display_geometry(&self) -> GeometryOutcome {
        if self.mode == GeometryMode::Off {
            return GeometryOutcome::Skipped;
        }
        let Ok(_guard) = self.lock.try_lock() else {
            return GeometryOutcome::AlreadyRunning;
        };

        let baseline = match self.backend.topology().await {
            Ok(topology) => topology,
            Err(error) => {
                self.log(&format!("baseline probe failed: {error}"));
                return GeometryOutcome::Aborted(error);
            }
        };
        let baseline_connectors: HashSet<String> = baseline
            .monitors
            .iter()
            .map(|m| m.connector.clone())
            .collect();

        let deadline = tokio::time::Instant::now() + self.poll_timeout;
        loop {
            if tokio::time::Instant::now() >= deadline {
                self.log("timed out waiting for a new virtual Phone Display connector");
                return GeometryOutcome::TimedOut;
            }
            sleep(self.poll_interval).await;

            let topology = match self.backend.topology().await {
                Ok(topology) => topology,
                Err(error) => {
                    self.log(&format!("probe failed mid-poll: {error}"));
                    return GeometryOutcome::Aborted(error);
                }
            };

            let missing_baseline: Vec<&String> = baseline_connectors
                .iter()
                .filter(|connector| !topology.monitors.iter().any(|m| &m.connector == *connector))
                .collect();
            if !missing_baseline.is_empty() {
                let reason = format!("baseline connector(s) vanished: {missing_baseline:?}");
                self.log(&reason);
                return GeometryOutcome::Aborted(reason);
            }

            let new_connectors: Vec<&PhysicalMonitor> = topology
                .monitors
                .iter()
                .filter(|m| !baseline_connectors.contains(&m.connector))
                .collect();
            if new_connectors.len() > 1 {
                let reason = format!(
                    "ambiguous: {} new connectors appeared",
                    new_connectors.len()
                );
                self.log(&reason);
                return GeometryOutcome::Aborted(reason);
            }
            let Some(virtual_monitor) = new_connectors.into_iter().next() else {
                continue;
            };
            if virtual_monitor.current_pixels != Some((PHONE_WIDTH, PHONE_HEIGHT)) {
                // Not yet negotiated to the fixed resolution -- keep
                // polling; this is expected mid-handshake, not an error.
                continue;
            }
            if !virtual_monitor
                .supported_scales
                .iter()
                .any(|scale| (*scale - PHONE_SCALE).abs() < f64::EPSILON)
            {
                let reason = format!(
                    "{} does not advertise scale {PHONE_SCALE}; supported: {:?}",
                    virtual_monitor.connector, virtual_monitor.supported_scales
                );
                self.log(&reason);
                return GeometryOutcome::Aborted(reason);
            }

            let requests = match build_requests(&topology, &virtual_monitor.connector) {
                Ok(requests) => requests,
                Err(reason) => {
                    self.log(&reason);
                    return GeometryOutcome::Aborted(reason);
                }
            };
            if let Some(reason) =
                inconsistent_passthrough(&requests, &topology, &virtual_monitor.connector)
            {
                self.log(&reason);
                return GeometryOutcome::Aborted(reason);
            }

            return self.verify_then_apply(&requests).await;
        }
    }

    async fn verify_then_apply(&self, requests: &[LogicalMonitorRequest]) -> GeometryOutcome {
        self.log(&format!(
            "verify attempt: gdctl {}",
            gdctl_args(requests, true).join(" ")
        ));
        match self.backend.apply(requests, true).await {
            Ok(result) if result.success => {
                self.log(&format!("verify ok: {}", result.stdout.trim()));
            }
            Ok(result) => {
                let reason = format!(
                    "verify rejected: stdout={} stderr={}",
                    result.stdout.trim(),
                    result.stderr.trim()
                );
                self.log(&reason);
                return GeometryOutcome::VerifyFailed(reason);
            }
            Err(error) => {
                let reason = format!("verify call failed: {error}");
                self.log(&reason);
                return GeometryOutcome::VerifyFailed(reason);
            }
        }

        if self.mode == GeometryMode::VerifyOnly {
            return GeometryOutcome::VerifyOk;
        }

        self.log(&format!(
            "apply attempt: gdctl {}",
            gdctl_args(requests, false).join(" ")
        ));
        match self.backend.apply(requests, false).await {
            Ok(result) if result.success => {
                self.log(&format!("apply ok: {}", result.stdout.trim()));
                GeometryOutcome::Applied
            }
            Ok(result) => {
                let reason = format!(
                    "apply rejected: stdout={} stderr={}",
                    result.stdout.trim(),
                    result.stderr.trim()
                );
                self.log(&reason);
                GeometryOutcome::ApplyFailed(reason)
            }
            Err(error) => {
                let reason = format!("apply call failed: {error}");
                self.log(&reason);
                GeometryOutcome::ApplyFailed(reason)
            }
        }
    }

    /// Appends one durable, crash-survivable line (own open/append/sync,
    /// same discipline as `display.rs`'s restore-file writes) in addition
    /// to the normal tracing journal -- a plain file Bud can read after
    /// being ejected to GDM, not something needing `journalctl` recall.
    fn log(&self, line: &str) {
        tracing::info!(%line, "phone display geometry");
        if let Err(error) = self.append_log(line) {
            tracing::warn!(%error, "failed to write geometry-apply.log");
        }
    }

    fn append_log(&self, line: &str) -> io::Result<()> {
        if let Some(parent) = self.log_path.parent() {
            fs::create_dir_all(parent)?;
            fs::set_permissions(parent, fs::Permissions::from_mode(0o700))?;
        }
        let mut file = fs::OpenOptions::new()
            .create(true)
            .append(true)
            .mode(0o600)
            .open(&self.log_path)?;
        let timestamp = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        writeln!(file, "{timestamp} {line}")?;
        file.sync_all()
    }
}

/// Defense-in-depth re-check: every non-virtual request must restate its
/// own logical monitor's fields exactly. `build_requests` already
/// guarantees this by construction; this guards against a future
/// refactor accidentally introducing a mutation path for a physical
/// monitor.
fn inconsistent_passthrough(
    requests: &[LogicalMonitorRequest],
    topology: &Topology,
    virtual_connector: &str,
) -> Option<String> {
    for request in requests {
        if request.connector == virtual_connector {
            continue;
        }
        let Some(logical) = topology
            .logical_monitors
            .iter()
            .find(|l| l.connectors == [request.connector.clone()])
        else {
            return Some(format!(
                "no logical monitor entry for {}",
                request.connector
            ));
        };
        let transform_matches = transform_name(logical.transform).ok() == Some(request.transform);
        if !transform_matches
            || request.primary != logical.primary
            || request.x != logical.origin.0
            || request.y != logical.origin.1
            || request.scale != logical.scale
        {
            return Some(format!(
                "internal consistency check failed for {}",
                request.connector
            ));
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn monitor(connector: &str, pixels: Option<(u32, u32)>, scales: Vec<f64>) -> PhysicalMonitor {
        PhysicalMonitor {
            connector: connector.into(),
            current_mode: pixels.map(|(w, h)| format!("{w}x{h}@30.000")),
            current_pixels: pixels,
            supported_scales: scales,
        }
    }

    fn logical(connector: &str, origin: (i32, i32), scale: f64, primary: bool) -> LogicalMonitor {
        LogicalMonitor {
            connectors: vec![connector.into()],
            origin,
            scale,
            transform: 0,
            primary,
        }
    }

    #[test]
    fn transform_table_round_trips_all_eight_values() {
        let expected = [
            (0, "normal"),
            (1, "90"),
            (2, "180"),
            (3, "270"),
            (4, "flipped"),
            (5, "flipped-90"),
            (6, "flipped-270"),
            (7, "flipped-180"),
        ];
        for (value, name) in expected {
            assert_eq!(transform_name(value).unwrap(), name);
        }
        assert!(transform_name(8).is_err());
    }

    #[test]
    fn build_requests_passes_through_physical_verbatim_and_overrides_only_virtual_scale() {
        let topology = Topology {
            monitors: vec![
                monitor("HDMI-2", Some((3840, 2160)), vec![1.0, 2.6666667461395264]),
                monitor("RDP-1", Some((3840, 2160)), vec![1.0, 3.75]),
            ],
            logical_monitors: vec![
                logical("HDMI-2", (0, 0), 2.6666667461395264, true),
                logical("RDP-1", (1920, 0), 1.0, false),
            ],
        };
        let requests = build_requests(&topology, "RDP-1").unwrap();
        let physical = requests.iter().find(|r| r.connector == "HDMI-2").unwrap();
        assert_eq!(physical.scale, 2.6666667461395264);
        assert_eq!(physical.mode, "3840x2160@30.000");
        assert!(physical.primary);
        let virtual_request = requests.iter().find(|r| r.connector == "RDP-1").unwrap();
        assert_eq!(virtual_request.scale, PHONE_SCALE);
        assert!(!virtual_request.primary);
    }

    #[test]
    fn build_requests_rejects_mirrored_multi_connector_logical_monitor() {
        let topology = Topology {
            monitors: vec![monitor("HDMI-2", Some((3840, 2160)), vec![1.0])],
            logical_monitors: vec![LogicalMonitor {
                connectors: vec!["HDMI-2".into(), "HDMI-1".into()],
                origin: (0, 0),
                scale: 1.0,
                transform: 0,
                primary: true,
            }],
        };
        assert!(build_requests(&topology, "RDP-1").is_err());
    }

    #[test]
    fn gdctl_args_builds_verify_flag_and_full_precision_scale() {
        let requests = vec![LogicalMonitorRequest {
            connector: "HDMI-2".into(),
            mode: "3840x2160@30.000".into(),
            scale: 2.6666667461395264,
            transform: "normal",
            primary: true,
            x: 0,
            y: 0,
        }];
        let verify_args = gdctl_args(&requests, true);
        assert_eq!(verify_args[0], "set");
        assert!(verify_args.contains(&"--verify".to_string()));
        assert!(verify_args.contains(&"2.6666667461395264".to_string()));
        let apply_args = gdctl_args(&requests, false);
        assert!(!apply_args.contains(&"--verify".to_string()));
        assert!(!apply_args.iter().any(|a| a == "--persistent"));
    }
}
