mod apps;
mod auth;

use apps::{default_application_dirs, discover_apps, DesktopApp};
use auth::require_bearer;
use axum::{extract::State, http::HeaderMap, routing::get, Json, Router};
use serde::Serialize;
use std::{env, net::SocketAddr, path::PathBuf, sync::Arc};
use tokio::net::TcpListener;
use tower_http::trace::TraceLayer;

#[derive(Debug, Clone)]
struct AppState {
    token: Option<String>,
    app_dirs: Vec<PathBuf>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct HealthResponse {
    status: &'static str,
    service: &'static str,
    version: &'static str,
    auth_required: bool,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
struct CapabilitiesResponse {
    app_discovery: bool,
    app_launch: &'static str,
    files: &'static str,
    terminal: &'static str,
    session_control: &'static str,
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env().add_directive("modebid=info".parse()?))
        .init();

    let bind = env::var("MODEBID_BIND").unwrap_or_else(|_| "127.0.0.1:8765".to_string());
    let addr: SocketAddr = bind.parse()?;
    let home = env::var_os("HOME").map(PathBuf::from);
    let state = AppState {
        token: env::var("MODEBI_DEV_TOKEN").ok(),
        app_dirs: default_application_dirs(home.as_deref()),
    };

    let app = router(Arc::new(state));
    let listener = TcpListener::bind(addr).await?;
    tracing::info!(%addr, "modebid listening");
    axum::serve(listener, app).await?;
    Ok(())
}

fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/v1/health", get(health))
        .route("/v1/capabilities", get(capabilities))
        .route("/v1/apps", get(apps))
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

async fn health(State(state): State<Arc<AppState>>) -> Json<HealthResponse> {
    Json(HealthResponse {
        status: "ok",
        service: "modebid",
        version: env!("CARGO_PKG_VERSION"),
        auth_required: state.token.is_some(),
    })
}

async fn capabilities(State(state): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<CapabilitiesResponse>, auth::AuthError> {
    require_bearer(&headers, state.token.as_deref())?;
    Ok(Json(CapabilitiesResponse {
        app_discovery: true,
        app_launch: "planned",
        files: "planned",
        terminal: "planned",
        session_control: "planned",
    }))
}

async fn apps(State(state): State<Arc<AppState>>, headers: HeaderMap) -> Result<Json<Vec<DesktopApp>>, auth::AuthError> {
    require_bearer(&headers, state.token.as_deref())?;
    Ok(Json(discover_apps(&state.app_dirs)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{body::Body, http::{Request, StatusCode}};
    use tower::ServiceExt;

    #[tokio::test]
    async fn health_is_public() {
        let app = router(Arc::new(AppState { token: Some("secret".to_string()), app_dirs: vec![] }));
        let response = app.oneshot(Request::builder().uri("/v1/health").body(Body::empty()).unwrap()).await.unwrap();
        assert_eq!(response.status(), StatusCode::OK);
    }

    #[tokio::test]
    async fn capabilities_requires_token() {
        let app = router(Arc::new(AppState { token: Some("secret".to_string()), app_dirs: vec![] }));
        let response = app.oneshot(Request::builder().uri("/v1/capabilities").body(Body::empty()).unwrap()).await.unwrap();
        assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn capabilities_accepts_token() {
        let app = router(Arc::new(AppState { token: Some("secret".to_string()), app_dirs: vec![] }));
        let response = app.oneshot(
            Request::builder()
                .uri("/v1/capabilities")
                .header("authorization", "Bearer secret")
                .body(Body::empty())
                .unwrap()
        ).await.unwrap();
        assert_eq!(response.status(), StatusCode::OK);
    }
}
