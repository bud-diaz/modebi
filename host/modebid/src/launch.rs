use crate::apps::{discover_apps, is_safe_desktop_id};
use async_trait::async_trait;
use std::{
    env, fmt, fs, io,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::Stdio,
    sync::Arc,
};
use tokio::process::Command;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LaunchSupport {
    Supported,
    Unsupported(String),
}

impl LaunchSupport {
    pub fn status(&self) -> &'static str {
        match self {
            Self::Supported => "supported",
            Self::Unsupported(_) => "unsupported",
        }
    }
}

#[derive(Debug)]
pub enum LaunchBackendError {
    Spawn(io::Error),
    Exited(Option<i32>),
}

impl fmt::Display for LaunchBackendError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Spawn(error) => write!(formatter, "could not start gtk-launch: {error}"),
            Self::Exited(Some(code)) => write!(formatter, "gtk-launch exited with status {code}"),
            Self::Exited(None) => write!(formatter, "gtk-launch was terminated by a signal"),
        }
    }
}

#[async_trait]
pub trait LaunchBackend: Send + Sync {
    fn support(&self) -> LaunchSupport;
    async fn launch(&self, desktop_id: &str) -> Result<(), LaunchBackendError>;
}

pub struct GtkLaunchBackend {
    executable: Option<PathBuf>,
    support: LaunchSupport,
}

impl GtkLaunchBackend {
    pub fn detect() -> Self {
        let executable = find_executable("gtk-launch");
        let has_display =
            env::var_os("DISPLAY").is_some() || env::var_os("WAYLAND_DISPLAY").is_some();
        let has_session_bus = env::var_os("DBUS_SESSION_BUS_ADDRESS").is_some();
        let support = if executable.is_none() {
            LaunchSupport::Unsupported("gtk-launch was not found in PATH".to_string())
        } else if !has_display {
            LaunchSupport::Unsupported(
                "modebid is not running with DISPLAY or WAYLAND_DISPLAY".to_string(),
            )
        } else if !has_session_bus {
            LaunchSupport::Unsupported(
                "modebid is not running with DBUS_SESSION_BUS_ADDRESS".to_string(),
            )
        } else {
            LaunchSupport::Supported
        };
        Self {
            executable,
            support,
        }
    }
}

#[async_trait]
impl LaunchBackend for GtkLaunchBackend {
    fn support(&self) -> LaunchSupport {
        self.support.clone()
    }

    async fn launch(&self, desktop_id: &str) -> Result<(), LaunchBackendError> {
        let executable = self.executable.as_ref().ok_or_else(|| {
            LaunchBackendError::Spawn(io::Error::new(
                io::ErrorKind::NotFound,
                "gtk-launch is unavailable",
            ))
        })?;
        let status = Command::new(executable)
            .arg("--")
            .arg(desktop_id)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .await
            .map_err(LaunchBackendError::Spawn)?;
        if status.success() {
            Ok(())
        } else {
            Err(LaunchBackendError::Exited(status.code()))
        }
    }
}

pub struct LaunchService {
    app_dirs: Vec<PathBuf>,
    backend: Arc<dyn LaunchBackend>,
}

impl LaunchService {
    pub fn new(app_dirs: Vec<PathBuf>, backend: Arc<dyn LaunchBackend>) -> Self {
        Self { app_dirs, backend }
    }

    pub fn support(&self) -> LaunchSupport {
        self.backend.support()
    }

    pub async fn launch(&self, desktop_id: &str) -> Result<(), LaunchError> {
        if !is_safe_desktop_id(desktop_id) {
            return Err(LaunchError::NotFound);
        }
        let Some(app) = discover_apps(&self.app_dirs)
            .into_iter()
            .find(|app| app.id == desktop_id)
        else {
            return Err(LaunchError::NotFound);
        };
        if !app.launchable {
            return Err(LaunchError::NotLaunchable);
        }
        if let LaunchSupport::Unsupported(reason) = self.backend.support() {
            return Err(LaunchError::Unsupported(reason));
        }
        self.backend
            .launch(desktop_id)
            .await
            .map_err(LaunchError::Backend)?;
        tracing::info!(app_id = %desktop_id, "launched desktop application");
        Ok(())
    }
}

#[derive(Debug)]
pub enum LaunchError {
    NotFound,
    NotLaunchable,
    Unsupported(String),
    Backend(LaunchBackendError),
}

fn find_executable(name: &str) -> Option<PathBuf> {
    let path = env::var_os("PATH")?;
    env::split_paths(&path)
        .map(|directory| directory.join(name))
        .find(|candidate| is_executable(candidate))
}

fn is_executable(path: &Path) -> bool {
    fs::metadata(path)
        .map(|metadata| metadata.is_file() && metadata.permissions().mode() & 0o111 != 0)
        .unwrap_or(false)
}
