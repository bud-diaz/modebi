//! MS-RDPEI (touch input) server side: the `Microsoft::Windows::RDS::Input`
//! dynamic virtual channel.
//!
//! The GNOMAD phone app sends real multitouch over this channel in its Direct
//! Touch mode; without it the app falls back to mouse emulation, where a
//! one-finger drag is a left-button drag. IronRDP has no RDPEI implementation,
//! so this is a minimal one: SC_READY out, CS_READY / TOUCH / DISMISS_HOVERING in.
//! Pen events are not advertised (protocol V200, no multipen feature).

use std::sync::Arc;

use ironrdp_core::{impl_as_any, Encode, EncodeResult, WriteCursor};
use ironrdp_dvc::{DvcEncode, DvcMessage, DvcProcessor};
use ironrdp_pdu::PduResult;
use tracing::{debug, info, warn};

pub const CHANNEL_NAME: &str = "Microsoft::Windows::RDS::Input";

const EVENTID_SC_READY: u16 = 0x0001;
const EVENTID_CS_READY: u16 = 0x0002;
const EVENTID_TOUCH: u16 = 0x0003;
const EVENTID_DISMISS_HOVERING_CONTACT: u16 = 0x0006;

const HEADER_LEN: usize = 6;

pub const PROTOCOL_V200: u32 = 0x0002_0000;

const CONTACT_DATA_CONTACTRECT_PRESENT: u16 = 0x0001;
const CONTACT_DATA_ORIENTATION_PRESENT: u16 = 0x0002;
const CONTACT_DATA_PRESSURE_PRESENT: u16 = 0x0004;

pub const CONTACT_FLAG_DOWN: u32 = 0x0001;
pub const CONTACT_FLAG_UPDATE: u32 = 0x0002;
pub const CONTACT_FLAG_UP: u32 = 0x0004;
#[allow(dead_code)] // part of the flag set; only the tests build contacts with it
pub const CONTACT_FLAG_INRANGE: u32 = 0x0008;
pub const CONTACT_FLAG_INCONTACT: u32 = 0x0010;
pub const CONTACT_FLAG_CANCELED: u32 = 0x0020;

/// One contact in one frame, in session (desktop) pixel coordinates.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Contact {
    pub id: u8,
    pub x: i32,
    pub y: i32,
    pub flags: u32,
}

/// Where decoded touch frames go (the Windows injector, or a test double).
pub trait TouchSink: Send + Sync {
    /// Contacts in one RDPEI frame, in order.
    fn frame(&self, contacts: Vec<Contact>);
    /// The channel closed: lift every active contact.
    fn reset(&self);
}

#[derive(Debug, PartialEq, Eq)]
pub enum ClientPdu {
    Ready {
        flags: u32,
        protocol_version: u32,
        max_touch_contacts: u16,
    },
    /// Frames of contacts; frame offsets and encode time are not needed for injection.
    Touch(Vec<Vec<Contact>>),
    DismissHoveringContact(u8),
    Other(u16),
}

#[derive(Debug, PartialEq, Eq)]
pub struct DecodeError(pub &'static str);

struct Reader<'a> {
    buf: &'a [u8],
}

impl<'a> Reader<'a> {
    fn u8(&mut self) -> Result<u8, DecodeError> {
        let (&b, rest) = self.buf.split_first().ok_or(DecodeError("truncated"))?;
        self.buf = rest;
        Ok(b)
    }

    fn le_u16(&mut self) -> Result<u16, DecodeError> {
        Ok(u16::from_le_bytes([self.u8()?, self.u8()?]))
    }

    fn le_u32(&mut self) -> Result<u32, DecodeError> {
        Ok(u32::from_le_bytes([
            self.u8()?,
            self.u8()?,
            self.u8()?,
            self.u8()?,
        ]))
    }

    /// Appends `extra` big-endian bytes to `value`.
    fn more(&mut self, mut value: u64, extra: u8) -> Result<u64, DecodeError> {
        for _ in 0..extra {
            value = (value << 8) | u64::from(self.u8()?);
        }
        Ok(value)
    }

    /// TWO_BYTE_UNSIGNED_INTEGER (MS-RDPEI 2.2.2.1)
    fn two_byte_unsigned(&mut self) -> Result<u16, DecodeError> {
        let b = self.u8()?;
        let v = self.more(u64::from(b & 0x7F), b >> 7)?;
        Ok(v as u16)
    }

    /// TWO_BYTE_SIGNED_INTEGER (2.2.2.2)
    fn two_byte_signed(&mut self) -> Result<i16, DecodeError> {
        let b = self.u8()?;
        let v = self.more(u64::from(b & 0x3F), b >> 7)? as i16;
        Ok(if b & 0x40 != 0 { -v } else { v })
    }

    /// FOUR_BYTE_UNSIGNED_INTEGER (2.2.2.3)
    fn four_byte_unsigned(&mut self) -> Result<u32, DecodeError> {
        let b = self.u8()?;
        Ok(self.more(u64::from(b & 0x3F), b >> 6)? as u32)
    }

    /// FOUR_BYTE_SIGNED_INTEGER (2.2.2.4)
    fn four_byte_signed(&mut self) -> Result<i32, DecodeError> {
        let b = self.u8()?;
        let v = self.more(u64::from(b & 0x1F), b >> 6)? as i32;
        Ok(if b & 0x20 != 0 { -v } else { v })
    }

    /// EIGHT_BYTE_UNSIGNED_INTEGER (2.2.2.5)
    fn eight_byte_unsigned(&mut self) -> Result<u64, DecodeError> {
        let b = self.u8()?;
        self.more(u64::from(b & 0x1F), b >> 5)
    }
}

pub fn decode(pdu: &[u8]) -> Result<ClientPdu, DecodeError> {
    let mut r = Reader { buf: pdu };
    let event_id = r.le_u16()?;
    let len = r.le_u32()? as usize;
    if len < HEADER_LEN || len > pdu.len() {
        return Err(DecodeError("bad pduLength"));
    }
    r.buf = &pdu[HEADER_LEN..len];

    match event_id {
        EVENTID_CS_READY => Ok(ClientPdu::Ready {
            flags: r.le_u32()?,
            protocol_version: r.le_u32()?,
            max_touch_contacts: r.le_u16()?,
        }),
        EVENTID_TOUCH => {
            let _encode_time = r.four_byte_unsigned()?;
            let frame_count = r.two_byte_unsigned()?;
            let mut frames = Vec::with_capacity(usize::from(frame_count).min(64));
            for _ in 0..frame_count {
                let contact_count = r.two_byte_unsigned()?;
                let _frame_offset = r.eight_byte_unsigned()?;
                let mut contacts = Vec::with_capacity(usize::from(contact_count).min(64));
                for _ in 0..contact_count {
                    let id = r.u8()?;
                    let fields = r.two_byte_unsigned()?;
                    let x = r.four_byte_signed()?;
                    let y = r.four_byte_signed()?;
                    let flags = r.four_byte_unsigned()?;
                    if fields & CONTACT_DATA_CONTACTRECT_PRESENT != 0 {
                        for _ in 0..4 {
                            r.two_byte_signed()?;
                        }
                    }
                    if fields & CONTACT_DATA_ORIENTATION_PRESENT != 0 {
                        r.four_byte_unsigned()?;
                    }
                    if fields & CONTACT_DATA_PRESSURE_PRESENT != 0 {
                        r.four_byte_unsigned()?;
                    }
                    contacts.push(Contact { id, x, y, flags });
                }
                frames.push(contacts);
            }
            Ok(ClientPdu::Touch(frames))
        }
        EVENTID_DISMISS_HOVERING_CONTACT => Ok(ClientPdu::DismissHoveringContact(r.u8()?)),
        other => Ok(ClientPdu::Other(other)),
    }
}

/// RDPINPUT_SC_READY_PDU. V200 carries no supportedFeatures field.
pub struct ScReady;

impl Encode for ScReady {
    fn encode(&self, dst: &mut WriteCursor<'_>) -> EncodeResult<()> {
        dst.write_u16(EVENTID_SC_READY);
        dst.write_u32(self.size() as u32);
        dst.write_u32(PROTOCOL_V200);
        Ok(())
    }

    fn name(&self) -> &'static str {
        "RDPINPUT_SC_READY_PDU"
    }

    fn size(&self) -> usize {
        HEADER_LEN + 4
    }
}

impl DvcEncode for ScReady {}

pub struct RdpeiChannel {
    sink: Arc<dyn TouchSink>,
}

impl RdpeiChannel {
    pub fn new(sink: Arc<dyn TouchSink>) -> Self {
        Self { sink }
    }
}

impl_as_any!(RdpeiChannel);

impl DvcProcessor for RdpeiChannel {
    fn channel_name(&self) -> &str {
        CHANNEL_NAME
    }

    fn start(&mut self, channel_id: u32) -> PduResult<Vec<DvcMessage>> {
        info!(channel_id, "RDPEI channel opened, sending SC_READY (V200)");
        Ok(vec![Box::new(ScReady)])
    }

    fn process(&mut self, _channel_id: u32, payload: &[u8]) -> PduResult<Vec<DvcMessage>> {
        // A malformed PDU is logged and dropped rather than tearing down the session.
        match decode(payload) {
            Ok(ClientPdu::Ready {
                flags,
                protocol_version,
                max_touch_contacts,
            }) => info!(
                flags = format!("{flags:#x}"),
                protocol_version = format!("{protocol_version:#x}"),
                max_touch_contacts,
                "RDPEI client ready"
            ),
            Ok(ClientPdu::Touch(frames)) => {
                for contacts in frames {
                    debug!(?contacts, "touch frame");
                    self.sink.frame(contacts);
                }
            }
            Ok(ClientPdu::DismissHoveringContact(id)) => debug!(id, "dismiss hovering contact"),
            Ok(ClientPdu::Other(id)) => debug!(event_id = id, "unhandled RDPEI event"),
            Err(e) => warn!(?e, len = payload.len(), "malformed RDPEI PDU dropped"),
        }
        Ok(Vec::new())
    }

    fn close(&mut self, channel_id: u32) {
        info!(channel_id, "RDPEI channel closed");
        self.sink.reset();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Client-side encoders, written from MS-RDPEI 2.2.2, to build realistic PDUs.
    fn put_four_signed(out: &mut Vec<u8>, v: i32) {
        let neg = v < 0;
        let m = v.unsigned_abs();
        assert!(m <= 0x1FFF_FFFF);
        let extra = [0x1F, 0x1FFF, 0x1F_FFFF]
            .iter()
            .take_while(|&&max| m > max)
            .count() as u32;
        let sign = if neg { 0x20 } else { 0 };
        out.push(((extra as u8) << 6) | sign | ((m >> (8 * extra)) as u8 & 0x1F));
        for i in (0..extra).rev() {
            out.push((m >> (8 * i)) as u8);
        }
    }

    fn touch_pdu(frames: &[&[Contact]]) -> Vec<u8> {
        let mut body = vec![0x00, frames.len() as u8]; // encodeTime 0, frameCount (< 0x80)
        for contacts in frames {
            body.push(contacts.len() as u8); // contactCount
            body.push(0x00); // frameOffset 0
            for c in *contacts {
                body.push(c.id);
                body.push(0x00); // fieldsPresent
                put_four_signed(&mut body, c.x);
                put_four_signed(&mut body, c.y);
                body.push(c.flags as u8); // flags < 0x40
            }
        }
        let mut pdu = EVENTID_TOUCH.to_le_bytes().to_vec();
        pdu.extend_from_slice(&((HEADER_LEN + body.len()) as u32).to_le_bytes());
        pdu.extend(body);
        pdu
    }

    #[test]
    fn decodes_hand_assembled_touch_down() {
        // id 0 at (1000, 500), DOWN|INRANGE|INCONTACT, assembled byte by byte from the spec.
        let pdu = [
            0x03, 0x00, 0x11, 0x00, 0x00, 0x00, // header: TOUCH, length 17
            0x00, // encodeTime 0
            0x01, // frameCount 1
            0x01, // contactCount 1
            0x00, // frameOffset 0
            0x00, // contactId 0
            0x00, // fieldsPresent 0
            0x43, 0xE8, // x = 0x3E8: c=1, s=0, high 5 bits 0x03
            0x41, 0xF4, // y = 0x1F4
            0x19, // DOWN|INRANGE|INCONTACT
        ];
        assert_eq!(
            decode(&pdu),
            Ok(ClientPdu::Touch(vec![vec![Contact {
                id: 0,
                x: 1000,
                y: 500,
                flags: CONTACT_FLAG_DOWN | CONTACT_FLAG_INRANGE | CONTACT_FLAG_INCONTACT,
            }]]))
        );
    }

    #[test]
    fn decodes_multi_frame_multi_contact_with_negatives_and_large_values() {
        let a = Contact {
            id: 0,
            x: -5,
            y: 70_000,
            flags: CONTACT_FLAG_UPDATE | CONTACT_FLAG_INRANGE | CONTACT_FLAG_INCONTACT,
        };
        let b = Contact {
            id: 1,
            x: 1919,
            y: 0,
            flags: CONTACT_FLAG_UP,
        };
        let c = Contact {
            id: 0,
            x: 3,
            y: -300,
            flags: CONTACT_FLAG_UP | CONTACT_FLAG_CANCELED,
        };
        let pdu = touch_pdu(&[&[a, b], &[c]]);
        assert_eq!(
            decode(&pdu),
            Ok(ClientPdu::Touch(vec![vec![a, b], vec![c]]))
        );
    }

    #[test]
    fn skips_optional_contact_fields() {
        let mut pdu = vec![0x03, 0x00, 0, 0, 0, 0, 0x00, 0x01, 0x01, 0x00, 0x07];
        pdu.push(0x07); // fieldsPresent: rect | orientation | pressure
        pdu.extend([0x0A, 0x14, 0x19]); // x 10, y 20, DOWN|INRANGE|INCONTACT
        pdu.extend([0x42, 0x02, 0x02, 0x42]); // rect -2, 2, 2, -2 (one byte each: c=0, sign bit 0x40)
        pdu.extend([0x40, 0x5A]); // orientation 90
        pdu.extend([0x42, 0x00]); // pressure 512
        let len = pdu.len() as u32;
        pdu[2..6].copy_from_slice(&len.to_le_bytes());
        let got = decode(&pdu).unwrap();
        let ClientPdu::Touch(frames) = got else {
            panic!("not touch: {got:?}")
        };
        assert_eq!(
            frames[0][0],
            Contact {
                id: 7,
                x: 10,
                y: 20,
                flags: 0x19
            }
        );
    }

    #[test]
    fn decodes_cs_ready() {
        let mut pdu = vec![0x02, 0x00, 16, 0, 0, 0];
        pdu.extend(1u32.to_le_bytes());
        pdu.extend(0x0002_0000u32.to_le_bytes());
        pdu.extend(10u16.to_le_bytes());
        assert_eq!(
            decode(&pdu),
            Ok(ClientPdu::Ready {
                flags: 1,
                protocol_version: 0x0002_0000,
                max_touch_contacts: 10
            })
        );
    }

    #[test]
    fn rejects_truncated_and_bad_length() {
        assert!(decode(&[0x03, 0x00]).is_err());
        assert!(decode(&[0x03, 0x00, 0xFF, 0, 0, 0, 0x00]).is_err());
        assert!(decode(&[0x03, 0x00, 8, 0, 0, 0, 0x00, 0x01]).is_err()); // frameCount 1 but no frame
    }

    #[test]
    fn encodes_sc_ready() {
        let bytes = ironrdp_core::encode_vec(&ScReady).unwrap();
        assert_eq!(
            bytes,
            [0x01, 0x00, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00]
        );
    }
}
