import ModebiCore
import SwiftUI

/// Home's app grid: core shortcuts that always work (Desktop, Pair Host),
/// companion-only shortcuts that stay disabled until paired (Terminal,
/// Files), and discovered host apps once a companion is paired.
struct AppGridView: View {
  var isCompanionPaired: Bool
  var hostApps: [HostApp]
  var onSelectDesktop: () -> Void
  var onPairHost: () -> Void
  var onSelectHostApp: (HostApp) -> Void
  var onSelectTerminal: () -> Void
  var onSelectFiles: () -> Void

  private let columns = [GridItem(.adaptive(minimum: 96), spacing: 16)]

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      LazyVGrid(columns: columns, spacing: 16) {
        ModebiAppIcon(title: "Desktop", systemImage: "display", action: onSelectDesktop)
        ModebiAppIcon(title: "Terminal", systemImage: "terminal", isEnabled: isCompanionPaired, action: onSelectTerminal)
        ModebiAppIcon(title: "Files", systemImage: "folder", isEnabled: isCompanionPaired, action: onSelectFiles)
        ModebiAppIcon(
          title: isCompanionPaired ? "Host Paired" : "Pair Host",
          systemImage: "link",
          isEnabled: !isCompanionPaired,
          action: onPairHost
        )
      }

      if isCompanionPaired {
        if hostApps.isEmpty {
          Text("No host apps discovered yet.")
            .font(.callout)
            .foregroundStyle(.secondary)
        } else {
          LazyVGrid(columns: columns, spacing: 16) {
            ForEach(hostApps) { app in
              ModebiAppIcon(title: app.name, systemImage: "app.badge", isEnabled: app.launchable) {
                onSelectHostApp(app)
              }
            }
          }
        }
      } else {
        Text("Pair Modebi Host to unlock host apps, terminal, and files.")
          .font(.callout)
          .foregroundStyle(.secondary)
          .padding()
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      }
    }
  }
}
