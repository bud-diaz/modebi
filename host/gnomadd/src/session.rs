/// Host desktop session control.
///
/// Always `Unsupported` in this release: GNOME Remote Desktop mirrors the
/// host user's own live GNOME login (see `docs/host-compatibility-matrix.md`)
/// rather than serving a separate remote-only session, so "terminating the
/// session" would mean logging the host out of their own desktop from a
/// phone tap -- not safe for an MVP host-control API. See
/// `docs/2026-10-15_113809-modebi-phase-4-implementation-plan.md`'s Task
/// 4.4 for the scope decision this encodes. There is deliberately no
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
