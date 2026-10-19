import ModebiCore
import SwiftUI

/// The Machines dashboard: one card per saved profile so switching hosts
/// never means retyping credentials. Connect is the prominent primary
/// action; editing lives behind a separate affordance so it's never an
/// accidental tap; swipe still deletes.
struct SavedDesktopsView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var profiles: [HostProfile]
  var activeProfileID: UUID?
  var activeConnectionState: RDPConnectionState
  var reachability: [UUID: MachineAvailability]
  var onSelect: (HostProfile) -> Void
  var onEdit: (HostProfile) -> Void
  var onDelete: (HostProfile) -> Void
  var onAddDesktop: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: GnomadSpacing.small) {
      HStack {
        Text("Your machines")
          .font(GnomadTypography.geist(15, weight: .semibold))
        Spacer()
        Button(action: onAddDesktop) {
          Label("Add", systemImage: "plus.circle.fill")
            .font(.subheadline)
        }
      }

      if profiles.isEmpty {
        Text("Your desk is looking a little empty. Add a machine to take your desktop somewhere else.")
          .font(.caption)
          .foregroundStyle(.secondary)
      } else {
        VStack(spacing: GnomadSpacing.small) {
          ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
            SwipeToDeleteRow(onDelete: { onDelete(profile) }) {
              MachineCard(
                profile: profile,
                isActive: profile.id == activeProfileID,
                availability: availability(for: profile),
                onConnect: { onSelect(profile) },
                onEdit: { onEdit(profile) }
              )
            }
            .transition(.opacity)
            .animation(
              reduceMotion ? nil : .easeOut(duration: 0.2).delay(Double(index) * 0.05),
              value: profiles.count
            )
          }
        }
      }
    }
    .padding(GnomadSpacing.medium)
    .gnomadCardBackground()
  }

  /// The active profile always has a real, live `RDPConnectionState`; every
  /// other saved profile only has whatever `HostReachabilityProbe` last
  /// found (defaulting to `.unknown` until that first probe resolves) --
  /// never fabricated as "Available."
  private func availability(for profile: HostProfile) -> MachineAvailability {
    guard profile.id == activeProfileID else {
      return reachability[profile.id] ?? .unknown
    }
    switch activeConnectionState {
    case .connected: return .available
    case .connecting, .reconnecting: return .connecting
    case .disconnected: return reachability[profile.id] ?? .unknown
    case .failed: return .offline
    }
  }
}

private struct MachineCard: View {
  var profile: HostProfile
  var isActive: Bool
  var availability: MachineAvailability
  var onConnect: () -> Void
  var onEdit: () -> Void

  var body: some View {
    HStack(spacing: GnomadSpacing.medium) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 6) {
          Text(profile.displayName)
            .font(GnomadTypography.geist(16, weight: .semibold))
            .foregroundStyle(.primary)
          if isActive {
            Image(systemName: "checkmark.circle.fill")
              .font(.caption)
              .foregroundStyle(GnomadPalette.primary)
          }
        }
        Text("\(profile.host):\(profile.rdpPort)")
          .font(GnomadTypography.plexMono(12))
          .foregroundStyle(.secondary)
        StatusBadge(availability)
      }

      Spacer()

      Button(action: onEdit) {
        Image(systemName: "ellipsis.circle")
          .font(.title3)
          .foregroundStyle(.secondary)
          .frame(width: 32, height: 32)
      }
      .buttonStyle(.plain)

      Button(action: onConnect) {
        Text("Connect")
          .font(GnomadTypography.geist(14, weight: .semibold))
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
      }
      .buttonStyle(.borderedProminent)
      .tint(GnomadPalette.primary)
    }
    .padding(GnomadSpacing.medium)
    .gnomadCardBackground(tier: .interactive)
    .contentShape(Rectangle())
  }
}

/// Reveals a Delete button behind `content` on a leading drag, snapping
/// open past the halfway point and closed otherwise. A real `List` with
/// `.swipeActions` would be the stock approach, but `SavedDesktopsView`
/// lives inside a parent `ScrollView` (Home/Desktop's own), and an
/// unbounded `List` embedded there has no natural height and fights that
/// outer scroll -- so the gesture is rolled by hand here instead.
private struct SwipeToDeleteRow<Content: View>: View {
  var onDelete: () -> Void
  @ViewBuilder var content: Content

  private let deleteButtonWidth: CGFloat = 72
  @State private var dragOffset: CGFloat = 0

  var body: some View {
    ZStack(alignment: .trailing) {
      Button(role: .destructive, action: onDelete) {
        Label("Delete", systemImage: "trash")
          .font(.subheadline.weight(.medium))
          .foregroundStyle(.white)
          .frame(width: deleteButtonWidth, height: 44)
      }
      .buttonStyle(.plain)
      .background(Color.red)

      content
        // Opaque, not `.regularMaterial` -- a translucent background here
        // sits directly over the solid red delete button in the ZStack
        // below, so its blur lets red bleed through across the whole row
        // at rest, not just the swiped-open portion. Matches the app
        // canvas (not `.systemBackground`) now that it's GNOMAD's own
        // Deep Aubergine, not the system default.
        .background(GnomadPalette.background)
        .offset(x: dragOffset)
        // `content` is itself a `Button` (tap-to-connect) -- a plain
        // `.gesture()` here never gets a chance to recognize because the
        // nested button's own tap recognizer claims the touch first, so
        // swiping did nothing at all. `.highPriorityGesture` gives the drag
        // first refusal: once it crosses `minimumDistance` it wins and the
        // button's tap is cancelled; a touch that never moves that far
        // still falls through to the button as an ordinary tap.
        .highPriorityGesture(
          DragGesture(minimumDistance: 10)
            .onChanged { value in
              dragOffset = min(0, max(-deleteButtonWidth, value.translation.width))
            }
            .onEnded { value in
              let shouldOpen = value.translation.width < -deleteButtonWidth / 2
              withAnimation(.easeOut(duration: 0.2)) {
                dragOffset = shouldOpen ? -deleteButtonWidth : 0
              }
            }
        )
    }
    .clipShape(Rectangle())
  }
}
