import GnomadCore
import SwiftUI

/// Adds a brand-new machine and pairs it with GNOMAD Host in one step --
/// just a host address and a pairing code, not the full `HostSetupView`
/// form saved first. A successful pair auto-fills most of a Windows host's
/// remaining fields (RDP port, username, password, security --
/// `CompanionCoordinator.pair`); a Linux host still needs its own real
/// system username/password to actually connect afterward, so those stay
/// here as optional fields rather than forcing a second trip through the
/// full form just to make the new profile connectable.
struct PairNewHostView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  @State private var displayName = ""
  @State private var host = ""
  @State private var hostPlatform: HostPlatform = .linux
  @State private var username = ""
  @State private var password = ""
  @State private var allowNonLocalHost = false
  @State private var code = ""
  @State private var isPairing = false
  @State private var errorMessage: String?
  @State private var pairSuccessTick = 0
  @State private var pairErrorTick = 0
  @State private var pairedProfile: HostProfile?

  /// Same local/VPN-scope guard `HostSetupView` applies, so a host added
  /// through this lighter path never skips the "don't expose raw RDP to
  /// the public internet" warning.
  private var hostIsOutsideLocalScope: Bool {
    let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    let probe = RDPConnectionProfile(host: trimmed, username: "", displayName: "")
    return !FreeRDPBookmarkDraft(profile: probe, password: "").isLocalNetworkOnly
  }

  private var canSubmit: Bool {
    !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !isPairing
  }

  var body: some View {
    NavigationStack {
      Form {
        if let pairedProfile {
          pairedSections(for: pairedProfile)
        } else {
          formSections
        }
      }
      .scrollContentBackground(.hidden)
      .gnomadScreenBackground()
      .tint(GnomadPalette.primary)
      .navigationTitle("Pair a New Machine")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
      .sensoryFeedback(.success, trigger: pairSuccessTick)
      .sensoryFeedback(.error, trigger: pairErrorTick)
    }
  }

  @ViewBuilder
  private var formSections: some View {
    Section {
      PairHostInstallGuide(platform: hostPlatform)
    }
    .listRowBackground(GnomadPalette.surface)

    Section("Machine") {
      TextField("Display name (optional)", text: $displayName)
      Picker("Host type", selection: $hostPlatform) {
        Text("Ubuntu / Linux").tag(HostPlatform.linux)
        Text("Windows").tag(HostPlatform.windows)
      }
      TextField("Host or IP", text: $host)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(.URL)
        .disabled(isPairing)
    }
    .listRowBackground(GnomadPalette.surfaceDeep)

    if hostIsOutsideLocalScope {
      Section {
        Toggle("Allow connecting outside LAN/VPN", isOn: $allowNonLocalHost)
        GnomadInlineMessage(
          text: "This host isn't on a LAN, .local, or Tailscale address. Only enable this if you trust the network path.",
          tone: .info
        )
      }
      .listRowBackground(GnomadPalette.surface)
    }

    Section("Sign-in (optional -- Windows fills this in automatically; needed to connect on Linux)") {
      TextField("Username", text: $username)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .disabled(isPairing)
      SecureField("Password", text: $password)
        .disabled(isPairing)
    }
    .listRowBackground(GnomadPalette.surfaceDeep)

    Section("Pairing code") {
      TextField("ABCDE-12345", text: $code)
        .font(GnomadTypography.plexMono(17, weight: .medium, relativeTo: .body))
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
        .disabled(isPairing)
    }
    .listRowBackground(GnomadPalette.surfaceDeep)

    if let errorMessage {
      Section {
        GnomadInlineMessage(text: errorMessage, tone: .error)
      }
      .listRowBackground(GnomadPalette.surface)
    }

    Section {
      Button {
        Task { await pairNewHost() }
      } label: {
        if isPairing {
          ProgressView().tint(GnomadPalette.onPrimary)
        } else {
          Text("Add and Pair")
        }
      }
      .buttonStyle(.gnomadPrimary)
      .disabled(!canSubmit)
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets())
  }

  @ViewBuilder
  private func pairedSections(for profile: HostProfile) -> some View {
    Section {
      GnomadInlineMessage(text: "Added and paired \(profile.displayName).", tone: .success)
    }
    .listRowBackground(GnomadPalette.surface)

    if let capabilities = appState.companionCoordinator.capabilities {
      Section("Companion capabilities") {
        CompanionCapabilitiesView(capabilities: capabilities)
      }
      .listRowBackground(GnomadPalette.surface)
    }

    Section {
      Button("Done") { dismiss() }
        .buttonStyle(.gnomadPrimary)
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets())
  }

  private func pairNewHost() async {
    errorMessage = nil
    isPairing = true
    defer { isPairing = false }

    let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    let profile = HostProfile(
      displayName: trimmedName.isEmpty ? trimmedHost : trimmedName,
      host: trimmedHost,
      hostPlatform: hostPlatform,
      username: username.trimmingCharacters(in: .whitespacesAndNewlines),
      allowNonLocalHost: allowNonLocalHost ? true : nil
    )

    do {
      try appState.saveProfile(profile, password: password)
    } catch {
      errorMessage = "Couldn't save this machine. Check the host address and try again."
      pairErrorTick += 1
      return
    }

    await appState.companionCoordinator.pair(code: trimmedCode, host: profile)
    if appState.companionCoordinator.isPaired {
      appState.reloadSavedProfiles()
      pairedProfile = profile
      pairSuccessTick += 1
    } else {
      errorMessage = appState.companionCoordinator.lastError?.userMessage ?? "Couldn't pair. Check the code and try again."
      pairErrorTick += 1
    }
  }
}
