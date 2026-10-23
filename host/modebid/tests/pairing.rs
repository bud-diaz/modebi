use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
};
use modebid::{
    pairing::{Clock, PairingExchangeError, PairingManager},
    router, AppState,
};
use serde::Deserialize;
#[cfg(unix)]
use std::os::unix::fs::PermissionsExt;
use std::{
    sync::{Arc, Mutex},
    time::{Duration, SystemTime},
};
use tower::ServiceExt;

#[derive(Debug)]
struct TestClock(Mutex<SystemTime>);

impl TestClock {
    fn new(now: SystemTime) -> Self {
        Self(Mutex::new(now))
    }

    fn advance(&self, duration: Duration) {
        let mut now = self.0.lock().expect("test clock lock");
        *now = now
            .checked_add(duration)
            .expect("test time should not overflow");
    }
}

impl Clock for TestClock {
    fn now(&self) -> SystemTime {
        *self.0.lock().expect("test clock lock")
    }
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct PairResponse {
    token: String,
    token_type: String,
}

#[tokio::test]
async fn pairing_code_is_single_use_and_token_authenticates() {
    let temp = tempfile::tempdir().expect("tempdir");
    let pairing = Arc::new(
        PairingManager::new(
            temp.path().join("token.json"),
            Some("http://127.0.0.1:8765".to_string()),
            Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
        )
        .expect("pairing manager"),
    );
    let issued = pairing.issue_code().await.expect("pairing code");
    let app = router(Arc::new(
        AppState::new(Arc::clone(&pairing), vec![], temp.path().to_path_buf()).expect("app state"),
    ));

    let response = app
        .clone()
        .oneshot(pair_request(&issued.code))
        .await
        .expect("pair response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("pair body");
    let paired: PairResponse = serde_json::from_slice(&body).expect("pair JSON");
    assert_eq!(paired.token_type, "Bearer");
    assert!(paired.token.len() >= 40);

    let reused = app
        .clone()
        .oneshot(pair_request(&issued.code))
        .await
        .expect("reuse response");
    assert_eq!(reused.status(), StatusCode::BAD_REQUEST);

    let missing = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/v1/capabilities")
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("missing-token response");
    assert_eq!(missing.status(), StatusCode::UNAUTHORIZED);

    let authorized = app
        .oneshot(
            Request::builder()
                .uri("/v1/capabilities")
                .header("authorization", format!("Bearer {}", paired.token))
                .body(Body::empty())
                .expect("request"),
        )
        .await
        .expect("authorized response");
    assert_eq!(authorized.status(), StatusCode::OK);
    let body = to_bytes(authorized.into_body(), usize::MAX)
        .await
        .expect("capabilities body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("capabilities JSON");
    assert_eq!(json["platform"], expected_platform());
    assert_eq!(json["desktopServer"], "unsupported");
}

#[tokio::test]
async fn expired_pairing_code_is_rejected() {
    let temp = tempfile::tempdir().expect("tempdir");
    let clock = Arc::new(TestClock::new(SystemTime::UNIX_EPOCH));
    let pairing = Arc::new(
        PairingManager::new(
            temp.path().join("token.json"),
            Some("http://127.0.0.1:8765".to_string()),
            clock.clone(),
        )
        .expect("pairing manager"),
    );
    let issued = pairing.issue_code().await.expect("pairing code");
    clock.advance(Duration::from_secs(301));
    let app = router(Arc::new(
        AppState::new(pairing, vec![], temp.path().to_path_buf()).expect("app state"),
    ));

    let response = app
        .oneshot(pair_request(&issued.code))
        .await
        .expect("expired response");
    assert_eq!(response.status(), StatusCode::GONE);
}

#[tokio::test]
async fn invalid_code_does_not_consume_the_active_code() {
    let temp = tempfile::tempdir().expect("tempdir");
    let pairing = PairingManager::new(
        temp.path().join("token.json"),
        Some("http://127.0.0.1:8765".to_string()),
        Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
    )
    .expect("pairing manager");
    let issued = pairing.issue_code().await.expect("pairing code");

    assert!(matches!(
        pairing.exchange_code("WRONG-CODE").await,
        Err(PairingExchangeError::Invalid)
    ));
    assert!(pairing.exchange_code(&issued.code).await.is_ok());
}

#[tokio::test]
async fn token_hash_persists_and_repairing_replaces_the_active_token() {
    let temp = tempfile::tempdir().expect("tempdir");
    let token_path = temp.path().join("state/token.json");
    let pairing = PairingManager::new(
        token_path.clone(),
        Some("http://127.0.0.1:8765".to_string()),
        Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
    )
    .expect("pairing manager");

    let first_code = pairing.issue_code().await.expect("first code");
    let first_token = pairing
        .exchange_code(&first_code.code)
        .await
        .expect("first token");
    let second_code = pairing.issue_code().await.expect("second code");
    let second_token = pairing
        .exchange_code(&second_code.code)
        .await
        .expect("second token");

    assert!(!pairing.verify_token(&first_token).await);
    assert!(pairing.verify_token(&second_token).await);
    let stored = std::fs::read_to_string(&token_path).expect("stored token hash");
    assert!(!stored.contains(&second_token));
    #[cfg(unix)]
    assert_eq!(
        std::fs::metadata(&token_path)
            .expect("token metadata")
            .permissions()
            .mode()
            & 0o777,
        0o600
    );

    let restarted = PairingManager::new(
        token_path,
        Some("http://127.0.0.1:8765".to_string()),
        Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
    )
    .expect("restarted pairing manager");
    assert!(restarted.verify_token(&second_token).await);
}

#[cfg(unix)]
#[tokio::test]
async fn configured_token_path_does_not_change_parent_permissions() {
    let temp = tempfile::tempdir().expect("tempdir");
    let state_dir = temp.path().join("shared-state");
    std::fs::create_dir(&state_dir).expect("state directory");
    std::fs::set_permissions(&state_dir, std::fs::Permissions::from_mode(0o755))
        .expect("state permissions");
    let pairing = PairingManager::new(
        state_dir.join("token.json"),
        Some("http://127.0.0.1:8765".to_string()),
        Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
    )
    .expect("pairing manager");

    let code = pairing.issue_code().await.expect("pairing code");
    pairing
        .exchange_code(&code.code)
        .await
        .expect("paired token");

    assert_eq!(
        std::fs::metadata(&state_dir)
            .expect("state metadata")
            .permissions()
            .mode()
            & 0o777,
        0o755
    );
}

fn pair_request(code: &str) -> Request<Body> {
    Request::builder()
        .method("POST")
        .uri("/v1/pair")
        .header("content-type", "application/json")
        .body(Body::from(serde_json::json!({ "code": code }).to_string()))
        .expect("request")
}

#[tokio::test]
async fn health_reports_platform_and_desktop_server_status() {
    let temp = tempfile::tempdir().expect("tempdir");
    let pairing = Arc::new(
        PairingManager::new(
            temp.path().join("token.json"),
            None,
            Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
        )
        .expect("pairing manager"),
    );
    let app = router(Arc::new(
        AppState::new(pairing, vec![], temp.path().to_path_buf()).expect("app state"),
    ));

    let response = app
        .oneshot(
            Request::builder()
                .uri("/v1/health")
                .body(Body::empty())
                .expect("health request"),
        )
        .await
        .expect("health response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("health body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("health JSON");
    assert_eq!(json["platform"], expected_platform());
    assert_eq!(json["desktopServer"], "unsupported");
}

fn expected_platform() -> &'static str {
    #[cfg(unix)]
    {
        "linux"
    }
    #[cfg(windows)]
    {
        "windows"
    }
}
#[cfg(windows)]
#[tokio::test]
async fn windows_display_status_has_an_honest_unsupported_reason() {
    let temp = tempfile::tempdir().expect("tempdir");
    let pairing = Arc::new(
        PairingManager::new(
            temp.path().join("token.json"),
            Some("http://127.0.0.1:8765".to_string()),
            Arc::new(TestClock::new(SystemTime::UNIX_EPOCH)),
        )
        .expect("pairing manager"),
    );
    let code = pairing.issue_code().await.expect("pairing code");
    let token = pairing
        .exchange_code(&code.code)
        .await
        .expect("paired token");
    let app = router(Arc::new(
        AppState::new(pairing, vec![], temp.path().to_path_buf()).expect("app state"),
    ));

    let response = app
        .oneshot(
            Request::builder()
                .uri("/v1/display/mode")
                .header("authorization", format!("Bearer {token}"))
                .body(Body::empty())
                .expect("display status request"),
        )
        .await
        .expect("display status response");
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("display status body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("display status JSON");

    assert_eq!(json["status"], "unsupported");
    assert_eq!(json["mode"], "mirror");
    assert!(json["reason"]
        .as_str()
        .expect("unsupported reason")
        .contains("Linux"));
}
