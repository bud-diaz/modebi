//! Embedded RDP client built on the `ironrdp-*` crates, mirroring the
//! behavioral contract of the iOS FreeRDP bridge
//! (apps/ios/Gnomad/RDP/Bridge/*.mm): Graphics Pipeline required, AVC444/
//! h264 disabled, 32-bit color, NLA/CredSSP for Windows hosts, cert pinning
//! by SHA-256 fingerprint, decode into an RGBA framebuffer with dirty-rect
//! tracking. No touch/RDPEI, audio, or clipboard in v1.
//!
//! Pinned to the `ironrdp-connector` 0.10 / `ironrdp-session` 0.11 line (see
//! Cargo.toml comment) -- this version has no RAIL/RemoteApp support and no
//! server-redirect handling, both out of scope for GNOMAD's use case
//! (a single paired desktop/laptop, not a connection broker).

use std::net::SocketAddr;

use ironrdp_async::{FramedWrite, NetworkClient, connect_begin, connect_finalize, mark_as_upgraded};
use ironrdp_connector::sspi::generator::NetworkRequest;
use ironrdp_connector::{BitmapConfig, ClientConnector, Config, Credentials, DesktopSize, ServerName, general_err};
use ironrdp_graphics::image_processing::PixelFormat;
use ironrdp_pdu::input::fast_path::FastPathInputEvent;
use ironrdp_pdu::rdp::capability_sets::{self, BitmapCodecs};
use ironrdp_pdu::{gcc, geometry::Rectangle as _};
use ironrdp_session::image::DecodedImage;
use ironrdp_session::{ActiveStage, ActiveStageBuilder, ActiveStageOutput};
use ironrdp_tokio::TokioFramed;
use sha2::{Digest, Sha256};
use tokio::net::TcpStream;

use crate::store::RdpSecurity;

#[derive(Debug, Clone)]
pub struct RdpSessionConfig {
    pub host: String,
    pub port: u16,
    pub username: String,
    pub password: String,
    pub domain: Option<String>,
    pub security: RdpSecurity,
    pub width: u16,
    pub height: u16,
    /// SHA-256 fingerprint captured at pairing time (`PairDesktopServerResponse.certFingerprint`),
    /// formatted as colon-separated uppercase hex, matching
    /// `host/gnomadd/src/desktop_server/tls.rs`'s `build()`. `None` falls back to
    /// trust-on-first-use (dangerously accept), matching the iOS bridge.
    pub pinned_fingerprint: Option<String>,
}

#[derive(Debug, Clone, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DirtyRectUpdate {
    pub x: u16,
    pub y: u16,
    pub width: u16,
    pub height: u16,
    /// Tightly packed RGBA rows for exactly this rect (`width * height * 4` bytes).
    pub rgba: Vec<u8>,
}

#[derive(Debug, thiserror::Error)]
pub enum RdpSessionError {
    #[error("io error: {0}")]
    Io(String),
    #[error("tls error: {0}")]
    Tls(String),
    #[error("connector error: {0}")]
    Connector(String),
    #[error("session error: {0}")]
    Session(String),
}

impl From<std::io::Error> for RdpSessionError {
    fn from(err: std::io::Error) -> Self {
        RdpSessionError::Io(err.to_string())
    }
}

impl From<ironrdp_connector::ConnectorError> for RdpSessionError {
    fn from(err: ironrdp_connector::ConnectorError) -> Self {
        RdpSessionError::Connector(err.to_string())
    }
}

impl From<ironrdp_session::SessionError> for RdpSessionError {
    fn from(err: ironrdp_session::SessionError) -> Self {
        RdpSessionError::Session(err.to_string())
    }
}

/// GNOMAD's RDP targets (GNOME Remote Desktop, Windows login) are reached
/// over a local LAN/VPN with username+password or NTLM, never Kerberos
/// domain auth, so this client does not implement the Kerberos KDC network
/// round-trip CredSSP can request.
struct NoKerberosNetworkClient;

impl NetworkClient for NoKerberosNetworkClient {
    async fn send(&mut self, _request: &NetworkRequest) -> ironrdp_connector::ConnectorResult<Vec<u8>> {
        Err(general_err!(
            "Kerberos network requests are not supported by the GNOMAD desktop client"
        ))
    }
}

fn sha256_fingerprint(der: &[u8]) -> String {
    Sha256::digest(der)
        .iter()
        .map(|byte| format!("{byte:02X}"))
        .collect::<Vec<_>>()
        .join(":")
}

/// `ironrdp-connector` 0.10 has no field for plain/unencrypted "Standard RDP
/// Security" -- every negotiated session goes through a TLS upgrade, so
/// `RdpSecurity::Rdp` (legacy, no NLA) is treated the same as `Tls` here.
fn build_config(config: &RdpSessionConfig) -> Config {
    let (enable_tls, enable_credssp) = match config.security {
        RdpSecurity::Automatic => (true, true),
        RdpSecurity::Rdp | RdpSecurity::Tls => (true, false),
        RdpSecurity::Nla => (false, true),
    };

    Config {
        desktop_size: DesktopSize {
            width: config.width,
            height: config.height,
        },
        desktop_scale_factor: 0,
        enable_tls,
        enable_credssp,
        credentials: Credentials::UsernamePassword {
            username: config.username.clone(),
            password: config.password.clone(),
        },
        domain: config.domain.clone(),
        client_build: 0,
        client_name: "GNOMAD".to_string(),
        keyboard_type: gcc::KeyboardType::IbmEnhanced,
        keyboard_subtype: 0,
        keyboard_functional_keys_count: 12,
        keyboard_layout: 0,
        ime_file_name: String::new(),
        // 32-bit color, no lossy compression -- matches the iOS bridge's fixed
        // `colors: 32` connection param. No codecs advertised: AVC444/H.264
        // and the Graphics Pipeline are out of scope for v1.
        bitmap: Some(BitmapConfig {
            lossy_compression: false,
            color_depth: 32,
            codecs: BitmapCodecs::default(),
        }),
        dig_product_id: String::new(),
        client_dir: String::new(),
        alternate_shell: String::new(),
        work_dir: String::new(),
        platform: capability_sets::MajorPlatformType::UNIX,
        hardware_id: None,
        request_data: None,
        autologon: false,
        enable_audio_playback: false,
        performance_flags: Default::default(),
        license_cache: None,
        timezone_info: Default::default(),
        compression_type: None,
        // Client-side pointer rendering off: the UI draws its own cursor from
        // the canvas, matching Direct Touch mode's "no artificial cursor" choice.
        enable_server_pointer: false,
        pointer_software_rendering: false,
        multitransport_flags: None,
    }
}

pub struct RdpSession {
    framed: TokioFramed<ironrdp_tls::TlsStream<TcpStream>>,
    active_stage: ActiveStage,
    image: DecodedImage,
}

impl RdpSession {
    pub async fn connect(config: RdpSessionConfig) -> Result<Self, RdpSessionError> {
        let addr: SocketAddr = tokio::net::lookup_host((config.host.as_str(), config.port))
            .await?
            .next()
            .ok_or_else(|| RdpSessionError::Io(format!("could not resolve {}", config.host)))?;

        let stream = TcpStream::connect(addr).await?;
        let local_addr = stream.local_addr()?;

        let ironrdp_config = build_config(&config);
        let mut connector = ClientConnector::new(ironrdp_config, local_addr);

        let mut framed = TokioFramed::new(stream);
        let should_upgrade = connect_begin(&mut framed, &mut connector).await?;

        let (tcp_stream, leftover) = framed.into_inner();
        let server_name = config.host.clone();

        let (tls_stream, tls_cert) = if let Some(pinned) = config.pinned_fingerprint.clone() {
            let callback: ironrdp_tls::CertificateValidationCallback =
                std::sync::Arc::new(move |der, _endpoint, _error| sha256_fingerprint(der) == pinned);
            ironrdp_tls::upgrade_with_certificate_validation_callback(tcp_stream, &server_name, callback)
                .await
                .map_err(|e| RdpSessionError::Tls(e.to_string()))?
        } else {
            // Trust-on-first-use: GNOMAD already established trust via the
            // paired companion channel, matching the iOS bridge's fallback
            // when no pin is stored yet.
            ironrdp_tls::upgrade(tcp_stream, &server_name)
                .await
                .map_err(|e| RdpSessionError::Tls(e.to_string()))?
        };

        let server_public_key = ironrdp_tls::extract_tls_server_public_key(&tls_cert)
            .ok_or_else(|| RdpSessionError::Tls("server certificate has no public key".to_string()))?
            .to_vec();

        let mut framed = TokioFramed::new_with_leftover(tls_stream, leftover);
        let upgraded = mark_as_upgraded(should_upgrade, &mut connector);

        let mut network_client = NoKerberosNetworkClient;
        let result = connect_finalize(
            upgraded,
            connector,
            &mut framed,
            &mut network_client,
            ServerName::new(config.host.clone()),
            server_public_key,
            None,
        )
        .await?;

        let active_stage = ActiveStageBuilder {
            static_channels: result.static_channels,
            user_channel_id: result.user_channel_id,
            io_channel_id: result.io_channel_id,
            message_channel_id: result.message_channel_id,
            share_id: result.share_id,
            compression_type: result.compression_type,
            enable_server_pointer: false,
            pointer_software_rendering: false,
        }
        .build();

        let image = DecodedImage::new(PixelFormat::RgbA32, result.desktop_size.width, result.desktop_size.height);

        Ok(Self {
            framed,
            active_stage,
            image,
        })
    }

    /// Drives the session until the server terminates it, the `input_rx`
    /// channel closes (caller disconnected), or a fatal error occurs.
    /// `on_dirty_rect` is called for every framebuffer region the server
    /// actually changed. Input and network processing both run on this one
    /// task -- `active_stage`/`image` are mutated by both, so they are never
    /// touched concurrently from a second task.
    pub async fn run(
        &mut self,
        mut input_rx: tokio::sync::mpsc::UnboundedReceiver<Vec<FastPathInputEvent>>,
        mut on_dirty_rect: impl FnMut(DirtyRectUpdate),
    ) -> Result<(), RdpSessionError> {
        loop {
            tokio::select! {
                pdu = self.framed.read_pdu() => {
                    let (action, frame) = pdu?;
                    let outputs = self.active_stage.process(&mut self.image, action, &frame)?;
                    for output in outputs {
                        match output {
                            ActiveStageOutput::ResponseFrame(bytes) => {
                                self.framed.write_all(&bytes).await?;
                            }
                            ActiveStageOutput::GraphicsUpdate(rect) => {
                                on_dirty_rect(self.extract_dirty_rect(&rect));
                            }
                            ActiveStageOutput::Terminate(_reason) => return Ok(()),
                            _ => {}
                        }
                    }
                }
                events = input_rx.recv() => {
                    match events {
                        Some(events) => self.send_input(&events).await?,
                        None => return Ok(()),
                    }
                }
            }
        }
    }

    fn extract_dirty_rect(&self, rect: &ironrdp_pdu::geometry::InclusiveRectangle) -> DirtyRectUpdate {
        let bpp = self.image.bytes_per_pixel();
        let stride = self.image.stride();
        let data = self.image.data();
        let width = rect.width();
        let height = rect.height();
        let row_bytes = usize::from(width) * bpp;
        let mut rgba = Vec::with_capacity(row_bytes * usize::from(height));

        for row in rect.top..=rect.bottom {
            let start = usize::from(row) * stride + usize::from(rect.left) * bpp;
            rgba.extend_from_slice(&data[start..start + row_bytes]);
        }

        DirtyRectUpdate {
            x: rect.left,
            y: rect.top,
            width,
            height,
            rgba,
        }
    }

    /// Encodes and sends fastpath input events immediately.
    async fn send_input(&mut self, events: &[FastPathInputEvent]) -> Result<(), RdpSessionError> {
        let outputs = self.active_stage.process_fastpath_input(&mut self.image, events)?;
        for output in outputs {
            if let ActiveStageOutput::ResponseFrame(bytes) = output {
                self.framed.write_all(&bytes).await?;
            }
        }
        Ok(())
    }

    pub async fn disconnect(self) {
        drop(self.framed);
    }
}
