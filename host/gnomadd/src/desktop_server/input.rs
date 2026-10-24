//! IronRDP input events -> Win32 `SendInput`.
//!
//! `SendInput` is refused (UIPI) for elevated windows and the secure desktop,
//! so input to UAC prompts and the lock screen is expected to do nothing.

use std::sync::Arc;

use ironrdp_pdu::input::fast_path::SynchronizeFlags;
use ironrdp_server::{KeyboardEvent, MouseEvent, RdpServerInputHandler};
use tracing::{debug, warn};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    GetKeyState, SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT,
    KEYBD_EVENT_FLAGS, KEYEVENTF_EXTENDEDKEY, KEYEVENTF_KEYUP, KEYEVENTF_SCANCODE,
    KEYEVENTF_UNICODE, MOUSEEVENTF_ABSOLUTE, MOUSEEVENTF_HWHEEL, MOUSEEVENTF_LEFTDOWN,
    MOUSEEVENTF_LEFTUP, MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_MIDDLEUP, MOUSEEVENTF_MOVE,
    MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_VIRTUALDESK, MOUSEEVENTF_WHEEL,
    MOUSEEVENTF_XDOWN, MOUSEEVENTF_XUP, MOUSEINPUT, MOUSE_EVENT_FLAGS, VIRTUAL_KEY, VK_CAPITAL,
    VK_NUMLOCK, VK_SCROLL,
};
use windows::Win32::UI::WindowsAndMessaging::{
    GetSystemMetrics, SM_CXVIRTUALSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN,
};

use super::capture::OutputInfo;
use super::mirror_geometry::MirrorGeometryCell;

const XBUTTON1: i32 = 1;
const XBUTTON2: i32 = 2;

pub struct SendInputHandler {
    output: OutputInfo,
    mirror_geometry: Arc<MirrorGeometryCell>,
}

impl SendInputHandler {
    pub fn new(output: OutputInfo, mirror_geometry: Arc<MirrorGeometryCell>) -> Self {
        Self {
            output,
            mirror_geometry,
        }
    }

    /// RDP session pixel (x, y) -> native primary-monitor pixel. When a
    /// primary-mirror session is active, this is the shared geometry's
    /// content-rectangle mapping (`None` for a letterbox bar); otherwise it's
    /// the direct 1:1 mapping an ordinary native-size Desktop session has
    /// always used.
    fn map_session_pixel(&self, x: u16, y: u16) -> Option<(u16, u16)> {
        match self.mirror_geometry.get() {
            Some(geometry) => geometry.map_input(x, y),
            None => Some((
                x.min(self.output.width.saturating_sub(1)),
                y.min(self.output.height.saturating_sub(1)),
            )),
        }
    }

    /// Native primary-monitor pixel -> SendInput absolute coordinates, which
    /// span the whole virtual desktop as 0..=65535 when
    /// MOUSEEVENTF_VIRTUALDESK is set. Returns `None` for a letterbox bar
    /// coordinate: callers must no-op rather than clamp to an edge, which
    /// would cause accidental clicks.
    fn normalise(&self, x: u16, y: u16) -> Option<(i32, i32)> {
        let (x, y) = self.map_session_pixel(x, y)?;
        // SAFETY: GetSystemMetrics has no preconditions.
        let (vx, vy, vw, vh) = unsafe {
            (
                GetSystemMetrics(SM_XVIRTUALSCREEN),
                GetSystemMetrics(SM_YVIRTUALSCREEN),
                GetSystemMetrics(SM_CXVIRTUALSCREEN).max(2),
                GetSystemMetrics(SM_CYVIRTUALSCREEN).max(2),
            )
        };
        let px = i64::from(self.output.left) + i64::from(x);
        let py = i64::from(self.output.top) + i64::from(y);
        let nx = (px - i64::from(vx)) * 65535 / i64::from(vw - 1);
        let ny = (py - i64::from(vy)) * 65535 / i64::from(vh - 1);
        Some((nx as i32, ny as i32))
    }
}

fn mouse(dx: i32, dy: i32, data: i32, flags: MOUSE_EVENT_FLAGS) -> INPUT {
    INPUT {
        r#type: INPUT_MOUSE,
        Anonymous: INPUT_0 {
            mi: MOUSEINPUT {
                dx,
                dy,
                mouseData: data as u32,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

fn key(vk: VIRTUAL_KEY, scan: u16, flags: KEYBD_EVENT_FLAGS) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: vk,
                wScan: scan,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

fn send(inputs: &[INPUT]) {
    // SAFETY: inputs is a valid slice of initialised INPUT structs.
    let sent = unsafe { SendInput(inputs, size_of::<INPUT>() as i32) };
    if sent as usize != inputs.len() {
        // Typically UIPI: the foreground window is elevated or the secure desktop is active.
        warn!(sent, wanted = inputs.len(), "SendInput blocked");
    }
}

impl RdpServerInputHandler for SendInputHandler {
    fn keyboard(&mut self, event: KeyboardEvent) {
        debug!(?event, "keyboard");
        match event {
            KeyboardEvent::Pressed { code, extended }
            | KeyboardEvent::Released { code, extended } => {
                let mut flags = KEYEVENTF_SCANCODE;
                if extended {
                    flags |= KEYEVENTF_EXTENDEDKEY;
                }
                if matches!(event, KeyboardEvent::Released { .. }) {
                    flags |= KEYEVENTF_KEYUP;
                }
                send(&[key(VIRTUAL_KEY(0), u16::from(code), flags)]);
            }
            KeyboardEvent::UnicodePressed(ch) => {
                send(&[key(VIRTUAL_KEY(0), ch, KEYEVENTF_UNICODE)])
            }
            KeyboardEvent::UnicodeReleased(ch) => {
                send(&[key(VIRTUAL_KEY(0), ch, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP)])
            }
            KeyboardEvent::Synchronize(flags) => {
                // Align the PC's lock keys with the client's by tapping any that differ.
                for (want, vk) in [
                    (flags.contains(SynchronizeFlags::CAPS_LOCK), VK_CAPITAL),
                    (flags.contains(SynchronizeFlags::NUM_LOCK), VK_NUMLOCK),
                    (flags.contains(SynchronizeFlags::SCROLL_LOCK), VK_SCROLL),
                ] {
                    // SAFETY: GetKeyState has no preconditions.
                    let on = unsafe { GetKeyState(i32::from(vk.0)) } & 1 != 0;
                    if on != want {
                        send(&[
                            key(vk, 0, KEYBD_EVENT_FLAGS(0)),
                            key(vk, 0, KEYEVENTF_KEYUP),
                        ]);
                    }
                }
            }
        }
    }

    fn mouse(&mut self, event: MouseEvent) {
        match event {
            MouseEvent::Move { x, y } => {
                // A bar coordinate is a true no-op: the cursor simply stays
                // at its last in-content position.
                if let Some((nx, ny)) = self.normalise(x, y) {
                    send(&[mouse(
                        nx,
                        ny,
                        0,
                        MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK,
                    )]);
                }
            }
            MouseEvent::RelMove { x, y } => send(&[mouse(x, y, 0, MOUSEEVENTF_MOVE)]),
            MouseEvent::LeftPressed => send(&[mouse(0, 0, 0, MOUSEEVENTF_LEFTDOWN)]),
            MouseEvent::LeftReleased => send(&[mouse(0, 0, 0, MOUSEEVENTF_LEFTUP)]),
            MouseEvent::RightPressed => send(&[mouse(0, 0, 0, MOUSEEVENTF_RIGHTDOWN)]),
            MouseEvent::RightReleased => send(&[mouse(0, 0, 0, MOUSEEVENTF_RIGHTUP)]),
            MouseEvent::MiddlePressed => send(&[mouse(0, 0, 0, MOUSEEVENTF_MIDDLEDOWN)]),
            MouseEvent::MiddleReleased => send(&[mouse(0, 0, 0, MOUSEEVENTF_MIDDLEUP)]),
            MouseEvent::Button4Pressed => send(&[mouse(0, 0, XBUTTON1, MOUSEEVENTF_XDOWN)]),
            MouseEvent::Button4Released => send(&[mouse(0, 0, XBUTTON1, MOUSEEVENTF_XUP)]),
            MouseEvent::Button5Pressed => send(&[mouse(0, 0, XBUTTON2, MOUSEEVENTF_XDOWN)]),
            MouseEvent::Button5Released => send(&[mouse(0, 0, XBUTTON2, MOUSEEVENTF_XUP)]),
            // RDP wheel units are already WHEEL_DELTA (120) per notch, signed.
            MouseEvent::VerticalScroll { value } => {
                debug!(value, "wheel");
                send(&[mouse(0, 0, i32::from(value), MOUSEEVENTF_WHEEL)]);
            }
            MouseEvent::Scroll { x, y } => {
                debug!(x, y, "ainput scroll");
                if y != 0 {
                    send(&[mouse(0, 0, y, MOUSEEVENTF_WHEEL)]);
                }
                if x != 0 {
                    send(&[mouse(0, 0, x, MOUSEEVENTF_HWHEEL)]);
                }
            }
        }
    }
}
