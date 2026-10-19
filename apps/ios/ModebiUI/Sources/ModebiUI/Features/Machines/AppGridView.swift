import ModebiCore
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
        ModebiAppIcon(title: "Terminal", systemImage: "terminal", isEnabled: isCompanionPaired, action: onSelectTerminal)
        ModebiAppIcon(title: "Files", systemImage: "folder", isEnabled: isCompanionPaired, action: onSelectFiles)
        ModebiAppIcon(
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
              ModebiAppIcon(title: app.name, systemImage: "app.badge", isEnabled: app.launchable) {
                onSelectHostApp(app)
              }
            }
          }
        }
      } else {
        Text("Pair GNOMAD Host to unlock host apps, terminal, and files.")
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textSecondary)
          .padding(GnomadSpacing.s4)
          .frame(maxWidth: .infinity, alignment: .leading)
          .gnomadCard()
      }
    }
  }
}
