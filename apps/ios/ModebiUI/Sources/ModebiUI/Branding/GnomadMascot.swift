import SwiftUI

/// Expression/state variants of the Living Terminal mascot
/// (docs/gnomad-redesign-spec.md section 5.2). All share one hood shape,
/// palette and proportions -- never six unrelated characters.
public enum GnomadExpression: Sendable {
  /// `>_`, neutral, feet level. Brand master.
  case neutral
  /// Slight lean, alternating feet, short tangerine motion strokes. Searching.
  case walking
  /// Leans forward, tangerine celebration marks. Machine found / success.
  case happy
  /// Small lavender `?` above the right side. Help / onboarding.
  case curious
  /// Closed-eye arcs -- the only variant with eyes. Idle / inactive.
  case sleepy
  /// Small worried face, slight droop. Empty state / recoverable error.
  case sad
}

/// The Living Terminal mascot: a gradient hood that is its whole body, a
/// near-black face cavity with a white `>_` prompt, and two detached feet
/// (spec 5.1). No arms, no mouth, no literal gnome.
///
/// Geometry is the spec's 128 x 128 unit master, shared verbatim with
/// `scripts/gnomad_brand_assets.py` (SVG masters + app icon) and the native
/// Node symbol in `ModebiFreeRDPDiagnosticSessionViewController.m`. Change
/// all three together.
///
/// Responsive rule (spec 5.1): under 32pt the hood + an enlarged prompt; 32 to
/// 63pt hood + prompt; 64pt and above the complete mascot with feet. Pass
/// `showsFeet` to override.
public struct GnomadMascot: View {
  public enum Palette: Sendable {
    /// Hood gradient, black face, ivory prompt, lavender/tangerine feet.
    case brand
    /// Single flat color for monochrome lockups.
    case monochrome(Color)
  }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var expression: GnomadExpression
  var palette: Palette
  var showsFeet: Bool?
  var animated: Bool
  var accessibilityText: String?

  /// - Parameters:
  ///   - accessibilityLabel: `nil` marks the mascot decorative (hidden from
  ///     VoiceOver), which is the right default next to a text heading.
  public init(
    _ expression: GnomadExpression = .neutral,
    palette: Palette = .brand,
    showsFeet: Bool? = nil,
    animated: Bool = false,
    accessibilityLabel: String? = nil
  ) {
    self.expression = expression
    self.palette = palette
    self.showsFeet = showsFeet
    self.animated = animated
    self.accessibilityText = accessibilityLabel
  }

  public var body: some View {
    TimelineView(.animation(minimumInterval: 0.35, paused: !animated || reduceMotion)) { timeline in
      let step = animated && !reduceMotion
        ? Int(timeline.date.timeIntervalSinceReferenceDate / 0.35) % 2
        : 0
      Canvas { context, size in
        draw(in: &context, size: size, step: step)
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .accessibilityElement()
    .accessibilityLabel(accessibilityText ?? "")
    .accessibilityHidden(accessibilityText == nil)
  }

  // MARK: Drawing

  private func draw(in context: inout GraphicsContext, size: CGSize, step: Int) {
    let side = min(size.width, size.height)
    let feet = showsFeet ?? (side >= 64)
    let enlargePrompt = side < 32

    // With feet, map the full 128-unit grid. Without, crop to the hood's
    // padded bounds so the symbol fills its frame.
    let viewBox = feet
      ? CGRect(x: 0, y: 0, width: 128, height: 128)
      : CGRect(x: 15, y: 8, width: 98, height: 98)
    let scale = side / viewBox.width
    let origin = CGPoint(
      x: (size.width - side) / 2 - viewBox.minX * scale,
      y: (size.height - side) / 2 - viewBox.minY * scale
    )
    let grid = CGAffineTransform(translationX: origin.x, y: origin.y).scaledBy(x: scale, y: scale)

    let pose = Self.pose(for: expression)
    let body = CGAffineTransform(translationX: 64, y: 104 + pose.dy)
      .rotated(by: pose.rotation * .pi / 180)
      .translatedBy(x: -64, y: -104)
      .concatenating(grid)

    let hood = Self.hoodPath().applying(body)
    switch palette {
    case .brand:
      let bounds = hood.boundingRect
      context.fill(hood, with: .linearGradient(
        Self.hoodGradient,
        startPoint: CGPoint(x: bounds.maxX, y: bounds.minY),
        endPoint: CGPoint(x: bounds.minX, y: bounds.maxY)
      ))
    case .monochrome(let color):
      context.fill(hood, with: .color(color))
    }

    context.fill(Self.facePath().applying(body), with: .color(faceColor))
    drawFace(in: &context, transform: body, scale: scale, enlarge: enlargePrompt)

    if feet {
      for foot in Self.feet(for: expression, step: step) {
        let rect = CGRect(x: foot.cx - foot.rx, y: foot.cy - foot.ry, width: foot.rx * 2, height: foot.ry * 2)
        context.fill(Path(ellipseIn: rect).applying(grid), with: .color(footColor(foot.isLeft)))
      }
      drawAccents(in: &context, transform: grid, scale: scale)
    }
  }

  private func drawFace(in context: inout GraphicsContext, transform: CGAffineTransform, scale: CGFloat, enlarge: Bool) {
    let ink = inkColor
    switch expression {
    case .sleepy:
      var eyes = Path()
      eyes.move(to: CGPoint(x: 49, y: 70)); eyes.addQuadCurve(to: CGPoint(x: 61, y: 70), control: CGPoint(x: 55, y: 76))
      eyes.move(to: CGPoint(x: 69, y: 70)); eyes.addQuadCurve(to: CGPoint(x: 81, y: 70), control: CGPoint(x: 75, y: 76))
      context.stroke(eyes.applying(transform), with: .color(ink), style: StrokeStyle(lineWidth: 4 * scale, lineCap: .round))
    case .sad:
      context.fill(Path(ellipseIn: CGRect(x: 51.8, y: 64.8, width: 6.4, height: 6.4)).applying(transform), with: .color(ink))
      context.fill(Path(ellipseIn: CGRect(x: 71.8, y: 64.8, width: 6.4, height: 6.4)).applying(transform), with: .color(ink))
      var mouth = Path()
      mouth.move(to: CGPoint(x: 58, y: 83)); mouth.addQuadCurve(to: CGPoint(x: 72, y: 83), control: CGPoint(x: 65, y: 77))
      context.stroke(mouth.applying(transform), with: .color(ink), style: StrokeStyle(lineWidth: 4 * scale, lineCap: .round))
    default:
      // Under 32pt the prompt is scaled up ~25% around the face centre so it
      // stays legible (spec 5.1 responsive rule).
      let promptTransform = enlarge
        ? CGAffineTransform(translationX: 64, y: 70).scaledBy(x: 1.25, y: 1.25).translatedBy(x: -64, y: -70).concatenating(transform)
        : transform
      var prompt = Path()
      prompt.move(to: CGPoint(x: 51, y: 63)); prompt.addLine(to: CGPoint(x: 59, y: 70)); prompt.addLine(to: CGPoint(x: 51, y: 77))
      prompt.move(to: CGPoint(x: 63, y: 78)); prompt.addLine(to: CGPoint(x: 76, y: 78))
      let width = 5.5 * scale * (enlarge ? 1.25 : 1)
      context.stroke(prompt.applying(promptTransform), with: .color(ink),
                     style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
  }

  private func drawAccents(in context: inout GraphicsContext, transform: CGAffineTransform, scale: CGFloat) {
    let style = StrokeStyle(lineWidth: 3.5 * scale, lineCap: .round)
    switch expression {
    case .walking:
      var strokes = Path()
      strokes.move(to: CGPoint(x: 104, y: 44)); strokes.addLine(to: CGPoint(x: 114, y: 40))
      strokes.move(to: CGPoint(x: 106, y: 54)); strokes.addLine(to: CGPoint(x: 118, y: 54))
      strokes.move(to: CGPoint(x: 104, y: 64)); strokes.addLine(to: CGPoint(x: 114, y: 68))
      context.stroke(strokes.applying(transform), with: .color(accentWarm), style: style)
    case .happy:
      var marks = Path()
      marks.move(to: CGPoint(x: 108, y: 86)); marks.addLine(to: CGPoint(x: 116, y: 82))
      marks.move(to: CGPoint(x: 110, y: 96)); marks.addLine(to: CGPoint(x: 119, y: 97))
      marks.move(to: CGPoint(x: 104, y: 76)); marks.addLine(to: CGPoint(x: 110, y: 69))
      context.stroke(marks.applying(transform), with: .color(accentWarm), style: style)
    case .curious:
      var question = Path()
      question.move(to: CGPoint(x: 99, y: 13))
      question.addCurve(to: CGPoint(x: 110, y: 13), control1: CGPoint(x: 99, y: 6), control2: CGPoint(x: 110, y: 6))
      question.addCurve(to: CGPoint(x: 104, y: 23), control1: CGPoint(x: 110, y: 18), control2: CGPoint(x: 104, y: 18))
      context.stroke(question.applying(transform), with: .color(accentCool), style: style)
      context.fill(Path(ellipseIn: CGRect(x: 101.8, y: 26.8, width: 4.4, height: 4.4)).applying(transform), with: .color(accentCool))
    default:
      break
    }
  }

  // MARK: Colors

  private var faceColor: Color {
    switch palette {
    case .brand: GnomadPalette.black
    case .monochrome: GnomadPalette.bg
    }
  }

  private var inkColor: Color {
    switch palette {
    case .brand: .white
    case .monochrome(let color): color
    }
  }

  private func footColor(_ isLeft: Bool) -> Color {
    switch palette {
    case .brand: isLeft ? GnomadPalette.secondary : GnomadPalette.primary
    case .monochrome(let color): color
    }
  }

  private var accentWarm: Color {
    if case .monochrome(let color) = palette { return color }
    return GnomadPalette.primary
  }

  private var accentCool: Color {
    if case .monochrome(let color) = palette { return color }
    return GnomadPalette.secondary
  }

  // MARK: Geometry (128-unit master)

  static var hoodGradient: Gradient { Gradient(stops: [
    .init(color: Color(hex: 0xFFD09A), location: 0),
    .init(color: Color(hex: 0xFF9A55), location: 0.37),
    .init(color: Color(hex: 0xEF8269), location: 0.62),
    .init(color: Color(hex: 0xB6A3E3), location: 1),
  ]) }

  static func hoodPath() -> Path {
    var p = Path()
    p.move(to: CGPoint(x: 67, y: 10))
    p.addCurve(to: CGPoint(x: 89, y: 27), control1: CGPoint(x: 77, y: 10), control2: CGPoint(x: 83, y: 17))
    p.addCurve(to: CGPoint(x: 107, y: 78), control1: CGPoint(x: 99, y: 43), control2: CGPoint(x: 107, y: 61))
    p.addCurve(to: CGPoint(x: 80, y: 104), control1: CGPoint(x: 107, y: 95), control2: CGPoint(x: 96, y: 104))
    p.addLine(to: CGPoint(x: 50, y: 104))
    p.addCurve(to: CGPoint(x: 21, y: 80), control1: CGPoint(x: 32, y: 104), control2: CGPoint(x: 21, y: 95))
    p.addCurve(to: CGPoint(x: 45, y: 27), control1: CGPoint(x: 21, y: 63), control2: CGPoint(x: 31, y: 44))
    p.addCurve(to: CGPoint(x: 67, y: 10), control1: CGPoint(x: 52, y: 18), control2: CGPoint(x: 58, y: 10))
    p.closeSubpath()
    return p
  }

  static func facePath() -> Path {
    var p = Path()
    p.move(to: CGPoint(x: 65, y: 42))
    p.addCurve(to: CGPoint(x: 92, y: 76), control1: CGPoint(x: 77, y: 42), control2: CGPoint(x: 92, y: 61))
    p.addCurve(to: CGPoint(x: 75, y: 91), control1: CGPoint(x: 92, y: 86), control2: CGPoint(x: 85, y: 91))
    p.addLine(to: CGPoint(x: 55, y: 91))
    p.addCurve(to: CGPoint(x: 38, y: 76), control1: CGPoint(x: 45, y: 91), control2: CGPoint(x: 38, y: 85))
    p.addCurve(to: CGPoint(x: 65, y: 42), control1: CGPoint(x: 38, y: 61), control2: CGPoint(x: 53, y: 42))
    p.closeSubpath()
    return p
  }

  private struct Pose {
    var rotation: CGFloat
    var dy: CGFloat
  }

  private static func pose(for expression: GnomadExpression) -> Pose {
    switch expression {
    case .walking: Pose(rotation: -6, dy: 0)
    case .happy: Pose(rotation: 5, dy: 0)
    case .sleepy: Pose(rotation: 0, dy: 3)
    case .sad: Pose(rotation: 4, dy: 2)
    case .neutral, .curious: Pose(rotation: 0, dy: 0)
    }
  }

  private struct Foot {
    var cx: CGFloat, cy: CGFloat, rx: CGFloat, ry: CGFloat
    var isLeft: Bool
  }

  private static func feet(for expression: GnomadExpression, step: Int) -> [Foot] {
    if expression == .walking {
      // Alternating stride; `step` only advances when animation is allowed.
      return step == 0
        ? [Foot(cx: 40, cy: 111, rx: 8, ry: 5.5, isLeft: true), Foot(cx: 88, cy: 115, rx: 8.5, ry: 5.5, isLeft: false)]
        : [Foot(cx: 44, cy: 115, rx: 8, ry: 5.5, isLeft: true), Foot(cx: 84, cy: 111, rx: 8.5, ry: 5.5, isLeft: false)]
    }
    return [Foot(cx: 45, cy: 114, rx: 8, ry: 5.5, isLeft: true), Foot(cx: 85, cy: 112.5, rx: 8.5, ry: 5.5, isLeft: false)]
  }
}
