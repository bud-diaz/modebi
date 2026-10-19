import ModebiCore
import SwiftUI
import UIKit

struct DesktopView: View {
  @Environment(ModebiAppState.self) private var appState
  @State private var isPresentingAddDesktop = false
  @AppStorage("ui.control_bar_collapsed") private var isControlClusterCollapsed = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var controlClusterOffset: CGSize = .zero
  @State private var controlClusterDragOffset: CGSize = .zero
  @State private var controlClusterSize: CGSize = .zero
  @State private var controlAreaSize: CGSize = .zero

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
        }
      }
      .overlay {
        if appState.connectionCoordinator.state != .disconnected {
          GeometryReader { geometry in
            controlCluster
              .background {
                GeometryReader { cluster in
                  Color.clear.preference(key: ControlClusterSizeKey.self, value: cluster.size)
                }
              }
              .onPreferenceChange(ControlClusterSizeKey.self) { controlClusterSize = $0 }
              .position(clusterPosition(in: geometry.size))
              .onChange(of: geometry.size, initial: true) { _, size in controlAreaSize = size }
          }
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
    Group {
      if isControlClusterCollapsed {
        Button(action: toggleControlCluster) {
          Image(systemName: "rectangle.expand.vertical")
            .font(.system(size: 18, weight: .semibold))
            .frame(width: 44, height: 44)
            .background(.thinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Expand desktop controls")
        // A simultaneous drag lets the glyph remain a real, tappable button.
        .simultaneousGesture(clusterDragGesture)
      } else {
        VStack(spacing: 8) {
          HStack(spacing: 4) {
            dragHandle
            Button(action: toggleControlCluster) {
              Image(systemName: "chevron.down")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Collapse desktop controls")
          }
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
    }
    .transition(.opacity)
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
      .gesture(clusterDragGesture)
  }

  private var clusterDragGesture: some Gesture {
    DragGesture(minimumDistance: 10)
      .onChanged { value in controlClusterDragOffset = value.translation }
      .onEnded { value in
        // GeometryReader's live bounds account for rotation and the software
        // keyboard. Snap horizontally to the edge nearest the projected end.
        let bounds = controlAreaSize
        let projectedX = bounds.width / 2 + controlClusterOffset.width
          + value.predictedEndTranslation.width
        let edgeX = projectedX < bounds.width / 2
          ? controlClusterSize.width / 2 + 12
          : bounds.width - controlClusterSize.width / 2 - 12
        let halfHeight = controlClusterSize.height / 2
        let restingY = bounds.height - 24 - halfHeight
        let projectedY = restingY + controlClusterOffset.height
          + value.predictedEndTranslation.height
        let targetY = min(max(projectedY, halfHeight + 12),
          max(halfHeight + 12, bounds.height - halfHeight - 12))
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 1)) {
          controlClusterOffset = CGSize(
            width: edgeX - bounds.width / 2,
            height: targetY - restingY
          )
          controlClusterDragOffset = .zero
        }
      }
  }

  private func toggleControlCluster() {
    withAnimation(
      reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 1),
      completionCriteria: .logicallyComplete
    ) {
      isControlClusterCollapsed.toggle()
    } completion: {
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
  }

  private func clusterPosition(in bounds: CGSize) -> CGPoint {
    let halfWidth = controlClusterSize.width / 2
    let halfHeight = controlClusterSize.height / 2
    let desiredX = bounds.width / 2 + controlClusterOffset.width + controlClusterDragOffset.width
    let desiredY = bounds.height - 24 - halfHeight
      + controlClusterOffset.height + controlClusterDragOffset.height
    return CGPoint(
      x: min(max(desiredX, halfWidth + 12), max(halfWidth + 12, bounds.width - halfWidth - 12)),
      y: min(max(desiredY, halfHeight + 12), max(halfHeight + 12, bounds.height - halfHeight - 12))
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
}

private struct ControlClusterSizeKey: PreferenceKey {
  static let defaultValue: CGSize = .zero
  static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
    value = nextValue()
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
