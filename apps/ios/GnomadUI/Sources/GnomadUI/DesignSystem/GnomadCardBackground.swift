import SwiftUI

/// Surface level for a card. `.raised` is the highlighted machine card /
/// elevated control (`surfaceRaised`); `.standard` is ordinary grouped
/// content (`surface`); `.subdued` is an offline machine card.
public enum GnomadSurfaceLevel {
  case standard
  case raised
  case subdued
}

/// Legacy alias kept for older call sites: `.structural` maps to the
/// standard surface, `.interactive` to the raised one.
public enum GnomadMaterialTier {
  case structural
  case interactive
}

/// Opaque card surface with a hairline lavender outline (spec 4.3: 1pt
/// `color.border` at 55%). Opaque rather than blurred -- spec 2.3 keeps text
/// surfaces opaque for contrast; blur is optional decoration only.
public struct GnomadCardBackground: ViewModifier {
  var level: GnomadSurfaceLevel
  var cornerRadius: CGFloat
  var isSelected: Bool

  public init(level: GnomadSurfaceLevel = .standard, cornerRadius: CGFloat = GnomadRadius.card, isSelected: Bool = false) {
    self.level = level
    self.cornerRadius = cornerRadius
    self.isSelected = isSelected
  }

  public func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    content
      .background(fill, in: shape)
      .overlay {
        shape.strokeBorder(
          isSelected ? GnomadPalette.borderStrong : GnomadPalette.border.opacity(0.55),
          lineWidth: isSelected ? 1.5 : 1
        )
      }
      .shadow(color: level == .raised ? Color(hex: 0x080510, opacity: 0.28) : .clear, radius: 12, y: 8)
  }

  private var fill: Color {
    switch level {
    case .standard: GnomadPalette.surface
    case .raised: GnomadPalette.surfaceRaised
    case .subdued: GnomadPalette.surface.opacity(0.7)
    }
  }
}

public extension View {
  func gnomadCard(
    _ level: GnomadSurfaceLevel = .standard,
    cornerRadius: CGFloat = GnomadRadius.card,
    isSelected: Bool = false
  ) -> some View {
    modifier(GnomadCardBackground(level: level, cornerRadius: cornerRadius, isSelected: isSelected))
  }

  /// Legacy spelling from the first redesign pass.
  func gnomadCardBackground(
    tier: GnomadMaterialTier = .structural,
    cornerRadius: CGFloat = GnomadRadius.card
  ) -> some View {
    gnomadCard(tier == .structural ? .standard : .raised, cornerRadius: cornerRadius)
  }

  /// Full-bleed GNOMAD background gradient behind a screen.
  func gnomadScreenBackground() -> some View {
    background(GnomadPalette.backgroundGradient.ignoresSafeArea())
  }
}
