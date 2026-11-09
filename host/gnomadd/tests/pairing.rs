use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
};
use gnomadd::{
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
async fn desktop_session_requires_auth_and_rejects_invalid_primary_mirror_dimensions() {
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

    let missing_auth = app
        .clone()
        .oneshot(desktop_session_request(
            None,
            r#"{"mode":"primary_mirror","width":720,"height":1560}"#,
        ))
        .await
        .expect("missing auth response");
    assert_eq!(missing_auth.status(), StatusCode::UNAUTHORIZED);

    let bad_auth = app
        .clone()
        .oneshot(desktop_session_request(
            Some("not-the-paired-token"),
            r#"{"mode":"primary_mirror","width":720,"height":1560}"#,
        ))
        .await
        .expect("bad auth response");
    assert_eq!(bad_auth.status(), StatusCode::UNAUTHORIZED);

    let malformed_auth = app
        .clone()
        .oneshot(
            Request::builder()
                .method("POST")
                .uri("/v1/desktop/session")
                .header("content-type", "application/json")
                .header("authorization", "Basic malformed")
                .body(Body::from(
                    r#"{"mode":"primary_mirror","width":720,"height":1560}"#,
                ))
                .expect("malformed auth request"),
        )
        .await
        .expect("malformed auth response");
    assert_eq!(malformed_auth.status(), StatusCode::UNAUTHORIZED);

    for body in [
        r#"{"mode":"primary_mirror","width":721,"height":1560}"#,
        r#"{"mode":"primary_mirror","width":198,"height":1560}"#,
        r#"{"mode":"other","width":720,"height":1560}"#,
        r#"{"mode":"primary_mirror","width":720}"#,
    ] {
        let response = app
            .clone()
            .oneshot(desktop_session_request(Some(&token), body))
            .await
            .expect("invalid desktop-session response");
        assert_eq!(response.status(), StatusCode::BAD_REQUEST, "body: {body}");
    }

    let response = app
        .clone()
        .oneshot(desktop_session_request(
            Some(&token),
            r#"{"mode":"primary_mirror","width":720,"height":1560}"#,
        ))
        .await
        .expect("desktop-session response");
    #[cfg(not(windows))]
    assert_eq!(response.status(), StatusCode::SERVICE_UNAVAILABLE);
    #[cfg(windows)]
    assert!(matches!(
        response.status(),
        StatusCode::OK | StatusCode::SERVICE_UNAVAILABLE
    ));

    // Landscape dimensions are accepted by the validation layer too (the
    // portrait-only restriction was dropped so desktop/laptop clients can
    // request a landscape stream) -- the desktop server itself still
    // decides whether it can actually service the request.
    let landscape_response = app
        .oneshot(desktop_session_request(
            Some(&token),
            r#"{"mode":"primary_mirror","width":1560,"height":720}"#,
        ))
        .await
        .expect("landscape desktop-session response");
    #[cfg(not(windows))]
    assert_eq!(landscape_response.status(), StatusCode::SERVICE_UNAVAILABLE);
    #[cfg(windows)]
    assert!(matches!(
        landscape_response.status(),
        StatusCode::OK | StatusCode::SERVICE_UNAVAILABLE
    ));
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

fn desktop_session_request(token: Option<&str>, body: &'static str) -> Request<Body> {
    let mut request = Request::builder()
        .method("POST")
        .uri("/v1/desktop/session")
        .header("content-type", "application/json");
    if let Some(token) = token {
        request = request.header("authorization", format!("Bearer {token}"));
    }
    request
        .body(Body::from(body))
        .expect("desktop session request")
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

/// Unlike every other test in this file, this one calls
/// `enable_desktop_server()`, which does real work (binds a port, probes
/// DXGI, generates/loads a TLS cert). It briefly reserves an OS-assigned port,
/// releases it, then configures the server to bind that concrete port so the
/// API reports the same reachable port the server is listening on.
///
/// DXGI Desktop Duplication needs an interactive desktop session. A process
/// started over SSH (or on a headless CI runner) typically doesn't have one,
/// so `desktop_server` honestly reports `unsupported` with a "finding the
/// primary monitor" reason there instead of ever reaching `supported` --
/// confirmed live against this exact environment (SSH into Bud's Windows
/// laptop), not a hypothetical. This test accepts either outcome and checks
/// the behavior that *is* guaranteed regardless of environment: an honest,
/// stable status and, correspondingly, either real rotating RDP credentials
/// in `/v1/pair` or their honest absence -- never a crash or a lie.
#[cfg(windows)]
#[tokio::test]
async fn windows_desktop_server_pair_response_reflects_real_listener_status() {
    // Only printed if this test fails (cargo captures stdout on success).
    let _ = tracing_subscriber::fmt()
        .with_test_writer()
        .with_env_filter("gnomadd=debug")
        .try_init();
    // Bind to an OS-selected free port, then pass that concrete port to the
    // server. The server reports its configured port in pairing info, so `:0`
    // would bind successfully but return an unusable port zero to the client.
    let probe = std::net::TcpListener::bind("127.0.0.1:0").expect("reserve ephemeral port");
    let port = probe
        .local_addr()
        .expect("reserved listener address")
        .port();
    drop(probe);
    std::env::set_var("GNOMAD_DESKTOP_BIND", format!("127.0.0.1:{port}"));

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
    let state = Arc::new(
        AppState::new(Arc::clone(&pairing), vec![], temp.path().to_path_buf()).expect("app state"),
    );
    state.enable_desktop_server();
    let app = router(state);

    // Poll /v1/health (no auth needed) for up to a minute, hoping for
    // `supported` (a monitor was reachable). This test always starts from a
    // fresh tempdir, so on the `supported` path it always pays the
    // RSA-keygen cost (`tls::generate`), which in an unoptimized debug build
    // can take much longer than a release build -- generous patience here,
    // not a sign anything is actually slow in production (the real daemon
    // generates its cert once, ever, and loads the persisted one on every
    // later restart). The bare `desktopServer` string on `/v1/health` is
    // only ever "supported" or "unsupported" -- no detail to distinguish
    // "still starting up" from "permanently unavailable" -- so a timeout
    // here isn't itself a failure; it's treated as the degraded path below.
    let mut status = String::new();
    for _ in 0..300 {
        let response = app
            .clone()
            .oneshot(
                Request::builder()
                    .uri("/v1/health")
                    .body(Body::empty())
                    .expect("health request"),
            )
            .await
            .expect("health response");
        let body = to_bytes(response.into_body(), usize::MAX)
            .await
            .expect("health body");
        let json: serde_json::Value = serde_json::from_slice(&body).expect("health JSON");
        status = json["desktopServer"]
            .as_str()
            .expect("desktopServer")
            .to_string();
        if status == "supported" {
            break;
        }
        tokio::time::sleep(Duration::from_millis(200)).await;
    }

    let response = app
        .clone()
        .oneshot(pair_request(&issued.code))
        .await
        .expect("pair response");
    assert_eq!(response.status(), StatusCode::OK);
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("pair body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("pair JSON");

    if status != "supported" {
        eprintln!(
            "desktop server stayed unsupported in this environment (likely no interactive \
             desktop session reachable from this process, e.g. over SSH or on a headless CI \
             runner) -- verifying graceful degradation instead of the full RDP-credentials path"
        );
        assert!(
            json.get("desktopServer").is_none(),
            "pair response should omit desktopServer entirely when unsupported, got {json}"
        );
        return;
    }

    let desktop_server = &json["desktopServer"];
    assert!(
        desktop_server["port"].as_u64().expect("port") > 0,
        "an ephemeral port should have been assigned"
    );
    let username = desktop_server["username"]
        .as_str()
        .expect("username")
        .to_string();
    let password = desktop_server["password"]
        .as_str()
        .expect("password")
        .to_string();
    assert!(!username.is_empty());
    assert!(!password.is_empty());
    assert!(desktop_server["certFingerprint"]
        .as_str()
        .expect("certFingerprint")
        .contains(':'));

    // Re-pairing rotates the credentials.
    let second_code = pairing.issue_code().await.expect("second pairing code");
    let second = app
        .oneshot(pair_request(&second_code.code))
        .await
        .expect("second pair response");
    let body = to_bytes(second.into_body(), usize::MAX)
        .await
        .expect("second pair body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("second pair JSON");
    assert_ne!(
        json["desktopServer"]["password"]
            .as_str()
            .expect("password"),
        password
    );
}
