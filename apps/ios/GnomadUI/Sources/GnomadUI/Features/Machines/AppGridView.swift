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
  var onSelectFiles: () -> Void

  private let columns = [GridItem(.adaptive(minimum: 84), spacing: GnomadSpacing.s3)]

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s4) {
      LazyVGrid(columns: columns, spacing: GnomadSpacing.s3) {
        GnomadAppIcon(title: "Terminal", systemImage: "terminal", isEnabled: isCompanionPaired, action: onSelectTerminal)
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
/// delta-spec.md): paired shows the first row of real destinations --
/// Terminal, Files, then discovered host apps -- with a quiet overflow
/// count; unpaired shows a short locked explanation only, never a second
/// pairing button (the standalone CTA card already covers that pitch).
struct OnDesktopCompactPreview: View {
  var isCompanionPaired: Bool
  var hostApps: [HostApp]
  var onSelectTerminal: () -> Void
  var onSelectFiles: () -> Void
  var onSelectHostApp: (HostApp) -> Void

  private struct Destination: Identifiable {
    var id: String
    var title: String
    var systemImage: String
    var isEnabled: Bool
    var action: () -> Void
  }

  private var destinations: [Destination] {
    var items = [
      Destination(id: "terminal", title: "Terminal", systemImage: "terminal", isEnabled: true, action: onSelectTerminal),
      Destination(id: "files", title: "Files", systemImage: "folder", isEnabled: true, action: onSelectFiles),
    ]
    items += hostApps.map { app in
      Destination(id: app.id, title: app.name, systemImage: "app.badge", isEnabled: app.launchable) {
        onSelectHostApp(app)
      }
    }
    return items
  }

  private let columns = [GridItem(.adaptive(minimum: 84), spacing: GnomadSpacing.s3)]

  var body: some View {
    if isCompanionPaired {
      let shown = Array(destinations.prefix(4))
      let remaining = destinations.count - shown.count
      VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
        LazyVGrid(columns: columns, spacing: GnomadSpacing.s3) {
          ForEach(shown) { destination in
            GnomadAppIcon(title: destination.title, systemImage: destination.systemImage, isEnabled: destination.isEnabled, action: destination.action)
          }
        }
        if remaining > 0 {
          Text("\(remaining) more \(remaining == 1 ? "item" : "items")")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
        }
      }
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

#Preview("On Ubuntu Desktop compact: paired, overflow") {
  GnomadWindow(
    title: "On Ubuntu Desktop",
    minimize: .active(accessibilityLabel: "Expand On Ubuntu Desktop", action: {})
  ) {
    OnDesktopCompactPreview(
      isCompanionPaired: true,
      hostApps: previewHostApps,
      onSelectTerminal: {},
      onSelectFiles: {},
      onSelectHostApp: { _ in }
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
      hostApps: [],
      onSelectTerminal: {},
      onSelectFiles: {},
      onSelectHostApp: { _ in }
    )
  }
  .padding()
  .background(GnomadPalette.backgroundGradient)
}
