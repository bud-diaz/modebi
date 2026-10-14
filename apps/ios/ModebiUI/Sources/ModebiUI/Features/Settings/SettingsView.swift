import SwiftUI

struct SettingsView: View {
  var body: some View {
    NavigationStack {
      List {
        Section("Connection") {
          Label("One host profile for MVP", systemImage: "1.circle")
          Label("LAN/VPN only", systemImage: "lock.shield")
        }
        Section("Safety") {
          Text("Do not expose raw RDP to the public internet. Use LAN or a VPN.")
        }
      }
      .navigationTitle("Settings")
    }
  }
}
