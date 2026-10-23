//! Self-signed TLS certificate for the desktop server, persisted under the
//! Windows state directory so the fingerprint (which the phone pins after
//! pairing) stays stable across restarts -- unlike the original spike, which
//! regenerated a throwaway cert every run.

use std::path::Path;
use std::sync::Arc;

use anyhow::{Context, Result};
use ironrdp_server::tokio_rustls::rustls;
use ironrdp_server::tokio_rustls::rustls::pki_types::{
    CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer,
};
use ironrdp_server::tokio_rustls::TlsAcceptor;
use sha2::{Digest as _, Sha256};

use crate::platform;

pub struct Tls {
    pub acceptor: TlsAcceptor,
    /// SubjectPublicKey bits, which CredSSP binds to (`pubKeyAuth`).
    pub pub_key: Vec<u8>,
    pub fingerprint: String,
}

const CERT_FILE: &str = "cert.der";
const KEY_FILE: &str = "key.der";
const PUB_KEY_FILE: &str = "pubkey.der";

/// Loads the persisted cert/key/public-key if all three are present,
/// otherwise generates and persists a fresh self-signed set under `dir`.
pub fn load_or_generate(dir: &Path) -> Result<Tls> {
    platform::create_private_dir(dir).context("creating desktop-server state dir")?;
    let cert_path = dir.join(CERT_FILE);
    let key_path = dir.join(KEY_FILE);
    let pub_key_path = dir.join(PUB_KEY_FILE);

    let loaded = (
        std::fs::read(&cert_path),
        std::fs::read(&key_path),
        std::fs::read(&pub_key_path),
    );
    let (cert_der, key_der, pub_key) = match loaded {
        (Ok(cert_der), Ok(key_der), Ok(pub_key)) => (cert_der, key_der, pub_key),
        _ => {
            let fresh = generate()?;
            platform::secure_write(&cert_path, &fresh.cert_der)?;
            platform::secure_write(&key_path, &fresh.key_der)?;
            platform::secure_write(&pub_key_path, &fresh.pub_key)?;
            (fresh.cert_der, fresh.key_der, fresh.pub_key)
        }
    };

    build(cert_der, key_der, pub_key)
}

struct Generated {
    cert_der: Vec<u8>,
    key_der: Vec<u8>,
    pub_key: Vec<u8>,
}

fn generate() -> Result<Generated> {
    // RSA to match what Windows' own RDP serves; FreeRDP clients expect it.
    let key =
        rcgen::KeyPair::generate_for(&rcgen::PKCS_RSA_SHA256).context("generating RSA key")?;
    let host = std::env::var("COMPUTERNAME").unwrap_or_else(|_| "gnomad".to_owned());
    let mut params = rcgen::CertificateParams::new(vec![host.clone()])?;
    params
        .distinguished_name
        .push(rcgen::DnType::CommonName, host);
    let cert = params.self_signed(&key)?;
    Ok(Generated {
        cert_der: cert.der().to_vec(),
        key_der: key.serialize_der(),
        pub_key: key.public_key_raw().to_vec(),
    })
}

fn build(cert_der: Vec<u8>, key_der: Vec<u8>, pub_key: Vec<u8>) -> Result<Tls> {
    let cert_der: CertificateDer<'static> = CertificateDer::from(cert_der);
    let fingerprint = Sha256::digest(cert_der.as_ref())
        .iter()
        .map(|b| format!("{b:02X}"))
        .collect::<Vec<_>>()
        .join(":");
    let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_der));

    let config = rustls::ServerConfig::builder()
        .with_no_client_auth()
        .with_single_cert(vec![cert_der], key_der)
        .context("building rustls config")?;

    Ok(Tls {
        acceptor: TlsAcceptor::from(Arc::new(config)),
        pub_key,
        fingerprint,
    })
}
