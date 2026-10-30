import GnomadCore
import SwiftUI

/// The Machines card stack (docs/gnomad-redesign-spec.md sections 7.2-7.4):
/// one card per saved profile so switching hosts never means retyping
/// credentials, then the dashed "Add another machine" row. Swipe still
/// deletes.
struct MachineListView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var profiles: [HostProfile]
  var activeProfileID: UUID?
  var activeConnectionState: RDPConnectionState
  var reachability: [UUID: MachineAvailability]
  var isCheckingReachability: Bool
  var isCompanionPaired: Bool
  var onConnect: (HostProfile) -> Void
  var onEdit: (HostProfile) -> Void
  var onDelete: (HostProfile) -> Void
  var onRecheck: () -> Void
  var onAddMachine: () -> Void

  var body: some View {
    VStack(spacing: GnomadSpacing.s3) {
      ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
        SwipeToDeleteRow(onDelete: { onDelete(profile) }) {
          MachineCard(
            profile: profile,
            osDescriptor: osDescriptor(for: profile),
            availability: availability(for: profile),
            isChecking: isCheckingReachability,
            isSelected: profile.id == activeProfileID && profiles.count > 1,
            onConnect: { onConnect(profile) },
            onEdit: { onEdit(profile) },
            onRecheck: onRecheck
          )
        }
        .transition(.opacity)
        .animation(
          reduceMotion ? nil : GnomadMotion.standard.delay(Double(index) * 0.04),
          value: profiles.count
        )
      }
      AddMachineRow(action: onAddMachine)
    }
  }

  private func availability(for profile: HostProfile) -> MachineAvailability {
    machineAvailability(for: profile, activeProfileID: activeProfileID, activeConnectionState: activeConnectionState, reachability: reachability)
  }

  private func osDescriptor(for profile: HostProfile) -> String {
    machineOSDescriptor(for: profile, activeProfileID: activeProfileID, isCompanionPaired: isCompanionPaired)
  }
}

/// The active profile always has a real, live `RDPConnectionState`; every
/// other saved profile only has whatever `HostReachabilityProbe` last found
/// (`.unknown` until the first probe resolves) -- never fabricated as
/// "Available." Shared by `MachineListView` and `MachinesCompactPreview` so
/// the compact window preview's single card is never less truthful than
/// the expanded list.
func machineAvailability(
  for profile: HostProfile,
  activeProfileID: UUID?,
  activeConnectionState: RDPConnectionState,
  reachability: [UUID: MachineAvailability]
) -> MachineAvailability {
  guard profile.id == activeProfileID else {
    return reachability[profile.id] ?? .unknown
  }
  switch activeConnectionState {
  case .connected: return .available
  case .connecting: return .connecting
  case .reconnecting, .disconnected, .failed: return reachability[profile.id] ?? .unknown
  }
}

/// Spec 7.3: populate from actual metadata only, never a fabricated OS
/// version. A paired companion means a GNOMAD Host answered -- Windows or
/// Linux, so branch on the profile's own `hostPlatform` rather than
/// assuming Linux (legacy/undetermined profiles without a recorded
/// platform fall back to "Linux machine", matching this function's prior
/// unconditional behavior).
func machineOSDescriptor(for profile: HostProfile, activeProfileID: UUID?, isCompanionPaired: Bool) -> String {
  guard profile.id == activeProfileID, isCompanionPaired else { return "Remote machine" }
  return profile.hostPlatform == .windows ? "Windows machine" : "Linux machine"
}

/// The "Your Machines" window's default compact state (gnomad-ubuntu-window-
/// delta-spec.md): one condensed preview of the active/preferred machine --
/// name, truthful availability, its existing primary connect action -- plus
/// a quiet "N more machines" summary. Deliberately reuses `MachineCard`
/// rather than a second hand-rolled summary row, so the compact preview can
/// never drift from the expanded list's real connect/availability behavior.
struct MachinesCompactPreview: View {
  var profiles: [HostProfile]
  var activeProfileID: UUID?
  var activeConnectionState: RDPConnectionState
  var reachability: [UUID: MachineAvailability]
  var isCheckingReachability: Bool
  var isCompanionPaired: Bool
  var onConnect: (HostProfile) -> Void
  var onEdit: (HostProfile) -> Void
  var onRecheck: () -> Void
  var onAddMachine: () -> Void

  private var preferred: HostProfile? {
    profiles.first(where: { $0.id == activeProfileID }) ?? profiles.first
  }

  var body: some View {
    if let preferred {
      VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
        MachineCard(
          profile: preferred,
          osDescriptor: machineOSDescriptor(for: preferred, activeProfileID: activeProfileID, isCompanionPaired: isCompanionPaired),
          availability: machineAvailability(for: preferred, activeProfileID: activeProfileID, activeConnectionState: activeConnectionState, reachability: reachability),
          isChecking: isCheckingReachability,
          isSelected: false,
          onConnect: { onConnect(preferred) },
          onEdit: { onEdit(preferred) },
          onRecheck: onRecheck
        )
        if profiles.count > 1 {
          let remaining = profiles.count - 1
          Text("\(remaining) more \(remaining == 1 ? "machine" : "machines")")
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textMuted)
        }
      }
    } else {
      VStack(spacing: GnomadSpacing.s4) {
        Text("No machines yet.")
          .font(GnomadTypography.body)
          .foregroundStyle(GnomadPalette.textSecondary)
        Button("Add a machine", action: onAddMachine)
          .buttonStyle(.gnomadPrimary)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, GnomadSpacing.s3)
    }
  }
}

/// Machine card anatomy (spec 7.3). Tapping the card connects -- except on
/// the separate 44pt settings affordance, which only opens details. Offline
/// cards drop the Connect CTA and open details instead of a doomed session;
/// an inconclusive ("unknown") probe still allows connecting.
struct MachineCard: View {
  @Environment(GnomadPrivacyController.self) private var privacy
  var profile: HostProfile
  var osDescriptor: String
  var availability: MachineAvailability
  var isChecking: Bool
  var isSelected: Bool
  var onConnect: () -> Void
  var onEdit: () -> Void
  var onRecheck: () -> Void

  private var isOffline: Bool { availability == .offline }

  private func requestDetails() {
    Task {
      guard await privacy.authorize(.machineDetails) else { return }
      onEdit()
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.s3) {
      HStack(alignment: .top, spacing: GnomadSpacing.s3) {
        MachineGlyph(dimmed: isOffline)
          .frame(width: 72, height: 72)
        VStack(alignment: .leading, spacing: 3) {
          Text(profile.displayName)
            .font(GnomadTypography.cardTitle)
            .tracking(GnomadTypography.cardTitleTracking)
            .foregroundStyle(GnomadPalette.text)
            .lineLimit(2)
          Text(osDescriptor)
            .font(GnomadTypography.caption)
            .foregroundStyle(GnomadPalette.textSecondary)
          TimelineView(.periodic(from: .now, by: 1)) { _ in
            HStack(spacing: 0) {
              let endpoint = GnomadEndpointPresentation(host: profile.host, port: profile.rdpPort)
              let revealed = privacy.isEndpointRevealed(profile.id)
              Text(verbatim: endpoint.accessibilityValue(revealed: revealed))
                .font(GnomadTypography.technical)
                .foregroundStyle(GnomadPalette.textMuted)
                .lineLimit(1)
                .truncationMode(.middle)
                .accessibilityLabel("Network address")
                .accessibilityValue(endpoint.accessibilityValue(revealed: revealed))
              Button {
                if revealed { privacy.hideEndpoint(profile.id) }
                else { Task { await privacy.revealEndpoint(profile.id) } }
              } label: {
                Image(systemName: revealed ? "eye.slash" : "eye")
                  .font(.system(size: 15, weight: .medium))
                  .foregroundStyle(GnomadPalette.textSecondary)
                  .frame(width: 44, height: 44)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("\(revealed ? "Hide" : "Reveal") network address for \(profile.displayName)")
            }
          }
          ConnectionStatusBadge(availability, isChecking: isChecking)
            .padding(.top, 2)
        }
        Spacer(minLength: 0)
        GnomadIconButton(systemImage: "ellipsis", accessibilityLabel: "\(profile.displayName) settings", action: requestDetails)
          .padding(.top, -10)
          .padding(.trailing, -10)
      }

      if isOffline {
        Button("Retry check", action: onRecheck)
          .buttonStyle(.gnomadSecondary)
      } else {
        Button("Connect", action: onConnect)
          .buttonStyle(.gnomadConnect)
          .disabled(availability == .connecting)
          .accessibilityLabel("Connect to \(profile.displayName)")
      }
    }
    .padding(GnomadSpacing.s3)
    .gnomadCard(isOffline ? .subdued : .raised, isSelected: isSelected)
    .contentShape(RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous))
    // Whole-card tap; the inner Buttons win for their own hit areas.
    .onTapGesture { isOffline ? requestDetails() : onConnect() }
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: isOffline ? "Details" : "Connect") { isOffline ? requestDetails() : onConnect() }
    .accessibilityAction(named: "Settings", requestDetails)
    .onDisappear { privacy.hideEndpoint(profile.id) }
  }
}

/// Static abstract GNOMAD machine glyph -- never a fake desktop screenshot
/// presented as a real preview (spec 7.3).
private struct MachineGlyph: View {
  var dimmed: Bool

  var body: some View {
    ZStack(alignment: .bottomLeading) {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(LinearGradient(
          colors: [Color(hex: 0x3A2550), Color(hex: 0x6B3A55)],
          startPoint: .topLeading, endPoint: .bottomTrailing
        ))
      MountainShape()
        .fill(LinearGradient(
          colors: [GnomadPalette.primary.opacity(0.85), Color(hex: 0xEF8269).opacity(0.5)],
          startPoint: .top, endPoint: .bottom
        ))
        .frame(height: 38)
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(GnomadPalette.secondary.opacity(0.35), lineWidth: 1)
    }
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .saturation(dimmed ? 0.2 : 1)
    .opacity(dimmed ? 0.6 : 1)
    .accessibilityHidden(true)
  }
}

private struct MountainShape: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY * 0.7))
    path.addLine(to: CGPoint(x: rect.width * 0.32, y: rect.minY + rect.height * 0.15))
    path.addLine(to: CGPoint(x: rect.width * 0.5, y: rect.height * 0.5))
    path.addLine(to: CGPoint(x: rect.width * 0.7, y: rect.minY))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.height * 0.55))
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}

/// Dashed lavender "Add another machine" row (spec 7.4).
struct AddMachineRow: View {
  var title: String = "Add another machine"
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: "plus")
        .font(GnomadTypography.bodyStrong)
        .foregroundStyle(GnomadPalette.textSecondary)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background {
          RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(GnomadPalette.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1.25, dash: [6, 5]))
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(PressScaleButtonStyle())
  }
}

/// Reveals a Delete button behind `content` on a leading drag, snapping
/// open past the halfway point and closed otherwise. A real `List` with
/// `.swipeActions` would be the stock approach, but the card stack lives
/// inside a parent `ScrollView`, and an unbounded `List` embedded there has
/// no natural height and fights that outer scroll -- so the gesture is
/// rolled by hand here instead.
private struct SwipeToDeleteRow<Content: View>: View {
  var onDelete: () -> Void
  @ViewBuilder var content: Content

  private let deleteButtonWidth: CGFloat = 80
  @State private var dragOffset: CGFloat = 0

  var body: some View {
    ZStack(alignment: .trailing) {
      Button(role: .destructive, action: onDelete) {
        Label("Delete", systemImage: "trash")
          .labelStyle(.iconOnly)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(GnomadPalette.bg)
          .frame(width: deleteButtonWidth - 12)
          .frame(maxHeight: .infinity)
          .background(GnomadPalette.danger, in: RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous))
      }
      .buttonStyle(.plain)
      .opacity(dragOffset < 0 ? 1 : 0)
      .accessibilityHidden(dragOffset == 0)

      content
        .offset(x: dragOffset)
        // The card has its own tap gesture and Buttons -- a plain
        // `.gesture()` never gets a chance to recognize because the nested
        // tap recognizers claim the touch first. `.highPriorityGesture`
        // gives the drag first refusal: once it crosses `minimumDistance`
        // it wins and the tap is cancelled; a touch that never moves that
        // far still falls through as an ordinary tap.
        .highPriorityGesture(
          DragGesture(minimumDistance: 14)
            .onChanged { value in
              guard abs(value.translation.width) > abs(value.translation.height) else { return }
              dragOffset = min(0, max(-deleteButtonWidth, value.translation.width))
            }
            .onEnded { value in
              let shouldOpen = value.translation.width < -deleteButtonWidth / 2
              withAnimation(GnomadMotion.standard) {
                dragOffset = shouldOpen ? -deleteButtonWidth : 0
              }
            }
        )
    }
    .accessibilityAction(named: "Delete", onDelete)
  }
}

// MARK: - Preview fixtures

private let previewProfiles: [HostProfile] = [
  HostProfile(displayName: "Example workstation", host: "192.0.2.10", username: "example"),
  HostProfile(displayName: "Garage Pi", host: "192.0.2.11", username: "example"),
  HostProfile(displayName: "Office tower", host: "192.0.2.12", username: "example"),
]

#Preview("Required state 3: Your Machines expanded, several hosts") {
  ScrollView {
    GnomadWindow(
      title: "Your Machines",
      minimize: .active(accessibilityLabel: "Minimize Your Machines", action: {})
    ) {
      MachineListView(
        profiles: previewProfiles,
        activeProfileID: previewProfiles[0].id,
        activeConnectionState: .disconnected,
        reachability: [previewProfiles[1].id: .available, previewProfiles[2].id: .offline],
        isCheckingReachability: false,
        isCompanionPaired: true,
        onConnect: { _ in },
        onEdit: { _ in },
        onDelete: { _ in },
        onRecheck: {},
        onAddMachine: {}
      )
    }
    .padding()
  }
  .background(GnomadPalette.backgroundGradient)
  .environment(GnomadPrivacyController(authenticator: GnomadPreviewAuthenticator()))
}

#Preview("Machines compact: one host, more below") {
  GnomadWindow(
    title: "Your Machines",
    minimize: .active(accessibilityLabel: "Expand Your Machines", action: {})
  ) {
    MachinesCompactPreview(
      profiles: previewProfiles,
      activeProfileID: previewProfiles[0].id,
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
  .padding()
  .background(GnomadPalette.backgroundGradient)
  .environment(GnomadPrivacyController(authenticator: GnomadPreviewAuthenticator()))
}

#Preview("Machines compact: empty") {
  GnomadWindow(
    title: "Your Machines",
    minimize: .active(accessibilityLabel: "Expand Your Machines", action: {})
  ) {
    MachinesCompactPreview(
      profiles: [],
      activeProfileID: nil,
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
  .padding()
  .background(GnomadPalette.backgroundGradient)
  .environment(GnomadPrivacyController(authenticator: GnomadPreviewAuthenticator()))
}
