use crate::apps::{discover_apps, is_safe_desktop_id, DesktopApp};
use async_trait::async_trait;
use std::{env, fmt, io, path::PathBuf, process::Stdio, sync::Arc};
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
            Self::Spawn(error) => {
                write!(formatter, "could not start application launcher: {error}")
            }
            Self::Exited(Some(code)) => {
                write!(formatter, "application launcher exited with status {code}")
            }
            Self::Exited(None) => write!(formatter, "application launcher was terminated"),
        }
    }
}

#[async_trait]
pub trait LaunchBackend: Send + Sync {
    fn support(&self) -> LaunchSupport;
    async fn launch(&self, desktop_id: &str) -> Result<(), LaunchBackendError>;
}

#[cfg(unix)]
pub struct GtkLaunchBackend {
    executable: Option<PathBuf>,
    support: LaunchSupport,
}

#[cfg(unix)]
impl GtkLaunchBackend {
    pub fn detect() -> Self {
        let executable = crate::platform::find_executable("gtk-launch");
        let has_display =
            env::var_os("DISPLAY").is_some() || env::var_os("WAYLAND_DISPLAY").is_some();
        let has_session_bus = env::var_os("DBUS_SESSION_BUS_ADDRESS").is_some();
        let support = if executable.is_none() {
            LaunchSupport::Unsupported("gtk-launch was not found in PATH".to_string())
        } else if !has_display {
            LaunchSupport::Unsupported(
                "gnomadd is not running with DISPLAY or WAYLAND_DISPLAY".to_string(),
            )
        } else if !has_session_bus {
            LaunchSupport::Unsupported(
                "gnomadd is not running with DBUS_SESSION_BUS_ADDRESS".to_string(),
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

#[cfg(unix)]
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

#[cfg(windows)]
pub struct ShellLaunchBackend {
    executable: Option<PathBuf>,
    support: LaunchSupport,
}

#[cfg(windows)]
impl ShellLaunchBackend {
    pub fn detect() -> Self {
        let executable = env::var_os("WINDIR")
            .map(PathBuf::from)
            .map(|windows| windows.join("explorer.exe"))
            .filter(|path| crate::platform::is_executable(path))
            .or_else(|| crate::platform::find_executable("explorer"));
        let support = if executable.is_some() {
            LaunchSupport::Supported
        } else {
            LaunchSupport::Unsupported("explorer.exe was not found".to_string())
        };
        Self {
            executable,
            support,
        }
    }
}

#[cfg(windows)]
#[async_trait]
impl LaunchBackend for ShellLaunchBackend {
    fn support(&self) -> LaunchSupport {
        self.support.clone()
    }

    async fn launch(&self, desktop_id: &str) -> Result<(), LaunchBackendError> {
        let executable = self.executable.as_ref().ok_or_else(|| {
            LaunchBackendError::Spawn(io::Error::new(
                io::ErrorKind::NotFound,
                "explorer.exe is unavailable",
            ))
        })?;
        // explorer.exe hands `shell:AppsFolder\...` off to the single
        // already-running Explorer shell process via IPC and then exits
        // itself -- its own exit code does not reflect whether that
        // request actually succeeded (it is commonly non-zero even on a
        // successful launch). A failed *spawn* (explorer.exe couldn't
        // start at all) is the only failure this backend can actually
        // observe; waiting on and checking its exit status produced false
        // "could not launch" errors for app launches that visibly
        // succeeded on the Windows session.
        Command::new(executable)
            .arg(format!(r"shell:AppsFolder\{desktop_id}"))
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .map_err(LaunchBackendError::Spawn)?;
        Ok(())
    }
}

enum AppCatalog {
    Directories(Vec<PathBuf>),
    Static(Vec<DesktopApp>),
}

pub struct LaunchService {
    catalog: AppCatalog,
    backend: Arc<dyn LaunchBackend>,
}

impl LaunchService {
    pub fn new(app_dirs: Vec<PathBuf>, backend: Arc<dyn LaunchBackend>) -> Self {
        Self {
            catalog: AppCatalog::Directories(app_dirs),
            backend,
        }
    }

    pub fn with_apps(apps: Vec<DesktopApp>, backend: Arc<dyn LaunchBackend>) -> Self {
        Self {
            catalog: AppCatalog::Static(apps),
            backend,
        }
    }

    pub fn support(&self) -> LaunchSupport {
        self.backend.support()
    }

    pub async fn launch(&self, desktop_id: &str) -> Result<(), LaunchError> {
        if !is_safe_desktop_id(desktop_id) {
            return Err(LaunchError::NotFound);
        }
        let apps = match &self.catalog {
            AppCatalog::Directories(dirs) => discover_apps(dirs),
            AppCatalog::Static(apps) => apps.clone(),
        };
        let Some(app) = apps.into_iter().find(|app| app.id == desktop_id) else {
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
