import SwiftUI

/// Full-screen connection experience (docs/gnomad-redesign-spec.md sections
/// 8, 9 and 13). Tabs are hidden while this is up. Shows only real stages
/// from `ConnectionFlow`; Cancel is available immediately and aborts safely
/// via `GnomadAppState.cancelConnection()`.
struct ConnectingScreen: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var flow: ConnectionFlow

  var body: some View {
    GeometryReader { geometry in
      VStack(spacing: 0) {
        if flow.isFailed || flow.isReconnecting {
          Spacer(minLength: geometry.size.height * 0.14)
          failureContent
          Spacer()
        } else if flow.stage == .adapting {
          Spacer(minLength: geometry.size.height * 0.1)
          AdaptingIllustration()
          Spacer()
        } else {
          Spacer().frame(height: geometry.size.height * 0.1)
          GnomadMascot(.walking, showsFeet: true, animated: !reduceMotion)
            .frame(width: 112, height: 112)
          Spacer().frame(height: max(geometry.size.height * 0.12, GnomadSpacing.s8))
          ConnectionTimeline(flow: flow)
            .frame(maxWidth: .infinity)
          if let disclosure = notDeskDisclosure {
            Text(disclosure)
              .font(GnomadTypography.caption)
              .foregroundStyle(GnomadPalette.textMuted)
              .padding(.top, GnomadSpacing.s2)
              .accessibilityLabel(disclosure)
          }
          Spacer()
        }
        actions
          .padding(.bottom, GnomadSpacing.s6)
      }
      .padding(.horizontal, GnomadSpacing.screenGutter)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .gnomadScreenBackground()
    .onChange(of: flow.stage, initial: true) { _, _ in
      AccessibilityNotification.Announcement(ConnectionStageCopy.announcement(for: flow)).post()
    }
  }

  /// Host-reported primary/stream geometry, or the explicit native fallback.
  /// Neither wording claims an extra Windows display or a changed monitor.
  private var notDeskDisclosure: String? {
    switch appState.notDeskPreparation {
    case .windowsPrimaryMirror(let sourceWidth, let sourceHeight, let streamWidth, let streamHeight):
      return "Primary \(sourceWidth) × \(sourceHeight) → phone stream \(streamWidth) × \(streamHeight)"
    case .nativeFallback(let message):
      return message
    case .linuxRotatedPrimary:
      return "Your PC's monitor is rotated to portrait for this session."
    case .native, .linuxPhoneDisplay:
      return nil
    }
  }

  @ViewBuilder
  private var failureContent: some View {
    switch flow.stage {
    case .failed(let reason, _):
      StatusIllustration(kind: .disconnected(isRetrying: false), hostName: flow.hostName, detail: reason)
    default:
      StatusIllustration(kind: .disconnected(isRetrying: true), hostName: flow.hostName)
    }
  }

  @ViewBuilder
  private var actions: some View {
    switch flow.stage {
    case .failed(_, let canRetry):
      VStack(spacing: GnomadSpacing.s3) {
        if canRetry {
          Button("Reconnect") { appState.retryConnection() }
            .buttonStyle(.gnomadPrimary)
        }
        Button("Back to machines") { appState.dismissConnectionFailure() }
          .buttonStyle(.gnomadSecondary)
      }
      .frame(maxWidth: 360)
    default:
      Button("Cancel") { appState.cancelConnection() }
        .buttonStyle(.gnomadSecondary)
        .frame(maxWidth: 360)
    }
  }
}

/// Adaptive Geometry transition (spec 9): a landscape desktop frame morphs
/// toward a portrait one while the mascot perches above. Illustrative only --
/// never presented as a live preview. 450ms morph once; Reduce Motion gets a
/// short crossfade and a static frame. Progress is indeterminate because the
/// companion's display reconfiguration reports no percentage.
struct AdaptingIllustration: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var morphed = false

  var body: some View {
    VStack(spacing: GnomadSpacing.s6) {
      ZStack(alignment: .top) {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .strokeBorder(GnomadPalette.secondary.opacity(0.45), lineWidth: 1.5)
          .frame(width: 110, height: 190)
          .offset(y: 46)
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .fill(LinearGradient(
            colors: [GnomadPalette.surfaceRaised, Color(hex: 0x6B3A55), GnomadPalette.primary.opacity(0.75)],
            startPoint: .topLeading, endPoint: .bottomTrailing
          ))
          .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .strokeBorder(GnomadPalette.secondary, lineWidth: 1.5)
          }
          .frame(width: morphed ? 118 : 230, height: morphed ? 196 : 140)
          .rotation3DEffect(.degrees(morphed ? 0 : 12), axis: (x: 1, y: -0.4, z: 0))
          .offset(y: 46)
        GnomadMascot(.neutral, showsFeet: true)
          .frame(width: 80, height: 80)
          .offset(y: -18)
      }
      .frame(maxWidth: 300, maxHeight: 260)
      .accessibilityHidden(true)

      VStack(spacing: GnomadSpacing.s2) {
        Text("Adapting desktop...")
          .textCase(.uppercase)
          .font(GnomadTypography.plexMono(12, weight: .semibold, relativeTo: .caption))
          .tracking(GnomadTypography.statusTracking)
          .foregroundStyle(GnomadPalette.text)
        Text("Preparing your screen and input")
          .font(GnomadTypography.caption)
          .foregroundStyle(GnomadPalette.textSecondary)
      }
      IndeterminateBar()
        .frame(width: 180, height: 4)
    }
    .onAppear {
      withAnimation(reduceMotion ? GnomadMotion.reducedFade : GnomadMotion.scene) { morphed = true }
    }
  }
}

/// 4pt indeterminate progress -- a segment sliding across a track, no
/// percentage. Static half-filled track under Reduce Motion.
struct IndeterminateBar: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      ZStack(alignment: .leading) {
        Capsule().fill(GnomadPalette.surfaceRaised)
        if reduceMotion {
          Capsule().fill(GnomadPalette.primary).frame(width: width * 0.4)
        } else {
          TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
            Capsule()
              .fill(GnomadPalette.primary)
              .frame(width: width * 0.35)
              .offset(x: (width * 1.35) * t - width * 0.35)
          }
        }
      }
      .clipShape(Capsule())
    }
    .accessibilityLabel("In progress")
  }
}
