use serde::Serialize;

const UNSUPPORTED_REASON: &str =
    "Phone display mode is only available with GNOME Remote Desktop on Linux.";

#[derive(Debug)]
pub enum DisplayError {
    Unsupported(String),
    ActiveClient,
    Backend(String),
}

impl std::fmt::Display for DisplayError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Unsupported(reason) => formatter.write_str(reason),
            Self::ActiveClient => formatter.write_str("an RDP client is connected"),
            Self::Backend(reason) => formatter.write_str(reason),
        }
    }
}

impl std::error::Error for DisplayError {}

#[derive(Debug, Clone, Serialize, PartialEq, Eq)]
pub struct DisplayStatus {
    pub status: &'static str,
    pub mode: &'static str,
    pub reason: Option<String>,
}

pub struct DisplayService;

impl DisplayService {
    pub fn detect() -> Self {
        Self
    }

    pub fn pending_recovery(&self) -> bool {
        false
    }

    pub async fn status(&self) -> DisplayStatus {
        DisplayStatus {
            status: "unsupported",
            mode: "mirror",
            reason: Some(UNSUPPORTED_REASON.to_string()),
        }
    }

    pub async fn enable_phone_mode(&self) -> Result<DisplayStatus, DisplayError> {
        Err(DisplayError::Unsupported(UNSUPPORTED_REASON.to_string()))
    }

    pub async fn restore(&self) -> Result<DisplayStatus, DisplayError> {
        Err(DisplayError::Unsupported(UNSUPPORTED_REASON.to_string()))
    }

    pub async fn recover(&self) -> Result<(), DisplayError> {
        Ok(())
    }
}
