//! Live secure-desktop (UAC consent prompt, Win+L lock screen) status.
//!
//! DXGI Desktop Duplication fails with `E_ACCESSDENIED` while the secure
//! desktop owns the display -- a normal, expected condition, not a capture
//! bug. The capture thread (writer, one per listener generation) already
//! detects this on every retry; this cell is how that live fact reaches
//! anything that wants to report it (the `/v1/capabilities` handler, a
//! reader, on every poll). No platform dependency of its own, matching
//! `mirror_geometry`'s precedent of keeping shared state testable on every
//! host platform even though only Windows ever writes to it.
use std::sync::atomic::{AtomicBool, Ordering};

#[derive(Default)]
pub struct SecureDesktopCell(AtomicBool);

impl SecureDesktopCell {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn set(&self, active: bool) {
        self.0.store(active, Ordering::SeqCst);
    }

    pub fn get(&self) -> bool {
        self.0.load(Ordering::SeqCst)
    }
}

#[cfg(test)]
mod tests {
    use super::SecureDesktopCell;

    #[test]
    fn defaults_to_inactive_and_round_trips_through_set() {
        let cell = SecureDesktopCell::new();
        assert!(!cell.get());

        cell.set(true);
        assert!(cell.get());

        cell.set(false);
        assert!(!cell.get());
    }
}
