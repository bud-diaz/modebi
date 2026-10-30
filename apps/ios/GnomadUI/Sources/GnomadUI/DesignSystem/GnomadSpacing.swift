import Foundation

/// Spacing scale (docs/gnomad-redesign-spec.md section 4.1), in points.
public enum GnomadSpacing {
  public static let s1: CGFloat = 4
  public static let s2: CGFloat = 8
  public static let s3: CGFloat = 12
  public static let s4: CGFloat = 16
  public static let s5: CGFloat = 20
  public static let s6: CGFloat = 24
  public static let s8: CGFloat = 32
  public static let s10: CGFloat = 40
  public static let s12: CGFloat = 48

  /// Outer horizontal padding for dashboard screens (spec 7.2).
  public static let screenGutter: CGFloat = s5
  /// Minimum interactive hit target (spec 4.3).
  public static let hitTarget: CGFloat = 44

  // Legacy names from the first redesign pass.
  public static let xSmall: CGFloat = s1
  public static let small: CGFloat = s2
  public static let medium: CGFloat = s3
  public static let large: CGFloat = s5
  public static let xLarge: CGFloat = s6
}
