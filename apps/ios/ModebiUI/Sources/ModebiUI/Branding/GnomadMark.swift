import SwiftUI

/// The GNOMAD primary mark: the "Living Terminal" mascot's hood silhouette
/// alone (docs/redesign_concept.md section 2) -- a compact, rounded shape
/// with an asymmetric lower curve hinting at a lowercase "g", a dark inset
/// face, and two small detached feet. No arms, no gradients, no literal
/// pointy hat.
///
/// This is the mark used constantly (nav, Node, in-app chrome); the full
/// illustrated mascot with idle/curious/success/disconnected states is
/// separate, later, deferred work (section 2: "do not place the full
/// mascot on every screen").
public struct GnomadMark: View {
  public enum Style {
    /// Hood in Muted Plum, feet in Lavender/Tangerine, face in Deep Aubergine.
    case full
    /// Single flat color -- small controls, accessibility, system surfaces.
    case monochrome(Color)
  }

  var style: Style
  /// The `>_` glyph only reads at larger sizes; per spec it should
  /// "survive small sizes or simplify to a single glyph" -- callers using
  /// the mark at Node-collapsed-button scale should pass `false`.
  var showsFace: Bool

  public init(style: Style = .full, showsFace: Bool = true) {
    self.style = style
    self.showsFace = showsFace
  }

  public var body: some View {
    GeometryReader { geometry in
      let size = min(geometry.size.width, geometry.size.height)
      ZStack {
        HoodShape()
          .fill(hoodColor)
          .frame(width: size, height: size * 0.86)
          .position(x: size / 2, y: size * 0.43)

        if showsFace {
          RoundedRectangle(cornerRadius: size * 0.08, style: .continuous)
            .fill(faceColor)
            .frame(width: size * 0.46, height: size * 0.28)
            .overlay {
              Text(">_")
                .font(.system(size: size * 0.15, weight: .bold, design: .monospaced))
                .foregroundStyle(hoodColor)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            }
            .position(x: size * 0.52, y: size * 0.4)
        }

        Capsule()
          .fill(footColor(primary: true))
          .frame(width: size * 0.16, height: size * 0.09)
          .position(x: size * 0.35, y: size * 0.92)

        Capsule()
          .fill(footColor(primary: false))
          .frame(width: size * 0.14, height: size * 0.08)
          .position(x: size * 0.65, y: size * 0.94)
      }
    }
    .aspectRatio(1, contentMode: .fit)
  }

  private var hoodColor: Color {
    switch style {
    case .full: GnomadPalette.surface
    case .monochrome(let color): color
    }
  }

  private var faceColor: Color {
    switch style {
    case .full: GnomadPalette.background
    case .monochrome(let color): color.opacity(0.35)
    }
  }

  private func footColor(primary: Bool) -> Color {
    switch style {
    case .full: primary ? GnomadPalette.secondary : GnomadPalette.primary
    case .monochrome(let color): color
    }
  }
}

/// The hood's silhouette: two conventionally rounded top corners, and one
/// elongated, asymmetric lower curve (shorter on the right, longer on the
/// left) hinting at a lowercase "g" descender without drawing one literally.
private struct HoodShape: Shape {
  func path(in rect: CGRect) -> Path {
    let r = rect.width * 0.3
    var path = Path()
    path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
    path.addArc(
      center: CGPoint(x: rect.maxX - r, y: rect.minY + r),
      radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false
    )
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r * 0.5))
    path.addQuadCurve(
      to: CGPoint(x: rect.midX + rect.width * 0.05, y: rect.maxY),
      control: CGPoint(x: rect.maxX, y: rect.maxY)
    )
    path.addQuadCurve(
      to: CGPoint(x: rect.minX, y: rect.maxY - r * 1.4),
      control: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.maxY)
    )
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
    path.addArc(
      center: CGPoint(x: rect.minX + r, y: rect.minY + r),
      radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
    )
    path.closeSubpath()
    return path
  }
}
