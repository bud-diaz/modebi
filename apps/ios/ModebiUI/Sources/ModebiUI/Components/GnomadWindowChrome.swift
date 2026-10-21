import SwiftUI

/// Ubuntu/Yaru-style window chrome: a title bar with left-aligned traffic-light
/// dots (close, minimize, maximize) above arbitrary content, used to dress
/// Machines/Activity/Settings sections up as little app windows. Which dots
/// are interactive varies per call site -- a `nil` action renders a dot that
/// is genuinely non-pressable (a plain `View`, not a disabled `Button`), not
/// just visually dimmed.
enum GnomadWindowButtonKind {
  case close, minimize, maximize

  var systemImage: String {
    switch self {
    case .close: "xmark"
    case .minimize: "minus"
    case .maximize: "arrow.up.left.and.arrow.down.right"
    }
  }

  /// Tint when the dot has a real action. Close reads as destructive,
  /// minimize as the primary/orange working control, maximize as a
  /// lavender accent (defined for completeness; nothing uses it yet).
  var activeColor: Color {
    switch self {
    case .close: GnomadPalette.danger
    case .minimize: GnomadPalette.primary
    case .maximize: GnomadPalette.secondary
    }
  }

  var accessibilityLabel: String {
    switch self {
    case .close: "Close"
    case .minimize: "Minimize"
    case .maximize: "Full screen"
    }
  }
}

/// A single ~12pt traffic-light dot. `action: nil` renders an inert, grey
/// dot with no `Button` wrapper at all.
struct GnomadWindowDot: View {
  var kind: GnomadWindowButtonKind
  var action: (() -> Void)?

  var body: some View {
    if let action {
      Button(action: action) {
        glyph
          .foregroundStyle(GnomadPalette.bg)
          .frame(width: 12, height: 12)
          .background(kind.activeColor, in: Circle())
          .frame(width: GnomadSpacing.hitTarget, height: GnomadSpacing.hitTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(kind.accessibilityLabel)
    } else {
      glyph
        .foregroundStyle(GnomadPalette.textMuted.opacity(0.7))
        .frame(width: 12, height: 12)
        .background(GnomadPalette.border, in: Circle())
        .accessibilityHidden(true)
    }
  }

  private var glyph: some View {
    Image(systemName: kind.systemImage)
      .font(.system(size: 6, weight: .bold))
  }
}

/// Title bar: close/minimize/maximize dots in Ubuntu/Yaru left-to-right
/// order, then the window's title.
struct GnomadWindowTitleBar: View {
  var title: String
  var font: Font = GnomadTypography.eyebrow
  var close: (() -> Void)?
  var minimize: (() -> Void)?
  var maximize: (() -> Void)?

  var body: some View {
    HStack(spacing: GnomadSpacing.s2) {
      GnomadWindowDot(kind: .close, action: close)
            .padding(.trailing, -GnomadSpacing.s2)
      GnomadWindowDot(kind: .minimize, action: minimize)
            .padding(.trailing, -GnomadSpacing.s2)
      GnomadWindowDot(kind: .maximize, action: maximize)
      Text(title)
        .font(font)
        .tracking(GnomadTypography.eyebrowTracking)
        .foregroundStyle(GnomadPalette.textSecondary)
        .lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, GnomadSpacing.s3)
    .frame(height: 36)
    .background(GnomadPalette.surfaceDeep)
  }
}

/// A section styled as an Ubuntu app window: the title bar above `content`,
/// clipped to the standard card radius with the usual hairline border.
struct GnomadWindowCard<Content: View>: View {
  var title: String
  var titleFont: Font = GnomadTypography.eyebrow
  var close: (() -> Void)?
  var minimize: (() -> Void)?
  var maximize: (() -> Void)?
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      GnomadWindowTitleBar(title: title, font: titleFont, close: close, minimize: minimize, maximize: maximize)
      Rectangle()
        .fill(GnomadPalette.border.opacity(0.55))
        .frame(height: 1)
      content
    }
    .clipShape(RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous)
        .strokeBorder(GnomadPalette.border.opacity(0.55), lineWidth: 1)
    }
  }
}
