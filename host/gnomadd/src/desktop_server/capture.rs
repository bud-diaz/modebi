//! Primary-monitor capture with DXGI Desktop Duplication.
//!
//! One capture thread per RDP connection. It turns DXGI dirty and move
//! rectangles into IronRDP `BitmapUpdate`s (BGRX, top-down). The server diffs
//! those against its own framebuffer, so over-reporting damage only costs CPU.

use std::num::{NonZeroU16, NonZeroUsize};
use std::sync::Arc;
use std::time::{Duration, Instant};

use anyhow::{anyhow, Context as _};
use bytes::Bytes;
use ironrdp_server::{BitmapUpdate, DesktopSize, DisplayUpdate, PixelFormat};
use tokio::sync::mpsc;
use tracing::{debug, info, warn};
use windows::core::Interface as _;
use windows::Win32::Foundation::{E_ACCESSDENIED, HMODULE, RECT};
use windows::Win32::Graphics::Direct3D::D3D_DRIVER_TYPE_UNKNOWN;
use windows::Win32::Graphics::Direct3D11::{
    D3D11CreateDevice, ID3D11Device, ID3D11DeviceContext, ID3D11Texture2D, D3D11_CPU_ACCESS_READ,
    D3D11_CREATE_DEVICE_BGRA_SUPPORT, D3D11_MAPPED_SUBRESOURCE, D3D11_MAP_READ, D3D11_SDK_VERSION,
    D3D11_TEXTURE2D_DESC, D3D11_USAGE_STAGING,
};
use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
use windows::Win32::Graphics::Dxgi::{
    CreateDXGIFactory1, IDXGIAdapter1, IDXGIFactory1, IDXGIOutput, IDXGIOutput1,
    IDXGIOutputDuplication, IDXGIResource, DXGI_ERROR_ACCESS_LOST, DXGI_ERROR_WAIT_TIMEOUT,
    DXGI_OUTDUPL_FRAME_INFO, DXGI_OUTDUPL_MOVE_RECT,
};
use windows::Win32::UI::HiDpi::{
    SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
};

use super::mirror_geometry::{MirrorFrameTransformer, MirrorGeometry, MirrorSize};
use super::secure_desktop::SecureDesktopCell;

#[derive(Clone, Debug)]
pub struct OutputInfo {
    pub name: String,
    /// Desktop coordinates of the monitor's top-left corner (virtual-screen space).
    pub left: i32,
    pub top: i32,
    pub width: u16,
    pub height: u16,
}

pub fn make_process_dpi_aware() {
    // SAFETY: plain Win32 call with a constant argument.
    if let Err(e) =
        unsafe { SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2) }
    {
        warn!(%e, "SetProcessDpiAwarenessContext failed; coordinates may be DPI-scaled");
    }
}

/// The monitor whose desktop rectangle starts at (0, 0), i.e. the primary.
pub fn primary_output() -> anyhow::Result<OutputInfo> {
    let (_, output) = find_primary()?;
    output_info(&output)
}

fn find_primary() -> anyhow::Result<(IDXGIAdapter1, IDXGIOutput)> {
    // SAFETY: DXGI enumeration; all out-params are handled by the windows crate.
    unsafe {
        let factory: IDXGIFactory1 = CreateDXGIFactory1()?;
        let mut a = 0;
        while let Ok(adapter) = factory.EnumAdapters1(a) {
            let mut o = 0;
            while let Ok(output) = adapter.EnumOutputs(o) {
                let desc = output.GetDesc()?;
                let r = desc.DesktopCoordinates;
                if desc.AttachedToDesktop.as_bool() && r.left == 0 && r.top == 0 {
                    return Ok((adapter, output));
                }
                o += 1;
            }
            a += 1;
        }
    }
    Err(anyhow!("no attached monitor at desktop origin (0,0)"))
}

fn output_info(output: &IDXGIOutput) -> anyhow::Result<OutputInfo> {
    // SAFETY: GetDesc fills a plain struct.
    let desc = unsafe { output.GetDesc()? };
    let r = desc.DesktopCoordinates;
    let len = desc
        .DeviceName
        .iter()
        .position(|&c| c == 0)
        .unwrap_or(desc.DeviceName.len());
    Ok(OutputInfo {
        name: String::from_utf16_lossy(&desc.DeviceName[..len]),
        left: r.left,
        top: r.top,
        width: u16::try_from(r.right - r.left).context("monitor width")?,
        height: u16::try_from(r.bottom - r.top).context("monitor height")?,
    })
}

struct Duplicator {
    info: OutputInfo,
    device: ID3D11Device,
    context: ID3D11DeviceContext,
    dup: IDXGIOutputDuplication,
    staging: Option<ID3D11Texture2D>,
}

/// Distinguishes the specific, expected "secure desktop is up" failure from
/// every other way constructing a `Duplicator` can fail, so the capture
/// retry loop can report a truthful live status instead of a generic
/// "capture unavailable."
enum DuplicatorError {
    SecureDesktop,
    Other(anyhow::Error),
}

impl From<anyhow::Error> for DuplicatorError {
    fn from(e: anyhow::Error) -> Self {
        Self::Other(e)
    }
}

impl std::fmt::Display for DuplicatorError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::SecureDesktop => f.write_str("secure desktop (UAC/lock screen) active"),
            Self::Other(e) => write!(f, "{e:#}"),
        }
    }
}

impl Duplicator {
    fn new() -> Result<Self, DuplicatorError> {
        let (adapter, output) = find_primary()?;
        let info = output_info(&output)?;
        let mut device = None;
        let mut context = None;
        // SAFETY: standard D3D11 device creation on a known adapter.
        unsafe {
            D3D11CreateDevice(
                &adapter,
                D3D_DRIVER_TYPE_UNKNOWN,
                HMODULE::default(),
                D3D11_CREATE_DEVICE_BGRA_SUPPORT,
                None,
                D3D11_SDK_VERSION,
                Some(&mut device),
                None,
                Some(&mut context),
            )
            .context("D3D11CreateDevice")?;
        }
        let device = device.ok_or_else(|| anyhow!("no D3D11 device"))?;
        let context = context.ok_or_else(|| anyhow!("no D3D11 context"))?;
        let output1: IDXGIOutput1 = output.cast().context("IDXGIOutput1 cast")?;
        // SAFETY: device belongs to the output's adapter.
        let dup = match unsafe { output1.DuplicateOutput(&device) } {
            Ok(dup) => dup,
            Err(e) if e.code() == E_ACCESSDENIED => return Err(DuplicatorError::SecureDesktop),
            Err(e) => return Err(anyhow::Error::new(e).context("DuplicateOutput").into()),
        };
        Ok(Self {
            info,
            device,
            context,
            dup,
            staging: None,
        })
    }

    fn staging_for(&mut self, src: &ID3D11Texture2D) -> anyhow::Result<ID3D11Texture2D> {
        if let Some(t) = &self.staging {
            return Ok(t.clone());
        }
        let mut desc = D3D11_TEXTURE2D_DESC::default();
        // SAFETY: GetDesc fills a plain struct.
        unsafe { src.GetDesc(&mut desc) };
        let desc = D3D11_TEXTURE2D_DESC {
            Width: desc.Width,
            Height: desc.Height,
            MipLevels: 1,
            ArraySize: 1,
            Format: desc.Format,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            Usage: D3D11_USAGE_STAGING,
            BindFlags: 0,
            CPUAccessFlags: D3D11_CPU_ACCESS_READ.0 as u32,
            MiscFlags: 0,
        };
        info!(width = desc.Width, height = desc.Height, format = ?desc.Format, "duplication texture");
        let mut tex = None;
        // SAFETY: valid desc, no initial data.
        unsafe { self.device.CreateTexture2D(&desc, None, Some(&mut tex))? };
        let tex = tex.ok_or_else(|| anyhow!("no staging texture"))?;
        self.staging = Some(tex.clone());
        Ok(tex)
    }
}

enum Exit {
    ClientGone,
    AccessLost,
}

/// Builds the initial scaled-mirror transformer, if the connection requested
/// one. A construction failure (only possible if a native monitor somehow
/// reports an odd pixel dimension) degrades to dropping frames rather than
/// sending native-size rectangles into a logical framebuffer IronRDP was
/// already told was a different, fixed size.
fn build_transformer(
    target: Option<MirrorSize>,
    width: u16,
    height: u16,
) -> Option<MirrorFrameTransformer> {
    let target = target?;
    let source = match MirrorSize::new(u32::from(width), u32::from(height)) {
        Ok(source) => source,
        Err(error) => {
            warn!(%error, width, height, "primary monitor size invalid for mirror geometry");
            return None;
        }
    };
    match MirrorGeometry::aspect_fit(source, target) {
        Ok(geometry) => Some(MirrorFrameTransformer::new(geometry)),
        Err(error) => {
            warn!(%error, "primary-mirror aspect-fit geometry invalid");
            None
        }
    }
}

pub fn spawn(
    initial: OutputInfo,
    tx: mpsc::Sender<DisplayUpdate>,
    session_start: Instant,
    mirror_target: Option<MirrorSize>,
    mirror_geometry: Arc<super::mirror_geometry::MirrorGeometryCell>,
    secure_desktop: Arc<SecureDesktopCell>,
) {
    std::thread::Builder::new()
        .name("dxgi-capture".to_owned())
        .spawn(move || {
            let mut size = (initial.width, initial.height);
            let mut first_frame_logged = false;
            let mut transformer = build_transformer(mirror_target, initial.width, initial.height);
            mirror_geometry.set(transformer.as_ref().map(MirrorFrameTransformer::geometry));
            // DXGI images exclude the cursor; the client draws its own default arrow.
            if tx.blocking_send(DisplayUpdate::DefaultPointer).is_err() {
                return;
            }
            loop {
                if tx.is_closed() {
                    break;
                }
                let dup = match Duplicator::new() {
                    Ok(d) => {
                        if secure_desktop.get() {
                            info!("secure desktop cleared; capture resumed");
                        }
                        secure_desktop.set(false);
                        d
                    }
                    Err(e @ DuplicatorError::SecureDesktop) => {
                        if !secure_desktop.get() {
                            info!("secure desktop active; capture blocked until it clears");
                        }
                        secure_desktop.set(true);
                        debug!("capture unavailable, retrying in 500 ms: {e}");
                        std::thread::sleep(Duration::from_millis(500));
                        continue;
                    }
                    Err(e) => {
                        secure_desktop.set(false);
                        warn!("capture unavailable, retrying in 500 ms: {e}");
                        std::thread::sleep(Duration::from_millis(500));
                        continue;
                    }
                };
                let new_size = (dup.info.width, dup.info.height);
                if mirror_target.is_some() && transformer.is_none() {
                    transformer = build_transformer(mirror_target, new_size.0, new_size.1);
                }
                match transformer.as_mut() {
                    Some(t) => {
                        match MirrorSize::new(u32::from(new_size.0), u32::from(new_size.1)) {
                            Ok(source) => match t.resize_source(source) {
                                Ok(changed) => {
                                    if changed {
                                        info!(?new_size, content = ?t.geometry().content, "primary-mirror source resized; recomputed letterbox geometry");
                                    }
                                }
                                Err(error) => warn!(%error, "primary-mirror resize rejected; keeping previous geometry"),
                            },
                            Err(error) => warn!(%error, ?new_size, "primary monitor resized to an invalid mirror source size"),
                        }
                        mirror_geometry.set(Some(t.geometry()));
                    }
                    None if mirror_target.is_none() => {
                        if new_size != size {
                            info!(?size, ?new_size, "desktop size changed");
                            size = new_size;
                            let resize = DisplayUpdate::Resize(DesktopSize {
                                width: new_size.0,
                                height: new_size.1,
                            });
                            if tx.blocking_send(resize).is_err() {
                                break;
                            }
                        }
                    }
                    None => {
                        warn!(?new_size, "primary-mirror geometry unavailable; dropping frames until a valid size appears");
                    }
                }
                match run(
                    dup,
                    &tx,
                    session_start,
                    &mut first_frame_logged,
                    mirror_target,
                    &mut transformer,
                ) {
                    Ok(Exit::ClientGone) => break,
                    Ok(Exit::AccessLost) => {
                        info!("duplication access lost (desktop switch or mode change); recreating")
                    }
                    Err(e) => {
                        warn!("capture error, recreating: {e:#}");
                        std::thread::sleep(Duration::from_millis(200));
                    }
                }
            }
            mirror_geometry.clear();
            secure_desktop.set(false);
            info!("capture thread exiting (client disconnected)");
        })
        .expect("spawning capture thread");
}

fn run(
    mut d: Duplicator,
    tx: &mpsc::Sender<DisplayUpdate>,
    session_start: Instant,
    first_frame_logged: &mut bool,
    mirror_target: Option<MirrorSize>,
    transformer: &mut Option<MirrorFrameTransformer>,
) -> anyhow::Result<Exit> {
    // Every new duplication starts with a full frame: the server's framebuffer
    // (and so its diffing) is only initialised by a full-desktop bitmap.
    let mut need_full = true;
    let mut stats = Stats::new();
    let mut dirty: Vec<RECT> = Vec::new();
    let mut moves: Vec<DXGI_OUTDUPL_MOVE_RECT> = Vec::new();

    loop {
        if tx.is_closed() {
            return Ok(Exit::ClientGone);
        }
        let mut info = DXGI_OUTDUPL_FRAME_INFO::default();
        let mut resource: Option<IDXGIResource> = None;
        // SAFETY: out-params are valid for the call.
        match unsafe { d.dup.AcquireNextFrame(100, &mut info, &mut resource) } {
            Ok(()) => {}
            Err(e) if e.code() == DXGI_ERROR_WAIT_TIMEOUT => {
                stats.maybe_log();
                continue;
            }
            Err(e) if e.code() == DXGI_ERROR_ACCESS_LOST => return Ok(Exit::AccessLost),
            Err(e) => return Err(e).context("AcquireNextFrame"),
        }

        let result = (|| -> anyhow::Result<Vec<BitmapUpdate>> {
            // LastPresentTime == 0: only the pointer changed, no new image.
            if info.LastPresentTime == 0 && !need_full {
                return Ok(Vec::new());
            }
            // A mirror session was requested but geometry isn't ready yet
            // (see `build_transformer`'s doc comment): drop frames rather
            // than send native-size rectangles into a logical framebuffer of
            // a different, fixed size.
            if mirror_target.is_some() && transformer.is_none() {
                return Ok(Vec::new());
            }
            let resource = resource
                .as_ref()
                .ok_or_else(|| anyhow!("frame without resource"))?;
            let texture: ID3D11Texture2D = resource.cast()?;

            if let Some(t) = transformer.as_mut() {
                // Scaled sessions always send the whole logical frame:
                // correctness before dirty-rectangle optimization.
                let staging = d.staging_for(&texture)?;
                // SAFETY: same device, same size/format.
                unsafe { d.context.CopyResource(&staging, &texture) };
                let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
                // SAFETY: staging texture was created with CPU read access.
                unsafe {
                    d.context
                        .Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped))?
                };
                let pitch = mapped.RowPitch as usize;
                // SAFETY: Map returned a pointer valid for RowPitch * height bytes until Unmap.
                let frame = unsafe {
                    std::slice::from_raw_parts(
                        mapped.pData as *const u8,
                        pitch * usize::from(d.info.height),
                    )
                };
                let target = t.target();
                let out = t.transform(frame, pitch);
                let update = BitmapUpdate {
                    x: 0,
                    y: 0,
                    width: NonZeroU16::new(target.width())
                        .ok_or_else(|| anyhow!("zero mirror target width"))?,
                    height: NonZeroU16::new(target.height())
                        .ok_or_else(|| anyhow!("zero mirror target height"))?,
                    format: PixelFormat::BgrX32,
                    data: Bytes::copy_from_slice(out),
                    stride: NonZeroUsize::new(usize::from(target.width()) * 4)
                        .ok_or_else(|| anyhow!("zero mirror target stride"))?,
                };
                // SAFETY: matches the Map above.
                unsafe { d.context.Unmap(&staging, 0) };
                return Ok(vec![update]);
            }

            let rects = if need_full {
                vec![full_rect(&d.info)]
            } else {
                frame_rects(&d.dup, &info, &mut dirty, &mut moves, &d.info)?
            };
            if rects.is_empty() {
                return Ok(Vec::new());
            }

            let staging = d.staging_for(&texture)?;
            // SAFETY: same device, same size/format.
            unsafe { d.context.CopyResource(&staging, &texture) };
            let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
            // SAFETY: staging texture was created with CPU read access.
            unsafe {
                d.context
                    .Map(&staging, 0, D3D11_MAP_READ, 0, Some(&mut mapped))?
            };
            let pitch = mapped.RowPitch as usize;
            // SAFETY: Map returned a pointer valid for RowPitch * height bytes until Unmap.
            let frame = unsafe {
                std::slice::from_raw_parts(
                    mapped.pData as *const u8,
                    pitch * usize::from(d.info.height),
                )
            };
            let updates = rects
                .iter()
                .filter_map(|r| copy_rect(frame, pitch, r))
                .collect();
            // SAFETY: matches the Map above.
            unsafe { d.context.Unmap(&staging, 0) };
            Ok(updates)
        })();

        // SAFETY: paired with the successful AcquireNextFrame above.
        unsafe {
            let _ = d.dup.ReleaseFrame();
        }

        let updates = result?;
        if updates.is_empty() {
            continue;
        }
        if need_full {
            need_full = false;
            if !*first_frame_logged {
                *first_frame_logged = true;
                info!(
                    ms = session_start.elapsed().as_millis() as u64,
                    "first full frame handed to the RDP encoder"
                );
            }
        }
        stats.frames += 1;
        for u in updates {
            stats.rects += 1;
            stats.bytes += u.data.len();
            if tx.blocking_send(DisplayUpdate::Bitmap(u)).is_err() {
                return Ok(Exit::ClientGone);
            }
        }
        stats.maybe_log();
    }
}

fn full_rect(o: &OutputInfo) -> RECT {
    RECT {
        left: 0,
        top: 0,
        right: i32::from(o.width),
        bottom: i32::from(o.height),
    }
}

/// Dirty rects plus move destinations, clipped to the monitor. The acquired
/// image is the whole current desktop, so a move's destination is simply damage.
fn frame_rects(
    dup: &IDXGIOutputDuplication,
    info: &DXGI_OUTDUPL_FRAME_INFO,
    dirty: &mut Vec<RECT>,
    moves: &mut Vec<DXGI_OUTDUPL_MOVE_RECT>,
    o: &OutputInfo,
) -> anyhow::Result<Vec<RECT>> {
    let buf = info.TotalMetadataBufferSize as usize;
    if buf == 0 {
        return Ok(Vec::new());
    }
    dirty.resize(buf / size_of::<RECT>() + 1, RECT::default());
    moves.resize(
        buf / size_of::<DXGI_OUTDUPL_MOVE_RECT>() + 1,
        DXGI_OUTDUPL_MOVE_RECT::default(),
    );

    let mut out = Vec::new();
    let mut used = 0u32;
    // SAFETY: buffers are at least TotalMetadataBufferSize bytes.
    unsafe {
        dup.GetFrameMoveRects(
            (moves.len() * size_of::<DXGI_OUTDUPL_MOVE_RECT>()) as u32,
            moves.as_mut_ptr(),
            &mut used,
        )?;
    }
    let n = used as usize / size_of::<DXGI_OUTDUPL_MOVE_RECT>();
    out.extend(moves[..n].iter().map(|m| m.DestinationRect));

    // SAFETY: as above.
    unsafe {
        dup.GetFrameDirtyRects(
            (dirty.len() * size_of::<RECT>()) as u32,
            dirty.as_mut_ptr(),
            &mut used,
        )?;
    }
    let n = used as usize / size_of::<RECT>();
    out.extend_from_slice(&dirty[..n]);

    let full = full_rect(o);
    Ok(out
        .into_iter()
        .map(|r| RECT {
            left: r.left.max(full.left),
            top: r.top.max(full.top),
            right: r.right.min(full.right),
            bottom: r.bottom.min(full.bottom),
        })
        .filter(|r| r.right > r.left && r.bottom > r.top)
        .collect())
}

fn copy_rect(frame: &[u8], pitch: usize, r: &RECT) -> Option<BitmapUpdate> {
    const BPP: usize = 4;
    let (x, y) = (r.left as usize, r.top as usize);
    let (w, h) = ((r.right - r.left) as usize, (r.bottom - r.top) as usize);
    let row = w * BPP;
    let mut data = Vec::with_capacity(row * h);
    for line in y..y + h {
        let start = line * pitch + x * BPP;
        data.extend_from_slice(frame.get(start..start + row)?);
    }
    Some(BitmapUpdate {
        x: u16::try_from(x).ok()?,
        y: u16::try_from(y).ok()?,
        width: NonZeroU16::new(u16::try_from(w).ok()?)?,
        height: NonZeroU16::new(u16::try_from(h).ok()?)?,
        // DXGI_FORMAT_B8G8R8A8_UNORM: bytes B,G,R,A; desktop alpha is meaningless.
        format: PixelFormat::BgrX32,
        data: Bytes::from(data),
        stride: NonZeroUsize::new(row)?,
    })
}

struct Stats {
    since: Instant,
    frames: u64,
    rects: u64,
    bytes: usize,
}

impl Stats {
    fn new() -> Self {
        Self {
            since: Instant::now(),
            frames: 0,
            rects: 0,
            bytes: 0,
        }
    }

    fn maybe_log(&mut self) {
        let elapsed = self.since.elapsed();
        if elapsed < Duration::from_secs(5) {
            return;
        }
        let secs = elapsed.as_secs_f64();
        if self.frames > 0 {
            info!(
                fps = format!("{:.1}", self.frames as f64 / secs),
                rects_per_s = format!("{:.1}", self.rects as f64 / secs),
                raw_mb_per_s = format!("{:.1}", self.bytes as f64 / secs / 1_048_576.0),
                "capture"
            );
        } else {
            debug!("capture idle");
        }
        *self = Self::new();
    }
}
