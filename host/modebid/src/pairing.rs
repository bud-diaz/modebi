use anyhow::{anyhow, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use rand::{rngs::OsRng, Rng, RngCore};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, OpenOptions},
    io::{self, Write},
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    sync::Arc,
    time::{Duration, SystemTime},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{UnixListener, UnixStream},
    sync::{Mutex, RwLock},
};

const CODE_ALPHABET: &[u8] = b"23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
const CODE_LENGTH: usize = 10;
const CODE_TTL: Duration = Duration::from_secs(5 * 60);

pub trait Clock: Send + Sync {
    fn now(&self) -> SystemTime;
}

#[derive(Debug)]
pub struct SystemClock;

impl Clock for SystemClock {
    fn now(&self) -> SystemTime {
        SystemTime::now()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IssuedPairingCode {
    pub code: String,
    pub host_url: String,
    pub expires_in_seconds: u64,
}

struct PendingCode {
    hash: [u8; 32],
    expires_at: SystemTime,
}

pub struct PairingManager {
    pending: Mutex<Option<PendingCode>>,
    active_token_hash: RwLock<Option<[u8; 32]>>,
    token_path: PathBuf,
    public_url: Option<String>,
    clock: Arc<dyn Clock>,
}

impl PairingManager {
    pub fn new(
        token_path: PathBuf,
        public_url: Option<String>,
        clock: Arc<dyn Clock>,
    ) -> Result<Self> {
        let active_token_hash = load_token_hash(&token_path)?;
        Ok(Self {
            pending: Mutex::new(None),
            active_token_hash: RwLock::new(active_token_hash),
            token_path,
            public_url,
            clock,
        })
    }

    pub async fn issue_code(&self) -> Result<IssuedPairingCode> {
        let host_url = self.public_url.clone().ok_or_else(|| {
            anyhow!("MODEBID_PUBLIC_URL is required when binding to an unspecified address")
        })?;
        let normalized = random_code();
        let display_code = format!("{}-{}", &normalized[..5], &normalized[5..]);
        let expires_at = self
            .clock
            .now()
            .checked_add(CODE_TTL)
            .ok_or_else(|| anyhow!("pairing-code expiration overflowed system time"))?;

        *self.pending.lock().await = Some(PendingCode {
            hash: hash_secret(normalized.as_bytes()),
            expires_at,
        });

        Ok(IssuedPairingCode {
            code: display_code,
            host_url,
            expires_in_seconds: CODE_TTL.as_secs(),
        })
    }

    pub async fn exchange_code(&self, supplied_code: &str) -> Result<String, PairingExchangeError> {
        let normalized = normalize_code(supplied_code).ok_or(PairingExchangeError::Invalid)?;
        let supplied_hash = hash_secret(normalized.as_bytes());

        let mut pending = self.pending.lock().await;
        let Some(current) = pending.as_ref() else {
            return Err(PairingExchangeError::Invalid);
        };
        if self.clock.now() >= current.expires_at {
            *pending = None;
            return Err(PairingExchangeError::Expired);
        }
        if !constant_time_eq(&supplied_hash, &current.hash) {
            return Err(PairingExchangeError::Invalid);
        }
        *pending = None;

        let token = random_token();
        let token_hash = hash_secret(token.as_bytes());
        persist_token_hash(&self.token_path, token_hash).map_err(PairingExchangeError::Storage)?;
        *self.active_token_hash.write().await = Some(token_hash);
        Ok(token)
    }

    pub async fn verify_token(&self, token: &str) -> bool {
        let supplied_hash = hash_secret(token.as_bytes());
        self.active_token_hash
            .read()
            .await
            .as_ref()
            .is_some_and(|expected| constant_time_eq(&supplied_hash, expected))
    }
}

#[derive(Debug)]
pub enum PairingExchangeError {
    Invalid,
    Expired,
    Storage(anyhow::Error),
}

#[derive(Debug, Serialize)]
#[serde(tag = "status", rename_all = "snake_case")]
enum ControlResponse {
    Ok {
        code: String,
        host_url: String,
        expires_in_seconds: u64,
    },
    Error {
        error: &'static str,
        message: String,
    },
}

pub async fn bind_control_socket(path: &Path) -> io::Result<UnixListener> {
    let parent = path.parent().ok_or_else(|| {
        io::Error::new(io::ErrorKind::InvalidInput, "control socket has no parent")
    })?;
    fs::create_dir_all(parent)?;

    if path.exists() {
        if UnixStream::connect(path).await.is_ok() {
            return Err(io::Error::new(
                io::ErrorKind::AddrInUse,
                format!(
                    "modebid control socket is already active at {}",
                    path.display()
                ),
            ));
        }
        fs::remove_file(path)?;
    }

    let listener = UnixListener::bind(path)?;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
    Ok(listener)
}

pub async fn serve_control(listener: UnixListener, pairing: Arc<PairingManager>) -> io::Result<()> {
    loop {
        let (stream, _) = listener.accept().await?;
        let pairing = Arc::clone(&pairing);
        tokio::spawn(async move {
            if let Err(error) = handle_control_connection(stream, pairing).await {
                tracing::warn!(%error, "modebid control request failed");
            }
        });
    }
}

async fn handle_control_connection(
    mut stream: UnixStream,
    pairing: Arc<PairingManager>,
) -> io::Result<()> {
    let mut request = Vec::new();
    {
        let mut limited = (&mut stream).take(257);
        limited.read_to_end(&mut request).await?;
    }

    let response = if request.len() > 256 {
        ControlResponse::Error {
            error: "request_too_large",
            message: "The local control request was too large.".to_string(),
        }
    } else if String::from_utf8_lossy(&request).trim() != "CREATE_PAIRING_CODE" {
        ControlResponse::Error {
            error: "unknown_command",
            message: "The local control command was not recognized.".to_string(),
        }
    } else {
        match pairing.issue_code().await {
            Ok(issued) => ControlResponse::Ok {
                code: issued.code,
                host_url: issued.host_url,
                expires_in_seconds: issued.expires_in_seconds,
            },
            Err(error) => ControlResponse::Error {
                error: "pairing_unavailable",
                message: error.to_string(),
            },
        }
    };

    let body = serde_json::to_vec(&response).map_err(io::Error::other)?;
    stream.write_all(&body).await?;
    stream.shutdown().await
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct TokenRecord {
    version: u8,
    token_hash: String,
}

fn load_token_hash(path: &Path) -> Result<Option<[u8; 32]>> {
    let body = match fs::read(path) {
        Ok(body) => body,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error).with_context(|| format!("read {}", path.display())),
    };
    let record: TokenRecord =
        serde_json::from_slice(&body).with_context(|| format!("parse {}", path.display()))?;
    if record.version != 1 {
        return Err(anyhow!(
            "unsupported token-store version {}",
            record.version
        ));
    }
    let decoded = URL_SAFE_NO_PAD
        .decode(record.token_hash)
        .context("decode stored token hash")?;
    let token_hash: [u8; 32] = decoded
        .try_into()
        .map_err(|_| anyhow!("stored token hash has the wrong length"))?;
    Ok(Some(token_hash))
}

fn persist_token_hash(path: &Path, token_hash: [u8; 32]) -> Result<()> {
    let parent = path
        .parent()
        .ok_or_else(|| anyhow!("token path has no parent"))?;
    fs::create_dir_all(parent).with_context(|| format!("create {}", parent.display()))?;

    let temp_path = path.with_extension(format!(
        "tmp-{}-{}",
        std::process::id(),
        rand::random::<u64>()
    ));
    let result = (|| -> Result<()> {
        let mut file = OpenOptions::new()
            .create_new(true)
            .write(true)
            .open(&temp_path)
            .with_context(|| format!("create {}", temp_path.display()))?;
        file.set_permissions(fs::Permissions::from_mode(0o600))?;
        let record = TokenRecord {
            version: 1,
            token_hash: URL_SAFE_NO_PAD.encode(token_hash),
        };
        serde_json::to_writer(&mut file, &record)?;
        file.write_all(b"\n")?;
        file.sync_all()?;
        fs::rename(&temp_path, path).with_context(|| format!("replace {}", path.display()))?;
        fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp_path);
    }
    result
}

fn random_code() -> String {
    let mut rng = OsRng;
    (0..CODE_LENGTH)
        .map(|_| CODE_ALPHABET[rng.gen_range(0..CODE_ALPHABET.len())] as char)
        .collect()
}

fn random_token() -> String {
    let mut bytes = [0u8; 32];
    OsRng.fill_bytes(&mut bytes);
    URL_SAFE_NO_PAD.encode(bytes)
}

fn normalize_code(code: &str) -> Option<String> {
    let normalized: String = code
        .chars()
        .filter(|character| *character != '-' && !character.is_ascii_whitespace())
        .map(|character| character.to_ascii_uppercase())
        .collect();
    if normalized.len() == CODE_LENGTH
        && normalized
            .bytes()
            .all(|character| CODE_ALPHABET.contains(&character))
    {
        Some(normalized)
    } else {
        None
    }
}

fn hash_secret(secret: &[u8]) -> [u8; 32] {
    Sha256::digest(secret).into()
}

fn constant_time_eq(left: &[u8], right: &[u8]) -> bool {
    if left.len() != right.len() {
        return false;
    }
    let mut diff = 0u8;
    for (left, right) in left.iter().zip(right.iter()) {
        diff |= left ^ right;
    }
    diff == 0
}
