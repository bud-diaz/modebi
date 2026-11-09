#![cfg_attr(not(feature = "app"), allow(dead_code, unused_imports))]

#[cfg(feature = "app")]
mod app {
    use std::sync::Arc;

    use gnomad_desktop::{
        api::{
            ApiError, CapabilitiesResponse, DesktopApp, DirectoryListing, HealthResponse,
            LaunchResponse, PairResponse, TerminalSession, TextFile,
        },
        coordinator::Coordinator,
        store::{HostProfile, HostProfileStore},
        terminal::TerminalSender,
    };
    use tauri::{AppHandle, Emitter, Manager, State};
    use tokio::sync::Mutex as AsyncMutex;
    use uuid::Uuid;

    pub struct AppState {
        coordinator: Coordinator,
        terminal_sender: Arc<AsyncMutex<Option<TerminalSender>>>,
    }

    impl AppState {
        fn profile(&self, profile_id: &str) -> Result<HostProfile, String> {
            let id = Uuid::parse_str(profile_id).map_err(|e| e.to_string())?;
            let snapshot = self.coordinator.profiles.load().map_err(|e| e.to_string())?;
            snapshot
                .profiles
                .into_iter()
                .find(|p| p.id == id)
                .ok_or_else(|| "profile not found".to_string())
        }

        async fn token(&self, profile_id: Uuid) -> Result<String, String> {
            self.coordinator
                .token_for(profile_id)
                .map_err(|e| e.to_string())?
                .ok_or_else(|| "not paired".to_string())
        }
    }

    fn describe(err: ApiError) -> String {
        err.to_string()
    }

    #[tauri::command]
    async fn cmd_health(base_url: String) -> Result<HealthResponse, String> {
        let api = gnomad_desktop::api::ApiClient::new();
        api.health(&base_url).await.map_err(describe)
    }

    #[tauri::command]
    async fn cmd_pair(
        state: State<'_, AppState>,
        profile_id: String,
        code: String,
    ) -> Result<PairResponse, String> {
        let profile = state.profile(&profile_id)?;
        state.coordinator.pair(profile, &code).await.map_err(describe)
    }

    #[tauri::command]
    async fn cmd_capabilities(
        state: State<'_, AppState>,
        profile_id: String,
    ) -> Result<CapabilitiesResponse, String> {
        let profile = state.profile(&profile_id)?;
        let token = state.token(profile.id).await?;
        state
            .coordinator
            .api
            .capabilities(&profile.companion_base_url(), &token)
            .await
            .map_err(describe)
    }

    #[tauri::command]
    async fn cmd_list_apps(
        state: State<'_, AppState>,
        profile_id: String,
    ) -> Result<Vec<DesktopApp>, String> {
        let profile = state.profile(&profile_id)?;
        let token = state.token(profile.id).await?;
        state
            .coordinator
            .api
            .list_apps(&profile.companion_base_url(), &token)
            .await
            .map_err(describe)
    }

    #[tauri::command]
    async fn cmd_launch_app(
        state: State<'_, AppState>,
        profile_id: String,
        id: String,
    ) -> Result<LaunchResponse, String> {
        let profile = state.profile(&profile_id)?;
        let token = state.token(profile.id).await?;
        state
            .coordinator
            .api
            .launch_app(&profile.companion_base_url(), &token, &id)
            .await
            .map_err(describe)
    }

    #[tauri::command]
    async fn cmd_list_files(
        state: State<'_, AppState>,
        profile_id: String,
        path: Option<String>,
    ) -> Result<DirectoryListing, String> {
        let profile = state.profile(&profile_id)?;
        let token = state.token(profile.id).await?;
        state
            .coordinator
            .api
            .list_files(&profile.companion_base_url(), &token, path.as_deref())
            .await
            .map_err(describe)
    }

    #[tauri::command]
    async fn cmd_read_file(
        state: State<'_, AppState>,
        profile_id: String,
        path: String,
    ) -> Result<TextFile, String> {
        let profile = state.profile(&profile_id)?;
        let token = state.token(profile.id).await?;
        state
            .coordinator
            .api
            .read_file(&profile.companion_base_url(), &token, &path)
            .await
            .map_err(describe)
    }

    #[tauri::command]
    fn cmd_list_profiles(state: State<'_, AppState>) -> Result<Vec<HostProfile>, String> {
        Ok(state
            .coordinator
            .profiles
            .load()
            .map_err(|e| e.to_string())?
            .profiles)
    }

    #[tauri::command]
    fn cmd_save_profile(state: State<'_, AppState>, profile: HostProfile) -> Result<(), String> {
        state
            .coordinator
            .profiles
            .upsert(profile)
            .map_err(|e| e.to_string())
    }

    #[tauri::command]
    fn cmd_delete_profile(state: State<'_, AppState>, profile_id: String) -> Result<(), String> {
        let id = Uuid::parse_str(&profile_id).map_err(|e| e.to_string())?;
        state.coordinator.profiles.delete(id).map_err(|e| e.to_string())
    }

    /// Mirrors `TerminalCoordinator.start`'s own refusal: the UI is expected
    /// to show a one-time acknowledgement screen first, but the command
    /// independently refuses if that flag is false, as defense in depth.
    #[tauri::command]
    async fn cmd_create_terminal_session(
        app: AppHandle,
        state: State<'_, AppState>,
        profile_id: String,
        acknowledge_host_control: bool,
    ) -> Result<TerminalSession, String> {
        if !acknowledge_host_control {
            return Err("You must acknowledge the host-control warning first.".to_string());
        }
        let profile = state.profile(&profile_id)?;
        let token = state.token(profile.id).await?;
        let base_url = profile.companion_base_url();

        let session = state
            .coordinator
            .api
            .create_terminal_session(&base_url, &token, true)
            .await
            .map_err(describe)?;

        let transport = gnomad_desktop::terminal::TerminalTransport::connect(&base_url, &token, &session)
            .await
            .map_err(|e| e.to_string())?;
        let (sender, mut receiver) = transport.split();

        {
            let mut slot = state.terminal_sender.lock().await;
            *slot = Some(sender);
        }

        let app_handle = app.clone();
        tauri::async_runtime::spawn(async move {
            while let Some(chunk) = receiver.recv().await {
                match chunk {
                    Ok(bytes) => {
                        let _ = app_handle.emit("terminal:data", bytes);
                    }
                    Err(_) => break,
                }
            }
            let _ = app_handle.emit("terminal:closed", ());
        });

        Ok(session)
    }

    #[tauri::command]
    async fn cmd_terminal_send(state: State<'_, AppState>, data: Vec<u8>) -> Result<(), String> {
        let mut slot = state.terminal_sender.lock().await;
        match slot.as_mut() {
            Some(sender) => sender.send(data).await.map_err(|e| e.to_string()),
            None => Err("no active terminal session".to_string()),
        }
    }

    #[tauri::command]
    async fn cmd_terminal_disconnect(state: State<'_, AppState>) -> Result<(), String> {
        let sender = state.terminal_sender.lock().await.take();
        if let Some(sender) = sender {
            sender.close().await.map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    pub fn run() {
        tauri::Builder::default()
            .setup(|app| {
                let config_dir = app
                    .path()
                    .app_config_dir()
                    .expect("app config dir should resolve");
                let profiles = HostProfileStore::new(config_dir.join("profiles.json"));
                app.manage(AppState {
                    coordinator: Coordinator::new(profiles),
                    terminal_sender: Arc::new(AsyncMutex::new(None)),
                });
                Ok(())
            })
            .invoke_handler(tauri::generate_handler![
                cmd_health,
                cmd_pair,
                cmd_capabilities,
                cmd_list_apps,
                cmd_launch_app,
                cmd_list_files,
                cmd_read_file,
                cmd_list_profiles,
                cmd_save_profile,
                cmd_delete_profile,
                cmd_create_terminal_session,
                cmd_terminal_send,
                cmd_terminal_disconnect,
            ])
            .run(tauri::generate_context!())
            .expect("error while running GNOMAD desktop app");
    }
}

fn main() {
    #[cfg(feature = "app")]
    app::run();
    #[cfg(not(feature = "app"))]
    eprintln!("gnomad-desktop was built without the \"app\" feature (no Tauri windowing); nothing to run.");
}
