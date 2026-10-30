/// Host desktop session control.
///
/// Always `Unsupported` in this release: GNOME Remote Desktop mirrors the
/// host user's own live GNOME login (see `docs/host-compatibility-matrix.md`)
/// rather than serving a separate remote-only session, so "terminating the
/// session" would mean logging the host out of their own desktop from a
/// phone tap -- not safe for an MVP host-control API. See
/// Task 4.4 in the Phase 4 implementation plan for the scope decision this
/// encodes. There is deliberately no
/// `disconnect` counterpart here: disconnecting the phone while preserving
/// the host session needs no host cooperation at all -- the iOS client
/// just closes its own RDP connection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SessionControlSupport {
    Unsupported(String),
}

impl SessionControlSupport {
    pub fn detect() -> Self {
        Self::Unsupported(
            "Terminating the session would end the host user's own live desktop login; \
             not supported."
                .to_string(),
        )
    }

    pub fn status(&self) -> &'static str {
        match self {
            Self::Unsupported(_) => "unsupported",
        }
    }

    pub fn reason(&self) -> &str {
        match self {
            Self::Unsupported(reason) => reason,
        }
    }
}
