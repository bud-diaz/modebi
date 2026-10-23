import GnomadCore
import SwiftUI

/// Adds a new saved host profile (also the first-run onboarding form), or
/// edits one as the Machines card's details affordance. Persists through
/// `HostProfileStore`/`KeychainCredentialStore` instead of staying
/// transient. Always creates a fresh profile with its own id -- it never
/// silently overwrites whichever profile happens to be active, since Home
/// can present this while a different saved profile is selected.
struct HostSetupView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  /// Non-`nil` when this view is the Machines dashboard's edit affordance
  /// for an already-saved profile, rather than the add-a-host flow.
  private let editingProfile: HostProfile?
  private let profileID: UUID
  @State private var displayName: String
  @State private var host: String
  @State private var hostPlatform: HostPlatform
  @State private var tailscaleHost: String
  @State private var port: String
  @State private var username: String
  @State private var password = ""
  @State private var security: RDPConnectionSecurity
  @State private var allowNonLocalHost: Bool
  @State private var testResult: ConnectionTestResult = .idle
  @State private var saveError: String?
  @State private var saveSuccessTick = 0
  @State private var saveErrorTick = 0

  init(editingProfile: HostProfile? = nil) {
    self.editingProfile = editingProfile
    profileID = editingProfile?.id ?? UUID()
    _displayName = State(initialValue: editingProfile?.displayName ?? "Ubuntu Desktop")
    _host = State(initialValue: editingProfile?.host ?? "")
    _hostPlatform = State(initialValue: editingProfile?.hostPlatform ?? .linux)
    _tailscaleHost = State(initialValue: editingProfile?.tailscaleHost ?? "")
    _port = State(initialValue: editingProfile.map { String($0.rdpPort) } ?? "3389")
    _username = State(initialValue: editingProfile?.username ?? "")
    _security = State(initialValue: editingProfile?.security ?? .nla)
    _allowNonLocalHost = State(initialValue: editingProfile?.allowNonLocalHost ?? false)
  }

  private var isEditing: Bool { editingProfile != nil }

  /// Whether the entered host falls outside the app's local/VPN scope, so the
  /// explicit override is relevant. Uses the same predicate the connection
  /// guard does.
  private var hostIsOutsideLocalScope: Bool {
    let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    let probe = RDPConnectionProfile(host: trimmed, username: "", displayName: "")
    return !FreeRDPBookmarkDraft(profile: probe, password: "").isLocalNetworkOnly
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GnomadSpacing.s6) {
        GnomadGroup(title: "Machine") {
          GnomadTextField(label: "Display name", placeholder: "PAL", text: $displayName)
          Picker("Host type", selection: $hostPlatform) {
            Text("Ubuntu / Linux").tag(HostPlatform.linux)
            Text("Windows").tag(HostPlatform.windows)
          }
          Text(hostPlatform == .windows
            ? "Install with: irm https://github.com/bud-diaz/paper-packs/releases/download/gnomad/install.ps1 | iex"
            : "Install with the Ubuntu install.sh command from the GNOMAD guide.")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textSecondary)
          GnomadTextField(
            label: "Host or IP", placeholder: "pal.local", text: $host,
            autocapitalization: .never, disablesAutocorrection: true
          )
          GnomadTextField(label: "Port", placeholder: "3389", text: $port, keyboard: .numberPad)
          GnomadTextField(
            label: "Tailscale IP (optional)", placeholder: "100.x.x.x", text: $tailscaleHost,
            autocapitalization: .never, disablesAutocorrection: true
          )
        }

        GnomadGroup(title: "Sign-in") {
          GnomadTextField(
            label: "Username", text: $username,
            autocapitalization: .never, disablesAutocorrection: true
          )
          GnomadTextField(
            label: isEditing ? "New password" : "Password",
            placeholder: isEditing ? "Leave blank to keep current" : "",
            text: $password,
            isSecure: true
          )
          HStack {
            Text("Security")
              .font(GnomadTypography.geist(13, weight: .semibold, relativeTo: .footnote))
              .foregroundStyle(GnomadPalette.textSecondary)
            Spacer()
            Picker("Security", selection: $security) {
              ForEach(RDPConnectionSecurity.allCases) { option in
                Text(option.title).tag(option)
              }
            }
            .tint(GnomadPalette.primary)
          }
          .frame(minHeight: 44)
        }

        if hostIsOutsideLocalScope {
          VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
            Toggle(isOn: $allowNonLocalHost) {
              GnomadRow(
                systemImage: "exclamationmark.shield",
                title: "Allow connecting outside LAN/VPN",
                subtitle: "This host isn't on a LAN, .local or Tailscale address. Only enable this if you trust the network path."
              )
            }
            .tint(GnomadPalette.primary)
            GnomadInlineMessage(
              text: "Raw RDP should never be exposed directly to the public internet. Use a VPN.",
              tone: .info
            )
          }
        }

        VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
          Button("Check host and port") { runTest() }
            .buttonStyle(.gnomadSecondary)
          ConnectionTestView(result: testResult)
        }

        if let saveError {
          GnomadInlineMessage(text: saveError, tone: .error)
        }

        Button(isEditing ? "Save changes" : "Save and continue") { save() }
          .buttonStyle(.gnomadPrimary)
          .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        if isEditing {
          sessionGroup
        }

        GnomadInlineMessage(
          text: "Use a LAN or VPN connection only. Do not expose RDP to the public internet.",
          tone: .info
        )
        GnomadInlineMessage(
          text: "If set, GNOMAD automatically tries the Tailscale IP when the host isn't reachable on your LAN.",
          tone: .info
        )
      }
      .padding(.horizontal, GnomadSpacing.screenGutter)
      .padding(.vertical, GnomadSpacing.s5)
    }
    .scrollDismissesKeyboard(.interactively)
    .gnomadScreenBackground()
    .navigationTitle(isEditing ? "Machine details" : "Add a machine")
    .navigationBarTitleDisplayMode(.inline)
    .toolbarBackground(GnomadPalette.bg, for: .navigationBar)
    .sensoryFeedback(.success, trigger: saveSuccessTick)
    .sensoryFeedback(.error, trigger: saveErrorTick)
  }

  /// Host-session controls for a saved machine. Terminating the host
  /// session stays capability-gated and honestly disabled: GRD mirrors the
  /// host user's own live desktop, so there is no separate remote-only
  /// session to end (docs/2026-10-15_113809-gnomad-phase-4-implementation-plan.md,
  /// Task 4.4). Wired to the real `sessionControl` capability so it lights up
  /// if a later companion adds support.
  private var sessionGroup: some View {
    let isActive = appState.hostProfile?.id == profileID
    let support = isActive ? appState.companionCoordinator.capabilities?.sessionControl : nil
    let reason: String = {
      guard let support else { return "Pair with GNOMAD Host to see session controls." }
      return support == "supported"
        ? "This host reports support, but GNOMAD can't end host sessions yet."
        : "Terminating the session isn't supported by this host."
    }()
    return GnomadGroup(title: "Session") {
      GnomadRow(systemImage: "poweroff", title: "Terminate host session", subtitle: reason, tint: GnomadPalette.danger)
        .opacity(0.55)
        .accessibilityValue("Unavailable")
    }
  }

  private func makeProfile() -> HostProfile {
    // Editing must not silently wipe fields this form doesn't expose
    // (companion bridge port, phone-display preference, preferred
    // framebuffer size) -- carry them over from the profile being edited.
    HostProfile(
      id: profileID,
      displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : displayName,
      host: host.trimmingCharacters(in: .whitespacesAndNewlines),
      hostPlatform: hostPlatform,
      tailscaleHost: tailscaleHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? nil : tailscaleHost.trimmingCharacters(in: .whitespacesAndNewlines),
      rdpPort: Int(port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 3389,
      username: username.trimmingCharacters(in: .whitespacesAndNewlines),
      security: security,
      bridgePort: editingProfile?.bridgePort,
      preferredWidth: editingProfile?.preferredWidth,
      preferredHeight: editingProfile?.preferredHeight,
      phoneDisplayEnabled: editingProfile?.phoneDisplayEnabled,
      allowNonLocalHost: allowNonLocalHost ? true : nil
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
