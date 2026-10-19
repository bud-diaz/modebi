import ModebiCore
import SwiftUI

/// Machines dashboard -- the default landing (docs/gnomad-redesign-spec.md
/// section 7): compact lockup + Setup gear, `YOUR MACHINES`, machine cards,
/// the dashed add row, then the companion section. One tap on an available
/// card or its Connect button starts exactly one connection attempt.
struct MachinesScreen: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isPresentingPairHost = false
  @State private var isPresentingTerminal = false
  @State private var isPresentingFiles = false
  @State private var isPresentingAddMachine = false
  @State private var editingProfile: HostProfile?
  @State private var searchText = ""
  @State private var launchErrorMessage: String?

  private var filteredHostApps: [HostApp] {
    let apps = appState.companionCoordinator.hostApps
    guard !searchText.isEmpty else { return apps }
    return apps.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        GnomadScreenHeader {
          GnomadIconButton(systemImage: "gearshape", accessibilityLabel: "Setup") {
            appState.selectedTab = .setup
          }
        }
        .padding(.top, GnomadSpacing.s4)

        GnomadEyebrow("Your machines")
          .padding(.top, GnomadSpacing.s8)
          .padding(.bottom, GnomadSpacing.s3)

        if appState.savedProfiles.isEmpty {
          emptyState
        } else {
          MachineListView(
            profiles: appState.savedProfiles,
            activeProfileID: appState.hostProfile?.id,
            activeConnectionState: appState.connectionCoordinator.state,
            reachability: appState.reachability,
            isCheckingReachability: appState.isCheckingReachability,
            isCompanionPaired: appState.companionCoordinator.isPaired,
            onConnect: { appState.beginConnection(to: $0) },
            onEdit: { editingProfile = $0 },
            onDelete: { profile in Task { await appState.deleteProfile(profile) } },
            onRecheck: { Task { await appState.refreshReachability() } },
            onAddMachine: { isPresentingAddMachine = true }
          )
        }

        if let launchErrorMessage {
          LaunchErrorBanner(message: launchErrorMessage) { self.launchErrorMessage = nil }
            .padding(.top, GnomadSpacing.s4)
        }

        if let host = appState.hostProfile {
          GnomadEyebrow("On \(ConnectionFlow.sanitizedHostName(host.displayName))")
            .padding(.top, GnomadSpacing.s8)
            .padding(.bottom, GnomadSpacing.s3)
          if appState.companionCoordinator.hostApps.count > 8 {
            searchField
              .padding(.bottom, GnomadSpacing.s3)
          }
          AppGridView(
            isCompanionPaired: appState.companionCoordinator.isPaired,
            hostApps: filteredHostApps,
            onPairHost: { isPresentingPairHost = true },
            onSelectHostApp: { launch($0) },
            onSelectTerminal: { isPresentingTerminal = true },
            onSelectFiles: { isPresentingFiles = true }
          )
        }
      }
      .padding(.horizontal, GnomadSpacing.screenGutter)
      .padding(.bottom, GnomadSpacing.s8)
    }
    .scrollContentBackground(.hidden)
    .refreshable { await appState.refreshReachability() }
    .sheet(isPresented: $isPresentingPairHost) {
      PairHostView()
    }
    .sheet(isPresented: $isPresentingTerminal) {
      TerminalView()
    }
    .sheet(isPresented: $isPresentingFiles) {
      NavigationStack {
        FilesBrowserView(path: nil)
      }
    }
    .sheet(isPresented: $isPresentingAddMachine) {
      NavigationStack {
        HostSetupView()
      }
    }
    .sheet(item: $editingProfile) { profile in
      NavigationStack {
        HostSetupView(editingProfile: profile)
      }
    }
  }

  /// Spec 7.6 first-run/empty state.
  private var emptyState: some View {
    VStack(spacing: GnomadSpacing.s6) {
      StatusIllustration(kind: .empty)
      Button("Add a machine") { isPresentingAddMachine = true }
        .buttonStyle(.gnomadPrimary)
    }
    .padding(.vertical, GnomadSpacing.s6)
  }

  private var searchField: some View {
    HStack(spacing: GnomadSpacing.s2) {
      Image(systemName: "magnifyingglass")
        .foregroundStyle(GnomadPalette.textMuted)
      TextField("Search host apps", text: $searchText)
        .font(GnomadTypography.body)
        .foregroundStyle(GnomadPalette.text)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }
    .padding(.horizontal, GnomadSpacing.s3)
    .frame(minHeight: 44)
    .gnomadCard(cornerRadius: GnomadRadius.field)
  }

  /// Launches the app on the host, then brings up the live desktop it opened
  /// on through the normal connection flow. Failure stays on Machines with a
  /// plain-language banner.
  private func launch(_ app: HostApp) {
    launchErrorMessage = nil
    guard let profile = appState.hostProfile else { return }
    Task {
      let launched = await appState.companionCoordinator.launchApp(app, host: profile)
      if launched {
        appState.connectToSavedHostIfNeeded()
      } else {
        launchErrorMessage = appState.companionCoordinator.lastError?.userMessage ?? "Couldn't launch \(app.name)."
      }
    }
  }
}

private struct LaunchErrorBanner: View {
  var message: String
  var onDismiss: () -> Void

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: GnomadSpacing.s3) {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(GnomadPalette.danger)
        .accessibilityHidden(true)
      Text(message)
        .font(GnomadTypography.body)
        .foregroundStyle(GnomadPalette.text)
      Spacer(minLength: 0)
      Button("Dismiss", action: onDismiss)
        .font(GnomadTypography.bodyStrong)
        .tint(GnomadPalette.primary)
    }
    .padding(GnomadSpacing.s4)
    .gnomadCard()
  }
}
