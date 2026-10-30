//! Pure, portable coordinate math for the Windows primary-display mirror.
//!
//! Capture and input injection remain Windows-only; this module deliberately
//! has no platform dependency so its pixel mapping contract is testable on all
//! host platforms.

use core::fmt;
use std::sync::Mutex;

const MIN_TARGET_SIDE: u32 = 200;
const MAX_TARGET_SIDE: u32 = 4096;

/// Letterbox/pillarbox fill: opaque black in BGRX. Chosen once, globally, so
/// capture and any future preview rendering agree on "neutral."
pub const BAR_COLOR: [u8; 4] = [0, 0, 0, 0];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MirrorSize {
    width: u16,
    height: u16,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MirrorSizeError {
    Zero,
    Odd,
    TooLarge,
}

impl fmt::Display for MirrorSizeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Zero => f.write_str("mirror dimensions must be nonzero"),
            Self::Odd => f.write_str("mirror dimensions must be even"),
            Self::TooLarge => f.write_str("mirror dimensions must fit in u16"),
        }
    }
}

impl std::error::Error for MirrorSizeError {}

impl MirrorSize {
    pub fn new(width: u32, height: u32) -> Result<Self, MirrorSizeError> {
        if width == 0 || height == 0 {
            return Err(MirrorSizeError::Zero);
        }
        if width > u32::from(u16::MAX) || height > u32::from(u16::MAX) {
            return Err(MirrorSizeError::TooLarge);
        }
        if !width.is_multiple_of(2) || !height.is_multiple_of(2) {
            return Err(MirrorSizeError::Odd);
        }
        Ok(Self {
            width: width as u16,
            height: height as u16,
        })
    }

    pub fn width(self) -> u16 {
        self.width
    }

    pub fn height(self) -> u16 {
        self.height
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MirrorRect {
    pub x: u16,
    pub y: u16,
    pub width: u16,
    pub height: u16,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MirrorGeometryError {
    TargetOutsideRequestBounds,
    ContentDimensionZero,
}

impl fmt::Display for MirrorGeometryError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::TargetOutsideRequestBounds => {
                f.write_str("mirror target must be between 200 and 4096 pixels per side")
            }
            Self::ContentDimensionZero => {
                f.write_str("aspect-fit mirror content must be at least one pixel per side")
            }
        }
    }
}

impl std::error::Error for MirrorGeometryError {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MirrorGeometry {
    pub source: MirrorSize,
    pub target: MirrorSize,
    pub content: MirrorRect,
}

impl MirrorGeometry {
    /// Fits `source` inside `target` with integer-only, aspect-preserving math.
    /// The constrained dimension fills the target; the other is rounded down,
    /// so the remaining letterbox space has a stable top/left bias when odd.
    pub fn aspect_fit(source: MirrorSize, target: MirrorSize) -> Result<Self, MirrorGeometryError> {
        let target_width = u32::from(target.width);
        let target_height = u32::from(target.height);
        if !(MIN_TARGET_SIDE..=MAX_TARGET_SIDE).contains(&target_width)
            || !(MIN_TARGET_SIDE..=MAX_TARGET_SIDE).contains(&target_height)
        {
            return Err(MirrorGeometryError::TargetOutsideRequestBounds);
        }

        let source_width = u32::from(source.width);
        let source_height = u32::from(source.height);
        let (width, height) = if source_width * target_height > source_height * target_width {
            (target_width, target_width * source_height / source_width)
        } else {
            (target_height * source_width / source_height, target_height)
        };
        if width == 0 || height == 0 {
            return Err(MirrorGeometryError::ContentDimensionZero);
        }
        let x = (target_width - width) / 2;
        let y = (target_height - height) / 2;

        Ok(Self {
            source,
            target,
            content: MirrorRect {
                x: x as u16,
                y: y as u16,
                width: width as u16,
                height: height as u16,
            },
        })
    }

    /// Maps a target pixel into a source pixel, rejecting letterbox bars.
    pub fn map_input(&self, x: u16, y: u16) -> Option<(u16, u16)> {
        let local_x = x.checked_sub(self.content.x)?;
        let local_y = y.checked_sub(self.content.y)?;
        if local_x >= self.content.width || local_y >= self.content.height {
            return None;
        }

        Some((
            map_axis(local_x, self.content.width, self.source.width),
            map_axis(local_y, self.content.height, self.source.height),
        ))
    }

    /// Like [`Self::map_input`], but a bar coordinate is clamped to the
    /// nearest content-rectangle pixel instead of rejected. Touch lift/cancel
    /// must always reach a real coordinate so Windows never keeps a phantom
    /// contact down; taps and moves must use the strict form instead.
    pub fn map_input_clamped(&self, x: u16, y: u16) -> (u16, u16) {
        let max_x = self.content.x + self.content.width - 1;
        let max_y = self.content.y + self.content.height - 1;
        let clamped_x = x.clamp(self.content.x, max_x);
        let clamped_y = y.clamp(self.content.y, max_y);
        self.map_input(clamped_x, clamped_y)
            .expect("a coordinate clamped into the content rectangle is always in bounds")
    }

    pub fn source(self) -> MirrorSize {
        self.source
    }

    pub fn target(self) -> MirrorSize {
        self.target
    }
}

fn map_axis(position: u16, content_length: u16, source_length: u16) -> u16 {
    if content_length == 1 {
        return 0;
    }
    ((u32::from(position) * u32::from(source_length - 1)) / u32::from(content_length - 1)) as u16
}

/// Full-frame BGRX letterbox transform for a primary-mirror RDP session.
/// Deliberately recomputes every pixel each call rather than tracking dirty
/// rectangles: correctness first, per the implementation plan. `source_frame`
/// must be at least `source_pitch * source.height()` bytes.
pub struct MirrorFrameTransformer {
    geometry: MirrorGeometry,
    buffer: Vec<u8>,
}

impl MirrorFrameTransformer {
    pub fn new(geometry: MirrorGeometry) -> Self {
        let len = usize::from(geometry.target.width()) * usize::from(geometry.target.height()) * 4;
        Self {
            geometry,
            buffer: vec![0; len],
        }
    }

    pub fn geometry(&self) -> MirrorGeometry {
        self.geometry
    }

    pub fn target(&self) -> MirrorSize {
        self.geometry.target
    }

    /// Recomputes the aspect-fit geometry for a new native source size,
    /// keeping the target fixed. Returns `Ok(true)` when the source actually
    /// changed (callers should treat the next `transform()` as a fresh
    /// full-frame redraw at the new letterbox layout); `Ok(false)` when the
    /// source is unchanged, so the previous geometry/content rect still hold.
    pub fn resize_source(&mut self, source: MirrorSize) -> Result<bool, MirrorGeometryError> {
        if source == self.geometry.source {
            return Ok(false);
        }
        self.geometry = MirrorGeometry::aspect_fit(source, self.geometry.target)?;
        Ok(true)
    }

    /// Produces the full logical target-sized BGRX frame: bars filled with
    /// [`BAR_COLOR`], content nearest-neighbor sampled from `source_frame`.
    /// The returned slice is tightly packed (`stride == target.width() * 4`).
    pub fn transform(&mut self, source_frame: &[u8], source_pitch: usize) -> &[u8] {
        const BPP: usize = 4;
        let target_w = usize::from(self.geometry.target.width());
        let target_h = usize::from(self.geometry.target.height());
        let content = self.geometry.content;
        let content_x0 = usize::from(content.x);
        let content_y0 = usize::from(content.y);
        let content_x1 = content_x0 + usize::from(content.width);
        let content_y1 = content_y0 + usize::from(content.height);
        let out_pitch = target_w * BPP;

        for y in 0..target_h {
            let row = &mut self.buffer[y * out_pitch..(y + 1) * out_pitch];
            if y < content_y0 || y >= content_y1 {
                for pixel in row.as_chunks_mut::<BPP>().0 {
                    pixel.copy_from_slice(&BAR_COLOR);
                }
                continue;
            }
            let content_y = (y - content_y0) as u16;
            let source_y = usize::from(map_axis(
                content_y,
                content.height,
                self.geometry.source.height(),
            ));
            let source_row = &source_frame[source_y * source_pitch..];
            for x in 0..target_w {
                let pixel = &mut row[x * BPP..x * BPP + BPP];
                if x < content_x0 || x >= content_x1 {
                    pixel.copy_from_slice(&BAR_COLOR);
                    continue;
                }
                let content_x = (x - content_x0) as u16;
                let source_x = usize::from(map_axis(
                    content_x,
                    content.width,
                    self.geometry.source.width(),
                ));
                let src_off = source_x * BPP;
                pixel.copy_from_slice(&source_row[src_off..src_off + BPP]);
            }
        }
        &self.buffer
    }
}

/// Live mirror geometry shared by the capture thread (writer, one per
/// connection) and the mouse/touch input paths (readers, on every event).
/// `None` means the active connection -- if any -- is an ordinary native-size
/// Desktop session; readers must pass coordinates through unchanged rather
/// than rejecting or remapping them.
#[derive(Default)]
pub struct MirrorGeometryCell(Mutex<Option<MirrorGeometry>>);

impl MirrorGeometryCell {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn set(&self, geometry: Option<MirrorGeometry>) {
        *self.0.lock().expect("mirror geometry cell lock") = geometry;
    }

    pub fn clear(&self) {
        self.set(None);
    }

    pub fn get(&self) -> Option<MirrorGeometry> {
        *self.0.lock().expect("mirror geometry cell lock")
    }
}
