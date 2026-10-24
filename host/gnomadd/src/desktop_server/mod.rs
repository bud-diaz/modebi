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

#[cfg_attr(not(windows), allow(dead_code))]
pub mod rdpei;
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

        pub async fn pairing_info(&self) -> Option<DesktopServerPairingInfo> {
            None
        }

        pub async fn rotate(&self) -> Option<DesktopServerPairingInfo> {
            None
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
    use super::rdpei::{RdpeiChannel, TouchSink};
    use super::touch::Injector;
    use super::{tls, DesktopServerPairingInfo, DesktopServerStatus};

    const DEFAULT_BIND: &str = "0.0.0.0:3390";

    /// One RDPEI channel per connection, all feeding the single injection thread.
    struct RdpeiFactory(Arc<Injector>);

    impl DvcChannelFactory for RdpeiFactory {
        fn build(&self) -> Box<dyn ironrdp_dvc::DvcProcessor> {
            Box::new(RdpeiChannel::new(Arc::clone(&self.0) as Arc<dyn TouchSink>))
        }
    }

    /// Rejects a second concurrent connection; the spike had no such guard at
    /// all, since it was only ever tested with one phone.
    struct SingleSessionGuard {
        busy: Arc<AtomicBool>,
    }

    impl ConnectionHandler for SingleSessionGuard {
        fn on_accept(&mut self, peer: SocketAddr) -> bool {
            if self.busy.swap(true, Ordering::SeqCst) {
                warn!(%peer, "rejecting a second desktop-server connection; one phone at a time");
                false
            } else {
                info!(%peer, "desktop server accepted a connection");
                true
            }
        }

        fn on_disconnected(
            &mut self,
            peer: SocketAddr,
            duration: Duration,
            error: Option<&anyhow::Error>,
        ) -> PostConnectionAction {
            self.busy.store(false, Ordering::SeqCst);
            info!(%peer, ?duration, had_error = error.is_some(), "desktop server connection ended");
            PostConnectionAction::Continue
        }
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
            capture::spawn(self.output.clone(), tx, std::time::Instant::now());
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
            // The read lock above is released before this disk write, and
            // before the restarting listener (woken by notify_one below)
            // tries to re-read the same credentials file.
            let creds = credentials.rotate().ok()?;
            self.rotate.notify_one();
            Some(DesktopServerPairingInfo {
                port,
                username: creds.username,
                password: creds.password,
                cert_fingerprint,
            })
        }

        async fn run_forever(self: Arc<Self>, dir: PathBuf) {
            loop {
                match self.run_one_generation(&dir).await {
                    Ok(()) => info!("desktop server credentials rotated; restarting listener"),
                    Err(error) => {
                        warn!(%error, "desktop server unavailable");
                        *self.status.write().await =
                            DesktopServerStatus::unsupported(error.to_string());
                        *self.ready.write().await = None;
                        tokio::time::sleep(Duration::from_secs(5)).await;
                    }
                }
            }
        }

        async fn run_one_generation(&self, dir: &Path) -> anyhow::Result<()> {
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

            let busy = Arc::new(AtomicBool::new(false));
            let mut server = RdpServer::builder()
                .with_addr(bind)
                .with_hybrid(tls.acceptor, tls.pub_key)
                .with_input_handler(SendInputHandler::new(output.clone()))
                .with_display_handler(DuplicationDisplay { output })
                .with_connection_handler(Some(Box::new(SingleSessionGuard { busy })))
                .build();
            server.set_credentials(Some(server_creds));
            server.add_dvc_factory(Arc::new(RdpeiFactory(Injector::spawn(output_for_touch))));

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
