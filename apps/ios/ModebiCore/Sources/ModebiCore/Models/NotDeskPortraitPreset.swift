import Foundation

/// A portrait aspect-ratio Not-Desk can request from the host on connection.
/// Entirely separate from `HostProfile.preferredWidth`/`preferredHeight`,
/// which remain ordinary Desktop RDP's own saved framebuffer size -- Not-Desk
/// never reads or writes those fields. All presets are portrait, even, and
/// within the native bridge's accepted 200...4096 bound per side (see
/// `docs/not-desk-portrait-presets.md`). Selecting one is a *request*: the
/// host may still negotiate a different size, which `RDPSessionViewController`
/// reports rather than assumes.
public enum NotDeskPortraitPreset: String, CaseIterable, Codable, Sendable, Identifiable {
  case classic
  case balanced
  case tall

  public var id: String { rawValue }

  /// All presets share one requested width; only the aspect ratio (height)
  /// varies between them.
  public var width: Int { 720 }

  public var height: Int {
    switch self {
    case .classic: 1280
    case .balanced: 1560
    case .tall: 1600
    }
  }

  public var title: String {
    switch self {
    case .classic: "Classic · 9:16"
    case .balanced: "Balanced · 9:19.5"
    case .tall: "Tall · 9:20"
    }
  }

  /// First candidate for new or legacy (no saved preset) Not-Desk profiles.
  public static let defaultPreset: NotDeskPortraitPreset = .balanced
}

extension NotDeskPortraitPreset {
  /// The size a Not-Desk phone-mode connection should request for
  /// `connectingHost`, from `profile`'s saved preset -- `defaultPreset` if
  /// `profile` is `nil`, has no saved preset, or (defense in depth) doesn't
  /// actually match `connectingHost` by `host` or `tailscaleHost`. The last
  /// case guards against a stale or different host's saved preset leaking
  /// into another profile's request.
  public static func notDeskRequestSize(
    for profile: HostProfile?,
    connectingHost: String
  ) -> (width: Int, height: Int) {
    guard let profile, matches(profile, connectingHost) else {
      return (defaultPreset.width, defaultPreset.height)
    }
    let preset = profile.notDeskPortraitPreset ?? .defaultPreset
    return (preset.width, preset.height)
  }

  private static func matches(_ profile: HostProfile, _ connectingHost: String) -> Bool {
    profile.host.caseInsensitiveCompare(connectingHost) == .orderedSame
      || (profile.tailscaleHost.map { $0.caseInsensitiveCompare(connectingHost) == .orderedSame } ?? false)
  }
}
