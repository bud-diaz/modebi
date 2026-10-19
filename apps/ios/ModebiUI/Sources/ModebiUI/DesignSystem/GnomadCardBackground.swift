import SwiftUI

/// Material weight encodes hierarchy: `.structural` surfaces (the panel
/// that contains other controls) read heavier/darker; `.interactive`
/// surfaces (a control living inside one) stay lighter. Never nest two
/// `.interactive` surfaces -- legibility collapses when translucent layers
/// stack directly on each other.
public enum GnomadMaterialTier {
  case structural
  case interactive
}

public struct GnomadCardBackground: ViewModifier {
  var tier: GnomadMaterialTier
  var shape: AdaptiveGeometryCardShape

  public init(tier: GnomadMaterialTier = .structural, shape: AdaptiveGeometryCardShape = AdaptiveGeometryCardShape()) {
    self.tier = tier
    self.shape = shape
  }

  public func body(content: Content) -> some View {
    content.background {
      shape
        .fill(GnomadPalette.surface.opacity(tier == .structural ? 0.92 : 0.55))
        .background(.ultraThinMaterial, in: shape)
    }
  }
}

public extension View {
  /// Applies the GNOMAD OS card surface (Muted Plum over an `.ultraThinMaterial`
  /// blur) in an `AdaptiveGeometryCardShape`.
  func gnomadCardBackground(
    tier: GnomadMaterialTier = .structural,
    cornerRadius: CGFloat = GnomadRadius.card
  ) -> some View {
    modifier(GnomadCardBackground(tier: tier, shape: AdaptiveGeometryCardShape(cornerRadius: cornerRadius)))
  }
}
