//! Fastpath input PDU builders. Key mapping (browser key -> PC/AT scancode)
//! lives in the UI layer (TypeScript); this module only wraps already-
//! resolved primitives into wire PDUs. No touch/RDPEI, audio, or clipboard
//! in v1 -- out of scope per docs/GNOMADesktop.md step 5.

use ironrdp_pdu::input::fast_path::{FastPathInputEvent, KeyboardFlags};
use ironrdp_pdu::input::mouse::PointerFlags;
use ironrdp_pdu::input::MousePdu;

#[derive(Debug, Clone, Copy, Default)]
pub struct MouseButtons {
    pub left: bool,
    pub right: bool,
    pub middle: bool,
}

/// Absolute mouse move/button event at `(x, y)`.
pub fn mouse_event(x: u16, y: u16, buttons: MouseButtons, down_mask: MouseButtons) -> FastPathInputEvent {
    let mut flags = PointerFlags::MOVE;
    if down_mask.left {
        flags |= PointerFlags::LEFT_BUTTON;
        if buttons.left {
            flags |= PointerFlags::DOWN;
        }
    }
    if down_mask.right {
        flags |= PointerFlags::RIGHT_BUTTON;
        if buttons.right {
            flags |= PointerFlags::DOWN;
        }
    }
    if down_mask.middle {
        flags |= PointerFlags::MIDDLE_BUTTON_OR_WHEEL;
        if buttons.middle {
            flags |= PointerFlags::DOWN;
        }
    }

    FastPathInputEvent::MouseEvent(MousePdu {
        flags,
        number_of_wheel_rotation_units: 0,
        x_position: x,
        y_position: y,
    })
}

/// Vertical mouse wheel event; `rotation` is signed per [MS-RDPBCGR] 2.2.8.1.1.3.1.1.3.
pub fn mouse_wheel_event(x: u16, y: u16, rotation: i16) -> FastPathInputEvent {
    let mut flags = PointerFlags::VERTICAL_WHEEL;
    if rotation < 0 {
        flags |= PointerFlags::WHEEL_NEGATIVE;
    }
    FastPathInputEvent::MouseEvent(MousePdu {
        flags,
        number_of_wheel_rotation_units: rotation,
        x_position: x,
        y_position: y,
    })
}

/// A single scancode key event. `extended` corresponds to the E0 prefix
/// (e.g. right Ctrl/Alt, arrow keys, Insert/Delete/Home/End/PageUp/PageDown).
pub fn key_event(scancode: u8, extended: bool, pressed: bool) -> FastPathInputEvent {
    let mut flags = KeyboardFlags::empty();
    if extended {
        flags |= KeyboardFlags::EXTENDED;
    }
    if !pressed {
        flags |= KeyboardFlags::RELEASE;
    }
    FastPathInputEvent::KeyboardEvent(flags, scancode)
}

#[cfg(test)]
mod tests {
    use ironrdp_pdu::ironrdp_core::encode_vec;

    use super::*;

    #[test]
    fn mouse_event_sets_left_button_and_down_flags() {
        let event = mouse_event(
            10,
            20,
            MouseButtons { left: true, right: false, middle: false },
            MouseButtons { left: true, right: false, middle: false },
        );
        let FastPathInputEvent::MouseEvent(pdu) = event else {
            panic!("expected MouseEvent");
        };
        assert!(pdu.flags.contains(PointerFlags::LEFT_BUTTON));
        assert!(pdu.flags.contains(PointerFlags::DOWN));
        assert_eq!(pdu.x_position, 10);
        assert_eq!(pdu.y_position, 20);
    }

    #[test]
    fn mouse_event_without_down_mask_has_no_button_flags() {
        let event = mouse_event(0, 0, MouseButtons::default(), MouseButtons::default());
        let FastPathInputEvent::MouseEvent(pdu) = event else {
            panic!("expected MouseEvent");
        };
        assert!(!pdu.flags.contains(PointerFlags::LEFT_BUTTON));
        assert!(!pdu.flags.contains(PointerFlags::DOWN));
        assert!(pdu.flags.contains(PointerFlags::MOVE));
    }

    #[test]
    fn key_event_release_sets_release_flag() {
        let event = key_event(0x1E, false, false);
        let FastPathInputEvent::KeyboardEvent(flags, code) = event else {
            panic!("expected KeyboardEvent");
        };
        assert!(flags.contains(KeyboardFlags::RELEASE));
        assert_eq!(code, 0x1E);
    }

    #[test]
    fn events_encode_without_error() {
        let event = mouse_wheel_event(5, 5, -120);
        encode_vec(&event).expect("encode wheel event");
        let event = key_event(0x48, true, true);
        encode_vec(&event).expect("encode extended key event");
    }
}
