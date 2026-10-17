import ModebiCore
import SwiftUI

struct DesktopView: View {
  private enum Field: Hashable {
    case host, port, username, password, displayName
  }

  @Environment(ModebiAppState.self) private var appState
  @State private var host = ""
  @State private var port = "3389"
  @State private var username = ""
  @State private var password = ""
  @State private var displayName = "Ubuntu RDP"
  @State private var security: RDPConnectionSecurity = .automatic
  @State private var requestPortrait = true
  @FocusState private var focusedField: Field?

  var body: some View {
    NavigationStack {
      ZStack {
        DesktopSurfacePlaceholder(
          state: appState.connectionCoordinator.state,
          inputMode: appState.inputMode
        )

        VStack {
          connectionCard
            .padding(.horizontal)
            .padding(.top)

          Spacer()
          KeyboardToolbar(
            onSendShortcut: sendShortcut,
            onToggleKeyboard: showKeyboard
          )
          .padding(.horizontal)
          DesktopToolbar(
            inputMode: inputModeBinding,
            sessionControlSupport: appState.companionCoordinator.capabilities?.sessionControl,
            onKeyboard: showKeyboard,
            onDisconnect: disconnect
          )
          .padding()
        }
        .frame(maxWidth: .infinity)
      }
      .navigationTitle("Desktop")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { focusedField = nil }
        }
      }
    }
  }

  private var connectionCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("RDP runtime spike")
        .font(.headline)
      Text("Enter a LAN/VPN Ubuntu RDP target. Modebi will hand this off to the embedded iFreeRDP session view.")
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)

      TextField("Host or IP", text: $host)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textFieldStyle(.roundedBorder)
        .focused($focusedField, equals: .host)
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack {
        TextField("Port", text: $port)
          .keyboardType(.numberPad)
          .textFieldStyle(.roundedBorder)
          .focused($focusedField, equals: .port)
          .frame(maxWidth: .infinity)
        TextField("Display name", text: $displayName)
          .textFieldStyle(.roundedBorder)
          .focused($focusedField, equals: .displayName)
          .frame(maxWidth: .infinity)
      }
      TextField("Username", text: $username)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .textFieldStyle(.roundedBorder)
        .focused($focusedField, equals: .username)
        .frame(maxWidth: .infinity, alignment: .leading)
      SecureField("Password", text: $password)
        .textFieldStyle(.roundedBorder)
        .focused($focusedField, equals: .password)
        .frame(maxWidth: .infinity, alignment: .leading)

      Picker("Security", selection: $security) {
        ForEach(RDPConnectionSecurity.allCases) { option in
          Text(option.title).tag(option)
        }
      }
      .pickerStyle(.segmented)
      Text("For GNOME Remote Desktop, use NLA first; Automatic is the fallback. TLS/RDP modes are rejected by GRD.")
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
      Toggle("Request portrait framebuffer (720×1280)", isOn: $requestPortrait)
      Text("If connection fails, turn this off to retry with 1280×720. Mirrored hosts may keep their physical resolution; rotation scales to fit and does not resize the host.")
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)

      Button {
        connect()
      } label: {
        Label("Launch iFreeRDP session", systemImage: "display.and.arrow.down")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

      if appState.connectionCoordinator.retryExhausted {
        Button {
          retryNow()
        } label: {
          Label("Retry connection", systemImage: "arrow.clockwise")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
  }

  private var inputModeBinding: Binding<InputMode> {
    Binding(
      get: { appState.inputMode },
      set: { appState.inputMode = $0 }
    )
  }

  private func connect() {
    let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
    let parsedPort = Int(port.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 3389
    let profile = RDPConnectionProfile(
      host: cleanHost,
      port: parsedPort,
      username: cleanUsername,
      displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? cleanHost : displayName,
      preferredWidth: requestPortrait ? RDPConnectionProfile.portraitWidth : 1280,
      preferredHeight: requestPortrait ? RDPConnectionProfile.portraitHeight : 720,
      security: security
    )

    Task {
      await appState.connectionCoordinator.connect(profile, password: password)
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
      await appState.connectionCoordinator.forceDisconnect()
    }
  }
}

struct DesktopSurfacePlaceholder: View {
  var state: RDPConnectionState
  var inputMode: InputMode

  var body: some View {
    Rectangle()
      .fill(.black.gradient)
      .overlay {
        VStack(spacing: 16) {
          Image(systemName: "display")
            .font(.system(size: 48))
          Text(statusText)
            .font(.headline)
          Text("Input: \(inputMode.title)")
            .font(.callout.weight(.medium))

          if inputMode == .trackpad {
            VirtualTrackpadView()
              .padding(.horizontal, 24)
          } else {
            Text("The next launch mounts iFreeRDP's session view over this screen.")
              .font(.callout)
              .foregroundStyle(.secondary)
          }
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
