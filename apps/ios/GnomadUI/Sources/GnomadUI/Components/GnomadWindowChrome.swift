import SwiftUI

/// Ubuntu/GNOME-style application window chrome (`docs/gnomad-ubuntu-window-delta-spec.md`):
/// a 52pt title bar with substantial circular controls on the **right**, in
/// Ubuntu/Yaru order minus/maximize/close, above a clipped content body.
/// Corrects the first pass's macOS-reading left-aligned traffic-light dots.
public enum GnomadWindowStyle {
  /// Geist semibold title, `GnomadPalette.surface` body.
  case standard
  /// IBM Plex Mono title, deep terminal-aubergine body.
  case terminal
}

/// Explicit per-control behavior instead of inferring "inert" from an
/// optional closure: `.inert` renders a genuinely non-pressable view (no
/// `Button`, excluded from VoiceOver, no gesture attached at all), never
/// just a dimmed/disabled button. `.active` always carries its own
/// accessibility label, since the same control (e.g. minimize) can mean
/// different things at different call sites ("Expand Your Machines" vs.
/// "Clear recent activity").
public enum GnomadWindowControlState {
  case inert
  case active(accessibilityLabel: String, accessibilityHint: String? = nil, action: () -> Void)
}

private enum GnomadWindowControlKind {
  case minimize, maximize, close

  var systemImage: String {
    switch self {
    case .minimize: "minus"
    // Outlined square, never the macOS diagonal-arrow fullscreen glyph.
    case .maximize: "square"
    case .close: "xmark"
    }
  }
}

/// One 35pt circular GNOME-style control. Its *layout* footprint is just
/// the visible circle -- the 44×44pt minimum hit target (spec: "at least
/// 44×44pt even when the visible circle is 36pt") is added via an outward
/// `contentShape` inset instead of an inflated frame, so three adjacent
/// controls don't force ~130pt of extra, mostly-invisible title bar width
/// beyond what the circles themselves need. Neighboring controls' invisible
/// hit regions may overlap slightly at the shared edge; that's an accepted
/// trade-off for packing real 44pt targets into a mobile title bar.
private struct GnomadWindowControlButton: View {
  fileprivate var kind: GnomadWindowControlKind
  var state: GnomadWindowControlState
  /// Close doubles as a destructive "clear" action (Activity) -- rose
  /// rather than tangerine when active.
  var activeTint: Color = GnomadPalette.primary
  var activeGlyphColor: Color = GnomadPalette.bg

  static let visibleDiameter: CGFloat = 35
  private var hitTargetOutset: CGFloat { (GnomadSpacing.hitTarget - Self.visibleDiameter) / 2 }

  var body: some View {
    switch state {
    case .active(let accessibilityLabel, let accessibilityHint, let action):
      Button(action: action) {
        glyph
          .foregroundStyle(activeGlyphColor)
          .frame(width: Self.visibleDiameter, height: Self.visibleDiameter)
          .background(activeTint, in: Circle())
      }
      .buttonStyle(.plain)
      .contentShape(Rectangle().inset(by: -hitTargetOutset))
      .accessibilityLabel(accessibilityLabel)
      .accessibilityHint(accessibilityHint ?? "")
    case .inert:
      glyph
        .foregroundStyle(GnomadPalette.textMuted.opacity(0.75))
        .frame(width: Self.visibleDiameter, height: Self.visibleDiameter)
        .background(GnomadPalette.surfaceDeep, in: Circle())
        .overlay {
          Circle().strokeBorder(GnomadPalette.border.opacity(0.4), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
  }

  private var glyph: some View {
    Image(systemName: kind.systemImage)
      .font(.system(size: 13, weight: .semibold))
  }
}

/// Right-aligned minus/maximize/close cluster -- controls are never placed
/// on the left.
private struct GnomadWindowControlCluster: View {
  var minimize: GnomadWindowControlState
  var maximize: GnomadWindowControlState
  var close: GnomadWindowControlState
  /// Activity's close control clears history, not "closes" the window --
  /// it reads as a destructive/rose control when active, not tangerine.
  var closeIsDestructive: Bool = false

  var body: some View {
    HStack(spacing: 7) {
      GnomadWindowControlButton(kind: .minimize, state: minimize)
      GnomadWindowControlButton(kind: .maximize, state: maximize)
      GnomadWindowControlButton(
        kind: .close,
        state: close,
        activeTint: closeIsDestructive ? GnomadPalette.danger : GnomadPalette.primary,
        activeGlyphColor: closeIsDestructive ? GnomadPalette.black : GnomadPalette.bg
      )
    }
    .padding(.trailing, 9)
  }
}

/// 52pt title bar: title leading-aligned so the full label stays readable
/// (rather than centered and eaten into by symmetric reserve space),
/// controls cluster on the right.
private let gnomadWindowTitleBarHeight: CGFloat = 52

private struct GnomadWindowTitleBar: View {
  var title: String
  var style: GnomadWindowStyle
  var minimize: GnomadWindowControlState
  var maximize: GnomadWindowControlState
  var close: GnomadWindowControlState
  var closeIsDestructive: Bool
  /// Lets tapping the label itself toggle the window, same action as
  /// minimize/maximize -- `nil` means no-op, preserving every other window's
  /// (Activity, Settings' `GnomadGroup`) existing non-interactive label.
  var onTitleTap: (() -> Void)?

  var body: some View {
    HStack(spacing: GnomadSpacing.s3) {
      Text(title)
        .font(titleFont)
        .tracking(style == .terminal ? GnomadTypography.technicalTracking : 0)
        .foregroundStyle(GnomadPalette.text)
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { onTitleTap?() }
        .accessibilityAddTraits(onTitleTap != nil ? [.isHeader, .isButton] : .isHeader)

      GnomadWindowControlCluster(
        minimize: minimize,
        maximize: maximize,
        close: close,
        closeIsDestructive: closeIsDestructive
      )
    }
    .padding(.leading, GnomadSpacing.s4)
    .frame(height: gnomadWindowTitleBarHeight)
    .background(GnomadPalette.surfaceDeep)
  }

  private var titleFont: Font {
    switch style {
    case .standard: GnomadTypography.geist(16, weight: .semibold, relativeTo: .headline)
    case .terminal: GnomadTypography.plexMono(14, weight: .medium, relativeTo: .subheadline)
    }
  }
}

/// A section styled as an Ubuntu/GNOME app window: title bar above clipped,
/// padded content, one continuous outer shape with a hairline border and a
/// restrained raised shadow.
public struct GnomadWindow<Content: View>: View {
  var title: String
  var style: GnomadWindowStyle = .standard
  var minimize: GnomadWindowControlState = .inert
  var maximize: GnomadWindowControlState = .inert
  var close: GnomadWindowControlState = .inert
  /// Only Activity's close is destructive (clears history); every other
  /// window's close is plain chrome.
  var closeIsDestructive: Bool = false
  /// `false` collapses the window to its title bar only -- no divider, no
  /// body, no residual empty strip -- rather than rendering an empty
  /// content area. Settings sections use this for a true open/closed
  /// disclosure (`GnomadGroup`'s `showsContent`).
  var showsContent: Bool = true
  /// Optional: tapping the title label does this, same as minimize/maximize.
  /// Defaults to `nil` so every existing call site is unaffected.
  var onTitleTap: (() -> Void)?
  @ViewBuilder var content: Content

  public init(
    title: String,
    style: GnomadWindowStyle = .standard,
    minimize: GnomadWindowControlState = .inert,
    maximize: GnomadWindowControlState = .inert,
    close: GnomadWindowControlState = .inert,
    closeIsDestructive: Bool = false,
    showsContent: Bool = true,
    onTitleTap: (() -> Void)? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.style = style
    self.minimize = minimize
    self.maximize = maximize
    self.close = close
    self.closeIsDestructive = closeIsDestructive
    self.showsContent = showsContent
    self.onTitleTap = onTitleTap
    self.content = content()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      GnomadWindowTitleBar(
        title: title,
        style: style,
        minimize: minimize,
        maximize: maximize,
        close: close,
        closeIsDestructive: closeIsDestructive,
        onTitleTap: onTitleTap
      )
      if showsContent {
        Rectangle()
          .fill(GnomadPalette.border.opacity(0.4))
          .frame(height: 1)
        content
          .padding(GnomadSpacing.s4)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(bodyBackground)
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous))
    .overlay {
      RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous)
        .strokeBorder(GnomadPalette.border.opacity(0.55), lineWidth: 1)
    }
    .shadow(color: Color(hex: 0x080510, opacity: 0.28), radius: 12, y: 8)
  }

  private var bodyBackground: Color {
    switch style {
    case .standard: GnomadPalette.surface
    case .terminal: GnomadPalette.terminalSurface
    }
  }
}

#Preview("All controls inert") {
  GnomadWindow(title: "About GNOMAD") {
    Text("Version 1.0 (42)")
      .font(GnomadTypography.body)
      .foregroundStyle(GnomadPalette.textSecondary)
  }
  .padding()
  .background(GnomadPalette.bg)
}

#Preview("Active orange minimize") {
  GnomadWindow(
    title: "Your Machines",
    minimize: .active(accessibilityLabel: "Expand Your Machines", action: {})
  ) {
    Text("t640 · Available")
      .font(GnomadTypography.body)
      .foregroundStyle(GnomadPalette.textSecondary)
  }
  .padding()
  .background(GnomadPalette.bg)
}

#Preview("Active rose close/clear") {
  GnomadWindow(
    title: "gnomad@iphone: ~/activity",
    style: .terminal,
    close: .active(accessibilityLabel: "Clear recent activity", action: {}),
    closeIsDestructive: true
  ) {
    Text("gnomad@iphone:~$ connect \"t640\"")
      .font(GnomadTypography.plexMono(13, relativeTo: .footnote))
      .foregroundStyle(GnomadPalette.text)
  }
  .padding()
  .background(GnomadPalette.bg)
}

#Preview("Terminal style") {
  GnomadWindow(title: "gnomad@iphone: ~/activity", style: .terminal) {
    VStack(alignment: .leading, spacing: 4) {
      Text("gnomad@iphone:~$ connect \"t640\"")
      Text("→ connected")
    }
    .font(GnomadTypography.plexMono(13, relativeTo: .footnote))
    .foregroundStyle(GnomadPalette.text)
  }
  .padding()
  .background(GnomadPalette.bg)
}
