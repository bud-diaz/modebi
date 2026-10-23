use axum::{
    body::{to_bytes, Body},
    http::{Request, StatusCode},
    Router,
};
use gnomadd::{
    files::MAX_TEXT_BYTES,
    pairing::{PairingManager, SystemClock},
    router, AppState,
};
#[cfg(unix)]
use std::os::unix::fs::symlink;
use std::{path::Path, sync::Arc};
use tower::ServiceExt;

#[tokio::test]
async fn lists_visible_entries_and_reads_bounded_text() {
    let temp = tempfile::tempdir().expect("tempdir");
    std::fs::create_dir(temp.path().join("Documents")).expect("documents directory");
    std::fs::write(temp.path().join("Documents/note.txt"), "hello GNOMAD\n").expect("text fixture");
    std::fs::write(temp.path().join(".secret"), "hidden").expect("hidden fixture");
    let (app, token) = authenticated_app(temp.path()).await;

    let listing = app
        .clone()
        .oneshot(authenticated_get("/v1/files", &token))
        .await
        .expect("listing response");
    assert_eq!(listing.status(), StatusCode::OK);
    let body = to_bytes(listing.into_body(), usize::MAX)
        .await
        .expect("listing body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("listing JSON");
    assert_eq!(json["path"], "");
    let names: Vec<&str> = json["entries"]
        .as_array()
        .expect("entries")
        .iter()
        .filter_map(|entry| entry["name"].as_str())
        .collect();
    assert!(names.contains(&"Documents"));
    assert!(!names.contains(&".secret"));

    let read = app
        .oneshot(authenticated_post(
            "/v1/files/read",
            &token,
            serde_json::json!({ "path": "Documents/note.txt" }),
        ))
        .await
        .expect("read response");
    assert_eq!(read.status(), StatusCode::OK);
    let body = to_bytes(read.into_body(), usize::MAX)
        .await
        .expect("read body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("read JSON");
    assert_eq!(json["path"], "Documents/note.txt");
    assert_eq!(json["content"], "hello GNOMAD\n");
    assert_eq!(json["size"], 13);
}

#[cfg(unix)]
#[tokio::test]
async fn rejects_traversal_hidden_paths_and_symlink_escape() {
    let temp = tempfile::tempdir().expect("tempdir");
    let outside = tempfile::tempdir().expect("outside tempdir");
    std::fs::write(outside.path().join("outside.txt"), "outside").expect("outside fixture");
    std::fs::write(temp.path().join(".secret"), "hidden").expect("hidden fixture");
    symlink(
        outside.path().join("outside.txt"),
        temp.path().join("outside-link"),
    )
    .expect("escape symlink");
    let (app, token) = authenticated_app(temp.path()).await;

    for path in ["../outside.txt", "/etc/passwd", ".secret", "outside-link"] {
        let response = app
            .clone()
            .oneshot(authenticated_post(
                "/v1/files/read",
                &token,
                serde_json::json!({ "path": path }),
            ))
            .await
            .expect("forbidden response");
        assert_eq!(response.status(), StatusCode::FORBIDDEN, "path={path}");
    }

    let invalid = app
        .oneshot(authenticated_post(
            "/v1/files/read",
            &token,
            serde_json::json!({ "path": "invalid\u{0}path" }),
        ))
        .await
        .expect("invalid response");
    assert_eq!(invalid.status(), StatusCode::BAD_REQUEST);
}

#[cfg(windows)]
#[tokio::test]
async fn skips_windows_hidden_and_system_entries() {
    let temp = tempfile::tempdir().expect("tempdir");
    let hidden = temp.path().join("hidden.txt");
    let system = temp.path().join("system.txt");
    let visible = temp.path().join("visible.txt");
    std::fs::write(&hidden, "hidden").expect("hidden fixture");
    std::fs::write(&system, "system").expect("system fixture");
    std::fs::write(&visible, "visible").expect("visible fixture");
    assert!(std::process::Command::new("attrib.exe")
        .arg("+H")
        .arg(&hidden)
        .status()
        .expect("mark hidden")
        .success());
    assert!(std::process::Command::new("attrib.exe")
        .arg("+S")
        .arg(&system)
        .status()
        .expect("mark system")
        .success());
    let (app, token) = authenticated_app(temp.path()).await;

    let response = app
        .oneshot(authenticated_get("/v1/files", &token))
        .await
        .expect("listing response");
    let body = to_bytes(response.into_body(), usize::MAX)
        .await
        .expect("listing body");
    let json: serde_json::Value = serde_json::from_slice(&body).expect("listing JSON");
    let names: Vec<&str> = json["entries"]
        .as_array()
        .expect("entries")
        .iter()
        .filter_map(|entry| entry["name"].as_str())
        .collect();

    assert!(names.contains(&"visible.txt"));
    assert!(!names.contains(&"hidden.txt"));
    assert!(!names.contains(&"system.txt"));
}
#[tokio::test]
async fn rejects_oversized_binary_and_wrong_kind_paths() {
    let temp = tempfile::tempdir().expect("tempdir");
    let large = std::fs::File::create(temp.path().join("large.txt")).expect("large fixture");
    large.set_len(MAX_TEXT_BYTES + 1).expect("large length");
    std::fs::write(temp.path().join("binary.dat"), [0xff, 0xfe, 0xfd]).expect("binary fixture");
    std::fs::create_dir(temp.path().join("folder")).expect("folder fixture");
    std::fs::write(temp.path().join("plain.txt"), "text").expect("plain fixture");
    let (app, token) = authenticated_app(temp.path()).await;

    let large_response = app
        .clone()
        .oneshot(authenticated_post(
            "/v1/files/read",
            &token,
            serde_json::json!({ "path": "large.txt" }),
        ))
        .await
        .expect("large response");
    assert_eq!(large_response.status(), StatusCode::PAYLOAD_TOO_LARGE);

    let binary_response = app
        .clone()
        .oneshot(authenticated_post(
            "/v1/files/read",
            &token,
            serde_json::json!({ "path": "binary.dat" }),
        ))
        .await
        .expect("binary response");
    assert_eq!(binary_response.status(), StatusCode::UNSUPPORTED_MEDIA_TYPE);

    let directory_read = app
        .clone()
        .oneshot(authenticated_post(
            "/v1/files/read",
            &token,
            serde_json::json!({ "path": "folder" }),
        ))
        .await
        .expect("directory read response");
    assert_eq!(directory_read.status(), StatusCode::CONFLICT);

    let file_listing = app
        .oneshot(authenticated_get("/v1/files?path=plain.txt", &token))
        .await
        .expect("file listing response");
    assert_eq!(file_listing.status(), StatusCode::CONFLICT);
}

#[tokio::test]
async fn files_endpoints_require_auth_and_write_stays_disabled() {
    let temp = tempfile::tempdir().expect("tempdir");
    let (app, token) = authenticated_app(temp.path()).await;

    let unauthorized = app
        .clone()
        .oneshot(
            Request::builder()
                .uri("/v1/files")
                .body(Body::empty())
                .expect("unauthorized request"),
        )
        .await
        .expect("unauthorized response");
    assert_eq!(unauthorized.status(), StatusCode::UNAUTHORIZED);

    let write = app
        .oneshot(authenticated_post(
            "/v1/files/write",
            &token,
            serde_json::json!({ "path": "new.txt", "content": "no" }),
        ))
        .await
        .expect("write response");
    assert_eq!(write.status(), StatusCode::NOT_IMPLEMENTED);
}

async fn authenticated_app(root: &Path) -> (Router, String) {
    let pairing = Arc::new(
        PairingManager::new(
            root.join(".gnomad-test/token.json"),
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

fn authenticated_get(uri: &str, token: &str) -> Request<Body> {
    Request::builder()
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .body(Body::empty())
        .expect("authenticated request")
}

fn authenticated_post(uri: &str, token: &str, body: serde_json::Value) -> Request<Body> {
    Request::builder()
        .method("POST")
        .uri(uri)
        .header("authorization", format!("Bearer {token}"))
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .expect("authenticated request")
}
