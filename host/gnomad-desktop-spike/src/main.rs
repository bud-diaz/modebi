//! GNOMAD Windows Home desktop spike (HANDOFF-windows.md, Step 1).
//!
//! Serves the primary monitor of the live console session over RDP using
//! IronRDP's server crate, DXGI Desktop Duplication for frames and Win32
//! `SendInput` for keyboard/mouse. Throwaway code: answers "is this usable from
//! the unmodified GNOMAD iPhone app?", nothing more.
//!
//! Configuration (environment variables):
//! - `GNOMAD_SPIKE_USER` / `GNOMAD_SPIKE_PASSWORD` (required): the single test
//!   login the phone must use. Never a real Windows password.
//! - `GNOMAD_SPIKE_BIND` (default `0.0.0.0:3390`)
//! - `GNOMAD_SPIKE_SECURITY`: `hybrid` (CredSSP/NLA, default) or `tls`
//! - `GNOMAD_SPIKE_TOUCH`: `on` (default) serves MS-RDPEI and injects real
//!   Windows touch; `off` leaves the phone on its mouse fallback
//! - `GNOMAD_SPIKE_CODECS`: comma list passed to IronRDP, e.g.
//!   `remotefx:off,qoi:off,qoiz:off` for plain bitmap updates only
//! - `RUST_LOG` (default `info`)

#[cfg(windows)]
mod capture;
#[cfg(windows)]
mod input;
#[cfg_attr(not(windows), allow(dead_code))]
mod rdpei;
#[cfg_attr(not(windows), allow(dead_code))]
mod touch;

#[cfg(not(windows))]
fn main() {
    eprintln!("gnomad-desktop-spike only runs on Windows");
}

#[cfg(windows)]
fn main() -> anyhow::Result<()> {
    win::main()
}

#[cfg(windows)]
mod win {
    use std::net::SocketAddr;
    use std::sync::Arc;
    use std::time::Instant;

    use anyhow::{bail, Context as _};
    use ironrdp_server::tokio_rustls::rustls;
    use ironrdp_server::tokio_rustls::rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
    use ironrdp_server::tokio_rustls::TlsAcceptor;
    use ironrdp_server::{
        Credentials, DesktopSize, ExactMatchCredentialValidator, RdpServer, RdpServerDisplay, RdpServerDisplayUpdates,
    };
    use sha2::{Digest as _, Sha256};
    use tokio::sync::mpsc;
    use tracing::info;

    use crate::capture::{self, OutputInfo};
    use crate::input::SendInputHandler;
    use crate::rdpei::{RdpeiChannel, TouchSink};
    use crate::touch::Injector;

    /// One RDPEI channel per connection, all feeding the single injection thread.
    struct RdpeiFactory(Arc<Injector>);

    impl ironrdp_server::DvcChannelFactory for RdpeiFactory {
        fn build(&self) -> Box<dyn ironrdp_dvc::DvcProcessor> {
            Box::new(RdpeiChannel::new(Arc::clone(&self.0) as Arc<dyn TouchSink>))
        }
    }

    pub fn main() -> anyhow::Result<()> {
        tracing_subscriber::fmt()
            .with_env_filter(
                tracing_subscriber::EnvFilter::try_from_default_env()
                    .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info")),
            )
            .init();

        // Physical-pixel coordinates for both DXGI and SendInput.
        capture::make_process_dpi_aware();

        let user = env_required("GNOMAD_SPIKE_USER")?;
        let password = env_required("GNOMAD_SPIKE_PASSWORD")?;
        let bind: SocketAddr = std::env::var("GNOMAD_SPIKE_BIND")
            .unwrap_or_else(|_| "0.0.0.0:3390".to_owned())
            .parse()
            .context("GNOMAD_SPIKE_BIND")?;
        let security = std::env::var("GNOMAD_SPIKE_SECURITY").unwrap_or_else(|_| "hybrid".to_owned());
        let codecs = std::env::var("GNOMAD_SPIKE_CODECS").unwrap_or_default();

        let output = capture::primary_output().context("finding the primary monitor")?;
        info!(
            width = output.width,
            height = output.height,
            left = output.left,
            top = output.top,
            name = %output.name,
            "native desktop size (primary monitor)"
        );

        let tls = make_tls()?;
        info!(sha256 = %tls.fingerprint, "self-signed TLS certificate generated for this run");

        let creds = Credentials {
            username: user,
            password,
            domain: None,
        };

        let builder = RdpServer::builder().with_addr(bind);
        let builder = match security.as_str() {
            "hybrid" => builder.with_hybrid(tls.acceptor, tls.pub_key),
            "tls" => builder.with_tls(tls.acceptor),
            other => bail!("GNOMAD_SPIKE_SECURITY must be `hybrid` or `tls`, got `{other}`"),
        };
        let output_for_touch = output.clone();
        let mut builder = builder
            .with_input_handler(SendInputHandler::new(output.clone()))
            .with_display_handler(DuplicationDisplay { output });
        if !codecs.is_empty() {
            let list: Vec<&str> = codecs.split(',').map(str::trim).collect();
            let parsed = ironrdp_pdu::rdp::capability_sets::server_codecs_capabilities(&list)
                .map_err(|e| anyhow::anyhow!("GNOMAD_SPIKE_CODECS: {e}"))?;
            builder = builder.with_bitmap_codecs(parsed);
        }
        let mut server = builder
            .with_credential_validator((security == "tls").then(|| {
                Arc::new(ExactMatchCredentialValidator::new(creds.clone())) as Arc<dyn ironrdp_server::CredentialValidator>
            }))
            .build();
        server.set_credentials(Some(creds));

        let touch = std::env::var("GNOMAD_SPIKE_TOUCH").unwrap_or_else(|_| "on".to_owned());
        match touch.as_str() {
            "on" => server.add_dvc_factory(Arc::new(RdpeiFactory(Injector::spawn(output_for_touch)))),
            "off" => info!("RDPEI touch disabled; the phone will use its mouse fallback"),
            other => bail!("GNOMAD_SPIKE_TOUCH must be `on` or `off`, got `{other}`"),
        }

        info!(%bind, %security, %touch, codecs = %if codecs.is_empty() { "default" } else { &codecs }, "listening");

        let rt = tokio::runtime::Runtime::new()?;
        rt.block_on(async move {
            tokio::select! {
                res = server.run() => res,
                _ = tokio::signal::ctrl_c() => {
                    info!("ctrl-c, shutting down");
                    Ok(())
                }
            }
        })
    }

    fn env_required(name: &str) -> anyhow::Result<String> {
        match std::env::var(name) {
            Ok(v) if !v.is_empty() => Ok(v),
            _ => bail!("set {name} (test credentials only; never a real Windows password)"),
        }
    }

    struct Tls {
        acceptor: TlsAcceptor,
        /// SubjectPublicKey bits, which CredSSP binds to (`pubKeyAuth`).
        pub_key: Vec<u8>,
        fingerprint: String,
    }

    fn make_tls() -> anyhow::Result<Tls> {
        // RSA to match what Windows' own RDP serves; FreeRDP clients expect it.
        let key = rcgen::KeyPair::generate_for(&rcgen::PKCS_RSA_SHA256).context("generating RSA key")?;
        let host = std::env::var("COMPUTERNAME").unwrap_or_else(|_| "gnomad-spike".to_owned());
        let mut params = rcgen::CertificateParams::new(vec![host.clone()])?;
        params.distinguished_name.push(rcgen::DnType::CommonName, host);
        let cert = params.self_signed(&key)?;

        let cert_der: CertificateDer<'static> = cert.der().clone();
        let fingerprint = Sha256::digest(cert_der.as_ref())
            .iter()
            .map(|b| format!("{b:02X}"))
            .collect::<Vec<_>>()
            .join(":");
        let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key.serialize_der()));

        let config = rustls::ServerConfig::builder()
            .with_no_client_auth()
            .with_single_cert(vec![cert_der], key_der)
            .context("building rustls config")?;

        Ok(Tls {
            acceptor: TlsAcceptor::from(Arc::new(config)),
            pub_key: key.public_key_raw().to_vec(),
            fingerprint,
        })
    }

    struct DuplicationDisplay {
        output: OutputInfo,
    }

    #[async_trait::async_trait]
    impl RdpServerDisplay for DuplicationDisplay {
        async fn size(&mut self) -> DesktopSize {
            DesktopSize {
                width: self.output.width,
                height: self.output.height,
            }
        }

        async fn updates(&mut self) -> anyhow::Result<Box<dyn RdpServerDisplayUpdates>> {
            info!("client session started, starting desktop capture");
            // Small buffer: when the client is slow, the capture thread blocks
            // and DXGI accumulates dirty regions for us instead of us queueing frames.
            let (tx, rx) = mpsc::channel(4);
            capture::spawn(self.output.clone(), tx, Instant::now());
            Ok(Box::new(Updates { rx }))
        }
    }

    struct Updates {
        rx: mpsc::Receiver<ironrdp_server::DisplayUpdate>,
    }

    #[async_trait::async_trait]
    impl RdpServerDisplayUpdates for Updates {
        async fn next_update(&mut self) -> anyhow::Result<Option<ironrdp_server::DisplayUpdate>> {
            // mpsc::Receiver::recv is cancel safe.
            Ok(self.rx.recv().await)
        }
    }
}
