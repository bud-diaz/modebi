//! Profile + secret storage, mirroring the 4-way split in
//! apps/ios/GnomadCore/Sources/GnomadCore/Services/{HostProfileStore,
//! CompanionTokenStore,KeychainCredentialStore,CompanionCertificatePinStore}.swift:
//! non-secret connection metadata lives in a plain JSON file; the bearer
//! token, RDP password, and TLS cert pin each live in their own OS-keychain
//! namespace, all keyed by profile UUID.

use std::{fs, path::PathBuf};

use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum HostProfileStoreError {
    #[error("host must not be empty")]
    InvalidHost,
    #[error("port {0} is out of range")]
    InvalidPort(u16),
    #[error("stored profile data is corrupt")]
    CorruptData,
    #[error("io error: {0}")]
    Io(String),
}

#[derive(Debug, thiserror::Error)]
pub enum SecretStoreError {
    #[error("keyring error: {0}")]
    Keyring(String),
}

impl From<keyring::Error> for SecretStoreError {
    fn from(err: keyring::Error) -> Self {
        SecretStoreError::Keyring(err.to_string())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HostPlatform {
    Linux,
    Windows,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum RdpSecurity {
    Automatic,
    Rdp,
    Tls,
    Nla,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HostProfile {
    pub id: Uuid,
    pub display_name: String,
    pub host: String,
    pub host_platform: Option<HostPlatform>,
    /// `gnomadd` companion API port; defaults to 8765 when absent.
    pub bridge_port: Option<u16>,
    pub rdp_port: u16,
    pub username: String,
    pub security: RdpSecurity,
}

impl HostProfile {
    pub fn new(display_name: impl Into<String>, host: impl Into<String>) -> Self {
        Self {
            id: Uuid::new_v4(),
            display_name: display_name.into(),
            host: host.into(),
            host_platform: None,
            bridge_port: None,
            rdp_port: 3389,
            username: String::new(),
            security: RdpSecurity::Automatic,
        }
    }

    pub fn companion_base_url(&self) -> String {
        format!("http://{}:{}", self.host, self.bridge_port.unwrap_or(8765))
    }
}

fn validate_profile(profile: &HostProfile) -> Result<(), HostProfileStoreError> {
    if profile.host.trim().is_empty() {
        return Err(HostProfileStoreError::InvalidHost);
    }
    if profile.rdp_port == 0 {
        return Err(HostProfileStoreError::InvalidPort(profile.rdp_port));
    }
    if let Some(bridge_port) = profile.bridge_port {
        if bridge_port == 0 {
            return Err(HostProfileStoreError::InvalidPort(bridge_port));
        }
    }
    Ok(())
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct Snapshot {
    pub profiles: Vec<HostProfile>,
    pub active_profile_id: Option<Uuid>,
}

pub struct HostProfileStore {
    path: PathBuf,
}

impl HostProfileStore {
    pub fn new(path: PathBuf) -> Self {
        Self { path }
    }

    pub fn load(&self) -> Result<Snapshot, HostProfileStoreError> {
        if !self.path.exists() {
            return Ok(Snapshot::default());
        }
        let data = fs::read_to_string(&self.path).map_err(|e| HostProfileStoreError::Io(e.to_string()))?;
        serde_json::from_str(&data).map_err(|_| HostProfileStoreError::CorruptData)
    }

    pub fn save(&self, snapshot: &Snapshot) -> Result<(), HostProfileStoreError> {
        for profile in &snapshot.profiles {
            validate_profile(profile)?;
        }
        if let Some(parent) = self.path.parent() {
            fs::create_dir_all(parent).map_err(|e| HostProfileStoreError::Io(e.to_string()))?;
        }
        let data = serde_json::to_string_pretty(snapshot)
            .map_err(|e| HostProfileStoreError::Io(e.to_string()))?;
        fs::write(&self.path, data).map_err(|e| HostProfileStoreError::Io(e.to_string()))
    }

    pub fn upsert(&self, profile: HostProfile) -> Result<(), HostProfileStoreError> {
        validate_profile(&profile)?;
        let mut snapshot = self.load()?;
        if let Some(existing) = snapshot.profiles.iter_mut().find(|p| p.id == profile.id) {
            *existing = profile;
        } else {
            let is_first = snapshot.profiles.is_empty();
            snapshot.profiles.push(profile.clone());
            if is_first {
                snapshot.active_profile_id = Some(profile.id);
            }
        }
        self.save(&snapshot)
    }

    pub fn delete(&self, id: Uuid) -> Result<(), HostProfileStoreError> {
        let mut snapshot = self.load()?;
        snapshot.profiles.retain(|p| p.id != id);
        if snapshot.active_profile_id == Some(id) {
            snapshot.active_profile_id = snapshot.profiles.first().map(|p| p.id);
        }
        self.save(&snapshot)
    }
}

/// A single OS-keychain namespace, keyed by profile UUID.
struct SecretField {
    service: &'static str,
}

impl SecretField {
    fn entry(&self, profile_id: Uuid) -> Result<keyring::Entry, SecretStoreError> {
        Ok(keyring::Entry::new(self.service, &profile_id.to_string())?)
    }

    fn save(&self, profile_id: Uuid, value: &str) -> Result<(), SecretStoreError> {
        self.entry(profile_id)?.set_password(value)?;
        Ok(())
    }

    fn read(&self, profile_id: Uuid) -> Result<Option<String>, SecretStoreError> {
        match self.entry(profile_id)?.get_password() {
            Ok(value) => Ok(Some(value)),
            Err(keyring::Error::NoEntry) => Ok(None),
            Err(err) => Err(err.into()),
        }
    }

    fn delete(&self, profile_id: Uuid) -> Result<(), SecretStoreError> {
        match self.entry(profile_id)?.delete_credential() {
            Ok(()) | Err(keyring::Error::NoEntry) => Ok(()),
            Err(err) => Err(err.into()),
        }
    }
}

/// Companion bearer token from `/v1/pair`.
pub struct CompanionTokenStore(SecretField);

impl Default for CompanionTokenStore {
    fn default() -> Self {
        Self(SecretField {
            service: "systems.paperweight.gnomad.companion",
        })
    }
}

impl CompanionTokenStore {
    pub fn save_token(&self, profile_id: Uuid, token: &str) -> Result<(), SecretStoreError> {
        self.0.save(profile_id, token)
    }

    pub fn read_token(&self, profile_id: Uuid) -> Result<Option<String>, SecretStoreError> {
        self.0.read(profile_id)
    }

    pub fn delete_token(&self, profile_id: Uuid) -> Result<(), SecretStoreError> {
        self.0.delete(profile_id)
    }
}

/// RDP password only -- never the companion token, never written to
/// `HostProfile`/the JSON file/logs.
pub struct KeychainCredentialStore(SecretField);

impl Default for KeychainCredentialStore {
    fn default() -> Self {
        Self(SecretField {
            service: "systems.paperweight.gnomad.rdp",
        })
    }
}

impl KeychainCredentialStore {
    pub fn save_password(&self, profile_id: Uuid, password: &str) -> Result<(), SecretStoreError> {
        self.0.save(profile_id, password)
    }

    pub fn read_password(&self, profile_id: Uuid) -> Result<Option<String>, SecretStoreError> {
        self.0.read(profile_id)
    }

    pub fn delete_password(&self, profile_id: Uuid) -> Result<(), SecretStoreError> {
        self.0.delete(profile_id)
    }
}

/// Pinned TLS certificate fingerprint captured during companion pairing
/// (`PairDesktopServerResponse.cert_fingerprint`).
pub struct CompanionCertificatePinStore(SecretField);

impl Default for CompanionCertificatePinStore {
    fn default() -> Self {
        Self(SecretField {
            service: "systems.paperweight.gnomad.rdp-pins",
        })
    }
}

impl CompanionCertificatePinStore {
    pub fn save_fingerprint(
        &self,
        profile_id: Uuid,
        fingerprint: &str,
    ) -> Result<(), SecretStoreError> {
        self.0.save(profile_id, fingerprint)
    }

    pub fn read_fingerprint(&self, profile_id: Uuid) -> Result<Option<String>, SecretStoreError> {
        self.0.read(profile_id)
    }

    pub fn delete_fingerprint(&self, profile_id: Uuid) -> Result<(), SecretStoreError> {
        self.0.delete(profile_id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_profile() -> HostProfile {
        HostProfile::new("Potna", "potna.local")
    }

    #[test]
    fn accepts_camel_case_profile_payloads_from_the_tauri_ui() {
        let id = Uuid::new_v4();
        let payload = format!(
            r#"{{"id":"{id}","displayName":"potna","host":"100.114.196.114","hostPlatform":null,"bridgePort":null,"rdpPort":3389,"username":"","security":"automatic"}}"#
        );

        let profile: HostProfile = serde_json::from_str(&payload).expect("UI profile payload should deserialize");
        assert_eq!(profile.id, id);
        assert_eq!(profile.display_name, "potna");
        assert_eq!(profile.rdp_port, 3389);
    }

    #[test]
    fn round_trips_a_profile() {
        let dir = tempfile::tempdir().expect("tempdir");
        let store = HostProfileStore::new(dir.path().join("profiles.json"));
        let profile = sample_profile();
        let id = profile.id;

        store.upsert(profile.clone()).expect("upsert");
        let loaded = store.load().expect("load");

        assert_eq!(loaded.profiles.len(), 1);
        assert_eq!(loaded.profiles[0].host, "potna.local");
        assert_eq!(loaded.active_profile_id, Some(id));
    }

    #[test]
    fn missing_file_loads_as_empty_snapshot() {
        let dir = tempfile::tempdir().expect("tempdir");
        let store = HostProfileStore::new(dir.path().join("does-not-exist.json"));
        let snapshot = store.load().expect("load");
        assert!(snapshot.profiles.is_empty());
        assert_eq!(snapshot.active_profile_id, None);
    }

    #[test]
    fn rejects_empty_host() {
        let dir = tempfile::tempdir().expect("tempdir");
        let store = HostProfileStore::new(dir.path().join("profiles.json"));
        let mut profile = sample_profile();
        profile.host = "   ".to_string();

        let err = store.upsert(profile).expect_err("empty host should fail");
        assert_eq!(err, HostProfileStoreError::InvalidHost);
    }

    #[test]
    fn rejects_zero_port() {
        let dir = tempfile::tempdir().expect("tempdir");
        let store = HostProfileStore::new(dir.path().join("profiles.json"));
        let mut profile = sample_profile();
        profile.rdp_port = 0;

        let err = store.upsert(profile).expect_err("zero port should fail");
        assert_eq!(err, HostProfileStoreError::InvalidPort(0));
    }

    #[test]
    fn delete_clears_active_profile_when_it_was_active() {
        let dir = tempfile::tempdir().expect("tempdir");
        let store = HostProfileStore::new(dir.path().join("profiles.json"));
        let profile = sample_profile();
        let id = profile.id;
        store.upsert(profile).expect("upsert");

        store.delete(id).expect("delete");
        let snapshot = store.load().expect("load");
        assert!(snapshot.profiles.is_empty());
        assert_eq!(snapshot.active_profile_id, None);
    }

    #[test]
    fn corrupt_file_reports_corrupt_data() {
        let dir = tempfile::tempdir().expect("tempdir");
        let path = dir.path().join("profiles.json");
        fs::write(&path, b"not json").expect("write garbage");
        let store = HostProfileStore::new(path);

        let err = store.load().expect_err("corrupt data should fail");
        assert_eq!(err, HostProfileStoreError::CorruptData);
    }
}
