//! GNOME Remote Desktop's virtual-display mode. Never changes a physical monitor.
use async_trait::async_trait;
use serde::{Deserialize, Serialize};
use std::{
    env, fs, io,
    os::unix::fs::{OpenOptionsExt, PermissionsExt},
    path::PathBuf,
    process::Stdio,
    sync::Arc,
};
use tokio::{process::Command, sync::Mutex};

const SCHEMA: &str = "org.gnome.desktop.remote-desktop.rdp";
const KEY: &str = "screen-share-mode";
const DOCK_SCHEMA: &str = "org.gnome.shell.extensions.dash-to-dock";
const DOCK_KEY: &str = "multi-monitor";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DisplaySupport {
    Supported,
    Unsupported(String),
}
impl DisplaySupport {
    pub fn status(&self) -> &'static str {
        match self {
            Self::Supported => "supported",
            Self::Unsupported(_) => "unsupported",
        }
    }
}
#[derive(Debug)]
pub enum DisplayError {
    Unsupported(String),
    Io(io::Error),
    Backend(String),
    InvalidSavedValue,
    ActiveClient,
}
impl std::fmt::Display for DisplayError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for DisplayError {}
impl From<io::Error> for DisplayError {
    fn from(e: io::Error) -> Self {
        Self::Io(e)
    }
}

#[async_trait]
pub trait DisplayBackend: Send + Sync {
    async fn support(&self) -> DisplaySupport;
    async fn get_mode(&self) -> Result<String, DisplayError>;
    async fn set_mode(&self, value: &str) -> Result<(), DisplayError>;
    async fn restart(&self) -> Result<(), DisplayError>;
    /// Err on an uncertain connection check; never restart an active RDP session on recovery.
    async fn client_connected(&self) -> Result<bool, DisplayError>;
    /// None means Ubuntu Dock is not installed; do not mutate unrelated docks.
    async fn get_dock_multi_monitor(&self) -> Result<Option<bool>, DisplayError>;
    async fn set_dock_multi_monitor(&self, enabled: bool) -> Result<(), DisplayError>;
}

#[cfg(test)]
mod tests {
    #[test]
    fn established_rdp_socket_prevents_crash_restore() {
        let sockets = "0 0 192.0.2.10:3389 192.0.2.20:54321\n0 0 192.0.2.10:443 192.0.2.20:60000";
        assert!(super::has_rdp_client(sockets));
        assert!(!super::has_rdp_client("0 0 192.0.2.10:443 192.0.2.20:3389"));
    }
}

fn has_rdp_client(connections: &str) -> bool {
    connections.lines().any(|line| {
        line.split_whitespace()
            .nth(2)
            .is_some_and(|local| local.ends_with(":3389") || local.ends_with(":3390"))
    })
}

pub struct GnomeDisplayBackend;
impl GnomeDisplayBackend {
    pub fn detect() -> Self {
        Self
    }
}
async fn run(program: &str, args: &[&str]) -> Result<String, DisplayError> {
    let output = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .output()
        .await
        .map_err(|e| DisplayError::Backend(format!("{program}: {e}")))?;
    if !output.status.success() {
        return Err(DisplayError::Backend(format!(
            "{program} {args:?} exited {}: {}",
            output.status,
            String::from_utf8_lossy(&output.stderr)
        )));
    }
    Ok(String::from_utf8_lossy(&output.stdout).trim().to_string())
}
#[async_trait]
impl DisplayBackend for GnomeDisplayBackend {
    async fn support(&self) -> DisplaySupport {
        if env::var_os("DBUS_SESSION_BUS_ADDRESS").is_none() {
            return DisplaySupport::Unsupported("No user session D-Bus address".into());
        }
        match run("gsettings", &["list-keys", SCHEMA]).await {
            Ok(keys) if keys.lines().any(|key| key == KEY) => {}
            Ok(_) => {
                return DisplaySupport::Unsupported(
                    "GRD screen-share-mode schema key not found".into(),
                )
            }
            Err(e) => return DisplaySupport::Unsupported(format!("gsettings unavailable: {e}")),
        }
        match run(
            "systemctl",
            &["--user", "is-active", "gnome-remote-desktop.service"],
        )
        .await
        {
            Ok(state) if state == "active" => DisplaySupport::Supported,
            Ok(state) => DisplaySupport::Unsupported(format!("GNOME Remote Desktop is {state}")),
            Err(e) => DisplaySupport::Unsupported(format!("GNOME Remote Desktop not active: {e}")),
        }
    }
    async fn get_mode(&self) -> Result<String, DisplayError> {
        let value = run("gsettings", &["get", SCHEMA, KEY]).await?;
        Ok(value.trim_matches('\'').to_string())
    }
    async fn set_mode(&self, value: &str) -> Result<(), DisplayError> {
        if !matches!(value, "extend" | "mirror-primary") {
            return Err(DisplayError::InvalidSavedValue);
        }
        run("gsettings", &["set", SCHEMA, KEY, value])
            .await
            .map(|_| ())
    }
    async fn restart(&self) -> Result<(), DisplayError> {
        run(
            "systemctl",
            &["--user", "restart", "gnome-remote-desktop.service"],
        )
        .await
        .map(|_| ())
    }
    async fn client_connected(&self) -> Result<bool, DisplayError> {
        // A conservative check of standard GRD RDP ports; failure blocks recovery.
        let connections = run("ss", &["-Htn", "state", "established"]).await?;
        Ok(has_rdp_client(&connections))
    }
    async fn get_dock_multi_monitor(&self) -> Result<Option<bool>, DisplayError> {
        let schemas = run("gsettings", &["list-schemas"]).await?;
        if !schemas.lines().any(|line| line == DOCK_SCHEMA) {
            return Ok(None);
        }
        let keys = run("gsettings", &["list-keys", DOCK_SCHEMA]).await?;
        if !keys.lines().any(|line| line == DOCK_KEY) {
            return Ok(None);
        }
        match run("gsettings", &["get", DOCK_SCHEMA, DOCK_KEY])
            .await?
            .as_str()
        {
            "true" => Ok(Some(true)),
            "false" => Ok(Some(false)),
            value => Err(DisplayError::Backend(format!(
                "invalid Ubuntu Dock value: {value}"
            ))),
        }
    }
    async fn set_dock_multi_monitor(&self, enabled: bool) -> Result<(), DisplayError> {
        run(
            "gsettings",
            &[
                "set",
                DOCK_SCHEMA,
                DOCK_KEY,
                if enabled { "true" } else { "false" },
            ],
        )
        .await
        .map(|_| ())
    }
}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DisplayStatus {
    pub status: &'static str,
    pub mode: &'static str,
    pub reason: Option<String>,
}
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct RestoreRecord {
    previous: String,
    /// Some(false) only when Modebi changed Ubuntu Dock from false to true.
    /// Optional for compatibility with restore files written by older releases.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    dock_multi_monitor: Option<bool>,
}

pub struct DisplayService {
    backend: Arc<dyn DisplayBackend>,
    restore_path: PathBuf,
    lock: Mutex<()>,
}
impl DisplayService {
    pub fn new(backend: Arc<dyn DisplayBackend>, restore_path: PathBuf) -> Self {
        Self {
            backend,
            restore_path,
            lock: Mutex::new(()),
        }
    }
    pub fn detect() -> Self {
        let base = env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/state")))
            .unwrap_or_else(|| PathBuf::from("/nonexistent"));
        Self::new(
            Arc::new(GnomeDisplayBackend::detect()),
            base.join("modebi/display-restore.json"),
        )
    }
    pub fn pending_recovery(&self) -> bool {
        self.restore_path.exists()
    }
    pub async fn status(&self) -> DisplayStatus {
        match self.backend.support().await {
            DisplaySupport::Unsupported(reason) => DisplayStatus {
                status: "unsupported",
                mode: "mirror",
                reason: Some(reason),
            },
            DisplaySupport::Supported => match self.backend.get_mode().await {
                Ok(mode) if mode == "extend" => DisplayStatus {
                    status: "supported",
                    mode: "phone",
                    reason: None,
                },
                Ok(_) => DisplayStatus {
                    status: "supported",
                    mode: "mirror",
                    reason: None,
                },
                Err(e) => DisplayStatus {
                    status: "unsupported",
                    mode: "mirror",
                    reason: Some(e.to_string()),
                },
            },
        }
    }
    async fn ensure_supported(&self) -> Result<(), DisplayError> {
        match self.backend.support().await {
            DisplaySupport::Supported => Ok(()),
            DisplaySupport::Unsupported(reason) => Err(DisplayError::Unsupported(reason)),
        }
    }
    pub async fn enable_phone_mode(&self) -> Result<DisplayStatus, DisplayError> {
        let _guard = self.lock.lock().await;
        self.ensure_supported().await?;
        if self.backend.get_mode().await? == "extend" {
            return Ok(self.status().await);
        }
        if self.backend.client_connected().await? {
            return Err(DisplayError::ActiveClient);
        }
        let previous = self.backend.get_mode().await?;
        if !matches!(previous.as_str(), "mirror-primary" | "extend") {
            return Err(DisplayError::InvalidSavedValue);
        }
        let saved = self.saved()?;
        if saved.is_none() {
            let dock_multi_monitor = match self.backend.get_dock_multi_monitor().await? {
                Some(false) => Some(false),
                _ => None,
            };
            self.save(&previous, dock_multi_monitor)?;
        }
        // Ownership was recorded durably before the dock preference is changed.
        if self
            .saved()?
            .is_some_and(|record| record.dock_multi_monitor == Some(false))
            && self.backend.get_dock_multi_monitor().await? == Some(false)
        {
            self.backend.set_dock_multi_monitor(true).await?;
        }
        self.backend.set_mode("extend").await?;
        self.backend.restart().await?;
        Ok(self.status().await)
    }
    pub async fn restore(&self) -> Result<DisplayStatus, DisplayError> {
        let _guard = self.lock.lock().await;
        self.ensure_supported().await?;
        self.restore_inner().await?;
        Ok(self.status().await)
    }
    async fn restore_inner(&self) -> Result<(), DisplayError> {
        let saved = self.saved()?;
        let target = saved
            .as_ref()
            .map_or("mirror-primary", |record| record.previous.as_str());
        if self.backend.get_mode().await? != target {
            self.backend.set_mode(target).await?;
            self.backend.restart().await?;
        }
        if saved
            .as_ref()
            .is_some_and(|record| record.dock_multi_monitor == Some(false))
            && self.backend.get_dock_multi_monitor().await? == Some(true)
        {
            self.backend.set_dock_multi_monitor(false).await?;
        }
        if saved.is_some() {
            fs::remove_file(&self.restore_path)?;
        }
        Ok(())
    }
    pub async fn recover(&self) -> Result<(), DisplayError> {
        let _guard = self.lock.lock().await;
        if self.saved()?.is_none() {
            return Ok(());
        }
        self.ensure_supported().await?;
        if self.backend.client_connected().await? {
            return Ok(());
        }
        self.restore_inner().await
    }
    fn saved(&self) -> Result<Option<RestoreRecord>, DisplayError> {
        let bytes = match fs::read(&self.restore_path) {
            Ok(bytes) => bytes,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
            Err(e) => return Err(e.into()),
        };
        let record: RestoreRecord =
            serde_json::from_slice(&bytes).map_err(|_| DisplayError::InvalidSavedValue)?;
        if !matches!(record.previous.as_str(), "mirror-primary" | "extend")
            || record.dock_multi_monitor == Some(true)
        {
            return Err(DisplayError::InvalidSavedValue);
        }
        Ok(Some(record))
    }
    fn save(&self, previous: &str, dock_multi_monitor: Option<bool>) -> Result<(), DisplayError> {
        let parent = self
            .restore_path
            .parent()
            .ok_or(DisplayError::InvalidSavedValue)?;
        fs::create_dir_all(parent)?;
        fs::set_permissions(parent, fs::Permissions::from_mode(0o700))?;
        let tmp = self
            .restore_path
            .with_extension(format!("json.tmp.{}", std::process::id()));
        let result = (|| -> Result<(), DisplayError> {
            let mut file = fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .mode(0o600)
                .open(&tmp)?;
            serde_json::to_writer(
                &mut file,
                &RestoreRecord {
                    previous: previous.into(),
                    dock_multi_monitor,
                },
            )
            .map_err(io::Error::other)?;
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
}
