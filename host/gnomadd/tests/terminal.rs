use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
#[cfg(unix)]
use futures_util::{SinkExt, StreamExt};
use gnomadd::{
    pairing::{PairingManager, SystemClock},
    router,
    terminal::{TerminalError, TerminalManager},
    AppState,
};
#[cfg(unix)]
use std::time::Duration;
use std::{path::Path, sync::Arc};
#[cfg(unix)]
use tokio::net::TcpListener;
#[cfg(unix)]
use tokio_tungstenite::{
    connect_async,
    tungstenite::{client::IntoClientRequest, Message},
};
use tower::ServiceExt;

#[tokio::test]
async fn terminal_creation_requires_auth_and_warning_acknowledgement() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, token) = authenticated_app(temp.path()).await;

    let unauthorized = app
        .clone()
        .oneshot(json_post(
            "/v1/terminal/sessions",
            None,
            serde_json::json!({ "acknowledgeHostControl": true }),
        ))
        .await
        .expect("unauthorized response");
    assert_eq!(unauthorized.status(), StatusCode::UNAUTHORIZED);

    let warning_required = app
        .clone()
        .oneshot(json_post(
            "/v1/terminal/sessions",
            Some(&token),
            serde_json::json!({ "acknowledgeHostControl": false }),
        ))
        .await
        .expect("warning response");
    assert_eq!(warning_required.status(), StatusCode::BAD_REQUEST);

    let created = app
        .clone()
        .oneshot(json_post(
            "/v1/terminal/sessions",
            Some(&token),
            serde_json::json!({ "acknowledgeHostControl": true }),
        ))
        .await
        .expect("create response");
    assert_eq!(created.status(), StatusCode::CREATED);
    let body = to_bytes(created.into_body(), usize::MAX)
        .await
        .expect("create body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("create JSON");
    assert!(json["id"].as_str().is_some());
    assert!(json["streamPath"]
        .as_str()
        .expect("stream path")
        .ends_with("/stream"));

    let busy = app
        .oneshot(json_post(
            "/v1/terminal/sessions",
            Some(&token),
            serde_json::json!({ "acknowledgeHostControl": true }),
        ))
        .await
        .expect("busy response");
    assert_eq!(busy.status(), StatusCode::CONFLICT);
}

#[tokio::test]
async fn terminal_manager_enforces_one_attachment_and_releases_cleanly() {
    let temp = tempfile::tempdir().expect("tempdir");
    let manager = TerminalManager::new(temp.path().to_path_buf());
    assert_eq!(manager.support().status(), "supported");

    let session = manager.create(true).await.expect("terminal session");
    manager.attach(session.id).await.expect("first attachment");
    assert!(matches!(
        manager.attach(session.id).await,
        Err(TerminalError::AlreadyAttached)
    ));
    manager.release(session.id).await;
    assert!(manager.create(true).await.is_ok());
}

#[tokio::test]
async fn capabilities_report_terminal_support() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, token) = authenticated_app(temp.path()).await;
    let response = app
        .oneshot(
            Request::builder()
                .uri("/v1/capabilities")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::empty())
                .expect("capabilities request"),
        )
        .await
        .expect("capabilities response");
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("capabilities body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("capabilities JSON");
    assert_eq!(json["terminal"], "supported");
}

#[cfg(unix)]
#[tokio::test]
async fn websocket_runs_commands_and_releases_session_after_exit() {
    let temp = tempfile::tempdir().expect("tempdir");
    std::fs::write(temp.path().join("marker.txt"), "terminal test\n").expect("marker fixture");
    let (app, token) = authenticated_app(temp.path()).await;
    let created = app
        .clone()
        .oneshot(json_post(
            "/v1/terminal/sessions",
            Some(&token),
            serde_json::json!({ "acknowledgeHostControl": true }),
        ))
        .await
        .expect("create response");
    let body = to_bytes(created.into_body(), usize::MAX)
        .await
        .expect("create body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("create JSON");
    let id = json["id"].as_str().expect("session id");

    let listener = TcpListener::bind("127.0.0.1:0").await.expect("listener");
    let address = listener.local_addr().expect("listener address");
    let server_app = app.clone();
    let server = tokio::spawn(async move {
        axum::serve(listener, server_app)
            .await
            .expect("test server");
    });
    let mut request = format!("ws://{address}/v1/terminal/sessions/{id}/stream")
        .into_client_request()
        .expect("websocket request");
    request.headers_mut().insert(
        "authorization",
        format!("Bearer {token}")
            .parse()
            .expect("authorization header"),
    );
    let (mut socket, _) = connect_async(request).await.expect("websocket connection");
    socket
        .send(Message::Text("pwd\rls\runame -a\rexit\r".into()))
        .await
        .expect("send commands");

    let mut output = Vec::new();
    tokio::time::timeout(Duration::from_secs(5), async {
        while let Some(message) = socket.next().await {
            match message.expect("websocket message") {
                Message::Binary(bytes) => output.extend_from_slice(&bytes),
                Message::Text(text) => output.extend_from_slice(text.as_bytes()),
                Message::Close(_) => break,
                _ => {}
            }
            let text = String::from_utf8_lossy(&output);
            if text.contains("marker.txt") && text.contains("Linux") {
                break;
            }
        }
    })
    .await
    .expect("terminal output timeout");
    let output = String::from_utf8_lossy(&output);
    assert!(output.contains(temp.path().to_string_lossy().as_ref()));
    assert!(output.contains("marker.txt"));
    assert!(output.contains("Linux"));
    let _ = socket.close(None).await;

    tokio::time::sleep(Duration::from_millis(100)).await;
    let recreated = app
        .oneshot(json_post(
            "/v1/terminal/sessions",
            Some(&token),
            serde_json::json!({ "acknowledgeHostControl": true }),
        ))
        .await
        .expect("recreate response");
    assert_eq!(recreated.status(), StatusCode::CREATED);
    server.abort();
}

async fn authenticated_app(root: &Path) -> (Router, String) {
    let pairing = Arc::new(
        PairingManager::new(
            root.join(".modebi-test/token.json"),
            Some("http://127.0.0.1:8765".to_string()),
            Arc::new(SystemClock),
        )
        .expect("pairing manager"),
    );
    let code = pairing.issue_code().await.expect("pairing code");
    let token = pairing
        .exchange_code(&code.code)
        .await
        .expect("paired token");
    (
        router(Arc::new(
            AppState::new(pairing, vec![], root.to_path_buf()).expect("app state"),
        )),
        token,
    )
}

fn json_post(uri: &str, token: Option<&str>, body: serde_json::Value) -> Request<Body> {
    let mut request = Request::builder()
        .method("POST")
        .uri(uri)
        .header("content-type", "application/json");
    if let Some(token) = token {
        request = request.header("authorization", format!("Bearer {token}"));
    }
    request
        .body(Body::from(body.to_string()))
        .expect("JSON request")
}
