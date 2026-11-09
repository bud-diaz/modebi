//! Drives `TerminalTransport` against a real in-process `gnomadd` over a
//! real TCP listener, mirroring host/gnomadd/tests/terminal.rs's own
//! websocket test but from the new client's side.

use std::{sync::Arc, time::Duration};

use gnomad_desktop::{api::ApiClient, terminal::TerminalTransport};
use gnomadd::pairing::{PairingManager, SystemClock};
use tokio::net::TcpListener;

async fn spawn_gnomadd_with_marker() -> (String, String) {
    let temp = tempfile::tempdir().expect("tempdir");
    std::fs::write(temp.path().join("marker.txt"), "terminal test\n").expect("marker fixture");
    let file_root = temp.path().to_path_buf();
    let token_path = temp.path().join("token.json");
    std::mem::forget(temp);

    let listener = TcpListener::bind("127.0.0.1:0").await.expect("bind");
    let addr = listener.local_addr().expect("local addr");
    let base_url = format!("http://{addr}");

    let pairing = Arc::new(
        PairingManager::new(token_path, Some(base_url.clone()), Arc::new(SystemClock))
            .expect("pairing manager"),
    );
    let app_state = Arc::new(
        gnomadd::AppState::new(Arc::clone(&pairing), vec![], file_root).expect("app state"),
    );
    let router = gnomadd::router(app_state);
    tokio::spawn(async move {
        axum::serve(listener, router).await.expect("serve");
    });

    let issued = pairing.issue_code().await.expect("issue code");
    let api = ApiClient::new();
    let paired = api.pair(&base_url, &issued.code).await.expect("pair");
    (base_url, paired.token)
}

#[cfg(unix)]
#[tokio::test]
async fn terminal_round_trips_commands_over_binary_frames() {
    let (base_url, token) = spawn_gnomadd_with_marker().await;
    let api = ApiClient::new();

    let session = api
        .create_terminal_session(&base_url, &token, true)
        .await
        .expect("create session");

    let mut transport = TerminalTransport::connect(&base_url, &token, &session)
        .await
        .expect("connect");

    transport
        .send(b"pwd\rls\runame -a\rexit\r".to_vec())
        .await
        .expect("send commands");

    let mut output = Vec::new();
    tokio::time::timeout(Duration::from_secs(5), async {
        while let Some(chunk) = transport.recv().await {
            output.extend_from_slice(&chunk.expect("recv chunk"));
            let text = String::from_utf8_lossy(&output);
            if text.contains("marker.txt") && text.contains("Linux") {
                break;
            }
        }
    })
    .await
    .expect("terminal output timeout");

    let text = String::from_utf8_lossy(&output);
    assert!(text.contains("marker.txt"));
    assert!(text.contains("Linux"));

    transport.disconnect().await.expect("disconnect");
}

#[tokio::test]
async fn create_terminal_session_without_ack_is_rejected() {
    let (base_url, token) = spawn_gnomadd_with_marker().await;
    let api = ApiClient::new();
    let err = api
        .create_terminal_session(&base_url, &token, false)
        .await
        .expect_err("should require acknowledgement");
    assert!(matches!(err, gnomad_desktop::api::ApiError::Server { .. }));
}
