use axum::extract::ws::{Message, WebSocket};
use futures_util::{SinkExt, StreamExt};
use portable_pty::{native_pty_system, CommandBuilder, PtySize};
use serde::Serialize;
use std::{
    fmt, io,
    path::PathBuf,
    sync::Arc,
    time::{Duration, Instant},
};

#[cfg(unix)]
use std::env;
use tokio::sync::{mpsc, Mutex};
use uuid::Uuid;

const PENDING_TTL: Duration = Duration::from_secs(30);

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TerminalSupport {
    Supported,
    Unsupported(String),
}

impl TerminalSupport {
    pub fn status(&self) -> &'static str {
        match self {
            Self::Supported => "supported",
            Self::Unsupported(_) => "unsupported",
        }
    }
}

#[derive(Clone)]
struct TerminalConfig {
    shell: PathBuf,
    home: PathBuf,
}

struct SessionSlot {
    id: Uuid,
    created_at: Instant,
    attached: bool,
}

pub struct TerminalManager {
    slot: Mutex<Option<SessionSlot>>,
    config: Option<TerminalConfig>,
    support: TerminalSupport,
}

impl TerminalManager {
    pub fn new(home: PathBuf) -> Self {
        let shell = detect_shell();
        match shell {
            Some(shell) => Self {
                slot: Mutex::new(None),
                config: Some(TerminalConfig { shell, home }),
                support: TerminalSupport::Supported,
            },
            None => Self {
                slot: Mutex::new(None),
                config: None,
                support: TerminalSupport::Unsupported(shell_unavailable_reason().to_string()),
            },
        }
    }

    pub fn support(&self) -> TerminalSupport {
        self.support.clone()
    }

    pub async fn create(&self, acknowledged: bool) -> Result<TerminalSession, TerminalError> {
        if !acknowledged {
            return Err(TerminalError::WarningRequired);
        }
        if let TerminalSupport::Unsupported(reason) = &self.support {
            return Err(TerminalError::Unsupported(reason.clone()));
        }

        let mut slot = self.slot.lock().await;
        if slot
            .as_ref()
            .is_some_and(|session| !session.attached && session.created_at.elapsed() >= PENDING_TTL)
        {
            *slot = None;
        }
        if slot.is_some() {
            return Err(TerminalError::Busy);
        }
        let id = Uuid::new_v4();
        *slot = Some(SessionSlot {
            id,
            created_at: Instant::now(),
            attached: false,
        });
        Ok(TerminalSession {
            id,
            stream_path: format!("/v1/terminal/sessions/{id}/stream"),
        })
    }

    pub async fn attach(&self, id: Uuid) -> Result<(), TerminalError> {
        let mut slot = self.slot.lock().await;
        let Some(session) = slot.as_mut() else {
            return Err(TerminalError::NotFound);
        };
        if session.id != id {
            return Err(TerminalError::NotFound);
        }
        if session.attached {
            return Err(TerminalError::AlreadyAttached);
        }
        if session.created_at.elapsed() >= PENDING_TTL {
            *slot = None;
            return Err(TerminalError::NotFound);
        }
        session.attached = true;
        Ok(())
    }

    pub async fn release(&self, id: Uuid) {
        let mut slot = self.slot.lock().await;
        if slot.as_ref().is_some_and(|session| session.id == id) {
            *slot = None;
        }
    }

    pub async fn run(self: Arc<Self>, socket: WebSocket, id: Uuid) {
        let result = match self.config.clone() {
            Some(config) => run_pty(socket, config).await,
            None => Err(anyhow::anyhow!("terminal shell became unavailable")),
        };
        if let Err(error) = result {
            tracing::warn!(%error, session_id = %id, "terminal session ended with an error");
        }
        self.release(id).await;
    }
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TerminalSession {
    pub id: Uuid,
    pub stream_path: String,
}

#[derive(Debug)]
pub enum TerminalError {
    WarningRequired,
    Unsupported(String),
    Busy,
    NotFound,
    AlreadyAttached,
}

impl fmt::Display for TerminalError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::WarningRequired => write!(formatter, "host-control acknowledgement is required"),
            Self::Unsupported(reason) => write!(formatter, "terminal is unsupported: {reason}"),
            Self::Busy => write!(formatter, "a terminal session already exists"),
            Self::NotFound => write!(formatter, "terminal session was not found"),
            Self::AlreadyAttached => write!(formatter, "terminal session is already attached"),
        }
    }
}

impl std::error::Error for TerminalError {}

async fn run_pty(socket: WebSocket, config: TerminalConfig) -> anyhow::Result<()> {
    let pair = native_pty_system().openpty(PtySize {
        rows: 24,
        cols: 80,
        pixel_width: 0,
        pixel_height: 0,
    })?;
    let mut command = CommandBuilder::new(config.shell);
    command.cwd(config.home);
    let mut child = pair.slave.spawn_command(command)?;
    drop(pair.slave);

    let mut reader = pair.master.try_clone_reader()?;
    let mut writer = pair.master.take_writer()?;
    let (output_tx, mut output_rx) = mpsc::channel::<Vec<u8>>(16);
    let (input_tx, mut input_rx) = mpsc::channel::<Vec<u8>>(16);

    let reader_task = tokio::task::spawn_blocking(move || {
        let mut buffer = [0u8; 4096];
        loop {
            match reader.read(&mut buffer) {
                Ok(0) => break,
                Ok(count) => {
                    if output_tx.blocking_send(buffer[..count].to_vec()).is_err() {
                        break;
                    }
                }
                Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
                Err(_) => break,
            }
        }
    });
    let writer_task = tokio::task::spawn_blocking(move || {
        while let Some(bytes) = input_rx.blocking_recv() {
            if writer.write_all(&bytes).is_err() || writer.flush().is_err() {
                break;
            }
        }
    });

    let (mut sender, mut receiver) = socket.split();
    loop {
        tokio::select! {
            output = output_rx.recv() => match output {
                Some(bytes) => sender.send(Message::Binary(bytes)).await?,
                None => break,
            },
            incoming = receiver.next() => match incoming {
                Some(Ok(Message::Binary(bytes))) => {
                    if input_tx.send(bytes).await.is_err() { break; }
                }
                Some(Ok(Message::Text(text))) => {
                    if input_tx.send(text.as_bytes().to_vec()).await.is_err() { break; }
                }
                Some(Ok(Message::Ping(bytes))) => sender.send(Message::Pong(bytes)).await?,
                Some(Ok(Message::Pong(_))) => {}
                Some(Ok(Message::Close(_))) | Some(Err(_)) | None => break,
            }
        }
    }

    drop(input_tx);
    let _ = child.kill();
    let _ = child.wait();
    let _ = writer_task.await;
    reader_task.abort();
    Ok(())
}

#[cfg(unix)]
fn detect_shell() -> Option<PathBuf> {
    env::var_os("SHELL")
        .map(PathBuf::from)
        .filter(|path| crate::platform::is_executable(path))
        .or_else(|| {
            let fallback = PathBuf::from("/bin/sh");
            crate::platform::is_executable(&fallback).then_some(fallback)
        })
}

#[cfg(windows)]
fn detect_shell() -> Option<PathBuf> {
    crate::platform::find_executable("pwsh")
        .or_else(|| crate::platform::find_executable("powershell"))
}

#[cfg(unix)]
fn shell_unavailable_reason() -> &'static str {
    "Neither SHELL nor /bin/sh is executable"
}

#[cfg(windows)]
fn shell_unavailable_reason() -> &'static str {
    "Neither pwsh.exe nor powershell.exe was found in PATH"
}
