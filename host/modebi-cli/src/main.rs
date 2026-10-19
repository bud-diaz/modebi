use anyhow::{bail, Context, Result};
use serde::Deserialize;
use std::{
    env,
    io::{Read, Write},
    net::Shutdown,
    os::unix::net::UnixStream,
    path::PathBuf,
};

fn main() -> Result<()> {
    let mut args = env::args().skip(1);
    match args.next().as_deref() {
        Some("pair") => pair(),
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
}
