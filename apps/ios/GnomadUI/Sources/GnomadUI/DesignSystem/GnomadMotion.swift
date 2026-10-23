import SwiftUI

/// Motion tokens (docs/gnomad-redesign-spec.md section 14.2). Every token has
/// a Reduce Motion variant: a fade no longer than 150ms, per section 14.2's
/// "replace large translations, rotations, and morphs with fades of ≤150ms".
public enum GnomadMotion {
  /// Press feedback, icon tint. 120ms ease-out.
  public static var fast: Animation { Animation.easeOut(duration: 0.12) }
  /// Card transitions, menu show/hide. 220ms ease-in-out.
  public static var standard: Animation { Animation.easeInOut(duration: 0.22) }
  /// Node expansion. 280ms, low overshoot.
  public static var expand: Animation { Animation.spring(response: 0.28, dampingFraction: 0.86) }
  /// Desktop frame morph. 450ms ease-in-out.
  public static var scene: Animation { Animation.easeInOut(duration: 0.45) }
  /// One-time mascot gestures.
  public static var status: Animation { Animation.easeInOut(duration: 0.75) }
  /// The Reduce Motion substitute for any of the above.
  public static var reducedFade: Animation { Animation.easeOut(duration: 0.15) }

  public static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation {
    reduceMotion ? reducedFade : animation
  }
}
