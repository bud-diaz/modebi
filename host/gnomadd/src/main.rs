// Task Scheduler's `Interactive` logon type runs gnomadd directly in the
// user's desktop session (not Session 0), so a default console-subsystem
// binary pops a visible, focus-stealing console window on every logon.
// The `windows` GUI subsystem never allocates one in the first place --
// no window-hiding workaround needed. No effect on other targets.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(unix)]
use gnomadd::dock_placement::{DockPlacementDefaultOutcome, DockPlacementDefaultService};
use gnomadd::{
    apps::default_application_dirs,
    pairing::{bind_control_socket, serve_control, PairingManager, SystemClock},
    router, AppState,
};
use std::{
    env,
    net::{SocketAddr, UdpSocket},
    path::PathBuf,
    sync::Arc,
};
use tokio::net::TcpListener;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let home = home_dir().ok_or_else(|| anyhow::anyhow!("{HOME_VAR} is required"))?;
    let state_dir = state_dir(Some(&home))?;
    init_tracing(&state_dir)?;

    warn_legacy_environment();
    #[cfg(target_os = "linux")]
    migrate_legacy_state()?;

    let bind = env::var("GNOMAD_BIND").unwrap_or_else(|_| "127.0.0.1:8765".to_string());
    let addr: SocketAddr = bind.parse()?;
    let token_path = env::var_os("GNOMAD_TOKEN_PATH")
        .map(PathBuf::from)
        .unwrap_or_else(|| state_dir.join("token.json"));
    let control_path = control_socket_path(&state_dir);
    let public_url = resolve_public_url(addr, env::var("GNOMAD_PUBLIC_URL").ok());

    let pairing = Arc::new(PairingManager::new(
        token_path,
        public_url,
        Arc::new(SystemClock),
    )?);
    let state = Arc::new(AppState::new(
        Arc::clone(&pairing),
        default_application_dirs(Some(&home)),
        home,
    )?);
    // Real port bind + DXGI probe happen here, not inside `AppState::new`,
    // so every test (which also goes through `AppState::new`) stays cheap.
    state.enable_desktop_server();
    let app = router(state);
    let listener = TcpListener::bind(addr).await?;
    let control_listener = bind_control_socket(&control_path).await?;

    // Best-effort, one-time-ever flip of dock placement to enabled-by-default
    // -- see dock_placement's module docs. Spawned so a slow/unavailable
    // `gnome-extensions` can never delay the server starting to listen.
    #[cfg(unix)]
    tokio::spawn(async move {
        match DockPlacementDefaultService::detect()
            .ensure_default_enabled()
            .await
        {
            Ok(DockPlacementDefaultOutcome::Enabled) => {
                tracing::info!("dock placement enabled by default for this desktop session")
            }
            Ok(DockPlacementDefaultOutcome::EnableFailed) => {
                tracing::warn!("dock placement was visible but failed to enable; not retrying")
            }
            Ok(DockPlacementDefaultOutcome::NotYetVisible) => tracing::debug!(
                "dock placement not yet visible to this session; will retry next startup"
            ),
            Ok(DockPlacementDefaultOutcome::AlreadyHandled) => {}
            Err(e) => tracing::warn!(error = %e, "dock placement default-enable check failed"),
        }
    });

    tracing::info!(%addr, control_socket = %control_path.display(), "gnomadd listening");
    let result: anyhow::Result<()> = tokio::select! {
        result = async { axum::serve(listener, app).await } => result.map_err(Into::into),
        result = serve_control(control_listener, pairing) => result.map_err(Into::into),
    };
    // A named pipe disappears with its last handle; only a Unix socket leaves a file.
    #[cfg(unix)]
    let _ = std::fs::remove_file(control_path);
    result
}

fn warn_legacy_environment() {
    const LEGACY: &[(&str, &str)] = &[
        ("MODEBID_BIND", "GNOMAD_BIND"),
        ("MODEBID_TOKEN_PATH", "GNOMAD_TOKEN_PATH"),
        ("MODEBID_PUBLIC_URL", "GNOMAD_PUBLIC_URL"),
        ("MODEBID_CONTROL_SOCKET", "GNOMAD_CONTROL_SOCKET"),
        ("MODEBID_PHONE_GEOMETRY", "GNOMAD_PHONE_GEOMETRY"),
        ("MODEBID_PROBE_SCRIPT", "GNOMAD_PROBE_SCRIPT"),
    ];
    for (old, new) in LEGACY {
        if env::var_os(old).is_some() {
            tracing::warn!(
                legacy_variable = old,
                replacement = new,
                "legacy environment variable is ignored"
            );
        }
    }
}

#[cfg(target_os = "linux")]
fn migrate_legacy_state() -> anyhow::Result<()> {
    let base = env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .or_else(|| home_dir().map(|h| h.join(".local/state")));
    let Some(base) = base else {
        return Ok(());
    };
    let old = base.join("modebi");
    let new = base.join("gnomad");
    if new.exists() {
        if old.exists() {
            tracing::warn!(from = %old.display(), to = %new.display(), "legacy state directory left in place because GNOMAD state already exists");
        }
        return Ok(());
    }
    if !old.exists() {
        return Ok(());
    }
    match std::fs::rename(&old, &new) {
        Ok(()) => {
            tracing::info!(from = %old.display(), to = %new.display(), "migrated legacy state directory")
        }
        Err(rename_error) => {
            std::fs::create_dir_all(&new)?;
            copy_tree(&old, &new)?;
            std::fs::remove_dir_all(&old)?;
            tracing::info!(from = %old.display(), to = %new.display(), %rename_error, "copied and removed legacy state directory across filesystems");
        }
    }
    Ok(())
}

#[cfg(target_os = "linux")]
fn copy_tree(from: &std::path::Path, to: &std::path::Path) -> anyhow::Result<()> {
    for entry in std::fs::read_dir(from)? {
        let entry = entry?;
        let target = to.join(entry.file_name());
        if entry.file_type()?.is_dir() {
            std::fs::create_dir_all(&target)?;
            copy_tree(&entry.path(), &target)?;
        } else {
            std::fs::copy(entry.path(), target)?;
        }
    }
    Ok(())
}

#[cfg(unix)]
const HOME_VAR: &str = "HOME";
#[cfg(windows)]
const HOME_VAR: &str = "USERPROFILE";

fn home_dir() -> Option<PathBuf> {
    env::var_os(HOME_VAR).map(PathBuf::from)
}

#[cfg(unix)]
fn state_dir(home: Option<&std::path::Path>) -> anyhow::Result<PathBuf> {
    if let Some(path) = env::var_os("XDG_STATE_HOME") {
        return Ok(PathBuf::from(path).join("gnomad"));
    }
    home.map(|path| path.join(".local/state/gnomad"))
        .ok_or_else(|| anyhow::anyhow!("HOME or XDG_STATE_HOME is required"))
}

/// `%LOCALAPPDATA%\GNOMAD`: per-user, not roamed, and its inherited ACL
/// already limits it to the user (plus SYSTEM and Administrators).
#[cfg(windows)]
fn state_dir(home: Option<&std::path::Path>) -> anyhow::Result<PathBuf> {
    if let Some(path) = env::var_os("LOCALAPPDATA") {
        return Ok(PathBuf::from(path).join("GNOMAD"));
    }
    home.map(|path| path.join(r"AppData\Local\GNOMAD"))
        .ok_or_else(|| anyhow::anyhow!("LOCALAPPDATA or USERPROFILE is required"))
}

/// On Windows, `gnomadd` is a GUI-subsystem binary (see the crate-root
/// attribute above) specifically so Task Scheduler's `Interactive` logon
/// never pops a console window -- but that also means stdout goes nowhere
/// at all, unlike Linux where it's captured by systemd/journald. Without
/// this, there would be no way to ever inspect gnomadd's logs on Windows.
/// Writes to `<state_dir>/gnomadd.log` (append, uncapped -- this is a
/// diagnostic aid for development, not a production log-rotation story
/// yet). Linux keeps logging to stdout unchanged.
#[cfg_attr(not(windows), allow(unused_variables))]
fn init_tracing(state_dir: &std::path::Path) -> anyhow::Result<()> {
    use tracing_subscriber::fmt::writer::BoxMakeWriter;

    let filter =
        tracing_subscriber::EnvFilter::from_default_env().add_directive("gnomadd=info".parse()?);

    #[cfg(windows)]
    let writer = {
        std::fs::create_dir_all(state_dir).ok();
        match std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(state_dir.join("gnomadd.log"))
        {
            Ok(file) => BoxMakeWriter::new(std::sync::Mutex::new(file)),
            Err(_) => BoxMakeWriter::new(std::io::stdout),
        }
    };
    #[cfg(not(windows))]
    let writer = BoxMakeWriter::new(std::io::stdout);

    tracing_subscriber::fmt()
        .with_env_filter(filter)
        .with_writer(writer)
        .with_ansi(cfg!(not(windows)))
        .init();
    Ok(())
}

/// Resolves the URL handed to the phone for pairing: an explicit override
/// always wins, a specific bind address is used directly, and an unspecified
/// bind address (e.g. `0.0.0.0`) falls back to auto-detecting the machine's
/// own LAN IPv4 since there's no single "the" address to report otherwise.
fn resolve_public_url(addr: SocketAddr, env_override: Option<String>) -> Option<String> {
    env_override.or_else(|| {
        if addr.ip().is_unspecified() {
            detect_lan_ipv4().map(|ip| format!("http://{ip}:{}", addr.port()))
        } else {
            Some(format!("http://{addr}"))
        }
    })
}

/// When bound to an unspecified address (e.g. `0.0.0.0`), there's no single
/// "the" address to hand to the phone for pairing. Ask the OS which local
/// interface it would route outbound traffic through instead of requiring a
/// static `GNOMAD_PUBLIC_URL`, which would go stale across DHCP renewals.
/// This opens no connection; UDP `connect` only picks a local route.
fn detect_lan_ipv4() -> Option<std::net::IpAddr> {
    let socket = UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect("1.1.1.1:80").ok()?;
    socket.local_addr().ok().map(|addr| addr.ip())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn explicit_override_wins_regardless_of_bind_address() {
        let addr: SocketAddr = "0.0.0.0:8765".parse().unwrap();
        assert_eq!(
            resolve_public_url(addr, Some("http://override.example:9999".to_string())),
            Some("http://override.example:9999".to_string())
        );
    }

    #[test]
    fn specified_bind_address_is_used_directly() {
        let addr: SocketAddr = "192.168.1.50:8765".parse().unwrap();
        assert_eq!(
            resolve_public_url(addr, None),
            Some("http://192.168.1.50:8765".to_string())
        );
    }

    #[test]
    fn unspecified_bind_address_falls_back_to_lan_autodetect() {
        let addr: SocketAddr = "0.0.0.0:8765".parse().unwrap();
        let resolved = resolve_public_url(addr, None);
        // detect_lan_ipv4() only fails if the sandbox has no route at all;
        // when it succeeds the result must carry the bind port and a real,
        // non-loopback host, not the unspecified 0.0.0.0 we started from.
        if let Some(url) = resolved {
            assert!(url.starts_with("http://"));
            assert!(url.ends_with(":8765"));
            assert!(!url.contains("0.0.0.0"));
        }
    }

    #[test]
    fn detect_lan_ipv4_returns_a_real_non_loopback_address() {
        if let Some(ip) = detect_lan_ipv4() {
            assert!(!ip.is_loopback());
            assert!(!ip.is_unspecified());
        }
    }
}

#[cfg(unix)]
fn control_socket_path(state_dir: &std::path::Path) -> PathBuf {
    if let Some(path) = env::var_os("GNOMAD_CONTROL_SOCKET") {
        return PathBuf::from(path);
    }
    if let Some(path) = env::var_os("XDG_RUNTIME_DIR") {
        return PathBuf::from(path).join("gnomad/gnomadd.sock");
    }
    state_dir.join("runtime/gnomadd.sock")
}

/// `\\.\pipe\gnomad-<user>`. Must match `gnomad-cli`'s `control_socket_path`.
#[cfg(windows)]
fn control_socket_path(_state_dir: &std::path::Path) -> PathBuf {
    if let Some(path) = env::var_os("GNOMAD_CONTROL_SOCKET") {
        return PathBuf::from(path);
    }
    let user: String = env::var("USERNAME")
        .unwrap_or_default()
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.') {
                c
            } else {
                '_'
            }
        })
        .collect();
    PathBuf::from(format!(r"\\.\pipe\gnomad-{user}"))
}

#[cfg(all(test, target_os = "linux"))]
mod migration_tests {
    use super::*;
    use std::{ffi::OsString, sync::Mutex};
    static ENV_LOCK: Mutex<()> = Mutex::new(());

    struct StateHomeGuard(Option<OsString>);
    impl StateHomeGuard {
        fn set(path: &std::path::Path) -> Self {
            let previous = std::env::var_os("XDG_STATE_HOME");
            std::env::set_var("XDG_STATE_HOME", path);
            Self(previous)
        }
    }
    impl Drop for StateHomeGuard {
        fn drop(&mut self) {
            if let Some(value) = self.0.take() {
                std::env::set_var("XDG_STATE_HOME", value);
            } else {
                std::env::remove_var("XDG_STATE_HOME");
            }
        }
    }

    #[test]
    fn old_only_state_is_moved() {
        let _lock = ENV_LOCK.lock().unwrap();
        let temp = tempfile::tempdir().unwrap();
        let _state_home = StateHomeGuard::set(temp.path());
        let old = temp.path().join("modebi");
        std::fs::create_dir(&old).unwrap();
        std::fs::write(old.join("token.json"), "token").unwrap();
        migrate_legacy_state().unwrap();
        assert!(!old.exists());
        assert_eq!(
            std::fs::read(temp.path().join("gnomad/token.json")).unwrap(),
            b"token"
        );
    }
    #[test]
    fn existing_new_state_is_untouched_and_old_is_left() {
        let _lock = ENV_LOCK.lock().unwrap();
        let temp = tempfile::tempdir().unwrap();
        let _state_home = StateHomeGuard::set(temp.path());
        let old = temp.path().join("modebi");
        let new = temp.path().join("gnomad");
        std::fs::create_dir(&old).unwrap();
        std::fs::write(old.join("legacy"), "old").unwrap();
        std::fs::create_dir(&new).unwrap();
        std::fs::write(new.join("current"), "new").unwrap();
        migrate_legacy_state().unwrap();
        assert!(old.join("legacy").exists());
        assert_eq!(std::fs::read(new.join("current")).unwrap(), b"new");
    }
}
