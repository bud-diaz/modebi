import SwiftUI

/// Primary action (spec 2.3/7.3): tangerine gradient, dark `#211A2E` label
/// (never white on orange, spec 2.4), 14pt radius, 48pt tall.
public struct GnomadPrimaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var showsArrow: Bool

  public init(showsArrow: Bool = false) {
    self.showsArrow = showsArrow
  }

  public func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.label
      if showsArrow {
        Image(systemName: "arrow.right")
          .font(.system(size: 14, weight: .bold))
          .accessibilityHidden(true)
      }
    }
    .font(GnomadTypography.button)
    .foregroundStyle(GnomadPalette.onPrimary)
    .frame(maxWidth: .infinity, minHeight: 48)
    .padding(.horizontal, GnomadSpacing.s4)
    .gnomadLiquidGlass(
      tint: GnomadPalette.primaryButtonGradient,
      opaqueFallback: GnomadPalette.primary,
      cornerRadius: GnomadRadius.button,
      tintOpacity: 0.55
    )
    .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
    .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
    .animation(GnomadMotion.fast, value: configuration.isPressed)
    .contentShape(Rectangle())
  }
}

/// Secondary action (spec 8.1 Cancel): plum fill, lavender outline, ivory text.
public struct GnomadSecondaryButtonStyle: ButtonStyle {
  @Environment(\.isEnabled) private var isEnabled

  var tint: Color

  public init(tint: Color = GnomadPalette.text) {
    self.tint = tint
  }

  public func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: GnomadRadius.button, style: .continuous)
    configuration.label
      .font(GnomadTypography.button)
      .foregroundStyle(tint)
      .frame(maxWidth: .infinity, minHeight: 48)
      .padding(.horizontal, GnomadSpacing.s4)
      .gnomadLiquidGlass(
        tint: GnomadPalette.secondary,
        opaqueFallback: GnomadPalette.surface,
        cornerRadius: GnomadRadius.button,
        tintOpacity: configuration.isPressed ? 0.4 : 0.28
      )
      .overlay { shape.strokeBorder(GnomadPalette.secondary.opacity(0.7), lineWidth: 1) }
      .opacity(isEnabled ? 1 : 0.45)
      .animation(GnomadMotion.fast, value: configuration.isPressed)
      .contentShape(Rectangle())
  }
}

public extension ButtonStyle where Self == GnomadPrimaryButtonStyle {
  static var gnomadPrimary: GnomadPrimaryButtonStyle { GnomadPrimaryButtonStyle() }
  static var gnomadConnect: GnomadPrimaryButtonStyle { GnomadPrimaryButtonStyle(showsArrow: true) }
}

public extension ButtonStyle where Self == GnomadSecondaryButtonStyle {
  static var gnomadSecondary: GnomadSecondaryButtonStyle { GnomadSecondaryButtonStyle() }
}
