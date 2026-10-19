import SwiftUI

/// Reusable mascot-led status states (docs/gnomad-redesign-spec.md section
/// 13) -- one component, not six hard-coded screens. Copy is the spec's
/// exact approved text; `<HOST>` is always a sanitized, length-limited name.
struct StatusIllustration: View {
  enum Kind: Equatable {
    case empty
    case searching
    case found
    case adapting
    case success
    /// `isRetrying` must reflect whether a retry is *actually* running:
    /// "Reconnecting..." is shown only then (spec 13).
    case disconnected(isRetrying: Bool)
    /// Activity with no history yet (spec 12.1).
    case noHistory
  }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var kind: Kind
  var hostName: String = "Machine"
  /// Narrow or keyboard-heavy layouts can hide the art (spec 13).
  var showsArt: Bool = true
  var mascotSize: CGFloat = 104
  /// Replaces the default supporting line (e.g. a specific error reason).
  var detail: String?

  var body: some View {
    VStack(spacing: GnomadSpacing.s4) {
      if showsArt {
        art
          .frame(height: mascotSize)
          .accessibilityHidden(true)
      }
      VStack(spacing: GnomadSpacing.s2) {
        Text(heading)
          .font(GnomadTypography.geist(22, weight: .bold, relativeTo: .title2))
          .tracking(-0.3)
          .foregroundStyle(GnomadPalette.text)
          .accessibilityAddTraits(.isHeader)
        if let line = detail ?? supporting {
          Text(line)
            .font(GnomadTypography.body)
            .foregroundStyle(GnomadPalette.textSecondary)
        }
      }
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }

  // MARK: Copy (spec 13 table)

  private var heading: String {
    switch kind {
    case .empty: "Your desk is looking a little empty."
    case .searching: "Locating machine..."
    case .found: "\(hostName) found."
    case .adapting: "Adapting desktop..."
    case .success: "You're not at your desk."
    case .disconnected: "Looks like your desktop stayed behind."
    case .noHistory: "No recent sessions yet."
    }
  }

  private var supporting: String? {
    switch kind {
    case .empty: "Add a machine to take your desktop somewhere else."
    case .searching: "Searching for your saved machine."
    case .found: "Establishing a connection."
    case .adapting: "Preparing your screen and input."
    case .success: "Welcome back."
    case .disconnected(let isRetrying): isRetrying ? "Reconnecting..." : nil
    case .noHistory: "Sessions you start from Machines will show up here."
    }
  }

  // MARK: Art

  @ViewBuilder
  private var art: some View {
    switch kind {
    case .empty:
      HStack(alignment: .bottom, spacing: 4) {
        mascot(.sad)
        EmptyDesktopProp().frame(width: mascotSize * 0.95, height: mascotSize * 0.7)
      }
    case .searching:
      HStack(alignment: .center, spacing: 0) {
        mascot(.walking, animated: true)
        Image(systemName: "magnifyingglass")
          .font(.system(size: mascotSize * 0.32, weight: .semibold))
          .foregroundStyle(GnomadPalette.secondary)
      }
    case .found:
      HStack(alignment: .bottom, spacing: 6) {
        mascot(.happy)
        MachineTileProp().frame(width: mascotSize * 0.5, height: mascotSize * 0.42)
      }
    case .adapting:
      HStack(alignment: .bottom, spacing: 6) {
        mascot(.neutral)
        PortraitFrameProp(glows: false).frame(width: mascotSize * 0.42, height: mascotSize * 0.72)
      }
    case .success:
      HStack(alignment: .bottom, spacing: 6) {
        mascot(.happy)
        PortraitFrameProp(glows: true).frame(width: mascotSize * 0.46, height: mascotSize * 0.8)
      }
    case .disconnected:
      HStack(alignment: .center, spacing: 6) {
        mascot(.sleepy)
        Image(systemName: "powerplug")
          .font(.system(size: mascotSize * 0.3, weight: .regular))
          .foregroundStyle(GnomadPalette.secondary)
          .rotationEffect(.degrees(-30))
      }
    case .noHistory:
      mascot(.sleepy)
    }
  }

  private func mascot(_ expression: GnomadExpression, animated: Bool = false) -> some View {
    GnomadMascot(expression, showsFeet: true, animated: animated && !reduceMotion)
      .frame(width: mascotSize, height: mascotSize)
  }
}

// MARK: Props -- simple outlined vector props in the brand palette.

struct EmptyDesktopProp: View {
  var body: some View {
    RoundedRectangle(cornerRadius: 10, style: .continuous)
      .strokeBorder(GnomadPalette.secondary.opacity(0.7), lineWidth: 1.5)
      .background(GnomadPalette.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      .overlay(alignment: .bottomTrailing) {
        Image(systemName: "rectangle.dashed")
          .font(.system(size: 12))
          .foregroundStyle(GnomadPalette.textMuted)
          .padding(6)
      }
  }
}

struct MachineTileProp: View {
  var body: some View {
    RoundedRectangle(cornerRadius: 8, style: .continuous)
      .fill(GnomadPalette.surfaceRaised)
      .overlay {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .strokeBorder(GnomadPalette.secondary.opacity(0.6), lineWidth: 1.5)
      }
      .overlay {
        Image(systemName: "terminal")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(GnomadPalette.primary)
      }
  }
}

struct PortraitFrameProp: View {
  var glows: Bool

  var body: some View {
    RoundedRectangle(cornerRadius: 8, style: .continuous)
      .fill(glows ? AnyShapeStyle(LinearGradient(
        colors: [GnomadPalette.primary.opacity(0.9), GnomadPalette.primary.opacity(0.25)],
        startPoint: .top, endPoint: .bottom
      )) : AnyShapeStyle(GnomadPalette.surface))
      .overlay {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .strokeBorder(GnomadPalette.secondary.opacity(0.8), lineWidth: 1.5)
      }
      .shadow(color: glows ? GnomadPalette.primary.opacity(0.35) : .clear, radius: 12)
  }
}
