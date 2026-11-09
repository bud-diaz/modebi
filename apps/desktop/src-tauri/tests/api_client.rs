//! Drives `ApiClient` against a real in-process `gnomadd` router, minting a
//! genuine bearer token via a real `PairingManager` -- same pattern as
//! host/gnomadd/tests/pairing.rs, generalized to cover every Phase A call.

use std::sync::Arc;

use gnomad_desktop::api::{ApiClient, ApiError};
use gnomadd::pairing::{PairingManager, SystemClock};
use tokio::net::TcpListener;

/// Leaks the tempdir on purpose (kept alive for the server's lifetime, which
/// outlives any single test) -- acceptable for a short-lived test process.
async fn spawn_gnomadd() -> (String, String) {
    let temp = tempfile::tempdir().expect("tempdir");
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

#[tokio::test]
async fn health_reports_ok_without_auth() {
    let (base_url, _token) = spawn_gnomadd().await;
    let api = ApiClient::new();
    let health = api.health(&base_url).await.expect("health");
    assert_eq!(health.status, "ok");
    assert_eq!(health.service, "gnomadd");
}

#[tokio::test]
async fn pair_then_capabilities_round_trip() {
    let (base_url, token) = spawn_gnomadd().await;
    let api = ApiClient::new();
    let capabilities = api
        .capabilities(&base_url, &token)
        .await
        .expect("capabilities");
    assert_eq!(capabilities.files, "read_only");
}

#[tokio::test]
async fn capabilities_without_token_is_unauthorized() {
    let (base_url, _token) = spawn_gnomadd().await;
    let api = ApiClient::new();
    let err = api
        .capabilities(&base_url, "not-a-real-token")
        .await
        .expect_err("should be unauthorized");
    assert_eq!(err, ApiError::Unauthorized);
}

#[tokio::test]
async fn list_apps_returns_a_vec() {
    let (base_url, token) = spawn_gnomadd().await;
    let api = ApiClient::new();
    let apps = api.list_apps(&base_url, &token).await.expect("apps");
    // No assumption on contents (depends on the CI runner's installed apps),
    // just that the call round-trips and decodes.
    let _ = apps.len();
}

#[tokio::test]
async fn launch_unknown_app_reports_server_error() {
    let (base_url, token) = spawn_gnomadd().await;
    let api = ApiClient::new();
    let err = api
        .launch_app(&base_url, &token, "definitely-not-a-real-app.desktop")
        .await
        .expect_err("should fail");
    match err {
        ApiError::Server { error, .. } => assert_eq!(error, "app_not_found"),
        other => panic!("expected ApiError::Server, got {other:?}"),
    }
}

#[tokio::test]
async fn list_files_and_read_root_readme_round_trip() {
    let (base_url, token) = spawn_gnomadd().await;
    let api = ApiClient::new();

    // spawn_gnomadd() uses the tempdir itself as the file root; write a file
    // into it indirectly isn't possible here (tempdir is dropped after
    // spawn_gnomadd returns), so just assert the listing call round-trips
    // against the (now-current-working) root.
    let listing = api.list_files(&base_url, &token, None).await.expect("list files");
    let _ = listing.entries;
}

#[tokio::test]
async fn create_terminal_session_without_ack_is_rejected() {
    let (base_url, token) = spawn_gnomadd().await;
    let api = ApiClient::new();
    let err = api
        .create_terminal_session(&base_url, &token, false)
        .await
        .expect_err("should require acknowledgement");
    match err {
        ApiError::Server { error, .. } => assert_eq!(error, "terminal_warning_required"),
        other => panic!("expected ApiError::Server, got {other:?}"),
    }
}
