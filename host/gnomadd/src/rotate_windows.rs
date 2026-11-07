//! Windows never rotates a monitor for Not-Desk; see
//! docs/2026-10-24-windows-not-desk-primary-mirror-plan.md (non-goals).
use std::sync::Arc;

const UNSUPPORTED_REASON: &str = "Rotating the primary monitor is only available on Linux.";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RotateSupport {
    Unsupported(String),
}
impl RotateSupport {
    pub fn status(&self) -> &'static str {
        "unsupported"
    }
}

#[derive(Debug)]
pub enum RotateError {
    Unsupported(String),
}
impl std::fmt::Display for RotateError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for RotateError {}
impl RotateError {
    pub fn http_parts(&self) -> (u16, &'static str, &'static str) {
        (
            503,
            "rotate_unsupported",
            "Rotating the primary monitor is unavailable on this host session.",
        )
    }
}

pub struct RotateService;

impl RotateService {
    pub fn detect() -> Self {
        Self
    }
    pub async fn support(&self) -> RotateSupport {
        RotateSupport::Unsupported(UNSUPPORTED_REASON.into())
    }
    pub fn is_active(&self) -> bool {
        false
    }
    pub async fn rotate(self: &Arc<Self>) -> Result<(), RotateError> {
        Err(RotateError::Unsupported(UNSUPPORTED_REASON.into()))
    }
    pub async fn restore(&self) -> Result<(), RotateError> {
        Ok(())
    }
    pub async fn recover(self: &Arc<Self>) -> Result<(), RotateError> {
        Ok(())
    }
}
