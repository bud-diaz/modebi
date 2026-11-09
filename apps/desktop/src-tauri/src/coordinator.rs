//! Business logic that sits above `api::ApiClient`, mirroring
//! apps/ios/GnomadCore/Sources/GnomadCore/Services/CompanionCoordinator.swift.

use std::time::Duration;

use uuid::Uuid;

use crate::{
    api::{ApiClient, ApiError, DesktopSessionMode, DesktopSessionResponse, DisplayMode, PairResponse},
    store::{
        CompanionCertificatePinStore, CompanionTokenStore, HostPlatform, HostProfile,
        HostProfileStore, KeychainCredentialStore, RdpSecurity,
    },
};

pub struct Coordinator {
    pub api: ApiClient,
    pub profiles: HostProfileStore,
    pub tokens: CompanionTokenStore,
    pub rdp_credentials: KeychainCredentialStore,
    pub cert_pins: CompanionCertificatePinStore,
}

impl Coordinator {
    pub fn new(profiles: HostProfileStore) -> Self {
        Self {
            api: ApiClient::new(),
            profiles,
            tokens: CompanionTokenStore::default(),
            rdp_credentials: KeychainCredentialStore::default(),
            cert_pins: CompanionCertificatePinStore::default(),
        }
    }

    /// Exchange a pairing code for a bearer token and persist it. If the
    /// host reports a desktop server (Windows), flip the profile to
    /// Windows/NLA and store the rotated RDP password -- mirrors
    /// `CompanionCoordinator.pair(code:host:)` lines 199-224.
    pub async fn pair(
        &self,
        mut profile: HostProfile,
        code: &str,
    ) -> Result<PairResponse, ApiError> {
        let base_url = profile.companion_base_url();
        let response = self.api.pair(&base_url, code).await?;

        self.tokens
            .save_token(profile.id, &response.token)
            .map_err(|e| ApiError::Network(e.to_string()))?;

        if let Some(desktop_server) = &response.desktop_server {
            profile.host_platform = Some(HostPlatform::Windows);
            profile.rdp_port = desktop_server.port;
            profile.username = desktop_server.username.clone();
            profile.security = RdpSecurity::Nla;
            self.rdp_credentials
                .save_password(profile.id, &desktop_server.password)
                .map_err(|e| ApiError::Network(e.to_string()))?;
            self.cert_pins
                .save_fingerprint(profile.id, &desktop_server.cert_fingerprint)
                .map_err(|e| ApiError::Network(e.to_string()))?;
        }

        self.profiles
            .upsert(profile)
            .map_err(|e| ApiError::Network(e.to_string()))?;

        Ok(response)
    }

    pub fn token_for(&self, profile_id: Uuid) -> Result<Option<String>, ApiError> {
        self.tokens
            .read_token(profile_id)
            .map_err(|e| ApiError::Network(e.to_string()))
    }

    /// Prepares the embedded Desktop (Not-Desk) connection before handing
    /// off to the RDP session, mirroring `CompanionCoordinator.prepareNotDesk`/
    /// `prepareWindowsPrimaryMirror`: always best-effort, never blocking plain
    /// RDP. Any failure -- missing token, capability absent, bad response,
    /// expired pairing -- falls back to connecting at the requested size.
    pub async fn prepare_not_desk(
        &self,
        profile: &HostProfile,
        requested_width: u16,
        requested_height: u16,
    ) -> NotDeskPreparation {
        let base_url = profile.companion_base_url();
        let token = match self.token_for(profile.id) {
            Ok(Some(token)) => token,
            _ => return NotDeskPreparation::Native,
        };

        let capabilities = match self.api.capabilities(&base_url, &token).await {
            Ok(capabilities) => capabilities,
            Err(ApiError::Unauthorized) => {
                let _ = self.tokens.delete_token(profile.id);
                return NotDeskPreparation::NativeFallback {
                    message: "Pairing expired; reconnect to use Not-Desk.".to_string(),
                };
            }
            Err(_) => return NotDeskPreparation::Native,
        };

        match profile.host_platform {
            Some(HostPlatform::Windows) => {
                self.prepare_windows_primary_mirror(
                    &base_url,
                    &token,
                    capabilities.desktop_server == "supported",
                    requested_width,
                    requested_height,
                )
                .await
            }
            _ => {
                // Linux/GNOME Remote Desktop needs no reservation -- just
                // nudge the display into the right mode, best-effort, and
                // connect RDP at the requested size regardless of outcome.
                if capabilities.display_rotate == "supported" {
                    let _ = self.prepare_display(&base_url, &token, DisplayMode::Rotate).await;
                } else if capabilities.display_mode == "supported" {
                    let _ = self.prepare_display(&base_url, &token, DisplayMode::Mirror).await;
                }
                NotDeskPreparation::Native
            }
        }
    }

    async fn prepare_windows_primary_mirror(
        &self,
        base_url: &str,
        token: &str,
        desktop_server_supported: bool,
        width: u16,
        height: u16,
    ) -> NotDeskPreparation {
        if !desktop_server_supported {
            return NotDeskPreparation::Native;
        }

        match self.api.prepare_desktop_session(base_url, token, width, height).await {
            Ok(response) if valid_mirror_dimensions(&response) => NotDeskPreparation::WindowsPrimaryMirror {
                source_width: response.source_width,
                source_height: response.source_height,
                stream_width: response.stream_width,
                stream_height: response.stream_height,
            },
            Ok(_) => NotDeskPreparation::NativeFallback {
                message: "Host returned an unexpected desktop session response.".to_string(),
            },
            Err(ApiError::Unauthorized) => {
                NotDeskPreparation::NativeFallback {
                    message: "Pairing expired; reconnect to use Not-Desk.".to_string(),
                }
            }
            Err(err) => NotDeskPreparation::NativeFallback {
                message: err.to_string(),
            },
        }
    }

    /// POSTs the display mode, then polls up to 10 times (400ms apart) until
    /// the host reports that mode -- mirrors `prepareDisplay(for:mode:attempts:delay:)`.
    async fn prepare_display(&self, base_url: &str, token: &str, mode: DisplayMode) -> Result<(), ApiError> {
        let requested = match mode {
            DisplayMode::Phone => "phone",
            DisplayMode::Mirror => "mirror",
            DisplayMode::Rotate => "rotate",
        };

        self.api.set_display_mode(base_url, token, mode).await?;

        for _ in 0..10 {
            let status = self.api.display_mode(base_url, token).await?;
            if status.mode == requested {
                return Ok(());
            }
            tokio::time::sleep(Duration::from_millis(400)).await;
        }

        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, serde::Serialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum NotDeskPreparation {
    /// Connect the embedded RDP client at the requested size directly; no
    /// host-side preparation was needed or available.
    Native,
    /// Preparation was attempted but failed; still connect natively, but
    /// surface `message` to the user.
    NativeFallback { message: String },
    /// The host (Windows) reserved a primary-mirror session; use
    /// `stream_width`/`stream_height` as the RDP target size.
    WindowsPrimaryMirror {
        source_width: u16,
        source_height: u16,
        stream_width: u16,
        stream_height: u16,
    },
}

/// Mirrors `CompanionCoordinator.validMirrorDimensions`.
fn valid_mirror_dimensions(response: &DesktopSessionResponse) -> bool {
    response.status == "ready"
        && response.mode == DesktopSessionMode::PrimaryMirror
        && response.source_width > 0
        && response.source_height > 0
        && (200..=4096).contains(&response.stream_width)
        && (200..=4096).contains(&response.stream_height)
        && response.stream_width % 2 == 0
        && response.stream_height % 2 == 0
}
