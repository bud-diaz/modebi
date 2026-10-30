import GnomadCore
import SwiftUI

/// Companion section under the machine cards: Terminal and Files (enabled
/// once a GNOMAD Host is paired), Pair Host, and discovered host apps. Not
/// part of the concept sheet, but kept rather than deleted (spec 0: preserve
/// working features).
struct AppGridView: View {
  var isCompanionPaired: Bool
  var hostApps: [HostApp]
  var onPairHost: () -> Void
  var onSelectHostApp: (HostApp) -> Void
  var onSelectTerminal: () -> Void
  /// Long-press skips straight to GNOMAD Terminal, bypassing the "which
  /// terminal?" dialog `onSelectTerminal` may trigger on tap. Defaults to a
  /// no-op so existing call sites/previews that don't need this keep
  /// compiling unchanged.
  var onLongPressTerminal: () -> Void = {}
  var onSelectFiles: () -> Void

  private let columns = [GridItem(.adaptive(minimum: 84), spacing: GnomadSpacing.s3)]

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s4) {
      LazyVGrid(columns: columns, spacing: GnomadSpacing.s3) {
        GnomadAppIcon(title: "Terminal", systemImage: "terminal", isEnabled: isCompanionPaired, action: onSelectTerminal)
          // `GnomadAppIcon` is a `Button`; a plain `.gesture()` (what
          // `.onLongPressGesture` uses under the hood) loses to the
          // Button's own built-in gesture recognizer and never fires.
          // `.simultaneousGesture` lets tap and long press both recognize.
          .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in onLongPressTerminal() }
          )
          .accessibilityAction(named: "Open GNOMAD Terminal directly", onLongPressTerminal)
        GnomadAppIcon(title: "Files", systemImage: "folder", isEnabled: isCompanionPaired, action: onSelectFiles)
        GnomadAppIcon(
          title: isCompanionPaired ? "Host paired" : "Pair host",
          systemImage: isCompanionPaired ? "checkmark.seal" : "link",
          isEnabled: !isCompanionPaired,
          action: onPairHost
        )
      }

      if isCompanionPaired {
        if hostApps.isEmpty {
          Text("No host apps discovered yet.")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
        } else {
          LazyVGrid(columns: columns, spacing: GnomadSpacing.s3) {
            ForEach(hostApps) { app in
              GnomadAppIcon(title: app.name, systemImage: "app.badge", isEnabled: app.launchable) {
                onSelectHostApp(app)
              }
            }
          }
        }
      }
      // Unpaired: the "Pair host" tile above is the only pairing affordance
      // here. The persuasive pitch now lives in the standalone Phone
      // Display CTA card between the two Machines windows (MachinesScreen),
      // so it isn't duplicated inside this window too.
    }
  }
}

/// "On Ubuntu Desktop"'s default compact preview (gnomad-ubuntu-window-
/// delta-spec.md): paired shows exactly 3 fixed, user-reorderable tiles --
/// Terminal, Files, "+" -- never host apps (those stay in the expanded
/// grid); unpaired shows a short locked explanation only, never a second
/// pairing button (the standalone CTA card already covers that pitch).
struct OnDesktopCompactPreview: View {
  var isCompanionPaired: Bool
  var order: [OnDesktopQuickTileRole]
  var onReorder: ([OnDesktopQuickTileRole]) -> Void
  var onSelectTerminal: () -> Void
  var onSelectFiles: () -> Void
  var onAddShortcut: () -> Void

  var body: some View {
    if isCompanionPaired {
      OnDesktopQuickTileRow(
        isCompanionPaired: isCompanionPaired,
        order: order,
        onReorder: onReorder,
        onSelectTerminal: onSelectTerminal,
        onSelectFiles: onSelectFiles,
        onAddShortcut: onAddShortcut
      )
    } else {
      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        Label("Locked until GNOMAD Host is paired", systemImage: "lock")
          .font(GnomadTypography.bodyStrong)
          .foregroundStyle(GnomadPalette.textSecondary)
        Text("Pair GNOMAD Host to unlock Terminal, Files, and host apps here.")
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textMuted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

// MARK: - Preview fixtures

private let previewHostApps: [HostApp] = [
  HostApp(id: "1", name: "GIMP", categories: ["Graphics"]),
  HostApp(id: "2", name: "Blender", categories: ["Graphics"]),
  HostApp(id: "3", name: "LibreOffice Writer", categories: ["Office"]),
  HostApp(id: "4", name: "Firefox", categories: ["Network"]),
  HostApp(id: "5", name: "Inkscape", categories: ["Graphics"]),
]

#Preview("Required state 4: On Ubuntu Desktop expanded, paired") {
  ScrollView {
    GnomadWindow(
      title: "On Ubuntu Desktop",
      minimize: .active(accessibilityLabel: "Minimize On Ubuntu Desktop", action: {})
    ) {
      AppGridView(
        isCompanionPaired: true,
        hostApps: previewHostApps,
        onPairHost: {},
        onSelectHostApp: { _ in },
        onSelectTerminal: {},
        onSelectFiles: {}
      )
    }
    .padding()
  }
  .background(GnomadPalette.backgroundGradient)
}

#Preview("On Ubuntu Desktop compact: paired, 3 tiles") {
  GnomadWindow(
    title: "On Ubuntu Desktop",
    minimize: .active(accessibilityLabel: "Expand On Ubuntu Desktop", action: {})
  ) {
    OnDesktopCompactPreview(
      isCompanionPaired: true,
      order: OnDesktopQuickTileOrderStore.defaultOrder,
      onReorder: { _ in },
      onSelectTerminal: {},
      onSelectFiles: {},
      onAddShortcut: {}
    )
  }
  .padding()
  .background(GnomadPalette.backgroundGradient)
}

#Preview("On Ubuntu Desktop compact: unpaired, locked") {
  GnomadWindow(
    title: "On Ubuntu Desktop",
    minimize: .active(accessibilityLabel: "Expand On Ubuntu Desktop", action: {})
  ) {
    OnDesktopCompactPreview(
      isCompanionPaired: false,
      order: OnDesktopQuickTileOrderStore.defaultOrder,
      onReorder: { _ in },
      onSelectTerminal: {},
      onSelectFiles: {},
      onAddShortcut: {}
    )
  }
  .padding()
  .background(GnomadPalette.backgroundGradient)
}
