//! Local control channel round trip (Unix socket on Linux, named pipe on
//! Windows): bind, request a pairing code the way `gnomad pair` does, and
//! check the code really pairs.

use modebid::pairing::{bind_control_socket, serve_control, PairingManager, SystemClock};
use serde_json::Value;
use std::{io, path::PathBuf, sync::Arc};

#[tokio::test]
async fn control_channel_round_trip_issues_a_working_pairing_code() {
    let temp = tempfile::tempdir().expect("temporary directory");
    let pairing = Arc::new(
        PairingManager::new(
            temp.path().join("token.json"),
            Some("http://127.0.0.1:8765".to_string()),
            Arc::new(SystemClock),
        )
        .expect("pairing manager"),
    );
    let path = control_path(&temp);
    let listener = bind_control_socket(&path)
        .await
        .expect("bind control channel");

    // Only one daemon may own the channel.
    let second = bind_control_socket(&path).await;
    assert_eq!(
        second.err().map(|error| error.kind()),
        Some(io::ErrorKind::AddrInUse)
    );

    let server = tokio::spawn(serve_control(listener, Arc::clone(&pairing)));

    let reply = request(&path, b"CREATE_PAIRING_CODE\n").await;
    assert_eq!(reply["status"], "ok", "{reply}");
    assert_eq!(reply["host_url"], "http://127.0.0.1:8765");
    let code = reply["code"].as_str().expect("code").to_string();
    let token = pairing.exchange_code(&code).await.expect("code exchanges");
    assert!(pairing.verify_token(&token).await);

    // The channel keeps serving after a request, and rejects unknown commands.
    let reply = request(&path, b"DELETE_EVERYTHING\n").await;
    assert_eq!(reply["status"], "error");
    assert_eq!(reply["error"], "unknown_command");

    let reply = request(&path, &[b'A'; 400]).await;
    assert_eq!(reply["error"], "request_too_large");

    server.abort();
}

#[cfg(unix)]
fn control_path(temp: &tempfile::TempDir) -> PathBuf {
    temp.path().join("runtime/modebid.sock")
}

#[cfg(windows)]
fn control_path(_temp: &tempfile::TempDir) -> PathBuf {
    PathBuf::from(format!(
        r"\\.\pipe\gnomad-test-{}-{}",
        std::process::id(),
        rand_suffix()
    ))
}

#[cfg(windows)]
fn rand_suffix() -> u64 {
    use std::time::{SystemTime, UNIX_EPOCH};
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_nanos() as u64)
        .unwrap_or(0)
}

#[cfg(unix)]
async fn request(path: &std::path::Path, body: &[u8]) -> Value {
    use tokio::io::{AsyncReadExt, AsyncWriteExt};

    let mut stream = tokio::net::UnixStream::connect(path)
        .await
        .expect("connect");
    stream.write_all(body).await.expect("write");
    stream.shutdown().await.expect("half-close");
    let mut reply = Vec::new();
    stream.read_to_end(&mut reply).await.expect("read");
    serde_json::from_slice(&reply).expect("JSON reply")
}

/// Mirrors `modebi-cli`: newline-terminated request, read one JSON line back.
#[cfg(windows)]
async fn request(path: &std::path::Path, body: &[u8]) -> Value {
    use std::time::Duration;
    use tokio::{
        io::{AsyncReadExt, AsyncWriteExt},
        net::windows::named_pipe::ClientOptions,
    };

    const ERROR_PIPE_BUSY: i32 = 231;
    let mut pipe = loop {
        match ClientOptions::new().open(path) {
            Ok(pipe) => break pipe,
            Err(error) if error.raw_os_error() == Some(ERROR_PIPE_BUSY) => {
                tokio::time::sleep(Duration::from_millis(20)).await
            }
            Err(error) => panic!("open control pipe: {error}"),
        }
    };
    pipe.write_all(body).await.expect("write");
    let mut reply = Vec::new();
    let mut byte = [0u8; 1];
    while !reply.ends_with(b"\n") {
        if pipe.read(&mut byte).await.expect("read") == 0 {
            break;
        }
        reply.push(byte[0]);
    }
    serde_json::from_slice(&reply).expect("JSON reply")
}
