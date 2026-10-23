#[cfg(unix)]
use modebid::dock_placement::{DockPlacementDefaultOutcome, DockPlacementDefaultService};
use modebid::{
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
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::from_default_env()
                .add_directive("modebid=info".parse()?),
        )
        .init();

    let bind = env::var("MODEBID_BIND").unwrap_or_else(|_| "127.0.0.1:8765".to_string());
    let addr: SocketAddr = bind.parse()?;
    let home = home_dir().ok_or_else(|| anyhow::anyhow!("{HOME_VAR} is required"))?;
    let state_dir = state_dir(Some(&home))?;
    let token_path = env::var_os("MODEBID_TOKEN_PATH")
        .map(PathBuf::from)
        .unwrap_or_else(|| state_dir.join("token.json"));
    let control_path = control_socket_path(&state_dir);
    let public_url = resolve_public_url(addr, env::var("MODEBID_PUBLIC_URL").ok());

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

    tracing::info!(%addr, control_socket = %control_path.display(), "modebid listening");
    let result: anyhow::Result<()> = tokio::select! {
        result = async { axum::serve(listener, app).await } => result.map_err(Into::into),
        result = serve_control(control_listener, pairing) => result.map_err(Into::into),
    };
    // A named pipe disappears with its last handle; only a Unix socket leaves a file.
    #[cfg(unix)]
    let _ = std::fs::remove_file(control_path);
    result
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
        return Ok(PathBuf::from(path).join("modebi"));
    }
    home.map(|path| path.join(".local/state/modebi"))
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
/// static `MODEBID_PUBLIC_URL`, which would go stale across DHCP renewals.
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
    if let Some(path) = env::var_os("MODEBID_CONTROL_SOCKET") {
        return PathBuf::from(path);
    }
    if let Some(path) = env::var_os("XDG_RUNTIME_DIR") {
        return PathBuf::from(path).join("modebi/modebid.sock");
    }
    state_dir.join("runtime/modebid.sock")
}

/// `\\.\pipe\gnomad-<user>`. Must match `modebi-cli`'s `control_socket_path`.
#[cfg(windows)]
fn control_socket_path(_state_dir: &std::path::Path) -> PathBuf {
    if let Some(path) = env::var_os("MODEBID_CONTROL_SOCKET") {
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
