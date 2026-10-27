use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use gnomadd::{
    pairing::{PairingManager, SystemClock},
    router, AppState,
};
use std::{path::Path, sync::Arc};
use tower::ServiceExt;

#[tokio::test]
async fn terminate_session_reports_unsupported_with_a_reason() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, token) = authenticated_app(temp.path()).await;

    let response = app
        .oneshot(authenticated_post("/v1/session/terminate", &token))
        .await
        .expect("terminate response");
    assert_eq!(response.status(), StatusCode::SERVICE_UNAVAILABLE);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("terminate body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("terminate JSON");
    assert_eq!(json["error"], "session_terminate_unsupported");
    assert!(json["message"]
        .as_str()
        .expect("message string")
        .contains("not supported"));
}

#[tokio::test]
async fn terminate_session_requires_authentication() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, _token) = authenticated_app(temp.path()).await;

    let response = app
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/v1/session/terminate")
                .body(Body::empty())
                .expect("unauthenticated request"),
        )
        .await
        .expect("unauthenticated response");
    assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn capabilities_reports_session_control_as_unsupported() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, token) = authenticated_app(temp.path()).await;

    let response = app
        .oneshot(authenticated_get("/v1/capabilities", &token))
        .await
        .expect("capabilities response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("capabilities body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("capabilities JSON");
    assert_eq!(json["sessionControl"], "unsupported");
}

#[tokio::test]
async fn capabilities_reports_secure_desktop_inactive_absent_a_live_capture_session() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, token) = authenticated_app(temp.path()).await;

    let response = app
        .oneshot(authenticated_get("/v1/capabilities", &token))
        .await
        .expect("capabilities response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("capabilities body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("capabilities JSON");
    assert_eq!(json["secureDesktopActive"], false);
}

async fn authenticated_app(app_dir: &Path) -> (Router, String) {
    let pairing = Arc::new(
        PairingManager::new(
            app_dir.join("token.json"),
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
    let app_dirs = vec![app_dir.to_path_buf()];
    (
        router(Arc::new(
            AppState::new(pairing, app_dirs, app_dir.to_path_buf()).expect("app state"),
        )),
        token,
    )
}

fn authenticated_get(uri: &str, token: &str) -> Request<Body> {
    Request::builder()
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .expect("authenticated request")
}

fn authenticated_post(uri: &str, token: &str) -> Request<Body> {
    Request::builder()
        .method("POST")
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .expect("authenticated request")
}
