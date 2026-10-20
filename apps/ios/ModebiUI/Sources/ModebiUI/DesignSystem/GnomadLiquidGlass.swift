import SwiftUI

/// GNOMAD's take on Apple's Liquid Glass: hued, frosted material rather
/// than Apple's clear/reflective look -- a thin blur base tinted with a
/// GNOMAD OS palette color, not a colorless pane. Scoped to buttons and
/// floating chrome (the Node); cards stay opaque per `GnomadCardBackground`'s
/// existing rule (spec 2.3: opaque text surfaces for contrast).
public struct GnomadLiquidGlass<Tint: ShapeStyle>: ViewModifier {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var tint: Tint
  var opaqueFallback: Color
  var cornerRadius: CGFloat
  var tintOpacity: Double

  public init(tint: Tint, opaqueFallback: Color, cornerRadius: CGFloat, tintOpacity: Double = 0.28) {
    self.tint = tint
    self.opaqueFallback = opaqueFallback
    self.cornerRadius = cornerRadius
    self.tintOpacity = tintOpacity
  }

  public func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    content.background {
      if reduceTransparency {
        // No blur at all when the setting is on (spec 15): a flat, opaque
        // fill in the same hue family as the glass it replaces.
        shape.fill(opaqueFallback.opacity(0.9))
      } else {
        ZStack {
          shape.fill(.ultraThinMaterial)
          shape.fill(tint.opacity(tintOpacity))
          shape.strokeBorder(
            LinearGradient(
              colors: [.white.opacity(0.35), .clear],
              startPoint: .top,
              endPoint: .center
            ),
            lineWidth: 1
          )
        }
      }
    }
  }
}

public extension View {
  /// Applies GNOMAD's hued frosted-glass background: `.ultraThinMaterial`
  /// tinted with `tint` (a flat color or gradient), plus a top-edge
  /// highlight. Falls back to an opaque flat `opaqueFallback` fill when
  /// Reduce Transparency is on.
  func gnomadLiquidGlass<Tint: ShapeStyle>(
    tint: Tint,
    opaqueFallback: Color,
    cornerRadius: CGFloat,
    tintOpacity: Double = 0.28
  ) -> some View {
    modifier(GnomadLiquidGlass(tint: tint, opaqueFallback: opaqueFallback, cornerRadius: cornerRadius, tintOpacity: tintOpacity))
  }
}
