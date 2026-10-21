import ModebiCore
import SwiftUI

/// Lets Bud pair this device with `modebid` after running `gnomad pair` on
/// Ubuntu (Task 4.2). Reuses `HostSetupView`'s save/error-tick/
/// `sensoryFeedback` conventions. Stays open after a successful pair to
/// show capabilities (per the original plan's UX note), instead of
/// dismissing immediately -- there's nothing else to see after a sheet
/// closes itself before the user can read anything.
struct PairHostView: View {
  @Environment(ModebiAppState.self) private var appState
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
      Text("Run `gnomad pair` on your Ubuntu host, then enter the code it prints below.")
        .font(GnomadTypography.body)
        .foregroundStyle(GnomadPalette.textSecondary)
    }
    .listRowBackground(GnomadPalette.surface)

    Section {
      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        installStep(1, "Install GNOMAD Host on your Ubuntu machine.")
        installStep(2, "Open a terminal and run `gnomad pair`.")
        installStep(3, "Enter the code it prints below.")
        Link(destination: GnomadLinks.productPage) {
          Text("Need help installing? Visit the GNOMAD page")
            .underline()
        }
        .font(GnomadTypography.caption)
        .foregroundStyle(GnomadPalette.primary)
        .padding(.top, GnomadSpacing.s1)
      }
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

  private func installStep(_ number: Int, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: GnomadSpacing.s2) {
      Text("\(number).")
        .font(GnomadTypography.plexMono(14, weight: .semibold, relativeTo: .footnote))
        .foregroundStyle(GnomadPalette.textMuted)
      Text(text)
        .font(GnomadTypography.body)
        .foregroundStyle(GnomadPalette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func pair() async {
    guard let profile = appState.hostProfile else { return }
    isPairing = true
    errorMessage = nil
    let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
    await appState.companionCoordinator.pair(code: trimmedCode, host: profile)
    isPairing = false
    if appState.companionCoordinator.isPaired {
      pairSuccessTick += 1
    } else {
      errorMessage = appState.companionCoordinator.lastError?.userMessage ?? "Couldn't pair. Try again."
      pairErrorTick += 1
    }
  }
}
