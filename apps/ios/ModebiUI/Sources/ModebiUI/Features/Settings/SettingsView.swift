import SwiftUI

struct SettingsView: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var displaySaveError: String?

  var body: some View {
    NavigationStack {
      List {
        Section("Connection") {
          Label("One host profile for MVP", systemImage: "1.circle")
          Label("LAN/VPN only", systemImage: "lock.shield")
        }

        Section("Display") {
          Toggle("Phone display", isOn: Binding(
            get: { appState.phoneDisplayEnabled },
            set: { enabled in
              do {
                try appState.setPhoneDisplayEnabled(enabled)
                displaySaveError = nil
              } catch {
                displaySaveError = error.localizedDescription
              }
            }
          ))
          .disabled(!appState.phoneDisplayAvailable)
          Text(appState.phoneDisplayAvailable
               ? "Creates a virtual monitor sized for this iPhone before connecting. End restores the original display mode."
               : "Requires a paired companion host with display mode support. Ordinary mirrored RDP remains available.")
            .font(.caption)
            .foregroundStyle(.secondary)
          if let displaySaveError { Text(displaySaveError).foregroundStyle(GnomadPalette.statusError) }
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
            .tint(GnomadPalette.statusError)
          }
        }

        Section("Safety") {
          Text("Do not expose raw RDP to the public internet. Use LAN or a VPN.")
        }
      }
      .scrollContentBackground(.hidden)
      .background(GnomadPalette.background)
      .navigationTitle("Setup")
    }
  }
}
