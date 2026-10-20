use anyhow::{bail, Context, Result};
use serde::Deserialize;
use std::{
    env,
    io::{Read, Write},
    net::Shutdown,
    os::unix::net::UnixStream,
    path::PathBuf,
    process::Command,
};

fn main() -> Result<()> {
    let mut args = env::args().skip(1);
    match args.next().as_deref() {
        Some("pair") => pair(),
        Some("dock-placement") => dock_placement(args.next().as_deref(), args.next()),
        Some("help") | Some("--help") | Some("-h") | None => {
            print_help();
            Ok(())
        }
        Some(other) => bail!("unknown command: {other}"),
    }
}

fn pair() -> Result<()> {
    let socket_path = control_socket_path()?;
    let mut stream = UnixStream::connect(&socket_path).with_context(|| {
        format!(
            "connect to modebid at {}; make sure the daemon is running",
            socket_path.display()
        )
    })?;
    stream.write_all(b"CREATE_PAIRING_CODE\n")?;
    stream.shutdown(Shutdown::Write)?;

    let mut body = Vec::new();
    stream.read_to_end(&mut body)?;
    match serde_json::from_slice::<ControlResponse>(&body).context("parse modebid response")? {
        ControlResponse::Ok {
            code,
            host_url,
            expires_in_seconds,
        } => {
            println!("GNOMAD Host pairing code");
            println!("host_url={host_url}");
            println!("code={code}");
            println!("expires_in_seconds={expires_in_seconds}");
            Ok(())
        }
        ControlResponse::Error { error, message } => bail!("{error}: {message}"),
    }
}

const DOCK_PLACEMENT_UUID: &str = "gnomad-dock-placement@gnomad";

fn dock_placement(action: Option<&str>, extra: Option<String>) -> Result<()> {
    if extra.is_some() {
        bail!("usage: gnomad dock-placement enable|disable|status");
    }
    let action = match action {
        Some(action @ ("enable" | "disable" | "status")) => action,
        _ => bail!("usage: gnomad dock-placement enable|disable|status"),
    };
    if action == "enable" || action == "status" {
        let info = Command::new("gnome-extensions")
            .args(["info", DOCK_PLACEMENT_UUID])
            .output()
            .context("run gnome-extensions in the logged-in GNOME desktop session")?;
        if !info.status.success() {
            bail!("GNOMAD dock placement is not visible to this GNOME session; install/upgrade modebi-host, then log out and back in before enabling it");
        }
        if action == "status" {
            print!("{}", String::from_utf8_lossy(&info.stdout));
            return Ok(());
        }
    }
    let output = Command::new("gnome-extensions")
        .args([action, DOCK_PLACEMENT_UUID])
        .output()
        .context("run gnome-extensions in the logged-in GNOME desktop session")?;
    if !output.status.success() {
        bail!(
            "GNOMAD dock placement {action} failed: {}",
            String::from_utf8_lossy(&output.stderr).trim()
        );
    }
    if action == "enable" {
        let info = Command::new("gnome-extensions")
            .args(["info", DOCK_PLACEMENT_UUID])
            .output()
            .context("check GNOME Shell extension state after enabling")?;
        let state = String::from_utf8_lossy(&info.stdout);
        if !info.status.success()
            || !state.lines().any(|line| {
                let line = line.trim();
                line == "State: ACTIVE" || line == "State: ENABLED"
            })
        {
            bail!("GNOMAD dock placement did not become active; inspect `gnomad dock-placement status` and the GNOME Shell journal");
        }
    }
    println!("GNOMAD dock placement {action}d for this desktop user");
    Ok(())
}

fn control_socket_path() -> Result<PathBuf> {
    if let Some(path) = env::var_os("MODEBID_CONTROL_SOCKET") {
        return Ok(PathBuf::from(path));
    }
    if let Some(path) = env::var_os("XDG_RUNTIME_DIR") {
        return Ok(PathBuf::from(path).join("modebi/modebid.sock"));
    }
    env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|home| PathBuf::from(home).join(".local/state")))
        .map(|path| path.join("modebi/runtime/modebid.sock"))
        .ok_or_else(|| {
            anyhow::anyhow!("HOME, XDG_STATE_HOME, or MODEBID_CONTROL_SOCKET is required")
        })
}

#[derive(Debug, Deserialize)]
#[serde(tag = "status", rename_all = "snake_case")]
enum ControlResponse {
    Ok {
        code: String,
        host_url: String,
        expires_in_seconds: u64,
    },
    Error {
        error: String,
        message: String,
    },
}

fn print_help() {
    println!("GNOMAD host CLI (modebi is a compatibility alias)");
    println!("usage:");
    println!("  gnomad pair    create a five-minute pairing code from the running daemon");
    println!("  modebi pair    legacy alias for gnomad pair");
    println!(
        "  gnomad dock-placement enable|disable|status  opt-in GNOME Phone Display dock placement"
    );
}
