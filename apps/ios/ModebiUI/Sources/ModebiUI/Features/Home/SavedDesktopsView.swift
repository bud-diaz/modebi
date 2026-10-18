import ModebiCore
import SwiftUI
import UIKit

/// Lists every saved desktop profile so switching hosts never means
/// retyping credentials -- tap connects with that profile's saved
/// password, swipe deletes it. Hidden entirely once there are no saved
/// profiles yet (the dock above already covers that empty state).
struct SavedDesktopsView: View {
  var profiles: [HostProfile]
  var activeProfileID: UUID?
  var onSelect: (HostProfile) -> Void
  var onDelete: (HostProfile) -> Void
  var onAddDesktop: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("Saved desktops")
          .font(.subheadline.weight(.semibold))
        Spacer()
        Button(action: onAddDesktop) {
          Label("Add", systemImage: "plus.circle.fill")
            .font(.subheadline)
        }
      }

      if profiles.isEmpty {
        Text("No saved desktops yet. Add one to connect without retyping credentials each time.")
          .font(.caption)
          .foregroundStyle(.secondary)
      } else {
        VStack(spacing: 0) {
          ForEach(profiles) { profile in
            SwipeToDeleteRow(onDelete: { onDelete(profile) }) {
              SavedDesktopRow(
                profile: profile,
                isActive: profile.id == activeProfileID,
                onSelect: { onSelect(profile) }
              )
            }
            if profile.id != profiles.last?.id {
              Divider()
            }
          }
        }
      }
    }
    .padding(14)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
  }
}

private struct SavedDesktopRow: View {
  var profile: HostProfile
  var isActive: Bool
  var onSelect: () -> Void

  var body: some View {
    Button(action: onSelect) {
      HStack(spacing: 12) {
        Image(systemName: isActive ? "checkmark.circle.fill" : "display")
          .foregroundStyle(isActive ? Color.accentColor : .secondary)
        VStack(alignment: .leading, spacing: 2) {
          Text(profile.displayName)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.primary)
          Text("\(profile.host):\(profile.rdpPort)")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        Spacer()
      }
      .padding(.vertical, 8)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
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
        // at rest, not just the swiped-open portion.
        .background(Color(uiColor: .systemBackground))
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
