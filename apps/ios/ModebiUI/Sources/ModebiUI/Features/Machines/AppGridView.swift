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
        PhoneDisplayCTACard(action: onPairHost)
      }
    }
  }
}

/// Nudges unpaired users toward pairing by leading with the Phone Display
/// payoff, not the generic "unlocks host apps" copy. Shares the Phone
/// Display description used on Setup (`SetupScreen.swift`) so the pitch
/// stays consistent wherever it's made.
private struct PhoneDisplayCTACard: View {
  var action: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
      Label("Turn your iPhone into a second monitor", systemImage: "iphone")
        .font(GnomadTypography.bodyStrong)
        .foregroundStyle(GnomadPalette.text)
      Text("Creates a virtual monitor sized for this iPhone before connecting. Ending the session restores the original display.")
        .font(GnomadTypography.caption)
        .foregroundStyle(GnomadPalette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
      Button("Pair GNOMAD Host", action: action)
        .buttonStyle(.gnomadPrimary)
    }
    .padding(GnomadSpacing.s4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .gnomadCard()
  }
}
