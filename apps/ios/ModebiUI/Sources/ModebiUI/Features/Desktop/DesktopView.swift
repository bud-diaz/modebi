import ModebiCore
import SwiftUI
import UIKit

struct DesktopView: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isPresentingAddDesktop = false
  @State private var controlClusterOffset: CGSize = .zero
  @State private var controlClusterDragOffset: CGSize = .zero

  var body: some View {
    NavigationStack {
      ZStack(alignment: .bottom) {
        DesktopSurfacePlaceholder(
          state: appState.connectionCoordinator.state,
          inputMode: appState.inputMode
        )

        if appState.connectionCoordinator.state == .disconnected {
          ScrollView {
            VStack(spacing: 16) {
              if appState.connectionCoordinator.retryExhausted {
                retryBanner
              }
              SavedDesktopsView(
                profiles: appState.savedProfiles,
                activeProfileID: appState.hostProfile?.id,
                onSelect: { selectAndConnect($0) },
                onDelete: { profile in Task { await appState.deleteProfile(profile) } },
                onAddDesktop: { isPresentingAddDesktop = true }
              )
            }
            .padding()
          }
        } else {
          controlCluster
            .padding(.bottom, 24)
            .offset(
              x: controlClusterOffset.width + controlClusterDragOffset.width,
              y: controlClusterOffset.height + controlClusterDragOffset.height
            )
        }
      }
      .navigationTitle("Desktop")
      .navigationBarTitleDisplayMode(.inline)
      .sheet(isPresented: $isPresentingAddDesktop) {
        NavigationStack {
          HostSetupView()
        }
      }
    }
  }

  private var controlCluster: some View {
    VStack(spacing: 8) {
      dragHandle
      KeyboardToolbar(
        onSendShortcut: sendShortcut,
        onToggleKeyboard: showKeyboard
      )
      DesktopToolbar(
        inputMode: inputModeBinding,
        sessionControlSupport: appState.companionCoordinator.capabilities?.sessionControl,
        onKeyboard: showKeyboard,
        onDisconnect: disconnect
      )
    }
  }

  /// A dedicated grab handle, not the whole cluster -- a `DragGesture`
  /// attached to a container that also holds `Button`s (shortcut keys,
  /// Keyboard, Disconnect/Terminate) intercepts touches meant for those
  /// buttons, so dragging from anywhere on the bar would break tapping it.
  /// Dragging the handle moves the whole cluster via the shared offset
  /// state below; every button keeps working normally.
  private var dragHandle: some View {
    Capsule()
      .fill(.secondary)
      .frame(width: 44, height: 5)
      .padding(10)
      .contentShape(Rectangle())
      .gesture(
        DragGesture()
          .onChanged { value in controlClusterDragOffset = value.translation }
          .onEnded { value in
            controlClusterOffset = clampedOffset(
              CGSize(
                width: controlClusterOffset.width + value.translation.width,
                height: controlClusterOffset.height + value.translation.height
              )
            )
            controlClusterDragOffset = .zero
          }
      )
  }

  private var retryBanner: some View {
    Button {
      retryNow()
    } label: {
      Label("Retry connection", systemImage: "arrow.clockwise")
        .frame(maxWidth: .infinity)
    }
    .buttonStyle(.bordered)
  }

  private var inputModeBinding: Binding<RDPInputMode> {
    Binding(
      get: { appState.inputMode },
      set: { newMode in Task { await appState.setInputMode(newMode) } }
    )
  }

  /// Switching profiles ends any current session first (see
  /// `ModebiAppState.selectProfile`), so this always reconnects with that
  /// profile's own saved credentials rather than reusing whatever was
  /// already live. Mirrors `HomeView`'s identical helper -- same behavior,
  /// just triggered from the Desktop tab's own saved-desktops list instead
  /// of Home's.
  private func selectAndConnect(_ profile: HostProfile) {
    Task {
      await appState.selectProfile(profile)
      await appState.connectToSavedHostIfNeeded()
    }
  }

  private func retryNow() {
    Task {
      await appState.connectionCoordinator.retryNow()
    }
  }

  private func showKeyboard() {
    Task {
      await appState.connectionCoordinator.toggleKeyboard()
    }
  }

  private func sendShortcut(_ shortcut: RDPKeyboardShortcut) {
    Task {
      await appState.connectionCoordinator.sendKeyboardShortcut(shortcut)
    }
  }

  private func disconnect() {
    Task {
      await appState.endSession()
    }
  }

  /// Keeps the floating cluster's drag offset from pushing it fully off the
  /// screen -- loose by design (half the screen's own bounds as the cap),
  /// not pixel-exact against the cluster's own measured size.
  private func clampedOffset(_ offset: CGSize) -> CGSize {
    let bounds = UIScreen.main.bounds.size
    let maxX = max(bounds.width / 2 - 40, 0)
    let maxY = max(bounds.height / 2 - 40, 0)
    return CGSize(
      width: min(max(offset.width, -maxX), maxX),
      height: min(max(offset.height, -maxY), maxY)
    )
  }
}

struct DesktopSurfacePlaceholder: View {
  var state: RDPConnectionState
  var inputMode: RDPInputMode

  var body: some View {
    Rectangle()
      .fill(.black)
      .overlay {
        VStack(spacing: 16) {
          Image(systemName: "display")
            .font(.system(size: 48))
          Text(statusText)
            .font(.headline)
          Text("Input: \(inputMode.title)")
            .font(.callout.weight(.medium))
          // The native iFreeRDP session view covers this entire screen once
          // connected -- its own control bar has a live mode menu with the
          // actual native/fallback status, which this placeholder can't see
          // while disconnected.
          Text("The next launch mounts iFreeRDP's session view over this screen. Switch modes live from its own control bar once connected.")
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .padding()
      }
  }

  private var statusText: String {
    switch state {
    case .disconnected: "Disconnected"
    case .connecting: "Connecting"
    case .connected: "Connected"
    case .reconnecting: "Reconnecting"
    case .failed(let message): "Failed: \(message)"
    }
  }
}
