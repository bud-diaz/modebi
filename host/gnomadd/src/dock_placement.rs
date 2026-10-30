//! Flips GNOMAD's dock-placement GNOME Shell extension
//! (`gnomad-dock-placement@gnomad`, see `host/gnome-shell/`) from opt-in to
//! enabled-by-default -- but only the first time it becomes visible to a
//! freshly logged-in session, and never again afterward. GNOME Shell can't
//! see a newly installed extension until the next login (see
//! `docs/dock-relative-placement.md`), so this is designed to be called
//! once at every `gnomadd` startup: it's a cheap no-op once a marker file
//! confirms the one real attempt has already happened, and a cheap no-op
//! while the extension still isn't visible yet (no marker written in that
//! case, so a later login/startup gets another chance). Once we've acted
//! once -- enabled it, or tried and failed -- we never touch the user's own
//! choice again; a user who disables it afterward stays disabled forever.
use async_trait::async_trait;
use std::{env, fs, io, path::PathBuf, process::Stdio};
use tokio::process::Command;

const UUID: &str = "gnomad-dock-placement@gnomad";

#[derive(Debug)]
pub enum DockPlacementError {
    Io(io::Error),
    Backend(String),
}
impl std::fmt::Display for DockPlacementError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for DockPlacementError {}
impl From<io::Error> for DockPlacementError {
    fn from(e: io::Error) -> Self {
        Self::Io(e)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DockPlacementDefaultOutcome {
    /// The one-time attempt already happened in a prior run; nothing done.
    AlreadyHandled,
    /// GNOME Shell hasn't discovered the extension yet; nothing done, and no
    /// marker written, so the next startup/login gets another chance.
    NotYetVisible,
    /// First contact: the extension was visible and is now enabled.
    Enabled,
    /// First contact: the extension was visible but `enable` failed; still
    /// marked as handled so we don't retry forever.
    EnableFailed,
}

#[async_trait]
pub trait DockPlacementBackend: Send + Sync {
    /// Whether GNOME Shell's extension system can see the extension at all
    /// yet (requires a login after install/upgrade; see module docs).
    async fn is_visible(&self) -> bool;
    async fn enable(&self) -> Result<(), DockPlacementError>;
}

pub struct GnomeDockPlacementBackend;
impl GnomeDockPlacementBackend {
    pub fn detect() -> Self {
        Self
    }
}
#[async_trait]
impl DockPlacementBackend for GnomeDockPlacementBackend {
    async fn is_visible(&self) -> bool {
        Command::new("gnome-extensions")
            .args(["info", UUID])
            .stdin(Stdio::null())
            .output()
            .await
            .map(|output| output.status.success())
            .unwrap_or(false)
    }
    async fn enable(&self) -> Result<(), DockPlacementError> {
        let output = Command::new("gnome-extensions")
            .args(["enable", UUID])
            .stdin(Stdio::null())
            .output()
            .await
            .map_err(|e| DockPlacementError::Backend(format!("gnome-extensions enable: {e}")))?;
        if !output.status.success() {
            return Err(DockPlacementError::Backend(
                String::from_utf8_lossy(&output.stderr).trim().to_string(),
            ));
        }
        Ok(())
    }
}

pub struct DockPlacementDefaultService<B: DockPlacementBackend> {
    backend: B,
    marker_path: PathBuf,
}
impl DockPlacementDefaultService<GnomeDockPlacementBackend> {
    pub fn detect() -> Self {
        let base = env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/state")))
            .unwrap_or_else(|| PathBuf::from("/nonexistent"));
        Self::new(
            GnomeDockPlacementBackend::detect(),
            base.join("gnomad/dock-placement-default-applied"),
        )
    }
}
impl<B: DockPlacementBackend> DockPlacementDefaultService<B> {
    pub fn new(backend: B, marker_path: PathBuf) -> Self {
        Self {
            backend,
            marker_path,
        }
    }
    pub async fn ensure_default_enabled(
        &self,
    ) -> Result<DockPlacementDefaultOutcome, DockPlacementError> {
        if self.marker_path.exists() {
            return Ok(DockPlacementDefaultOutcome::AlreadyHandled);
        }
        if !self.backend.is_visible().await {
            return Ok(DockPlacementDefaultOutcome::NotYetVisible);
        }
        let outcome = match self.backend.enable().await {
            Ok(()) => DockPlacementDefaultOutcome::Enabled,
            Err(_) => DockPlacementDefaultOutcome::EnableFailed,
        };
        self.write_marker()?;
        Ok(outcome)
    }
    fn write_marker(&self) -> Result<(), DockPlacementError> {
        if let Some(parent) = self.marker_path.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(&self.marker_path, b"")?;
        Ok(())
    }
}
