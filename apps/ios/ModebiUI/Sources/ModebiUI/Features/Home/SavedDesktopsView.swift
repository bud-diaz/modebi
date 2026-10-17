import ModebiCore
import SwiftUI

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
            SavedDesktopRow(
              profile: profile,
              isActive: profile.id == activeProfileID,
              onSelect: { onSelect(profile) }
            )
            .contextMenu {
              Button(role: .destructive) { onDelete(profile) } label: {
                Label("Delete", systemImage: "trash")
              }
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
