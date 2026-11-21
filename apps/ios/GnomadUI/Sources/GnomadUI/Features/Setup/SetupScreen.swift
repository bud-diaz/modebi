import GnomadCore
import SwiftUI
import UIKit

/// Setup (docs/gnomad-redesign-spec.md section 12.2): grouped plum cards for
/// connections and pairing, viewer defaults, help, and About. Never shows
/// saved passwords; requests no permissions.
struct SetupScreen: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(GnomadPrivacyController.self) private var privacy
  @Environment(GnomadThemeStore.self) private var themeStore
  @Environment(\.openURL) private var openURL
  @State private var displaySaveError: String?
  @State private var isPresentingAddMachine = false
  @State private var isPresentingPairHost = false
  @State private var didResetNode = false
  @State private var isChangingAppLock = false
  @State private var isPresentingAcknowledgements = false
  @State private var isAppearanceExpanded = false
  @State private var isHelpExpanded = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// NSUserDefaults keys the native in-session Node persists its position
  /// and collapsed state under (`GnomadFreeRDPDiagnosticSessionViewController.m`).
  static let nodeDefaultsKeys = ["ui.node_position.portrait", "ui.node_position.landscape", "ui.control_bar_collapsed"]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: GnomadSpacing.s6) {
        GnomadScreenHeader()
          .padding(.top, GnomadSpacing.s4)

        connections
        viewer
        appearance
        help
        about
      }
      .padding(.horizontal, GnomadSpacing.screenGutter)
      .padding(.bottom, GnomadSpacing.s8)
    }
    .scrollContentBackground(.hidden)
    .sheet(isPresented: $isPresentingAddMachine) {
      NavigationStack { HostSetupView() }
    }
    .sheet(isPresented: $isPresentingPairHost) {
      PairHostView()
    }
    .sheet(isPresented: $isPresentingAcknowledgements) {
      NavigationStack { AcknowledgementsView() }
    }
  }

  // MARK: Groups

  private var connections: some View {
    GnomadGroup(title: "Connections", chrome: true) {
      Button { isPresentingAddMachine = true } label: {
        GnomadRow(systemImage: "plus", title: "Add a machine", subtitle: "\(appState.savedProfiles.count) saved") {
          chevron
        }
      }
      .buttonStyle(.plain)

      divider

      if appState.companionCoordinator.isPaired {
        GnomadRow(systemImage: "checkmark.seal", title: "GNOMAD Host paired", subtitle: appState.hostProfile.map { ConnectionFlow.sanitizedHostName($0.displayName) })
        if let capabilities = appState.companionCoordinator.capabilities {
          CompanionCapabilitiesView(capabilities: capabilities)
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textSecondary)
        } else {
          Text("Paired. Capabilities haven't loaded yet.")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
        }
        Button("Unpair", role: .destructive) {
          if let profile = appState.hostProfile {
            appState.companionCoordinator.unpair(for: profile)
          }
        }
        .font(GnomadTypography.bodyStrong)
        .foregroundStyle(GnomadPalette.danger)
        .frame(minHeight: 44)
      } else {
        Button { isPresentingPairHost = true } label: {
          GnomadRow(systemImage: "link", title: "Pair GNOMAD Host", subtitle: "Unlocks host apps, terminal, files and Not-Desk.") {
            chevron
          }
        }
        .buttonStyle(.plain)
        .disabled(appState.hostProfile == nil)
      }

      divider

      GnomadRow(systemImage: "lock.shield", title: "LAN or VPN only", subtitle: "Do not expose RDP to the public internet.")
    }
  }

  private var appearance: some View {
    GnomadGroup(
      title: "Appearance",
      chrome: true,
      minimize: isAppearanceExpanded
        ? .active(accessibilityLabel: "Collapse Appearance", action: { toggle($isAppearanceExpanded) }) : .inert,
      maximize: !isAppearanceExpanded
        ? .active(accessibilityLabel: "Expand Appearance", action: { toggle($isAppearanceExpanded) }) : .inert,
      showsContent: isAppearanceExpanded
    ) {
      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        Text("Color Theme")
          .font(GnomadTypography.geist(13, weight: .semibold, relativeTo: .footnote))
          .foregroundStyle(GnomadPalette.textSecondary)
        Text("Make GNOMAD feel like yours.")
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textMuted)
      }

      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        ForEach(GnomadTheme.all) { theme in
          GnomadThemePreviewCard(theme: theme, isSelected: theme.id == themeStore.selectedID) {
            themeStore.select(theme.id)
          }
        }
      }
    }
  }

  private var viewer: some View {
    GnomadGroup(title: "Viewer", chrome: true) {
      VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
        Text("Default input")
          .font(GnomadTypography.geist(13, weight: .semibold, relativeTo: .footnote))
          .foregroundStyle(GnomadPalette.textSecondary)
        Picker("Default input", selection: inputModeBinding) {
          ForEach(RDPInputMode.allCases) { mode in
            Text(mode.gnomadTitle).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        Text("Touch taps exactly where your finger lands. Precision moves a pointer for tiny targets. Switch any time from the GNOMAD Node.")
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textMuted)
          .fixedSize(horizontal: false, vertical: true)
      }

      divider

      Toggle(isOn: Binding(
        get: { appState.phoneDisplayEnabled },
        set: { enabled in
          do {
            try appState.setPhoneDisplayEnabled(enabled)
            displaySaveError = nil
          } catch {
            displaySaveError = error.localizedDescription
          }
        }
      )) {
        GnomadRow(
          systemImage: "iphone",
          title: notDeskToggleTitle,
          subtitle: notDeskToggleSubtitle
        )
      }
      .tint(GnomadPalette.primary)
      .disabled(!appState.phoneDisplayAvailable)
      if appState.notDeskRotateAvailable {
        VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
          Picker("Not-Desk method", selection: notDeskMethodBinding) {
            ForEach(NotDeskMethod.allCases) { method in
              Text(method.title).tag(method)
            }
          }
          .pickerStyle(.segmented)
          .accessibilityLabel("Not-Desk method: extend to a separate display, or rotate this monitor")
          Text(appState.notDeskMethod.explanation)
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      // The portrait shape only applies to the separate (extended) display;
      // a rotated monitor keeps its own size.
      if appState.phoneDisplayAvailable && appState.notDeskMethod == .extend {
        VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
          Picker("Not-Desk display shape", selection: notDeskPortraitPresetBinding) {
            ForEach(NotDeskPortraitPreset.allCases) { preset in
              Text(preset.title).tag(preset)
            }
          }
          .pickerStyle(.segmented)
          let requested = appState.notDeskRequestedPixelSize
          Text(notDeskPickerCaption(requested: requested))
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      // The DPI hint applies regardless of extend/rotate method, so (unlike
      // the shape picker above) this isn't restricted to .extend.
      if appState.phoneDisplayAvailable {
        VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
          Picker("Not-Desk scale", selection: notDeskScaleBinding) {
            ForEach(NotDeskScale.allCases) { scale in
              Text(scale.title).tag(scale)
            }
          }
          .pickerStyle(.segmented)
          .accessibilityLabel("Not-Desk display scale")
          Text("Adjusts how large Ubuntu's UI renders on this iPhone. Takes effect next session.")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if appState.phoneDisplayAvailable {
        VStack(alignment: .leading, spacing: GnomadSpacing.s2) {
          let range = appState.notDeskScale.fineTuneRange
          Slider(
            value: notDeskScaleFineTuneBinding,
            in: Double(range.lowerBound)...Double(range.upperBound),
            step: 20
          )
          .accessibilityLabel("Fine-tune Not-Desk scale")
          .accessibilityValue("\(appState.notDeskEffectiveScalePercent) percent")
          Text("\(appState.notDeskEffectiveScalePercent)% -- fine-tune within \(appState.notDeskScale.title)'s range.")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if let displaySaveError {
        GnomadInlineMessage(text: displaySaveError, tone: .error)
      }

      divider

      Button {
        for key in Self.nodeDefaultsKeys { UserDefaults.standard.removeObject(forKey: key) }
        didResetNode = true
      } label: {
        GnomadRow(
          systemImage: "arrow.uturn.backward.circle",
          title: "Reset Node position",
          subtitle: didResetNode ? "Done. The Node returns to the bottom-right next session." : "Moves the in-session GNOMAD Node back to the bottom-right."
        )
      }
      .buttonStyle(.plain)
    }
  }

  private var help: some View {
    GnomadGroup(
      title: "Help & diagnostics",
      chrome: true,
      minimize: isHelpExpanded
        ? .active(accessibilityLabel: "Collapse Help & diagnostics", action: { toggle($isHelpExpanded) }) : .inert,
      maximize: !isHelpExpanded
        ? .active(accessibilityLabel: "Expand Help & diagnostics", action: { toggle($isHelpExpanded) }) : .inert,
      showsContent: isHelpExpanded
    ) {
      Toggle(isOn: Binding(
        get: { privacy.appLockEnabled },
        set: { enabled in
          guard !isChangingAppLock else { return }
          isChangingAppLock = true
          Task {
            _ = await privacy.setAppLockEnabled(enabled)
            isChangingAppLock = false
          }
        }
      )) {
        GnomadRow(
          systemImage: "lock.shield",
          title: privacy.settingTitle,
          subtitle: "Locks GNOMAD when you leave the app and protects machine details."
        )
      }
      .tint(GnomadPalette.primary)
      .disabled(isChangingAppLock || (!privacy.appLockEnabled && !privacy.authenticator.available))
      if !privacy.authenticator.available || privacy.recoveryMessage != nil {
        GnomadInlineMessage(
          text: privacy.recoveryMessage ?? "Set up a device passcode in iOS Settings to enable app lock.",
          tone: .info
        )
        Button("Open iOS Settings") {
          UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        }
        .frame(minHeight: 44)
      }
      Text("Face ID data is evaluated by iOS and is never received or stored by GNOMAD.")
        .font(GnomadTypography.caption)
        .foregroundStyle(GnomadPalette.textMuted)
        .fixedSize(horizontal: false, vertical: true)
      divider
      GnomadRow(systemImage: "figure.walk.motion", title: "Motion", subtitle: "GNOMAD follows the iOS Reduce Motion setting.")
      divider
      GnomadRow(systemImage: "doc.text.magnifyingglass", title: "Session diagnostics", subtitle: "Connection logs are written to Documents/GnomadRDPDebug.log on this iPhone. They never leave the device.")
    }
  }

  private var about: some View {
    GnomadGroup(
      title: "About GNOMAD",
      chrome: true,
      maximize: .active(
        accessibilityLabel: "Open GNOMAD website",
        accessibilityHint: "Opens the GNOMAD product page in your browser.",
        action: { openURL(GnomadLinks.productPage) }
      )
    ) {
      HStack(spacing: GnomadSpacing.s3) {
        GnomadMascot(.curious, showsFeet: true)
          .frame(width: 64, height: 64)
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: GnomadLogo.expansion)
            .font(GnomadTypography.bodyStrong)
            .foregroundStyle(GnomadPalette.text)
          Text("The desktop isn’t a place.")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.secondary)
          Text(verbatim: "Version \(Self.appVersion)")
            .font(GnomadTypography.technical)
            .foregroundStyle(GnomadPalette.textMuted)
        }
      }
      .accessibilityElement(children: .combine)

      divider

      Button { isPresentingAcknowledgements = true } label: {
        GnomadRow(systemImage: "doc.text", title: "Acknowledgements", subtitle: "Third-party software licenses.") {
          chevron
        }
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: Helpers

  private var chevron: some View {
    Image(systemName: "chevron.right")
      .font(.system(size: 13, weight: .semibold))
      .foregroundStyle(GnomadPalette.textMuted)
  }

  private func toggle(_ isExpanded: Binding<Bool>) {
    withAnimation(reduceMotion ? GnomadMotion.reducedFade : GnomadMotion.standard) {
      isExpanded.wrappedValue.toggle()
    }
  }

  private var divider: some View {
    Rectangle()
      .fill(GnomadPalette.secondary.opacity(0.18))
      .frame(height: 1)
  }

  private var inputModeBinding: Binding<RDPInputMode> {
    Binding(
      get: { appState.inputMode },
      set: { newMode in Task { await appState.setInputMode(newMode) } }
    )
  }

  private var notDeskToggleTitle: String {
    if appState.phoneDisplayComingSoon { return "Not-Desk · Primary Mirror (Coming Soon)" }
    return appState.hostProfile?.hostPlatform == .windows ? "Not-Desk · Primary Mirror" : "Not-Desk"
  }

  /// Truthful per-platform copy for the toggle row (spec: never call this a
  /// virtual/extended/resized display -- Windows only ever mirrors the real
  /// primary monitor into a phone-sized RDP stream).
  private var notDeskToggleSubtitle: String {
    if appState.phoneDisplayComingSoon {
      return "Still being refined on Windows -- the mirrored stream renders unreliably today. Temporarily disabled, not broken; ordinary mirrored RDP remains available."
    }
    guard appState.phoneDisplayAvailable else {
      return "Requires a paired GNOMAD Host with display support. Ordinary mirrored RDP remains available."
    }
    if appState.hostProfile?.hostPlatform == .windows {
      return "Mirrors your PC's primary screen at a phone-sized stream. Your monitor stays unchanged; this is not a separate Windows desktop."
    }
    if appState.notDeskMethod == .rotatePrimary {
      return "Rotates your Ubuntu monitor to portrait for this iPhone. Ending the session restores your original display setup."
    }
    return "Creates a dedicated Ubuntu display for this iPhone. Ending the session restores your original display setup."
  }

  private func notDeskPickerCaption(requested: (width: Int, height: Int)) -> String {
    if appState.hostProfile?.hostPlatform == .windows {
      return "Requests a \(requested.width)×\(requested.height) stream from the host. Takes effect next session. A landscape PC screen is letterboxed to fit, not rotated or resized."
    }
    return "Requests \(requested.width)×\(requested.height) from the host. Takes effect next session. Rotating your iPhone scales this fixed portrait desktop to fit -- it doesn't rotate the Ubuntu display."
  }

  private var notDeskMethodBinding: Binding<NotDeskMethod> {
    Binding(
      get: { appState.notDeskMethod },
      set: { newMethod in
        do {
          try appState.setNotDeskMethod(newMethod)
          displaySaveError = nil
        } catch {
          displaySaveError = error.localizedDescription
        }
      }
    )
  }

  private var notDeskPortraitPresetBinding: Binding<NotDeskPortraitPreset> {
    Binding(
      get: { appState.notDeskPortraitPreset },
      set: { newPreset in
        do {
          try appState.setNotDeskPortraitPreset(newPreset)
          displaySaveError = nil
        } catch {
          displaySaveError = error.localizedDescription
        }
      }
    )
  }

  private var notDeskScaleBinding: Binding<NotDeskScale> {
    Binding(
      get: { appState.notDeskScale },
      set: { newScale in
        do {
          try appState.setNotDeskScale(newScale)
          displaySaveError = nil
        } catch {
          displaySaveError = error.localizedDescription
        }
      }
    )
  }

  private var notDeskScaleFineTuneBinding: Binding<Double> {
    Binding(
      get: { Double(appState.notDeskEffectiveScalePercent) },
      set: { newValue in
        do {
          try appState.setNotDeskScaleFineTune(UInt32(newValue))
          displaySaveError = nil
        } catch {
          displaySaveError = error.localizedDescription
        }
      }
    )
  }

  static var appVersion: String { appVersion(in: Bundle.main.infoDictionary ?? [:]) }

  static func appVersion(in info: [String: Any]) -> String {
    info["CFBundleShortVersionString"] as? String ?? "–"
  }
}

#Preview("Required state 7: two inert-chrome Settings windows") {
  ScrollView {
    VStack(alignment: .leading, spacing: GnomadSpacing.s6) {
      GnomadGroup(title: "Connections", chrome: true) {
        GnomadRow(systemImage: "plus", title: "Add a machine", subtitle: "3 saved")
        Rectangle().fill(GnomadPalette.secondary.opacity(0.18)).frame(height: 1)
        GnomadRow(systemImage: "lock.shield", title: "LAN or VPN only", subtitle: "Do not expose RDP to the public internet.")
      }
      GnomadGroup(title: "Help & diagnostics", chrome: true) {
        GnomadRow(systemImage: "figure.walk.motion", title: "Motion", subtitle: "GNOMAD follows the iOS Reduce Motion setting.")
        Rectangle().fill(GnomadPalette.secondary.opacity(0.18)).frame(height: 1)
        GnomadRow(systemImage: "doc.text.magnifyingglass", title: "Session diagnostics", subtitle: "Connection logs are written locally. They never leave the device.")
      }
    }
    .padding(.horizontal, GnomadSpacing.screenGutter)
    .padding(.vertical, GnomadSpacing.s6)
  }
  .background(GnomadPalette.backgroundGradient)
}

extension RDPInputMode {
  /// Spec 10.3/11.2 labels: Direct Touch is "Touch (Direct)"; the explicit
  /// alternate pointer mode is "Precision".
  var gnomadTitle: String {
    switch self {
    case .directTouch: "Touch (Direct)"
    case .mouseCompatibility: "Precision"
    }
  }
}
