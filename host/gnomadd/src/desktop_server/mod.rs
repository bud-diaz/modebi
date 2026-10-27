//! The Windows-only desktop server: an IronRDP-based RDP server that mirrors
//! the live console session, so GNOMAD works on Windows Home (which has no
//! built-in RDP server) the same way it does on Ubuntu via GNOME Remote
//! Desktop. Promoted from the throwaway spike at `host/gnomad-desktop-spike`;
//! see `HANDOFF-windows.md`'s Step 2 Part F entry for the history.
//!
//! `rdpei`/`touch` (the MS-RDPEI protocol decoder and the touch-contact state
//! machine) have no Windows dependency of their own and are compiled and
//! tested on every platform; only the Win32/DXGI/IronRDP orchestration below
//! is Windows-only, mirroring `display.rs`/`display_windows.rs`'s precedent
//! of an honest `unsupported` reason on platforms that don't have it.

pub mod mirror_geometry;
#[cfg_attr(not(windows), allow(dead_code))]
pub mod rdpei;
pub mod secure_desktop;
pub mod session_request;
#[cfg_attr(not(windows), allow(dead_code))]
pub mod touch;

#[cfg(windows)]
mod capture;
#[cfg(windows)]
mod credentials;
#[cfg(windows)]
mod input;
#[cfg(windows)]
mod tls;

use serde::Serialize;
#[cfg(windows)]
use std::time::{SystemTime, UNIX_EPOCH};

/// A primary-display mirror session accepted by the desktop-server boundary.
/// Its one-shot pending request is consumed after RDP authentication; this type
/// intentionally carries no display-setting mutation.
#[derive(Debug, Clone)]
pub struct DesktopSessionReady {
    pub source_width: u16,
    pub source_height: u16,
    pub stream_width: u16,
    pub stream_height: u16,
    pub expires_at: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DesktopSessionError {
    ActiveConnection,
    PendingRequest,
    CaptureUnavailable,
}

impl DesktopSessionError {
    pub fn is_conflict(self) -> bool {
        matches!(self, Self::ActiveConnection | Self::PendingRequest)
    }
}

#[cfg(windows)]
fn rfc3339_utc(time: SystemTime) -> String {
    let duration = time.duration_since(UNIX_EPOCH).unwrap_or_default();
    let seconds = duration.as_secs() as i64;
    let nanos = duration.subsec_nanos();
    let days = seconds.div_euclid(86_400);
    let seconds_of_day = seconds.rem_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.{nanos:09}Z",
        seconds_of_day / 3_600,
        (seconds_of_day % 3_600) / 60,
        seconds_of_day % 60
    )
}

// Howard Hinnant's civil-date conversion, using Unix days as input.
#[cfg(windows)]
fn civil_from_days(days: i64) -> (i64, u32, u32) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365;
    let year = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = mp + if mp < 10 { 3 } else { -9 };
    (
        year + if month <= 2 { 1 } else { 0 },
        month as u32,
        day as u32,
    )
}

/// What `/v1/health` and `/v1/capabilities` report for `desktopServer`.
#[derive(Debug, Clone, Serialize)]
pub struct DesktopServerStatus {
    pub status: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub reason: Option<String>,
}

impl DesktopServerStatus {
    fn unsupported(reason: impl Into<String>) -> Self {
        Self {
            status: "unsupported",
            reason: Some(reason.into()),
        }
    }
}

/// What a successful `/v1/pair` hands the phone so it can connect to the
/// desktop server with no Windows account password.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DesktopServerPairingInfo {
    pub port: u16,
    pub username: String,
    pub password: String,
    pub cert_fingerprint: String,
}

#[cfg(windows)]
pub use windows_impl::DesktopServerService;

#[cfg(not(windows))]
pub use unsupported_impl::DesktopServerService;

#[cfg(not(windows))]
mod unsupported_impl {
    use std::path::PathBuf;
    use std::sync::Arc;

    use super::{DesktopServerPairingInfo, DesktopServerStatus};

    /// Non-Windows stand-in: GNOMAD's own desktop server only exists on
    /// Windows (Linux already has `displayMode` through GNOME Remote Desktop).
    pub struct DesktopServerService;

    impl DesktopServerService {
        pub fn new(_state_dir: PathBuf) -> Arc<Self> {
            Arc::new(Self)
        }

        pub fn enable(self: &Arc<Self>) {}

        pub async fn status(&self) -> DesktopServerStatus {
            DesktopServerStatus::unsupported("the GNOMAD desktop server only runs on Windows")
        }

        /// Always `false`: secure-desktop capture interruptions are a
        /// Windows-only DXGI Desktop Duplication condition.
        pub async fn secure_desktop_active(&self) -> bool {
            false
        }

        pub async fn pairing_info(&self) -> Option<DesktopServerPairingInfo> {
            None
        }

        pub async fn rotate(&self) -> Option<DesktopServerPairingInfo> {
            None
        }

        pub async fn prepare_primary_mirror(
            &self,
            _stream_width: u16,
            _stream_height: u16,
        ) -> Result<super::DesktopSessionReady, super::DesktopSessionError> {
            Err(super::DesktopSessionError::CaptureUnavailable)
        }
    }
}

#[cfg(windows)]
mod windows_impl {
    use std::net::SocketAddr;
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::time::Duration;

    use anyhow::Context as _;
    use ironrdp_server::{
        ConnectionHandler, Credentials, DesktopSize, DvcChannelFactory, PostConnectionAction,
        RdpServer, RdpServerDisplay, RdpServerDisplayUpdates,
    };
    use tokio::sync::{mpsc, Notify, RwLock};
    use tracing::{info, warn};

    use super::capture::{self, OutputInfo};
    use super::credentials::CredentialStore;
    use super::input::SendInputHandler;
    use super::mirror_geometry::{MirrorGeometryCell, MirrorSize};
    use super::rdpei::{RdpeiChannel, TouchSink};
    use super::secure_desktop::SecureDesktopCell;
    use super::session_request::{
        ConsumeResult, PendingMirrorRequestStore, ReservationResult, SessionMirrorConfig,
        SystemClock,
    };
    use super::touch::Injector;
    use super::{
        rfc3339_utc, tls, DesktopServerPairingInfo, DesktopServerStatus, DesktopSessionError,
        DesktopSessionReady,
    };

    const DEFAULT_BIND: &str = "0.0.0.0:3390";

    /// One RDPEI channel per connection, all feeding the single injection thread.
    struct RdpeiFactory(Arc<Injector>);

    impl DvcChannelFactory for RdpeiFactory {
        fn build(&self) -> Box<dyn ironrdp_dvc::DvcProcessor> {
            Box::new(RdpeiChannel::new(Arc::clone(&self.0) as Arc<dyn TouchSink>))
        }
    }

    /// Rejects a second concurrent raw TCP connection. This hook runs before
    /// RDP authentication, so it must reserve only the active-client slot and
    /// must not consume a prepared primary-mirror request.
    struct SingleSessionGuard {
        requests: Arc<PendingMirrorRequestStore>,
        mirror_geometry: Arc<MirrorGeometryCell>,
        secure_desktop: Arc<SecureDesktopCell>,
    }

    impl ConnectionHandler for SingleSessionGuard {
        fn on_accept(&mut self, peer: SocketAddr) -> bool {
            match self.requests.reserve_connection() {
                ReservationResult::RejectedActive => {
                    warn!(%peer, "rejecting a second desktop-server connection; one phone at a time");
                    false
                }
                ReservationResult::Reserved => {
                    info!(%peer, "desktop server reserved a connection slot");
                    true
                }
            }
        }

        fn on_disconnected(
            &mut self,
            peer: SocketAddr,
            duration: Duration,
            error: Option<&anyhow::Error>,
        ) -> PostConnectionAction {
            self.mirror_geometry.clear();
            self.secure_desktop.set(false);
            self.requests.disconnect();
            info!(%peer, ?duration, had_error = error.is_some(), "desktop server connection ended");
            PostConnectionAction::Continue
        }
    }

    struct DuplicationDisplay {
        output: OutputInfo,
        requests: Arc<PendingMirrorRequestStore>,
        /// Set from `size()` for the duration of one connection and read by
        /// `updates()`; separate from `mirror_geometry` (which carries the
        /// resolved content rectangle once capture is actually running).
        locked_stream_size: Option<MirrorSize>,
        mirror_geometry: Arc<MirrorGeometryCell>,
        secure_desktop: Arc<SecureDesktopCell>,
    }

    #[async_trait::async_trait]
    impl RdpServerDisplay for DuplicationDisplay {
        async fn size(&mut self) -> DesktopSize {
            // IronRDP calls this once per connection, before authentication,
            // to build the acceptor (vendor/ironrdp-server/src/server.rs:865-872).
            // The logical desktop size it reports here can never change for
            // the lifetime of the connection, so a scaled primary-mirror
            // session's stream size must already be decided now, not later in
            // `updates()`.
            self.locked_stream_size = self
                .requests
                .lock_pending_request_for_active_connection()
                .and_then(|config| {
                    MirrorSize::new(
                        u32::from(config.stream_width),
                        u32::from(config.stream_height),
                    )
                    .ok()
                });
            match self.locked_stream_size {
                Some(target) => DesktopSize {
                    width: target.width(),
                    height: target.height(),
                },
                None => DesktopSize {
                    width: self.output.width,
                    height: self.output.height,
                },
            }
        }

        async fn updates(&mut self) -> anyhow::Result<Box<dyn RdpServerDisplayUpdates>> {
            // `client_accepted` validates credentials at server.rs:1398-1422,
            // then `client_loop` (1538-1548) unconditionally invokes this
            // `updates()` hook (1274-1289): the first universal
            // post-authentication display callback. The value consumed here
            // is exactly what `size()` already locked in and reported to the
            // RDP acceptor before authentication, so the two can't disagree.
            let mirror_target = match self.requests.consume_on_authenticated_session_start() {
                ConsumeResult::Consumed(config) => {
                    info!(
                        stream_width = config.stream_width,
                        stream_height = config.stream_height,
                        "authenticated client consumed prepared primary-mirror request"
                    );
                    self.locked_stream_size
                }
                ConsumeResult::NoPendingRequest => {
                    info!("authenticated client starting an ordinary native-size Desktop session");
                    None
                }
                ConsumeResult::NoActiveConnection => {
                    warn!(
                        "authenticated client reached display setup without an active reservation"
                    );
                    None
                }
            };

            info!("client session started, starting desktop capture");
            // Small buffer: when the client is slow, the capture thread blocks
            // and DXGI accumulates dirty regions for us instead of us queueing frames.
            let (tx, rx) = mpsc::channel(4);
            capture::spawn(
                self.output.clone(),
                tx,
                std::time::Instant::now(),
                mirror_target,
                Arc::clone(&self.mirror_geometry),
                Arc::clone(&self.secure_desktop),
            );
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

    /// What a successfully started listener generation needs to answer
    /// `pairing_info()`/`rotate()` without re-touching the filesystem.
    struct Ready {
        credentials: Arc<CredentialStore>,
        cert_fingerprint: String,
        port: u16,
    }

    pub struct DesktopServerService {
        state_dir: PathBuf,
        status: RwLock<DesktopServerStatus>,
        ready: RwLock<Option<Ready>>,
        rotate: Notify,
        enabled: AtomicBool,
        requests: Arc<PendingMirrorRequestStore>,
        /// Daemon-lifetime, not per-listener-generation (unlike
        /// `mirror_geometry`, which is tied to one connection's resolved
        /// content rectangle): a secure-desktop interruption is a live fact
        /// about the current capture attempt, not connection-specific state
        /// that needs resetting on every credential rotation.
        secure_desktop: Arc<SecureDesktopCell>,
    }

    impl DesktopServerService {
        /// Cheap and synchronous: no port bind, no DXGI, no filesystem I/O --
        /// matches `DisplayService`/`GeometryService`'s `detect()` so that
        /// constructing `AppState` (which every test does, by the same
        /// constructor `main.rs` uses) never touches a real OS resource.
        /// Call [`Self::enable`] to actually start serving.
        pub fn new(state_dir: PathBuf) -> Arc<Self> {
            Arc::new(Self {
                state_dir,
                status: RwLock::new(DesktopServerStatus::unsupported("not started")),
                ready: RwLock::new(None),
                rotate: Notify::new(),
                enabled: AtomicBool::new(false),
                requests: Arc::new(PendingMirrorRequestStore::new(Arc::new(SystemClock))),
                secure_desktop: Arc::new(SecureDesktopCell::new()),
            })
        }

        /// Starts the real background listener. Idempotent: a second call is
        /// a no-op. Only `main.rs` calls this; tests that want to exercise
        /// the real listener call it explicitly and should pick a unique
        /// `GNOMAD_DESKTOP_BIND` (e.g. a port briefly reserved from the OS and
        /// then released) to avoid colliding with a real `gnomadd.exe` or
        /// other tests.
        ///
        /// Runs on its own OS thread with its own single-threaded Tokio
        /// runtime via `block_on`, not `tokio::spawn` on gnomadd's main
        /// (multi-threaded) runtime: IronRDP's `RdpServerDisplayUpdates`
        /// trait object isn't `Send`, which `tokio::spawn` requires but
        /// `block_on` does not -- the same reason the original spike ran its
        /// own dedicated runtime rather than spawning on a shared one.
        pub fn enable(self: &Arc<Self>) {
            if self.enabled.swap(true, Ordering::SeqCst) {
                return;
            }
            let background = Arc::clone(self);
            let dir = self.state_dir.join("desktop-server");
            std::thread::Builder::new()
                .name("desktop-server".to_owned())
                .spawn(move || {
                    // Physical-pixel coordinates for both DXGI and SendInput.
                    capture::make_process_dpi_aware();
                    let runtime = match tokio::runtime::Builder::new_current_thread()
                        .enable_all()
                        .build()
                    {
                        Ok(runtime) => runtime,
                        Err(error) => {
                            tracing::error!(%error, "desktop server runtime failed to start");
                            return;
                        }
                    };
                    runtime.block_on(background.run_forever(dir));
                })
                .expect("spawning desktop-server thread");
        }

        pub async fn status(&self) -> DesktopServerStatus {
            self.status.read().await.clone()
        }

        /// Whether the secure desktop (UAC consent prompt, Win+L lock
        /// screen) is currently blocking capture on the active connection,
        /// if any. `false` whenever there's no active capture attempt.
        pub async fn secure_desktop_active(&self) -> bool {
            self.secure_desktop.get()
        }

        pub async fn pairing_info(&self) -> Option<DesktopServerPairingInfo> {
            let ready = self.ready.read().await;
            let ready = ready.as_ref()?;
            let creds = ready.credentials.current();
            Some(DesktopServerPairingInfo {
                port: ready.port,
                username: creds.username,
                password: creds.password,
                cert_fingerprint: ready.cert_fingerprint.clone(),
            })
        }

        /// Rotates to fresh credentials and restarts the listener with them.
        /// Called on every successful re-pair. `RdpServer::set_credentials`
        /// only applies before `run()`, not to an already-running server, so
        /// rotation works by restarting the listener generation rather than
        /// mutating a live one -- acceptable since only one phone pairs at a
        /// time and re-pairing is rare.
        pub async fn rotate(&self) -> Option<DesktopServerPairingInfo> {
            let (port, cert_fingerprint, credentials) = {
                let guard = self.ready.read().await;
                let ready = guard.as_ref()?;
                (
                    ready.port,
                    ready.cert_fingerprint.clone(),
                    Arc::clone(&ready.credentials),
                )
            };
            // The read lock above is released before this disk write. Clear
            // synchronously before credentials change so the old listener
            // cannot consume a mirror request prepared for the old pairing.
            self.requests.clear_for_credential_rotation();
            let creds = credentials.rotate().ok()?;
            self.rotate.notify_one();
            Some(DesktopServerPairingInfo {
                port,
                username: creds.username,
                password: creds.password,
                cert_fingerprint,
            })
        }

        pub async fn prepare_primary_mirror(
            &self,
            stream_width: u16,
            stream_height: u16,
        ) -> Result<DesktopSessionReady, DesktopSessionError> {
            // Only a listener that is actually ready may create a reservation.
            if self.status.read().await.status != "supported" {
                return Err(DesktopSessionError::CaptureUnavailable);
            }
            // This probe returns the live primary output's real dimensions; it
            // never substitutes a production default.
            let source = capture::primary_output().map_err(|error| {
                tracing::warn!(%error, "desktop capture unavailable for primary mirror session");
                DesktopSessionError::CaptureUnavailable
            })?;
            let prepared = self
                .requests
                .prepare(SessionMirrorConfig::new(
                    source.width,
                    source.height,
                    stream_width,
                    stream_height,
                ))
                .map_err(|error| match error {
                    super::session_request::PrepareError::ActiveConnection => {
                        DesktopSessionError::ActiveConnection
                    }
                    super::session_request::PrepareError::PendingRequest => {
                        DesktopSessionError::PendingRequest
                    }
                })?;
            let config = prepared.config();
            Ok(DesktopSessionReady {
                source_width: config.source_width,
                source_height: config.source_height,
                stream_width: config.stream_width,
                stream_height: config.stream_height,
                // Fractional RFC 3339 preserves the exact 30-second deadline;
                // rounding to whole seconds could falsely advertise extra time.
                expires_at: rfc3339_utc(prepared.expires_at()),
            })
        }

        async fn run_forever(self: Arc<Self>, dir: PathBuf) {
            loop {
                match self.run_one_generation(&dir).await {
                    Ok(()) => info!("desktop server credentials rotated; restarting listener"),
                    Err(error) => {
                        warn!(%error, "desktop server unavailable");
                        self.requests.clear();
                        self.secure_desktop.set(false);
                        *self.status.write().await =
                            DesktopServerStatus::unsupported(error.to_string());
                        *self.ready.write().await = None;
                        tokio::time::sleep(Duration::from_secs(5)).await;
                    }
                }
            }
        }

        async fn run_one_generation(&self, dir: &Path) -> anyhow::Result<()> {
            // Credentials rotate and listener failures always start a fresh
            // generation; no pending request may cross that boundary.
            self.requests.clear();
            self.secure_desktop.set(false);
            let credentials = Arc::new(
                CredentialStore::load_or_generate(dir.join("credentials.json"))
                    .context("loading desktop-server credentials")?,
            );
            let tls =
                tls::load_or_generate(dir).context("loading desktop-server TLS certificate")?;

            let bind: SocketAddr = std::env::var("GNOMAD_DESKTOP_BIND")
                .unwrap_or_else(|_| DEFAULT_BIND.to_owned())
                .parse()
                .context("GNOMAD_DESKTOP_BIND")?;

            let output = capture::primary_output().context("finding the primary monitor")?;
            let output_for_touch = output.clone();
            let creds_snapshot = credentials.current();
            let server_creds = Credentials {
                username: creds_snapshot.username,
                password: creds_snapshot.password,
                domain: None,
            };

            let mirror_geometry = Arc::new(MirrorGeometryCell::new());
            let mut server = RdpServer::builder()
                .with_addr(bind)
                .with_hybrid(tls.acceptor, tls.pub_key)
                .with_input_handler(SendInputHandler::new(
                    output.clone(),
                    Arc::clone(&mirror_geometry),
                ))
                .with_display_handler(DuplicationDisplay {
                    output,
                    requests: Arc::clone(&self.requests),
                    locked_stream_size: None,
                    mirror_geometry: Arc::clone(&mirror_geometry),
                    secure_desktop: Arc::clone(&self.secure_desktop),
                })
                .with_connection_handler(Some(Box::new(SingleSessionGuard {
                    requests: Arc::clone(&self.requests),
                    mirror_geometry: Arc::clone(&mirror_geometry),
                    secure_desktop: Arc::clone(&self.secure_desktop),
                })))
                .build();
            server.set_credentials(Some(server_creds));
            server.add_dvc_factory(Arc::new(RdpeiFactory(Injector::spawn(
                output_for_touch,
                mirror_geometry,
            ))));

            *self.ready.write().await = Some(Ready {
                credentials: Arc::clone(&credentials),
                cert_fingerprint: tls.fingerprint,
                port: bind.port(),
            });
            *self.status.write().await = DesktopServerStatus {
                status: "supported",
                reason: None,
            };
            info!(%bind, "desktop server listening");

            tokio::select! {
                res = server.run() => res.context("desktop server stopped"),
                () = self.rotate.notified() => Ok(()),
            }
        }
    }
}
