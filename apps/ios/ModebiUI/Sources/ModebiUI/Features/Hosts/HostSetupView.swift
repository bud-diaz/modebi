import ModebiCore
import SwiftUI

/// Lets Bud enter the single MVP Ubuntu host profile. Reuses the same
/// host/port/username/password/security fields as `DesktopView`'s RDP spike
/// form, but persists through `HostProfileStore`/`KeychainCredentialStore`
/// instead of staying transient -- this is the real onboarding path Task
/// 2.2 calls for, not the Phase 1 dev harness.
struct HostSetupView: View {
  @Environment(ModebiAppState.self) private var appState

  @State private var displayName = "Ubuntu Desktop"
  @State private var host = ""
  @State private var port = "3389"
  @State private var username = ""
  @State private var password = ""
  @State private var security: RDPConnectionSecurity = .nla
  @State private var testResult: ConnectionTestResult = .idle
  @State private var saveError: String?
  @State private var saveSuccessTick = 0
  @State private var saveErrorTick = 0

  var body: some View {
    Form {
      Section("Host") {
        TextField("Display name", text: $displayName)
        TextField("Host or IP", text: $host)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        TextField("Port", text: $port)
          .keyboardType(.numberPad)
        TextField("Username", text: $username)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
        SecureField("Password", text: $password)
        Picker("Security", selection: $security) {
          ForEach(RDPConnectionSecurity.allCases) { option in
            Text(option.title).tag(option)
          }
        }
      }

      Section {
        Button("Test connection") { runTest() }
        ConnectionTestView(result: testResult)
      }

      if let saveError {
        Section {
          Label(saveError, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
        }
      }

      Section {
        Button {
          save()
        } label: {
          Label("Save and continue", systemImage: "checkmark.circle.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }

      Section {
        Text("Use a LAN or VPN connection only. Do not expose RDP to the public internet.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .navigationTitle("Add Ubuntu host")
    .sensoryFeedback(.success, trigger: saveSuccessTick)
    .sensoryFeedback(.error, trigger: saveErrorTick)
  }

  private func makeProfile() -> HostProfile {
    HostProfile(
      id: appState.hostProfile?.id ?? UUID(),
      displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : displayName,
      host: host.trimmingCharacters(in: .whitespacesAndNewlines),
      rdpPort: Int(port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 3389,
      username: username.trimmingCharacters(in: .whitespacesAndNewlines),
      security: security
    )
  }

  private func runTest() {
    let profile = makeProfile()
    guard !profile.host.isEmpty else {
      testResult = .invalid("Enter a host or IP address.")
      return
    }
    guard (1...65535).contains(profile.rdpPort) else {
      testResult = .invalid("Port must be between 1 and 65535.")
      return
    }
    testResult = .valid
  }

  private func save() {
    saveError = nil
    do {
      try appState.completeOnboarding(profile: makeProfile(), password: password)
      saveSuccessTick += 1
    } catch let error as HostProfileStoreError {
      switch error {
      case .invalidHost:
        saveError = "Enter a host or IP address."
      case .invalidPort:
        saveError = "Port must be between 1 and 65535."
      case .corruptData:
        saveError = "Couldn't read the previously saved host profile."
      }
      saveErrorTick += 1
    } catch {
      saveError = "Couldn't save the host password. Try again."
      saveErrorTick += 1
    }
  }
}
