import SwiftUI

/// Rounded rect with one chamfered ("interrupted") corner, expressing the
/// redesign's "Adaptive Geometry" language (docs/redesign_concept.md
/// section 5: "cards are rounded rectangles with one subtle unconventional
/// corner or geometric interruption"). Three corners stay conventionally
/// rounded so the fourth reads as a deliberate accent, not a mistake.
public struct AdaptiveGeometryCardShape: InsettableShape {
  public var cornerRadius: CGFloat
  public var chamferLength: CGFloat
  private var insetAmount: CGFloat = 0

  public init(cornerRadius: CGFloat = GnomadRadius.card, chamferLength: CGFloat = 16) {
    self.cornerRadius = cornerRadius
    self.chamferLength = chamferLength
  }

  public func inset(by amount: CGFloat) -> some InsettableShape {
    var copy = self
    copy.insetAmount += amount
    return copy
  }

  public func path(in rect: CGRect) -> Path {
    let bounds = rect.insetBy(dx: insetAmount, dy: insetAmount)
    let maxCorner = min(bounds.width, bounds.height) / 2
    let r = min(cornerRadius, maxCorner)
    let c = min(chamferLength, maxCorner)

    var path = Path()
    path.move(to: CGPoint(x: bounds.minX + r, y: bounds.minY))
    path.addLine(to: CGPoint(x: bounds.maxX - r, y: bounds.minY))
    path.addArc(
      center: CGPoint(x: bounds.maxX - r, y: bounds.minY + r),
      radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false
    )
    // Chamfered (cut, not rounded) bottom-trailing corner -- the "geometric
    // interruption."
    path.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY - c))
    path.addLine(to: CGPoint(x: bounds.maxX - c, y: bounds.maxY))
    path.addLine(to: CGPoint(x: bounds.minX + r, y: bounds.maxY))
    path.addArc(
      center: CGPoint(x: bounds.minX + r, y: bounds.maxY - r),
      radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false
    )
    path.addLine(to: CGPoint(x: bounds.minX, y: bounds.minY + r))
    path.addArc(
      center: CGPoint(x: bounds.minX + r, y: bounds.minY + r),
      radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
    )
    path.closeSubpath()
    return path
  }
}
