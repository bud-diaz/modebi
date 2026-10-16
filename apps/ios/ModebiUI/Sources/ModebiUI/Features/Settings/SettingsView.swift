import SwiftUI

struct SettingsView: View {
  @Environment(ModebiAppState.self) private var appState

  var body: some View {
    NavigationStack {
      List {
        Section("Connection") {
          Label("One host profile for MVP", systemImage: "1.circle")
          Label("LAN/VPN only", systemImage: "lock.shield")
        }

        if appState.companionCoordinator.isPaired {
          Section("Companion") {
            if let capabilities = appState.companionCoordinator.capabilities {
              CompanionCapabilitiesView(capabilities: capabilities)
            } else {
              Text("Paired. Capabilities haven't loaded yet.")
                .foregroundStyle(.secondary)
            }
            Button("Unpair", role: .destructive) {
              if let profile = appState.hostProfile {
                appState.companionCoordinator.unpair(for: profile)
              }
            }
          }
        }

        Section("Safety") {
          Text("Do not expose raw RDP to the public internet. Use LAN or a VPN.")
        }
      }
      .navigationTitle("Settings")
    }
  }
}
