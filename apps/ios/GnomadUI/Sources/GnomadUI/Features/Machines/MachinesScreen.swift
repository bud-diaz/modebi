import GnomadCore
import SwiftUI

/// Machines dashboard -- the default landing (docs/gnomad-redesign-spec.md
/// section 7, corrected by docs/gnomad-ubuntu-window-delta-spec.md): compact
/// lockup + Settings gear, the "Your Machines" window, the standalone Not-Desk
/// CTA, then the "On Ubuntu Desktop" window -- that order is
/// non-negotiable. One tap on an available card or its Connect button
/// starts exactly one connection attempt.
struct MachinesScreen: View {
  /// Window reveal state for the two Machines-tab windows. Always starts
  /// `.compact` -- there's no persistence, each launch opens to a useful
  /// condensed preview, never title-bar-only and never fully expanded.
  private enum SectionReveal { case compact, expanded }

  @Environment(GnomadAppState.self) private var appState
  @Environment(GnomadPrivacyController.self) private var privacy
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isPresentingPairHost = false
  @State private var isPresentingTerminal = false
  @State private var isPresentingFiles = false
  @State private var isPresentingAddMachine = false
  @State private var isPresentingPairNewHost = false
  @State private var isConfirmingAddMachineChoice = false
  @State private var editingProfile: HostProfile?
  @State private var searchText = ""
  @State private var launchErrorMessage: String?
  @State private var machinesReveal: SectionReveal = .compact
  @State private var appsReveal: SectionReveal = .compact
  @State private var quickTileOrder = OnDesktopQuickTileOrderStore.load()
  @State private var isPresentingShortcuts = false
  @State private var pendingAutoRunCommand: String?
  @State private var isConfirmingTerminalChoice = false

  private var filteredHostApps: [HostApp] {
    let apps = appState.companionCoordinator.hostApps
    guard !searchText.isEmpty else { return apps }
    return apps.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
  }

  /// Any discovered host app declaring the standard XDG `TerminalEmulator`
  /// category -- detected generically, never by hard-coding a specific
  /// desktop-file ID, so this works on any desktop environment's terminal
  /// app, not just the one on this dev box.
  private var desktopTerminalApps: [HostApp] {
    appState.companionCoordinator.hostApps.filter { $0.categories.contains("TerminalEmulator") }
  }

  /// Tap target for every "Terminal" tile: asks which terminal to open only
  /// when there's a real choice; otherwise goes straight to GNOMAD Terminal.
  private func requestTerminal() {
    if desktopTerminalApps.isEmpty {
      isPresentingTerminal = true
    } else {
      isConfirmingTerminalChoice = true
    }
  }

  /// "Add another machine" always asks: enter its details manually (the
  /// full `HostSetupView` form), or pair it directly with a one-time code
  /// (`PairNewHostView`) -- so a new GNOMAD Host no longer requires
  /// manually filling out and saving a full profile before pairing even
  /// becomes possible.
  private func requestAddMachine() {
    isConfirmingAddMachineChoice = true
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 0) {
        GnomadScreenHeader {
          GnomadIconButton(systemImage: "gearshape", accessibilityLabel: "Settings") {
            appState.selectedTab = .setup
          }
        }
        .padding(.top, GnomadSpacing.s4)

        GnomadWindow(
          title: "Your Machines",
          minimize: machinesReveal == .expanded
            ? .active(accessibilityLabel: "Minimize Your Machines", action: { toggle($machinesReveal) }) : .inert,
          maximize: machinesReveal == .compact
            ? .active(accessibilityLabel: "Expand Your Machines", action: { toggle($machinesReveal) }) : .inert,
          onTitleTap: { toggle($machinesReveal) }
        ) {
          machinesWindowContent
        }
        .padding(.top, GnomadSpacing.s8)

        if appState.hostProfile != nil, !appState.companionCoordinator.isPaired {
          NotDeskCTA(action: { isPresentingPairHost = true })
            .padding(.top, GnomadSpacing.s5)
        }

        if let launchErrorMessage {
          LaunchErrorBanner(message: launchErrorMessage) { self.launchErrorMessage = nil }
            .padding(.top, GnomadSpacing.s4)
        }

        if let host = appState.hostProfile {
          GnomadWindow(
            title: onDesktopWindowTitle(for: host),
            minimize: appsReveal == .expanded
              ? .active(accessibilityLabel: "Minimize \(onDesktopWindowTitle(for: host))", action: { toggle($appsReveal) }) : .inert,
            maximize: appsReveal == .compact
              ? .active(accessibilityLabel: "Expand \(onDesktopWindowTitle(for: host))", action: { toggle($appsReveal) }) : .inert,
            onTitleTap: { toggle($appsReveal) }
          ) {
            onDesktopWindowContent(host: host)
          }
          .padding(.top, GnomadSpacing.s8)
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
    .sheet(isPresented: $isPresentingTerminal, onDismiss: { pendingAutoRunCommand = nil }) {
      TerminalView(autoRunCommand: pendingAutoRunCommand)
    }
    .confirmationDialog("Open which terminal?", isPresented: $isConfirmingTerminalChoice, titleVisibility: .visible) {
      Button("GNOMAD Terminal") { isPresentingTerminal = true }
      ForEach(desktopTerminalApps) { app in
        Button(app.name) { launch(app) }
      }
      Button("Cancel", role: .cancel) {}
    }
    .sheet(isPresented: $isPresentingShortcuts) {
      CustomShortcutsView(onSelectShortcut: { shortcut in
        isPresentingShortcuts = false
        pendingAutoRunCommand = shortcut.command
        Task { @MainActor in isPresentingTerminal = true }
      })
    }
    .sheet(isPresented: $isPresentingFiles) {
      NavigationStack {
        FilesBrowserView(path: nil)
      }
    }
    .confirmationDialog("Add a machine", isPresented: $isConfirmingAddMachineChoice, titleVisibility: .visible) {
      Button("Enter Host Details") { isPresentingAddMachine = true }
      Button("Pair With a Code") { isPresentingPairNewHost = true }
      Button("Cancel", role: .cancel) {}
    }
    .sheet(isPresented: $isPresentingAddMachine) {
      NavigationStack {
        HostSetupView()
      }
    }
    .sheet(isPresented: $isPresentingPairNewHost) {
      PairNewHostView()
    }
    .sheet(item: $editingProfile) { profile in
      NavigationStack {
        HostSetupView(editingProfile: profile)
      }
    }
    .onDisappear { privacy.concealEndpoints() }
  }

  @ViewBuilder
  private var machinesWindowContent: some View {
    switch machinesReveal {
    case .compact:
      MachinesCompactPreview(
        profiles: appState.savedProfiles,
        activeProfileID: appState.hostProfile?.id,
        activeConnectionState: appState.connectionCoordinator.state,
        reachability: appState.reachability,
        isCheckingReachability: appState.isCheckingReachability,
        isCompanionPaired: appState.companionCoordinator.isPaired,
        onConnect: { appState.beginConnection(to: $0) },
        onEdit: { requestDetails(for: $0) },
        onRecheck: { Task { await appState.refreshReachability() } },
        onAddMachine: { requestAddMachine() }
      )
    case .expanded:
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
          onEdit: { requestDetails(for: $0) },
          onDelete: { profile in Task { await appState.deleteProfile(profile) } },
          onRecheck: { Task { await appState.refreshReachability() } },
          onAddMachine: { requestAddMachine() }
        )
      }
    }
  }

  /// Sanitized host name lives in body metadata, never the window title
  /// (spec: the title stays a fixed "On <platform> Desktop", not the
  /// per-machine hostname) -- but the platform word itself must reflect
  /// the connected host, not assume Ubuntu now that Windows hosts run the
  /// same app-launch/Terminal/Files surface.
  private func onDesktopWindowTitle(for host: HostProfile) -> String {
    host.hostPlatform == .windows ? "On Windows Desktop" : "On Ubuntu Desktop"
  }

  @ViewBuilder
  private func onDesktopWindowContent(host: HostProfile) -> some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
      Text(ConnectionFlow.sanitizedHostName(host.displayName))
        .font(GnomadTypography.technical)
        .foregroundStyle(GnomadPalette.textMuted)
        .lineLimit(1)
        .truncationMode(.middle)

      switch appsReveal {
      case .compact:
        OnDesktopCompactPreview(
          isCompanionPaired: appState.companionCoordinator.isPaired,
          order: quickTileOrder,
          onReorder: { newOrder in
            quickTileOrder = newOrder
            OnDesktopQuickTileOrderStore.save(newOrder)
          },
          onSelectTerminal: { requestTerminal() },
          onSelectFiles: { isPresentingFiles = true },
          onAddShortcut: { isPresentingShortcuts = true }
        )
      case .expanded:
        if appState.companionCoordinator.hostApps.count > 8 {
          searchField
        }
        AppGridView(
          isCompanionPaired: appState.companionCoordinator.isPaired,
          hostApps: filteredHostApps,
          onPairHost: { isPresentingPairHost = true },
          onSelectHostApp: { launch($0) },
          onSelectTerminal: { requestTerminal() },
          onLongPressTerminal: { isPresentingTerminal = true },
          onSelectFiles: { isPresentingFiles = true }
        )
      }
    }
  }

  private func toggle(_ reveal: Binding<SectionReveal>) {
    withAnimation(reduceMotion ? GnomadMotion.reducedFade : GnomadMotion.standard) {
      reveal.wrappedValue = reveal.wrappedValue == .compact ? .expanded : .compact
    }
  }

  private func requestDetails(for profile: HostProfile) {
    Task {
      guard await privacy.authorize(.machineDetails),
            appState.savedProfiles.contains(where: { $0.id == profile.id }) else { return }
      editingProfile = profile
    }
  }

  /// Spec 7.6 first-run/empty state.
  private var emptyState: some View {
    VStack(spacing: GnomadSpacing.s6) {
      StatusIllustration(kind: .empty)
      Button("Add a machine") { requestAddMachine() }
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

/// Standalone card between the two Machines windows -- not another fake
/// window -- shown only while there's a saved/selected host whose companion
/// isn't paired yet, and hidden the instant pairing succeeds (plain
/// condition on `companionCoordinator.isPaired`, no extra bookkeeping
/// needed since `GnomadAppState` is `@Observable`). Leads with the Not-Desk
/// benefit rather than implementation jargon.
private struct NotDeskCTA: View {
  var action: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
      HStack(spacing: GnomadSpacing.s3) {
        Image(systemName: "iphone")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(GnomadPalette.primary)
          .frame(width: 40, height: 40)
          .background(GnomadPalette.surfaceDeep, in: RoundedRectangle(cornerRadius: GnomadRadius.chip, style: .continuous))
          .accessibilityHidden(true)
        GnomadEyebrow("NOT-DESK")
      }
      Text("What desk?")
        .font(GnomadTypography.cardTitle)
        .tracking(GnomadTypography.cardTitleTracking)
        .foregroundStyle(GnomadPalette.text)
      Text("Pair GNOMAD Host to create a dedicated Ubuntu display for your iPhone, plus access host apps, Terminal, and Files.")
        .font(GnomadTypography.body)
        .foregroundStyle(GnomadPalette.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
      Button("Set up Not-Desk", action: action)
        .buttonStyle(.gnomadPrimary)
    }
    .padding(GnomadSpacing.s4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .gnomadCard()
  }
}

// MARK: - Preview fixtures

private let previewUnpairedProfile = HostProfile(displayName: "Example desktop", host: "192.0.2.10", username: "example")

#Preview("Required state 1: unpaired host, both compact, CTA visible") {
  ScrollView {
    VStack(alignment: .leading, spacing: 0) {
      GnomadWindow(
        title: "Your Machines",
        maximize: .active(accessibilityLabel: "Expand Your Machines", action: {})
      ) {
        MachinesCompactPreview(
          profiles: [previewUnpairedProfile],
          activeProfileID: previewUnpairedProfile.id,
          activeConnectionState: .disconnected,
          reachability: [:],
          isCheckingReachability: false,
          isCompanionPaired: false,
          onConnect: { _ in },
          onEdit: { _ in },
          onRecheck: {},
          onAddMachine: {}
        )
      }
      NotDeskCTA(action: {})
        .padding(.top, GnomadSpacing.s5)
      GnomadWindow(
        title: "On Ubuntu Desktop",
        maximize: .active(accessibilityLabel: "Expand On Ubuntu Desktop", action: {})
      ) {
        VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
          Text("t640")
            .font(GnomadTypography.technical)
            .foregroundStyle(GnomadPalette.textMuted)
          OnDesktopCompactPreview(
            isCompanionPaired: false,
            order: OnDesktopQuickTileOrderStore.defaultOrder,
            onReorder: { _ in },
            onSelectTerminal: {},
            onSelectFiles: {},
            onAddShortcut: {}
          )
        }
      }
      .padding(.top, GnomadSpacing.s8)
    }
    .padding(.horizontal, GnomadSpacing.screenGutter)
  }
  .background(GnomadPalette.backgroundGradient)
}

#Preview("Required state 2: paired host, both compact, no CTA") {
  let pairedProfile = HostProfile(displayName: "Example desktop", host: "192.0.2.10", username: "example")
  return ScrollView {
    VStack(alignment: .leading, spacing: 0) {
      GnomadWindow(
        title: "Your Machines",
        maximize: .active(accessibilityLabel: "Expand Your Machines", action: {})
      ) {
        MachinesCompactPreview(
          profiles: [pairedProfile],
          activeProfileID: pairedProfile.id,
          activeConnectionState: .connected,
          reachability: [:],
          isCheckingReachability: false,
          isCompanionPaired: true,
          onConnect: { _ in },
          onEdit: { _ in },
          onRecheck: {},
          onAddMachine: {}
        )
      }
      // No NotDeskCTA here: companion is paired.
      GnomadWindow(
        title: "On Ubuntu Desktop",
        maximize: .active(accessibilityLabel: "Expand On Ubuntu Desktop", action: {})
      ) {
        VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
          Text("t640")
            .font(GnomadTypography.technical)
            .foregroundStyle(GnomadPalette.textMuted)
          OnDesktopCompactPreview(
            isCompanionPaired: true,
            order: OnDesktopQuickTileOrderStore.defaultOrder,
            onReorder: { _ in },
            onSelectTerminal: {},
            onSelectFiles: {},
            onAddShortcut: {}
          )
        }
      }
      .padding(.top, GnomadSpacing.s8)
    }
    .padding(.horizontal, GnomadSpacing.screenGutter)
  }
  .background(GnomadPalette.backgroundGradient)
}
