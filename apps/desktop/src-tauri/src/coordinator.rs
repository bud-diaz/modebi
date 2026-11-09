//! Business logic that sits above `api::ApiClient`, mirroring
//! apps/ios/GnomadCore/Sources/GnomadCore/Services/CompanionCoordinator.swift.

use uuid::Uuid;

use crate::{
    api::{ApiClient, ApiError, PairResponse},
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
}
