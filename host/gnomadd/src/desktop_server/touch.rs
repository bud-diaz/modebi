//! RDPEI contacts -> Windows synthetic touch (`InjectTouchInput`).
//!
//! Windows' touch injection is strict: every injection after a contact goes
//! down must list *all* contacts still down, a pointer id may appear only once
//! per injection, and DOWN on an id that is already down is an error. RDPEI
//! frames only carry the contacts that changed, so [`TouchState`] keeps the
//! full set and expands each frame into a complete injection.

use super::rdpei::{
    Contact, CONTACT_FLAG_CANCELED, CONTACT_FLAG_DOWN, CONTACT_FLAG_INCONTACT, CONTACT_FLAG_UP,
    CONTACT_FLAG_UPDATE,
};

/// Simultaneous contacts injected; also the `InitializeTouchInjection` limit.
pub const MAX_CONTACTS: usize = 10;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Down,
    Move,
    Up,
    Cancel,
}

/// One pointer in one injection, in session pixel coordinates.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Injection {
    pub pointer_id: u32,
    pub x: i32,
    pub y: i32,
    pub phase: Phase,
}

#[derive(Clone, Copy, Debug)]
struct Slot {
    rdpei_id: u8,
    x: i32,
    y: i32,
}

#[derive(Default)]
pub struct TouchState {
    slots: [Option<Slot>; MAX_CONTACTS],
}

impl TouchState {
    pub fn has_active(&self) -> bool {
        self.slots.iter().any(Option::is_some)
    }

    fn find(&self, rdpei_id: u8) -> Option<usize> {
        self.slots
            .iter()
            .position(|s| s.is_some_and(|s| s.rdpei_id == rdpei_id))
    }

    /// Expands one RDPEI frame into a complete injection.
    pub fn apply(&mut self, contacts: &[Contact]) -> Vec<Injection> {
        let mut out = Vec::new();
        let mut seen = [false; MAX_CONTACTS];
        // Lifted slots are freed only after the frame, so a contact that goes
        // down in the same frame can't reuse (and duplicate) the pointer id.
        let mut lifted = Vec::new();

        for c in contacts {
            let existing = self.find(c.id);
            let (slot, phase) = if c.flags & CONTACT_FLAG_DOWN != 0 {
                match existing {
                    // A repeated DOWN for a contact already down is just a move.
                    Some(i) => (i, Phase::Move),
                    None => {
                        match (0..MAX_CONTACTS).find(|&i| self.slots[i].is_none() && !seen[i]) {
                            Some(i) => (i, Phase::Down),
                            None => continue, // more fingers than MAX_CONTACTS: ignore the extra
                        }
                    }
                }
            } else if c.flags & CONTACT_FLAG_UP != 0 {
                let Some(i) = existing else { continue };
                let phase = if c.flags & CONTACT_FLAG_CANCELED != 0 {
                    Phase::Cancel
                } else {
                    Phase::Up
                };
                (i, phase)
            } else if c.flags & CONTACT_FLAG_UPDATE != 0 {
                let Some(i) = existing else { continue }; // hover with no contact: nothing to inject
                if c.flags & CONTACT_FLAG_INCONTACT != 0 {
                    (i, Phase::Move)
                } else if c.flags & CONTACT_FLAG_CANCELED != 0 {
                    (i, Phase::Cancel)
                } else {
                    (i, Phase::Up) // still in range but no longer touching
                }
            } else {
                continue;
            };
            if seen[slot] {
                continue;
            }
            seen[slot] = true;

            let (x, y) = match phase {
                // Lift where the finger last was; RDPEI UP positions may be stale.
                Phase::Up | Phase::Cancel => {
                    let s = self.slots[slot].expect("existing slot");
                    lifted.push(slot);
                    (s.x, s.y)
                }
                Phase::Down | Phase::Move => {
                    self.slots[slot] = Some(Slot {
                        rdpei_id: c.id,
                        x: c.x,
                        y: c.y,
                    });
                    (c.x, c.y)
                }
            };
            out.push(Injection {
                pointer_id: slot as u32,
                x,
                y,
                phase,
            });
        }

        for (i, s) in self.slots.iter().enumerate() {
            if let (Some(s), false) = (s, seen[i]) {
                out.push(Injection {
                    pointer_id: i as u32,
                    x: s.x,
                    y: s.y,
                    phase: Phase::Move,
                });
            }
        }
        for i in lifted {
            self.slots[i] = None;
        }
        out
    }

    /// Re-sends every active contact in place, so a finger held still isn't timed out.
    pub fn refresh(&self) -> Vec<Injection> {
        self.slots
            .iter()
            .enumerate()
            .filter_map(|(i, s)| {
                s.map(|s| Injection {
                    pointer_id: i as u32,
                    x: s.x,
                    y: s.y,
                    phase: Phase::Move,
                })
            })
            .collect()
    }

    pub fn cancel_all(&mut self) -> Vec<Injection> {
        let out = self
            .slots
            .iter()
            .enumerate()
            .filter_map(|(i, s)| {
                s.map(|s| Injection {
                    pointer_id: i as u32,
                    x: s.x,
                    y: s.y,
                    phase: Phase::Cancel,
                })
            })
            .collect();
        self.slots = Default::default();
        out
    }
}

#[cfg(windows)]
pub use win::Injector;

#[cfg(windows)]
mod win {
    use std::sync::mpsc;
    use std::sync::Arc;
    use std::time::Duration;

    use tracing::{debug, info, warn};
    use windows::Win32::Foundation::{POINT, RECT};
    use windows::Win32::UI::Input::Pointer::{
        InitializeTouchInjection, InjectTouchInput, POINTER_FLAGS, POINTER_FLAG_CANCELED,
        POINTER_FLAG_DOWN, POINTER_FLAG_INCONTACT, POINTER_FLAG_INRANGE, POINTER_FLAG_UP,
        POINTER_FLAG_UPDATE, POINTER_INFO, POINTER_TOUCH_INFO, TOUCH_FEEDBACK_DEFAULT,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        PT_TOUCH, TOUCH_FLAG_NONE, TOUCH_MASK_CONTACTAREA, TOUCH_MASK_ORIENTATION,
        TOUCH_MASK_PRESSURE,
    };

    use super::{Injection, Phase, TouchState, MAX_CONTACTS};
    use crate::desktop_server::capture::OutputInfo;
    use crate::desktop_server::mirror_geometry::{MirrorGeometry, MirrorGeometryCell};
    use crate::desktop_server::rdpei::{Contact, TouchSink};

    /// With a finger held still, re-inject it this often.
    const REFRESH: Duration = Duration::from_millis(100);

    enum Msg {
        Frame(Vec<Contact>),
        Reset,
    }

    /// Owns the injection thread; `InitializeTouchInjection` and every
    /// `InjectTouchInput` happen on that one thread.
    pub struct Injector {
        tx: mpsc::Sender<Msg>,
    }

    impl Injector {
        pub fn spawn(output: OutputInfo, mirror_geometry: Arc<MirrorGeometryCell>) -> Arc<Self> {
            let (tx, rx) = mpsc::channel();
            std::thread::Builder::new()
                .name("touch-inject".to_owned())
                .spawn(move || run(output, rx, mirror_geometry))
                .expect("spawning touch injection thread");
            Arc::new(Self { tx })
        }
    }

    impl TouchSink for Injector {
        fn frame(&self, contacts: Vec<Contact>) {
            let _ = self.tx.send(Msg::Frame(contacts));
        }

        fn reset(&self) {
            let _ = self.tx.send(Msg::Reset);
        }
    }

    fn run(output: OutputInfo, rx: mpsc::Receiver<Msg>, mirror_geometry: Arc<MirrorGeometryCell>) {
        // SAFETY: plain Win32 call.
        match unsafe { InitializeTouchInjection(MAX_CONTACTS as u32, TOUCH_FEEDBACK_DEFAULT) } {
            Ok(()) => info!(max = MAX_CONTACTS, "touch injection initialised"),
            Err(e) => {
                warn!(%e, "InitializeTouchInjection failed; touch input disabled");
                return;
            }
        }
        let mut state = TouchState::default();
        loop {
            let injections = match rx.recv_timeout(REFRESH) {
                Ok(Msg::Frame(contacts)) => state.apply(&contacts),
                Ok(Msg::Reset) => state.cancel_all(),
                Err(mpsc::RecvTimeoutError::Timeout) if state.has_active() => state.refresh(),
                Err(mpsc::RecvTimeoutError::Timeout) => continue,
                Err(mpsc::RecvTimeoutError::Disconnected) => break,
            };
            if !injections.is_empty() {
                inject(&output, &injections, &mut state, &mirror_geometry);
            }
        }
    }

    fn inject(
        output: &OutputInfo,
        injections: &[Injection],
        state: &mut TouchState,
        mirror_geometry: &MirrorGeometryCell,
    ) {
        let geometry = mirror_geometry.get();
        let infos: Vec<POINTER_TOUCH_INFO> = injections
            .iter()
            .filter_map(|i| to_win(output, i, geometry))
            .collect();
        if infos.is_empty() {
            return;
        }
        // SAFETY: a valid slice of initialised structs.
        let result = unsafe { InjectTouchInput(&infos) };
        if result.is_ok() {
            debug!(?injections, "touch injected");
        }
        if let Err(e) = result {
            // Typically UIPI (elevated window / secure desktop) or a state mismatch
            // with Windows. Drop our contacts so the next DOWN starts clean.
            warn!(%e, ?injections, "InjectTouchInput failed; resetting contacts");
            let cancels = state.cancel_all();
            if !cancels.is_empty() {
                let infos: Vec<_> = cancels
                    .iter()
                    .filter_map(|i| to_win(output, i, geometry))
                    .collect();
                // SAFETY: as above. Best effort; Windows may already have dropped them.
                let _ = unsafe { InjectTouchInput(&infos) };
            }
        }
    }

    /// `None` means "do nothing": a tap or move landing on a letterbox bar
    /// must not be injected at all. Lift/cancel never return `None` -- they
    /// clamp into the content rectangle instead -- so Windows always gets a
    /// coordinate to release a contact at and never keeps a phantom touch
    /// down.
    fn to_win(
        output: &OutputInfo,
        i: &Injection,
        geometry: Option<MirrorGeometry>,
    ) -> Option<POINTER_TOUCH_INFO> {
        // RDPEI coordinates are in the negotiated RDP stream space, which can
        // be the portrait mirror target rather than the native output size.
        // Map them before applying any native-output clamp: e.g. a 1560px
        // stream on a 1440px display must not have its bottom segment folded
        // onto the native bottom edge first.
        let stream_x = i.x.clamp(0, i32::from(u16::MAX)) as u16;
        let stream_y = i.y.clamp(0, i32::from(u16::MAX)) as u16;
        let (native_x, native_y) = match geometry {
            Some(g) => match i.phase {
                Phase::Up | Phase::Cancel => g.map_input_clamped(stream_x, stream_y),
                Phase::Down | Phase::Move => g.map_input(stream_x, stream_y)?,
            },
            None => (
                stream_x.min(output.width.saturating_sub(1)),
                stream_y.min(output.height.saturating_sub(1)),
            ),
        };
        let x = output.left + i32::from(native_x);
        let y = output.top + i32::from(native_y);
        let flags: POINTER_FLAGS = match i.phase {
            Phase::Down => POINTER_FLAG_DOWN | POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT,
            Phase::Move => POINTER_FLAG_UPDATE | POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT,
            Phase::Up => POINTER_FLAG_UP,
            Phase::Cancel => POINTER_FLAG_UP | POINTER_FLAG_CANCELED,
        };
        Some(POINTER_TOUCH_INFO {
            pointerInfo: POINTER_INFO {
                pointerType: PT_TOUCH,
                pointerId: i.pointer_id,
                pointerFlags: flags,
                ptPixelLocation: POINT { x, y },
                ..Default::default()
            },
            touchFlags: TOUCH_FLAG_NONE,
            touchMask: TOUCH_MASK_CONTACTAREA | TOUCH_MASK_ORIENTATION | TOUCH_MASK_PRESSURE,
            rcContact: RECT {
                left: x - 2,
                top: y - 2,
                right: x + 2,
                bottom: y + 2,
            },
            orientation: 90,
            pressure: 512,
            ..Default::default()
        })
    }
}

#[cfg(test)]
mod tests {
    use super::super::rdpei::CONTACT_FLAG_INRANGE;
    use super::*;

    const DOWN: u32 = CONTACT_FLAG_DOWN | CONTACT_FLAG_INRANGE | CONTACT_FLAG_INCONTACT;
    const MOVE: u32 = CONTACT_FLAG_UPDATE | CONTACT_FLAG_INRANGE | CONTACT_FLAG_INCONTACT;
    const UP: u32 = CONTACT_FLAG_UP;

    fn c(id: u8, x: i32, y: i32, flags: u32) -> Contact {
        Contact { id, x, y, flags }
    }

    fn inj(pointer_id: u32, x: i32, y: i32, phase: Phase) -> Injection {
        Injection {
            pointer_id,
            x,
            y,
            phase,
        }
    }

    #[test]
    fn one_finger_drag() {
        let mut s = TouchState::default();
        assert_eq!(
            s.apply(&[c(5, 10, 10, DOWN)]),
            [inj(0, 10, 10, Phase::Down)]
        );
        assert_eq!(
            s.apply(&[c(5, 10, 40, MOVE)]),
            [inj(0, 10, 40, Phase::Move)]
        );
        assert_eq!(s.refresh(), [inj(0, 10, 40, Phase::Move)]);
        // Lifts at the last known position even if UP carries another.
        assert_eq!(s.apply(&[c(5, 0, 0, UP)]), [inj(0, 10, 40, Phase::Up)]);
        assert!(!s.has_active());
        assert!(s.refresh().is_empty());
    }

    #[test]
    fn frames_with_one_changed_finger_still_list_every_active_contact() {
        let mut s = TouchState::default();
        s.apply(&[c(1, 100, 100, DOWN), c(2, 200, 200, DOWN)]);
        assert_eq!(
            s.apply(&[c(2, 210, 220, MOVE)]),
            [inj(1, 210, 220, Phase::Move), inj(0, 100, 100, Phase::Move)]
        );
    }

    #[test]
    fn up_and_new_down_in_one_frame_never_share_a_pointer_id() {
        let mut s = TouchState::default();
        s.apply(&[c(1, 1, 1, DOWN)]);
        let out = s.apply(&[c(1, 1, 1, UP), c(2, 5, 5, DOWN)]);
        assert_eq!(out, [inj(0, 1, 1, Phase::Up), inj(1, 5, 5, Phase::Down)]);
        // Slot 0 is free again afterwards.
        assert_eq!(
            s.apply(&[c(3, 7, 7, DOWN)]),
            [inj(0, 7, 7, Phase::Down), inj(1, 5, 5, Phase::Move)]
        );
    }

    #[test]
    fn repeated_down_is_a_move_and_unknown_up_or_update_is_ignored() {
        let mut s = TouchState::default();
        s.apply(&[c(1, 1, 1, DOWN)]);
        assert_eq!(s.apply(&[c(1, 2, 2, DOWN)]), [inj(0, 2, 2, Phase::Move)]);
        assert_eq!(
            s.apply(&[c(9, 2, 2, UP), c(8, 3, 3, MOVE)]),
            [inj(0, 2, 2, Phase::Move)]
        );
    }

    #[test]
    fn cancel_and_reset() {
        let mut s = TouchState::default();
        s.apply(&[c(1, 1, 1, DOWN), c(2, 2, 2, DOWN)]);
        assert_eq!(
            s.apply(&[c(1, 1, 1, CONTACT_FLAG_UP | CONTACT_FLAG_CANCELED)]),
            [inj(0, 1, 1, Phase::Cancel), inj(1, 2, 2, Phase::Move)]
        );
        assert_eq!(s.cancel_all(), [inj(1, 2, 2, Phase::Cancel)]);
        assert!(!s.has_active());
    }

    #[test]
    fn extra_fingers_beyond_the_limit_are_dropped() {
        let mut s = TouchState::default();
        let downs: Vec<_> = (0..12).map(|i| c(i, i32::from(i), 0, DOWN)).collect();
        let out = s.apply(&downs);
        assert_eq!(out.len(), MAX_CONTACTS);
        assert!(out.iter().all(|i| i.phase == Phase::Down));
    }
}
