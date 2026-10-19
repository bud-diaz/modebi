import Foundation

/// Corner radii (docs/gnomad-redesign-spec.md section 4.2).
public enum GnomadRadius {
  /// Small chips and compact icon tiles.
  public static let chip: CGFloat = 10
  /// Text fields (spec 12.3).
  public static let field: CGFloat = 12
  /// Standard buttons.
  public static let button: CGFloat = 14
  /// Machine cards and grouped Setup cards.
  public static let card: CGFloat = 20
  /// Larger panels.
  public static let panel: CGFloat = 24

  // Legacy names from the first redesign pass.
  public static let small: CGFloat = chip
  public static let large: CGFloat = panel
}
