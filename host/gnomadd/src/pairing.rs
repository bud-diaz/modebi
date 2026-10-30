use anyhow::{anyhow, Context, Result};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use rand::{rngs::OsRng, Rng, RngCore};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs, io,
    path::{Path, PathBuf},
    sync::Arc,
    time::{Duration, SystemTime},
};
use tokio::{
    io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt},
    sync::{Mutex, RwLock},
};

const MAX_CONTROL_REQUEST: usize = 256;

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
            anyhow!("GNOMAD_PUBLIC_URL is required when binding to an unspecified address")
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

/// The local control channel: a 0600 Unix socket on Linux, a current-user-only
/// named pipe on Windows. Either way only this user can ask for a pairing code.
#[cfg(unix)]
pub type ControlListener = tokio::net::UnixListener;

#[cfg(unix)]
pub async fn bind_control_socket(path: &Path) -> io::Result<ControlListener> {
    use tokio::net::{UnixListener, UnixStream};

    let parent = path.parent().ok_or_else(|| {
        io::Error::new(io::ErrorKind::InvalidInput, "control socket has no parent")
    })?;
    fs::create_dir_all(parent)?;

    if path.exists() {
        if UnixStream::connect(path).await.is_ok() {
            return Err(io::Error::new(
                io::ErrorKind::AddrInUse,
                format!(
                    "gnomadd control socket is already active at {}",
                    path.display()
                ),
            ));
        }
        fs::remove_file(path)?;
    }

    let listener = UnixListener::bind(path)?;
    crate::platform::set_private_file(path)?;
    Ok(listener)
}

#[cfg(unix)]
pub async fn serve_control(
    listener: ControlListener,
    pairing: Arc<PairingManager>,
) -> io::Result<()> {
    loop {
        let (mut stream, _) = listener.accept().await?;
        let pairing = Arc::clone(&pairing);
        tokio::spawn(async move {
            if let Err(error) = handle_control_connection(&mut stream, pairing).await {
                tracing::warn!(%error, "gnomadd control request failed");
            }
        });
    }
}

#[cfg(windows)]
pub use self::pipe::{bind_control_socket, serve_control, ControlListener};

#[cfg(windows)]
mod pipe {
    use super::{handle_control_connection, PairingManager};
    use std::{ffi::OsString, io, path::Path, sync::Arc, time::Duration};
    use tokio::{
        io::AsyncReadExt,
        net::windows::named_pipe::{NamedPipeServer, ServerOptions},
    };

    /// ERROR_ACCESS_DENIED: what `first_pipe_instance` reports when the pipe already exists.
    const ERROR_ACCESS_DENIED: i32 = 5;

    pub struct ControlListener {
        name: OsString,
        /// The instance waiting for the next client. A fresh one is created
        /// before a connected instance is handed off, so the name never lapses.
        next: NamedPipeServer,
    }

    pub async fn bind_control_socket(path: &Path) -> io::Result<ControlListener> {
        let name = path.as_os_str().to_owned();
        let next = create_instance(&name, true).map_err(|error| {
            if error.raw_os_error() == Some(ERROR_ACCESS_DENIED) {
                io::Error::new(
                    io::ErrorKind::AddrInUse,
                    format!(
                        "GNOMAD is already running for this user (control pipe {} is in use)",
                        path.display()
                    ),
                )
            } else {
                error
            }
        })?;
        Ok(ControlListener { name, next })
    }

    pub async fn serve_control(
        mut listener: ControlListener,
        pairing: Arc<PairingManager>,
    ) -> io::Result<()> {
        loop {
            listener.next.connect().await?;
            let replacement = create_instance(&listener.name, false)?;
            let mut pipe = std::mem::replace(&mut listener.next, replacement);
            let pairing = Arc::clone(&pairing);
            tokio::spawn(async move {
                if let Err(error) = handle_control_connection(&mut pipe, pairing).await {
                    tracing::warn!(%error, "gnomadd control request failed");
                }
                // Hold our end open until the client has read the response
                // and closed, so it is never discarded with the instance.
                let mut byte = [0u8; 1];
                let _ = tokio::time::timeout(Duration::from_secs(5), pipe.read(&mut byte)).await;
            });
        }
    }

    fn create_instance(name: &OsString, first: bool) -> io::Result<NamedPipeServer> {
        let descriptor = security::CurrentUserOnly::new()?;
        let mut attributes = descriptor.attributes();
        // SAFETY: `attributes` points at a security descriptor that `descriptor`
        // keeps alive for the duration of this call, which is all CreateNamedPipe needs.
        unsafe {
            ServerOptions::new()
                .first_pipe_instance(first)
                .reject_remote_clients(true)
                .create_with_security_attributes_raw(
                    name,
                    std::ptr::addr_of_mut!(attributes).cast(),
                )
        }
    }

    mod security {
        use std::{io, ptr};
        use windows_sys::Win32::{
            Foundation::{CloseHandle, LocalFree, HANDLE},
            Security::{
                Authorization::{
                    ConvertSidToStringSidW, ConvertStringSecurityDescriptorToSecurityDescriptorW,
                    SDDL_REVISION_1,
                },
                GetTokenInformation, TokenUser, PSECURITY_DESCRIPTOR, SECURITY_ATTRIBUTES,
                TOKEN_QUERY, TOKEN_USER,
            },
            System::Threading::{GetCurrentProcess, OpenProcessToken},
        };

        /// A security descriptor whose DACL grants full access to the current
        /// user's SID and nobody else (no Everyone/anonymous read, unlike the
        /// default named-pipe DACL). Protected, so nothing is inherited.
        pub struct CurrentUserOnly(PSECURITY_DESCRIPTOR);

        impl CurrentUserOnly {
            pub fn new() -> io::Result<Self> {
                let sddl = format!("D:P(A;;GA;;;{})", current_user_sid()?);
                let wide: Vec<u16> = sddl.encode_utf16().chain([0]).collect();
                let mut descriptor: PSECURITY_DESCRIPTOR = ptr::null_mut();
                // SAFETY: `wide` is NUL-terminated; the out-pointer is valid.
                let ok = unsafe {
                    ConvertStringSecurityDescriptorToSecurityDescriptorW(
                        wide.as_ptr(),
                        SDDL_REVISION_1,
                        &mut descriptor,
                        ptr::null_mut(),
                    )
                };
                if ok == 0 {
                    return Err(io::Error::last_os_error());
                }
                Ok(Self(descriptor))
            }

            pub fn attributes(&self) -> SECURITY_ATTRIBUTES {
                SECURITY_ATTRIBUTES {
                    nLength: std::mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
                    lpSecurityDescriptor: self.0,
                    bInheritHandle: 0,
                }
            }
        }

        impl Drop for CurrentUserOnly {
            fn drop(&mut self) {
                // SAFETY: allocated by ConvertStringSecurityDescriptorToSecurityDescriptorW.
                unsafe { LocalFree(self.0) };
            }
        }

        fn current_user_sid() -> io::Result<String> {
            // SAFETY: standard token query; every handle and buffer is released below.
            unsafe {
                let mut token: HANDLE = ptr::null_mut();
                if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) == 0 {
                    return Err(io::Error::last_os_error());
                }
                let result = (|| {
                    let mut needed = 0u32;
                    GetTokenInformation(token, TokenUser, ptr::null_mut(), 0, &mut needed);
                    // u64 storage keeps the TOKEN_USER (pointer-aligned) correctly aligned.
                    let mut buffer = vec![0u64; (needed as usize).div_ceil(8)];
                    if GetTokenInformation(
                        token,
                        TokenUser,
                        buffer.as_mut_ptr().cast(),
                        needed,
                        &mut needed,
                    ) == 0
                    {
                        return Err(io::Error::last_os_error());
                    }
                    let user = &*(buffer.as_ptr() as *const TOKEN_USER);
                    let mut text = ptr::null_mut();
                    if ConvertSidToStringSidW(user.User.Sid, &mut text) == 0 {
                        return Err(io::Error::last_os_error());
                    }
                    let len = (0..).take_while(|&i| *text.add(i) != 0).count();
                    let sid = String::from_utf16_lossy(std::slice::from_raw_parts(text, len));
                    LocalFree(text.cast());
                    Ok(sid)
                })();
                CloseHandle(token);
                result
            }
        }

        #[cfg(test)]
        pub fn current_user_sid_for_tests() -> io::Result<String> {
            current_user_sid()
        }
    }

    #[cfg(test)]
    mod tests {
        use super::{create_instance, security};
        use std::{ffi::OsString, os::windows::io::AsRawHandle, ptr};
        use windows_sys::Win32::{
            Foundation::LocalFree,
            Security::{
                Authorization::{
                    ConvertSecurityDescriptorToStringSecurityDescriptorW,
                    ConvertStringSecurityDescriptorToSecurityDescriptorW, GetSecurityInfo,
                    SDDL_REVISION_1, SE_KERNEL_OBJECT,
                },
                DACL_SECURITY_INFORMATION, PSECURITY_DESCRIPTOR,
            },
        };

        /// Windows shortens well-known SIDs (for example the built-in
        /// Administrator SID) to SDDL aliases such as `LA`. Round-trip the
        /// expected descriptor through the same Windows conversion so this
        /// assertion checks the effective identity, not its printed spelling.
        fn canonicalize_sddl(sddl: &str) -> String {
            let wide: Vec<u16> = sddl.encode_utf16().chain([0]).collect();
            // SAFETY: `wide` is NUL-terminated and both output pointers are valid.
            unsafe {
                let mut descriptor: PSECURITY_DESCRIPTOR = ptr::null_mut();
                let ok = ConvertStringSecurityDescriptorToSecurityDescriptorW(
                    wide.as_ptr(),
                    SDDL_REVISION_1,
                    &mut descriptor,
                    ptr::null_mut(),
                );
                assert_ne!(
                    ok, 0,
                    "ConvertStringSecurityDescriptorToSecurityDescriptorW"
                );

                let mut text = ptr::null_mut();
                let ok = ConvertSecurityDescriptorToStringSecurityDescriptorW(
                    descriptor,
                    SDDL_REVISION_1,
                    DACL_SECURITY_INFORMATION,
                    &mut text,
                    ptr::null_mut(),
                );
                assert_ne!(
                    ok, 0,
                    "ConvertSecurityDescriptorToStringSecurityDescriptorW"
                );
                let len = (0..).take_while(|&i| *text.add(i) != 0).count();
                let canonical = String::from_utf16_lossy(std::slice::from_raw_parts(text, len));
                LocalFree(text.cast());
                LocalFree(descriptor);
                canonical
            }
        }

        /// The pipe's real DACL, read back from the kernel object, admits only
        /// the current user: no Everyone (WD) or Anonymous (AN) read access,
        /// which the default named-pipe DACL would grant.
        #[tokio::test]
        async fn control_pipe_dacl_admits_only_the_current_user() {
            let name = OsString::from(format!(r"\\.\pipe\gnomad-dacl-test-{}", std::process::id()));
            let pipe = create_instance(&name, true).expect("create pipe");
            let sid = security::current_user_sid_for_tests().expect("user SID");

            // SAFETY: the handle is live for the call; outputs are freed below.
            let sddl = unsafe {
                let mut descriptor: PSECURITY_DESCRIPTOR = ptr::null_mut();
                let status = GetSecurityInfo(
                    pipe.as_raw_handle(),
                    SE_KERNEL_OBJECT,
                    DACL_SECURITY_INFORMATION,
                    ptr::null_mut(),
                    ptr::null_mut(),
                    ptr::null_mut(),
                    ptr::null_mut(),
                    &mut descriptor,
                );
                assert_eq!(status, 0, "GetSecurityInfo");
                let mut text = ptr::null_mut();
                let ok = ConvertSecurityDescriptorToStringSecurityDescriptorW(
                    descriptor,
                    SDDL_REVISION_1,
                    DACL_SECURITY_INFORMATION,
                    &mut text,
                    ptr::null_mut(),
                );
                assert_ne!(
                    ok, 0,
                    "ConvertSecurityDescriptorToStringSecurityDescriptorW"
                );
                let len = (0..).take_while(|&i| *text.add(i) != 0).count();
                let sddl = String::from_utf16_lossy(std::slice::from_raw_parts(text, len));
                LocalFree(text.cast());
                LocalFree(descriptor);
                sddl
            };

            assert!(sddl.starts_with("D:P"), "DACL must be protected: {sddl}");
            // CreateNamedPipe maps GENERIC_ALL to FILE_ALL_ACCESS before the
            // kernel stores the ACE; Windows also prints well-known SIDs as
            // aliases. Compare against the same canonical representation.
            let expected = canonicalize_sddl(&format!("D:P(A;;FA;;;{sid})"));
            assert_eq!(
                sddl, expected,
                "pipe DACL must grant access only to the current user"
            );
            let aces = sddl.matches("(A;").count();
            assert_eq!(aces, 1, "exactly one allow ACE expected: {sddl}");
            assert!(!sddl.contains(";WD)") && !sddl.contains(";AN)"), "{sddl}");
        }
    }
}

/// Reads one request (up to a newline, EOF, or the size limit), answers it
/// with one JSON line, and shuts down the write side where the transport can.
/// Named pipes can't half-close, so the newline is what ends a request there.
async fn handle_control_connection<S>(
    stream: &mut S,
    pairing: Arc<PairingManager>,
) -> io::Result<()>
where
    S: AsyncRead + AsyncWrite + Unpin,
{
    let mut request = Vec::new();
    let mut chunk = [0u8; 64];
    while request.len() <= MAX_CONTROL_REQUEST && !request.contains(&b'\n') {
        let read = stream.read(&mut chunk).await?;
        if read == 0 {
            break;
        }
        request.extend_from_slice(&chunk[..read]);
    }

    // Drain and discard anything the client still has queued (an oversized
    // request, or trailing bytes after the newline) before responding and
    // closing below. Closing while data is still unread in the socket's
    // receive buffer makes the kernel send an abortive reset instead of a
    // clean close, which would surface to the client as a spurious error
    // on the read side even though the response was fully delivered.
    let mut discard = [0u8; 1024];
    loop {
        match tokio::time::timeout(Duration::from_secs(1), stream.read(&mut discard)).await {
            Ok(Ok(0)) | Ok(Err(_)) | Err(_) => break,
            Ok(Ok(_)) => continue,
        }
    }

    let response = if request.len() > MAX_CONTROL_REQUEST {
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

    let mut body = serde_json::to_vec(&response).map_err(io::Error::other)?;
    body.push(b'\n');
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
    let record = TokenRecord {
        version: 1,
        token_hash: URL_SAFE_NO_PAD.encode(token_hash),
    };
    let mut body = serde_json::to_vec(&record)?;
    body.push(b'\n');
    crate::platform::secure_write(path, &body).with_context(|| format!("write {}", path.display()))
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
