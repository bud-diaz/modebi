import GnomadCore
import SwiftUI

/// Lets Bud pair this device with `gnomadd` after running `gnomad pair` on
/// Ubuntu (Task 4.2). Reuses `HostSetupView`'s save/error-tick/
/// `sensoryFeedback` conventions. Stays open after a successful pair to
/// show capabilities (per the original plan's UX note), instead of
/// dismissing immediately -- there's nothing else to see after a sheet
/// closes itself before the user can read anything.
struct PairHostView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss

  @State private var code = ""
  @State private var isPairing = false
  @State private var errorMessage: String?
  @State private var pairSuccessTick = 0
  @State private var pairErrorTick = 0

  var body: some View {
    NavigationStack {
      Form {
        if appState.companionCoordinator.isPaired {
          pairedSections
        } else {
          codeEntrySections
        }
      }
      .scrollContentBackground(.hidden)
      .gnomadScreenBackground()
      .tint(GnomadPalette.primary)
      .navigationTitle("Pair GNOMAD Host")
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
  private var codeEntrySections: some View {
    Section {
      PairHostInstallGuide(platform: appState.hostProfile?.hostPlatform ?? .linux)
    }
    .listRowBackground(GnomadPalette.surface)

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
        Task { await pair() }
      } label: {
        if isPairing {
          ProgressView().tint(GnomadPalette.onPrimary)
        } else {
          Text("Pair")
        }
      }
      .buttonStyle(.gnomadPrimary)
      .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isPairing)
    }
    .listRowBackground(Color.clear)
    .listRowInsets(EdgeInsets())
  }

  @ViewBuilder
  private var pairedSections: some View {
    Section {
      GnomadInlineMessage(text: "Paired with GNOMAD Host.", tone: .success)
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

  private func pair() async {
    guard let profile = appState.hostProfile else { return }
    isPairing = true
    errorMessage = nil
    let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
    await appState.companionCoordinator.pair(code: trimmedCode, host: profile)
    isPairing = false
    if appState.companionCoordinator.isPaired {
      // Windows pairing replaces the host's manually entered RDP port and
      // credentials with per-device values returned by gnomadd.
      appState.reloadSavedProfiles()
      pairSuccessTick += 1
    } else {
      errorMessage = appState.companionCoordinator.lastError?.userMessage ?? "Couldn't pair. Try again."
      pairErrorTick += 1
    }
  }
}

/// Three-step install/pair guide, in this exact information order (spec):
/// install the host app, run `gnomad pair` in Terminal (rendered as a
/// distinct monospace pill, never a sentence with visible Markdown
/// backticks), then enter the code it prints. No `appState`/environment
/// dependency, so it previews standalone and always renders before the
/// code field at any Dynamic Type size (it's simply laid out first).
struct PairHostInstallGuide: View {
  var platform: HostPlatform = .linux

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
      step(1) {
        Text(platform == .windows
          ? "Install GNOMAD Host on your Windows computer."
          : "Install GNOMAD Host on your Ubuntu computer.")
          .font(GnomadTypography.body)
          .foregroundStyle(GnomadPalette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      step(2) {
        Text("Open Terminal and run:")
          .font(GnomadTypography.body)
          .foregroundStyle(GnomadPalette.textSecondary)
        GnomadCommandPill(text: "gnomad pair")
      }
      step(3) {
        Text("Enter the one-time code shown in Terminal below.")
          .font(GnomadTypography.body)
          .foregroundStyle(GnomadPalette.textSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Link(destination: GnomadLinks.productPage) {
        Text("View the GNOMAD installation guide")
          .underline()
      }
      .font(GnomadTypography.caption)
      .foregroundStyle(GnomadPalette.primary)
      .padding(.top, GnomadSpacing.s1)
    }
  }

  private func step<Content: View>(_ number: Int, @ViewBuilder content: () -> Content) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: GnomadSpacing.s2) {
      Text("\(number).")
        .font(GnomadTypography.plexMono(14, weight: .semibold, relativeTo: .footnote))
        .foregroundStyle(GnomadPalette.textMuted)
      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        content()
      }
    }
  }
}

/// `gnomad pair` rendered as a distinct monospace command pill, not a
/// sentence containing visible Markdown backticks.
struct GnomadCommandPill: View {
  var text: String

  var body: some View {
    Text(text)
      .font(GnomadTypography.plexMono(14, weight: .semibold, relativeTo: .footnote))
      .foregroundStyle(GnomadPalette.text)
      .padding(.horizontal, GnomadSpacing.s3)
      .padding(.vertical, GnomadSpacing.s2)
      .background(GnomadPalette.surfaceDeep, in: RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous))
      .overlay {
        RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous)
          .strokeBorder(GnomadPalette.border.opacity(0.6), lineWidth: 1)
      }
      .accessibilityLabel("Command: \(text)")
  }
}

// MARK: - Preview fixtures

#Preview("Required state 8: guide, pill, link, code field, Pair button") {
  NavigationStack {
    Form {
      Section {
        PairHostInstallGuide()
      }
      .listRowBackground(GnomadPalette.surface)

      Section("Pairing code") {
        TextField("ABCDE-12345", text: .constant(""))
          .font(GnomadTypography.plexMono(17, weight: .medium, relativeTo: .body))
      }
      .listRowBackground(GnomadPalette.surfaceDeep)

      Section {
        Text("Pair")
          .font(GnomadTypography.button)
          .foregroundStyle(GnomadPalette.onPrimary)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(GnomadPalette.primary, in: RoundedRectangle(cornerRadius: GnomadRadius.button, style: .continuous))
      }
      .listRowBackground(Color.clear)
      .listRowInsets(EdgeInsets())
    }
    .scrollContentBackground(.hidden)
    .gnomadScreenBackground()
    .navigationTitle("Pair GNOMAD Host")
    .navigationBarTitleDisplayMode(.inline)
  }
}

#Preview("Required state 9: Pair Host at large Dynamic Type") {
  NavigationStack {
    Form {
      Section {
        PairHostInstallGuide()
      }
      .listRowBackground(GnomadPalette.surface)

      Section("Pairing code") {
        TextField("ABCDE-12345", text: .constant(""))
          .font(GnomadTypography.plexMono(17, weight: .medium, relativeTo: .body))
      }
      .listRowBackground(GnomadPalette.surfaceDeep)
    }
    .scrollContentBackground(.hidden)
    .gnomadScreenBackground()
    .navigationTitle("Pair GNOMAD Host")
    .navigationBarTitleDisplayMode(.inline)
  }
  .dynamicTypeSize(.accessibility3)
}
