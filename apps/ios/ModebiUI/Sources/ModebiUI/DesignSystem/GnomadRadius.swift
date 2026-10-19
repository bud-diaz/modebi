import Foundation

/// Named corner radii, replacing the magic numbers (18, 14, ...) repeated
/// across Home/Desktop/Onboarding views.
public enum GnomadRadius {
  /// Small controls: status badges, chips, compact buttons.
  public static let small: CGFloat = 10
  /// Cards, panels, sheets -- the dominant surface radius.
  public static let card: CGFloat = 18
  /// Large containers: onboarding safety card, full-width banners.
  public static let large: CGFloat = 22
}
