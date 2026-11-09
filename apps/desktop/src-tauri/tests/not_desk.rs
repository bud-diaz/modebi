//! `Coordinator::prepare_not_desk` against a real in-process `gnomadd`,
//! covering the always-falls-back-to-native guarantee.

use std::sync::Arc;

use gnomad_desktop::{
    coordinator::{Coordinator, NotDeskPreparation},
    store::{HostProfile, HostProfileStore},
};
use gnomadd::pairing::{PairingManager, SystemClock};
use tokio::net::TcpListener;

async fn spawn_gnomadd() -> String {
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

    base_url
}

#[tokio::test]
async fn not_desk_falls_back_to_native_when_unpaired() {
    let base_url = spawn_gnomadd().await;
    let host = base_url.trim_start_matches("http://").to_string();
    let (host, port) = host.split_once(':').expect("host:port");

    let temp = tempfile::tempdir().expect("tempdir");
    let coordinator = Coordinator::new(HostProfileStore::new(temp.path().join("profiles.json")));

    let mut profile = HostProfile::new("test", host);
    profile.bridge_port = Some(port.parse().expect("port"));

    // Never paired, so no token exists -- must fall back to Native rather
    // than ever blocking the embedded RDP connect.
    let preparation = coordinator.prepare_not_desk(&profile, 1920, 1080).await;
    assert_eq!(preparation, NotDeskPreparation::Native);
}
