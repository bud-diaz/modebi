//! Not-Desk "Rotate primary": temporarily rotates the physical primary
//! monitor to portrait (GRD stays in `mirror-primary`), then puts it back.
//!
//! This is the opt-in alternative to `display.rs`'s GRD `extend` mode. The
//! earlier attempt to change monitor settings used a hand-built Mutter
//! `ApplyMonitorsConfig` call and crashed GNOME Shell (HANDOFF.md, 2026-10-19),
//! so every mutation here goes through GNOME's own `gdctl` tool instead:
//!
//! - the full layout is read fresh and every field is restated verbatim;
//!   only the primary monitor's `transform` changes;
//! - `gdctl set --verify` runs first; the real apply runs only if it passes;
//!   never `--persistent`, never a retry;
//! - the pre-rotation layout is durably recorded *before* the apply;
//! - restore happens on a `mirror` request, on daemon start-up, and from a
//!   watchdog once no RDP client has been connected for `idle_timeout`;
//! - restore only reapplies the saved layout while the monitor still has the
//!   rotation GNOMAD applied, so a change the user made meanwhile is kept.
use crate::geometry::{
    gdctl_args, transform_name, GdctlGeometryBackend, GdctlResult, GeometryBackend,
    LogicalMonitorRequest, Topology, GDCTL,
};
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use std::{
    env, fs,
    io::{self, Write},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::{sync::Mutex, time::Instant};

/// Mutter `MetaMonitorTransform` value applied to the primary: 90°.
pub const ROTATED_TRANSFORM: u32 = 1;
const NORMAL_TRANSFORM: u32 = 0;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RotateMode {
    /// The feature is disabled; capabilities report `unsupported`.
    Off,
    /// `gdctl set --verify` only; never a real apply (for first live tests).
    VerifyOnly,
    Apply,
}
impl RotateMode {
    /// Unset means `Apply` (the user chooses Rotate in the app); an
    /// unrecognized value fails safe to `Off`.
    pub fn from_env() -> Self {
        match env::var("GNOMAD_PRIMARY_ROTATE").as_deref() {
            Err(_) | Ok("apply") => Self::Apply,
            Ok("verify-only") => Self::VerifyOnly,
            _ => Self::Off,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RotateSupport {
    Supported,
    Unsupported(String),
}
impl RotateSupport {
    pub fn status(&self) -> &'static str {
        match self {
            Self::Supported => "supported",
            Self::Unsupported(_) => "unsupported",
        }
    }
}

#[derive(Debug)]
pub enum RotateError {
    Unsupported(String),
    /// An RDP client is already connected; rotate only before connecting.
    ActiveClient,
    /// The layout can't be rotated safely; nothing was changed.
    Refused(String),
    /// `GNOMAD_PRIMARY_ROTATE=verify-only`: the dry run passed, nothing applied.
    VerifyOnly,
    VerifyFailed(String),
    ApplyFailed(String),
    Backend(String),
    InvalidSavedValue,
    Io(io::Error),
}
impl std::fmt::Display for RotateError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for RotateError {}
impl RotateError {
    /// HTTP status, stable error code, and user-safe message.
    pub fn http_parts(&self) -> (u16, &'static str, &'static str) {
        match self {
            Self::Unsupported(_) => (
                503,
                "rotate_unsupported",
                "Rotating the primary monitor is unavailable on this host session.",
            ),
            Self::ActiveClient => (
                409,
                "display_client_connected",
                "An RDP client is connected.",
            ),
            Self::Refused(_) => (
                409,
                "rotate_refused",
                "Only a single, unrotated monitor can be rotated for Not-Desk.",
            ),
            Self::VerifyOnly => (
                503,
                "rotate_verify_only",
                "The rotation was checked but applying it is disabled on this host.",
            ),
            _ => (
                500,
                "rotate_failed",
                "Could not rotate the primary monitor.",
            ),
        }
    }
}
impl From<io::Error> for RotateError {
    fn from(e: io::Error) -> Self {
        Self::Io(e)
    }
}

#[async_trait]
pub trait RotateBackend: Send + Sync {
    async fn support(&self) -> RotateSupport;
    async fn topology(&self) -> Result<Topology, String>;
    async fn apply(
        &self,
        requests: &[LogicalMonitorRequest],
        verify_only: bool,
    ) -> Result<GdctlResult, String>;
    /// Err on an uncertain check; callers then neither rotate nor restore.
    async fn client_connected(&self) -> Result<bool, String>;
}

pub struct GdctlRotateBackend {
    geometry: GdctlGeometryBackend,
    probe_script: PathBuf,
}
impl GdctlRotateBackend {
    pub fn detect() -> Self {
        let probe_script = env::var_os("GNOMAD_PROBE_SCRIPT")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(crate::geometry::DEFAULT_PROBE_SCRIPT));
        Self {
            geometry: GdctlGeometryBackend::detect(),
            probe_script,
        }
    }
}
#[async_trait]
impl RotateBackend for GdctlRotateBackend {
    async fn support(&self) -> RotateSupport {
        if env::var_os("DBUS_SESSION_BUS_ADDRESS").is_none() {
            return RotateSupport::Unsupported("No user session D-Bus address".into());
        }
        if !Path::new(GDCTL).exists() {
            return RotateSupport::Unsupported(format!("{GDCTL} not found"));
        }
        if !self.probe_script.exists() {
            return RotateSupport::Unsupported(format!(
                "display probe {} not found",
                self.probe_script.display()
            ));
        }
        RotateSupport::Supported
    }
    async fn topology(&self) -> Result<Topology, String> {
        self.geometry.topology().await
    }
    async fn apply(
        &self,
        requests: &[LogicalMonitorRequest],
        verify_only: bool,
    ) -> Result<GdctlResult, String> {
        self.geometry.apply(requests, verify_only).await
    }
    async fn client_connected(&self) -> Result<bool, String> {
        let output = tokio::process::Command::new("ss")
            .args(["-Htn", "state", "established"])
            .stdin(std::process::Stdio::null())
            .output()
            .await
            .map_err(|e| format!("ss: {e}"))?;
        if !output.status.success() {
            return Err(format!("ss exited {}", output.status));
        }
        Ok(crate::display::has_rdp_client(&String::from_utf8_lossy(
            &output.stdout,
        )))
    }
}

/// One logical monitor exactly as read before rotating, with Mutter's numeric
/// transform so the record round-trips through JSON without lookups.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SavedMonitor {
    pub connector: String,
    pub mode: String,
    pub scale: f64,
    pub transform: u32,
    pub primary: bool,
    pub x: i32,
    pub y: i32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RotateRecord {
    /// The primary connector GNOMAD rotated.
    pub connector: String,
    /// The transform GNOMAD applied to it.
    pub applied_transform: u32,
    /// The complete pre-rotation layout.
    pub previous: Vec<SavedMonitor>,
}

impl SavedMonitor {
    fn request(&self) -> Result<LogicalMonitorRequest, String> {
        Ok(LogicalMonitorRequest {
            connector: self.connector.clone(),
            mode: self.mode.clone(),
            scale: self.scale,
            transform: transform_name(self.transform)?,
            primary: self.primary,
            x: self.x,
            y: self.y,
        })
    }
}

/// Pure: the current layout, verbatim. Only single-monitor layouts with an
/// unrotated primary are accepted -- rotating one monitor of several changes
/// its logical size, which would make neighbours overlap or leave gaps, and
/// recomputing their positions is exactly the kind of hand-built layout this
/// module refuses to guess at.
pub fn snapshot(topology: &Topology) -> Result<Vec<SavedMonitor>, String> {
    if topology.logical_monitors.len() != 1 {
        return Err(format!(
            "rotate supports exactly one monitor; found {}",
            topology.logical_monitors.len()
        ));
    }
    let mut saved = Vec::with_capacity(topology.logical_monitors.len());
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
        transform_name(logical.transform)?;
        saved.push(SavedMonitor {
            connector,
            mode,
            scale: logical.scale,
            transform: logical.transform,
            primary: logical.primary,
            x: logical.origin.0,
            y: logical.origin.1,
        });
    }
    let primaries: Vec<&SavedMonitor> = saved.iter().filter(|m| m.primary).collect();
    match primaries.as_slice() {
        [primary] if primary.transform == NORMAL_TRANSFORM => Ok(saved),
        [primary] => Err(format!(
            "primary {} is already rotated (transform {})",
            primary.connector, primary.transform
        )),
        other => Err(format!(
            "expected one primary monitor; found {}",
            other.len()
        )),
    }
}

/// Pure: the rotated layout -- `previous` restated verbatim except the
/// primary's transform.
pub fn rotated_requests(previous: &[SavedMonitor]) -> Result<Vec<LogicalMonitorRequest>, String> {
    previous
        .iter()
        .map(|monitor| {
            let mut request = monitor.request()?;
            if monitor.primary {
                request.transform = transform_name(ROTATED_TRANSFORM)?;
            }
            Ok(request)
        })
        .collect()
}

fn restore_requests(previous: &[SavedMonitor]) -> Result<Vec<LogicalMonitorRequest>, String> {
    previous.iter().map(SavedMonitor::request).collect()
}

pub struct RotateService {
    backend: Arc<dyn RotateBackend>,
    mode: RotateMode,
    restore_path: PathBuf,
    log_path: PathBuf,
    poll_interval: Duration,
    idle_timeout: Duration,
    lock: Mutex<()>,
    generation: AtomicU64,
}

impl RotateService {
    pub fn new(
        backend: Arc<dyn RotateBackend>,
        mode: RotateMode,
        state_dir: PathBuf,
        poll_interval: Duration,
        idle_timeout: Duration,
    ) -> Self {
        Self {
            backend,
            mode,
            restore_path: state_dir.join("rotate-restore.json"),
            log_path: state_dir.join("geometry-apply.log"),
            poll_interval,
            idle_timeout,
            lock: Mutex::new(()),
            generation: AtomicU64::new(0),
        }
    }

    pub fn detect() -> Self {
        let base = env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/state")))
            .unwrap_or_else(|| PathBuf::from("/nonexistent"));
        Self::new(
            Arc::new(GdctlRotateBackend::detect()),
            RotateMode::from_env(),
            base.join("gnomad"),
            Duration::from_secs(5),
            Duration::from_secs(60),
        )
    }

    pub async fn support(&self) -> RotateSupport {
        if self.mode == RotateMode::Off {
            return RotateSupport::Unsupported("disabled by GNOMAD_PRIMARY_ROTATE".into());
        }
        self.backend.support().await
    }

    /// True while GNOMAD owns a rotation (a restore record exists).
    pub fn is_active(&self) -> bool {
        self.restore_path.exists()
    }

    /// Rotates the primary monitor to portrait. Call before RDP connects;
    /// starts the idle watchdog on success.
    pub async fn rotate(self: &Arc<Self>) -> Result<(), RotateError> {
        {
            let _guard = self.lock.lock().await;
            if let RotateSupport::Unsupported(reason) = self.support().await {
                return Err(RotateError::Unsupported(reason));
            }
            if self.saved()?.is_some() {
                // Already rotated by GNOMAD (e.g. a quick reconnect).
                self.log("rotate requested while already rotated; keeping it");
            } else {
                if self
                    .backend
                    .client_connected()
                    .await
                    .map_err(RotateError::Backend)?
                {
                    return Err(RotateError::ActiveClient);
                }
                let topology = self.backend.topology().await.map_err(|e| {
                    self.log(&format!("rotate probe failed: {e}"));
                    RotateError::Backend(e)
                })?;
                let previous = snapshot(&topology).map_err(|reason| {
                    self.log(&format!("rotate refused: {reason}"));
                    RotateError::Refused(reason)
                })?;
                let requests = rotated_requests(&previous).map_err(RotateError::Refused)?;
                let primary = previous
                    .iter()
                    .find(|m| m.primary)
                    .map(|m| m.connector.clone())
                    .ok_or(RotateError::InvalidSavedValue)?;
                self.verify(&requests, "rotate")
                    .await
                    .map_err(RotateError::VerifyFailed)?;
                if self.mode == RotateMode::VerifyOnly {
                    return Err(RotateError::VerifyOnly);
                }
                // Ownership is recorded durably before anything changes.
                self.save(&RotateRecord {
                    connector: primary,
                    applied_transform: ROTATED_TRANSFORM,
                    previous,
                })?;
                if let Err(reason) = self.apply(&requests, "rotate").await {
                    // Mutter rejected the change: nothing to undo.
                    let _ = fs::remove_file(&self.restore_path);
                    return Err(RotateError::ApplyFailed(reason));
                }
            }
        }
        self.spawn_watchdog();
        Ok(())
    }

    /// Puts the saved layout back. A no-op when GNOMAD owns no rotation.
    pub async fn restore(&self) -> Result<(), RotateError> {
        let _guard = self.lock.lock().await;
        self.restore_inner().await
    }

    /// Start-up recovery: restore now if no client is connected, otherwise
    /// leave it to the watchdog.
    pub async fn recover(self: &Arc<Self>) -> Result<(), RotateError> {
        if self.saved()?.is_none() {
            return Ok(());
        }
        let connected = self
            .backend
            .client_connected()
            .await
            .map_err(RotateError::Backend)?;
        if connected {
            self.spawn_watchdog();
            return Ok(());
        }
        self.restore().await
    }

    async fn restore_inner(&self) -> Result<(), RotateError> {
        let Some(record) = self.saved()? else {
            return Ok(());
        };
        self.generation.fetch_add(1, Ordering::SeqCst);
        let topology = self.backend.topology().await.map_err(|e| {
            self.log(&format!("restore probe failed: {e}"));
            RotateError::Backend(e)
        })?;
        let current = topology
            .logical_monitors
            .iter()
            .find(|l| l.connectors == [record.connector.clone()]);
        match current {
            Some(logical) if logical.transform == record.applied_transform => {}
            Some(logical) => {
                self.log(&format!(
                    "restore skipped: {} now has transform {} (changed since GNOMAD rotated it)",
                    record.connector, logical.transform
                ));
                fs::remove_file(&self.restore_path)?;
                return Ok(());
            }
            None => {
                self.log(&format!(
                    "restore skipped: {} is no longer present",
                    record.connector
                ));
                fs::remove_file(&self.restore_path)?;
                return Ok(());
            }
        }
        let requests =
            restore_requests(&record.previous).map_err(|_| RotateError::InvalidSavedValue)?;
        self.verify(&requests, "restore")
            .await
            .map_err(RotateError::VerifyFailed)?;
        self.apply(&requests, "restore")
            .await
            .map_err(RotateError::ApplyFailed)?;
        fs::remove_file(&self.restore_path)?;
        Ok(())
    }

    /// Restores once no RDP client has been connected for `idle_timeout`
    /// (counted from the rotation and from the last time one was seen). Runs
    /// independently of the RDP session, so a dead phone can't leave the
    /// monitor sideways. Exits when the rotation is restored or replaced.
    fn spawn_watchdog(self: &Arc<Self>) {
        let generation = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        let service = Arc::clone(self);
        let Ok(runtime) = tokio::runtime::Handle::try_current() else {
            return;
        };
        runtime.spawn(async move {
            let mut last_seen = Instant::now();
            loop {
                tokio::time::sleep(service.poll_interval).await;
                if service.generation.load(Ordering::SeqCst) != generation || !service.is_active() {
                    return;
                }
                match service.backend.client_connected().await {
                    Ok(true) => last_seen = Instant::now(),
                    Ok(false) if last_seen.elapsed() >= service.idle_timeout => {
                        service.log("no RDP client connected; restoring primary rotation");
                        if let Err(error) = service.restore().await {
                            service.log(&format!("watchdog restore failed: {error}"));
                        }
                        return;
                    }
                    Ok(false) => {}
                    // Uncertain: keep the rotation and check again.
                    Err(error) => service.log(&format!("client check failed: {error}")),
                }
            }
        });
    }

    async fn verify(&self, requests: &[LogicalMonitorRequest], what: &str) -> Result<(), String> {
        self.log(&format!(
            "{what} verify attempt: gdctl {}",
            gdctl_args(requests, true).join(" ")
        ));
        match self.backend.apply(requests, true).await {
            Ok(result) if result.success => {
                self.log(&format!("{what} verify ok"));
                Ok(())
            }
            Ok(result) => {
                let reason = format!(
                    "{what} verify rejected: stdout={} stderr={}",
                    result.stdout.trim(),
                    result.stderr.trim()
                );
                self.log(&reason);
                Err(reason)
            }
            Err(error) => {
                let reason = format!("{what} verify call failed: {error}");
                self.log(&reason);
                Err(reason)
            }
        }
    }

    async fn apply(&self, requests: &[LogicalMonitorRequest], what: &str) -> Result<(), String> {
        self.log(&format!(
            "{what} apply attempt: gdctl {}",
            gdctl_args(requests, false).join(" ")
        ));
        match self.backend.apply(requests, false).await {
            Ok(result) if result.success => {
                self.log(&format!("{what} apply ok"));
                Ok(())
            }
            Ok(result) => {
                let reason = format!(
                    "{what} apply rejected: stdout={} stderr={}",
                    result.stdout.trim(),
                    result.stderr.trim()
                );
                self.log(&reason);
                Err(reason)
            }
            Err(error) => {
                let reason = format!("{what} apply call failed: {error}");
                self.log(&reason);
                Err(reason)
            }
        }
    }

    fn saved(&self) -> Result<Option<RotateRecord>, RotateError> {
        let bytes = match fs::read(&self.restore_path) {
            Ok(bytes) => bytes,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(e) => return Err(e.into()),
        };
        let record: RotateRecord =
            serde_json::from_slice(&bytes).map_err(|_| RotateError::InvalidSavedValue)?;
        if record.previous.iter().filter(|m| m.primary).count() != 1
            || !record
                .previous
                .iter()
                .any(|m| m.connector == record.connector)
            || record
                .previous
                .iter()
                .any(|m| transform_name(m.transform).is_err())
        {
            return Err(RotateError::InvalidSavedValue);
        }
        Ok(Some(record))
    }

    fn save(&self, record: &RotateRecord) -> Result<(), RotateError> {
        let parent = self
            .restore_path
            .parent()
            .ok_or(RotateError::InvalidSavedValue)?;
        crate::platform::create_private_dir(parent)?;
        let tmp = self
            .restore_path
            .with_extension(format!("json.tmp.{}", std::process::id()));
        let result = (|| -> Result<(), RotateError> {
            let mut file = crate::platform::private_open_options()
                .write(true)
                .create_new(true)
                .open(&tmp)?;
            serde_json::to_writer(&mut file, record).map_err(io::Error::other)?;
            file.sync_all()?;
            fs::rename(&tmp, &self.restore_path)?;
            fs::File::open(parent)?.sync_all()?;
            Ok(())
        })();
        if result.is_err() {
            let _ = fs::remove_file(&tmp);
        }
        result
    }

    fn log(&self, line: &str) {
        tracing::info!(%line, "primary rotation");
        let result = (|| -> io::Result<()> {
            if let Some(parent) = self.log_path.parent() {
                crate::platform::create_private_dir(parent)?;
            }
            let mut file = crate::platform::private_open_options()
                .create(true)
                .append(true)
                .open(&self.log_path)?;
            let timestamp = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs())
                .unwrap_or(0);
            writeln!(file, "{timestamp} {line}")?;
            file.sync_all()
        })();
        if let Err(error) = result {
            tracing::warn!(%error, "failed to write geometry-apply.log");
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geometry::{LogicalMonitor, PhysicalMonitor};

    fn topology(logicals: Vec<(&str, u32, bool)>) -> Topology {
        Topology {
            monitors: logicals
                .iter()
                .map(|(c, _, _)| PhysicalMonitor {
                    connector: c.to_string(),
                    current_mode: Some("3840x2160@30.000".into()),
                    current_pixels: Some((3840, 2160)),
                    supported_scales: vec![],
                })
                .collect(),
            logical_monitors: logicals
                .iter()
                .map(|(c, t, p)| LogicalMonitor {
                    connectors: vec![c.to_string()],
                    origin: (0, 0),
                    scale: 2.6666667461395264,
                    transform: *t,
                    primary: *p,
                })
                .collect(),
        }
    }

    #[test]
    fn snapshot_accepts_single_unrotated_primary_and_rotates_only_its_transform() {
        let saved = snapshot(&topology(vec![("HDMI-2", 0, true)])).unwrap();
        let requests = rotated_requests(&saved).unwrap();
        assert_eq!(requests.len(), 1);
        assert_eq!(requests[0].transform, "90");
        assert_eq!(requests[0].mode, "3840x2160@30.000");
        assert_eq!(requests[0].scale, 2.6666667461395264);
        assert!(requests[0].primary);
        assert_eq!(restore_requests(&saved).unwrap()[0].transform, "normal");
    }

    #[test]
    fn snapshot_refuses_multi_monitor_already_rotated_and_no_primary() {
        assert!(snapshot(&topology(vec![("HDMI-1", 0, true), ("DP-1", 0, false)])).is_err());
        assert!(snapshot(&topology(vec![("HDMI-2", 1, true)])).is_err());
        assert!(snapshot(&topology(vec![("HDMI-2", 0, false)])).is_err());
        assert!(snapshot(&topology(vec![])).is_err());
    }

    #[test]
    fn rotated_args_never_persist() {
        let saved = snapshot(&topology(vec![("HDMI-2", 0, true)])).unwrap();
        let args = gdctl_args(&rotated_requests(&saved).unwrap(), false);
        assert!(!args.iter().any(|a| a == "--persistent"));
        assert!(args.windows(2).any(|w| w == ["--transform", "90"]));
    }
}
