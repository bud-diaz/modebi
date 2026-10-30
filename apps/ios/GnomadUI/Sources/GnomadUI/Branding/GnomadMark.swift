import SwiftUI

/// The simplified GNOMAD hood symbol (spec 5.4/5.5): the same silhouette as
/// the mascot, no feet. Used in compact headers and anywhere the full
/// mascot would be too busy. A thin wrapper over `GnomadMascot` so the logo,
/// loading mascot and Node always share one shape.
public struct GnomadMark: View {
  public enum Style {
    case full
    case monochrome(Color)
  }

  var style: Style

  /// `showsFace` is retained for source compatibility with the first
  /// redesign pass; the spec requires the `>_` face at every size, so it is
  /// always drawn (enlarged below 32pt).
  public init(style: Style = .full, showsFace: Bool = true) {
    self.style = style
  }

  public var body: some View {
    GnomadMascot(.neutral, palette: palette, showsFeet: false)
  }

  private var palette: GnomadMascot.Palette {
    switch style {
    case .full: .brand
    case .monochrome(let color): .monochrome(color)
    }
  }
}

/// GNOMAD lockups (spec 5.3). `full` is mascot + wordmark + recursive
/// expansion; `compact` drops the expansion; the full lockup collapses to
/// compact on its own when there isn't room, rather than truncating the
/// expansion into nonsense.
public struct GnomadLogo: View {
  public enum Variant {
    case full
    case compact
    case monochrome
  }

  var variant: Variant
  var markSize: CGFloat

  public init(_ variant: Variant = .full, markSize: CGFloat = 40) {
    self.variant = variant
    self.markSize = markSize
  }

  public static let expansion = "GNOMAD’s Not On My Actual Desk."

  public var body: some View {
    switch variant {
    case .full:
      ViewThatFits(in: .horizontal) {
        lockup(showsExpansion: true)
        lockup(showsExpansion: false)
      }
    case .compact:
      lockup(showsExpansion: false)
    case .monochrome:
      lockup(showsExpansion: true, monochrome: true)
    }
  }

  private func lockup(showsExpansion: Bool, monochrome: Bool = false) -> some View {
    HStack(spacing: 10) {
      GnomadMascot(.neutral, palette: monochrome ? .monochrome(GnomadPalette.text) : .brand, showsFeet: false)
        .frame(width: markSize, height: markSize)
      VStack(alignment: .leading, spacing: 1) {
        Text(verbatim: "GNOMAD")
          .font(GnomadTypography.geist(markSize * 0.55, weight: .heavy, relativeTo: .title2))
          .tracking(-0.4)
          .foregroundStyle(GnomadPalette.text)
          .lineLimit(1)
          .fixedSize()
        if showsExpansion {
          Text(verbatim: Self.expansion)
            .font(GnomadTypography.plexMono(9.5, weight: .medium, relativeTo: .caption2))
            .tracking(0.4)
            .foregroundStyle(GnomadPalette.textSecondary)
            .lineLimit(1)
            .fixedSize()
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("GNOMAD")
    .accessibilityAddTraits(.isHeader)
  }
}
