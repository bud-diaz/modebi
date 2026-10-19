import ModebiCore
import SwiftUI

/// Adds a new saved Ubuntu host profile, or used for first-run onboarding.
/// Reuses the same host/port/username/password/security fields as
/// `DesktopView`'s RDP spike form, but persists through
/// `HostProfileStore`/`KeychainCredentialStore` instead of staying
/// transient. Always creates a fresh profile with its own id -- it never
/// silently overwrites whichever profile happens to be active, since Home
/// can present this while a different saved profile is selected.
struct HostSetupView: View {
  @Environment(ModebiAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  /// Non-`nil` when this view is the Machines dashboard's edit affordance
  /// for an already-saved profile, rather than the add-a-host flow.
  private let editingProfile: HostProfile?
  private let profileID: UUID
  @State private var displayName: String
  @State private var host: String
  @State private var port: String
  @State private var username: String
  @State private var password = ""
  @State private var security: RDPConnectionSecurity
  @State private var testResult: ConnectionTestResult = .idle
  @State private var saveError: String?
  @State private var saveSuccessTick = 0
  @State private var saveErrorTick = 0

  init(editingProfile: HostProfile? = nil) {
    self.editingProfile = editingProfile
    profileID = editingProfile?.id ?? UUID()
    _displayName = State(initialValue: editingProfile?.displayName ?? "Ubuntu Desktop")
    _host = State(initialValue: editingProfile?.host ?? "")
    _port = State(initialValue: editingProfile.map { String($0.rdpPort) } ?? "3389")
    _username = State(initialValue: editingProfile?.username ?? "")
    _security = State(initialValue: editingProfile?.security ?? .nla)
  }

  private var isEditing: Bool { editingProfile != nil }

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
        SecureField(isEditing ? "New password (leave blank to keep current)" : "Password", text: $password)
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
            .foregroundStyle(GnomadPalette.statusError)
        }
      }

      Section {
        Button {
          save()
        } label: {
          Label(isEditing ? "Save changes" : "Save and continue", systemImage: "checkmark.circle.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(GnomadPalette.primary)
        .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }

      Section {
        Text("Use a LAN or VPN connection only. Do not expose RDP to the public internet.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .scrollContentBackground(.hidden)
    .background(GnomadPalette.background)
    .navigationTitle(isEditing ? "Edit host" : "Add Ubuntu host")
    .sensoryFeedback(.success, trigger: saveSuccessTick)
    .sensoryFeedback(.error, trigger: saveErrorTick)
  }

  private func makeProfile() -> HostProfile {
    // Editing must not silently wipe fields this form doesn't expose
    // (companion bridge port, phone-display preference, preferred
    // framebuffer size) -- carry them over from the profile being edited.
    HostProfile(
      id: profileID,
      displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : displayName,
      host: host.trimmingCharacters(in: .whitespacesAndNewlines),
      rdpPort: Int(port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 3389,
      username: username.trimmingCharacters(in: .whitespacesAndNewlines),
      security: security,
      bridgePort: editingProfile?.bridgePort,
      preferredWidth: editingProfile?.preferredWidth,
      preferredHeight: editingProfile?.preferredHeight,
      phoneDisplayEnabled: editingProfile?.phoneDisplayEnabled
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
      if isEditing {
        try appState.updateProfile(makeProfile(), newPassword: password.isEmpty ? nil : password)
      } else {
        try appState.saveProfile(makeProfile(), password: password)
      }
      saveSuccessTick += 1
      dismiss()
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
