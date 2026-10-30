import SwiftUI

/// Rounded rect with an optional chamfered ("interrupted") bottom-trailing
/// corner. docs/gnomad-redesign-spec.md section 4.2 specifies plain rounded
/// cards, so the chamfer defaults to 0 (a conventional rounded rect); a
/// caller may still opt into the accent corner explicitly.
public struct AdaptiveGeometryCardShape: InsettableShape {
  public var cornerRadius: CGFloat
  public var chamferLength: CGFloat
  private var insetAmount: CGFloat = 0

  public init(cornerRadius: CGFloat = GnomadRadius.card, chamferLength: CGFloat = 0) {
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
