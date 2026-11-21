import Foundation

/// The RDP-negotiated UI scale ("DPI hint") Not-Desk requests from the host.
/// Distinct from `NotDeskPortraitPreset`, which chooses the requested
/// framebuffer's pixel size -- this chooses how large GNOME renders its UI
/// *within* that framebuffer (`FreeRDP_DesktopScaleFactor`/
/// `FreeRDP_DeviceScaleFactor` in `ios_freerdp.mm`'s `ios_pre_connect`).
/// Entirely client-side: no host-side Mutter/`gdctl` scale is touched.
public enum NotDeskScale: String, CaseIterable, Codable, Sendable, Identifiable {
  case compact
  case balanced
  case touch

  public var id: String { rawValue }

  /// The MS-RDPEDISP scale factor percentage sent as both
  /// `DesktopScaleFactor` and `DeviceScaleFactor`.
  public var percent: UInt32 {
    switch self {
    case .compact: 150
    case .balanced: 225
    case .touch: 300
    }
  }

  public var title: String {
    switch self {
    case .compact: "Compact"
    case .balanced: "Balanced"
    case .touch: "Touch"
    }
  }

  /// The inclusive range a fine-tune slider should offer for this preset:
  /// the preset's own base value up to +100, in 20-point steps.
  public var fineTuneRange: ClosedRange<UInt32> { percent...(percent + 100) }

  /// Today's unconditional behavior, kept as the default so shipping this
  /// setting doesn't change any existing Not-Desk session's look until a
  /// user deliberately picks something else.
  public static let defaultScale: NotDeskScale = .touch
}
