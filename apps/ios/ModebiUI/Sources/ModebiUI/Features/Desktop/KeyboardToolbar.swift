import ModebiCore
import SwiftUI

/// MVP on-screen keyboard toolbar for `DesktopView`. Only wires shortcuts
/// the FreeRDP bridge actually implements today (see
/// `ModebiFreeRDPSessionLauncher.objcShortcut`): Esc, Tab, Enter, the arrow
/// cluster, and Ctrl+Alt+Del. Standalone Ctrl/Alt/Super modifier keys and a
/// toolbar right-click button have no bridge transport yet -- direct touch
/// already gets a real right-click via `RDPSessionViewController`'s own
/// long-press gesture recognizer once connected. Add the missing modifier
/// keys to `RDPKeyboardShortcut` and the ObjC bridge together, rather than
/// shipping buttons here that would silently no-op.
struct KeyboardToolbar: View {
  var onSendShortcut: (RDPKeyboardShortcut) -> Void
  var onToggleKeyboard: () -> Void

  @State private var ctrlAltDeleteTick = 0

  var body: some View {
    HStack(spacing: 16) {
      VStack(spacing: 8) {
        HStack(spacing: 8) {
          shortcutButton("esc", .escape)
          shortcutButton("tab", .tab)
          shortcutButton("⏎", .enter)
        }
        Button {
          onSendShortcut(.ctrlAltDelete)
          ctrlAltDeleteTick += 1
        } label: {
          Text("Ctrl+Alt+Del")
            .font(.caption.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
      }

      arrowCluster

      Button(action: onToggleKeyboard) {
        Label("Show keyboard", systemImage: "keyboard")
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.bordered)
    }
    .tint(GnomadPalette.primary)
    .padding(12)
    .background(GnomadPalette.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous))
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: GnomadRadius.card, style: .continuous))
    .sensoryFeedback(.impact(weight: .medium), trigger: ctrlAltDeleteTick)
  }

  private var arrowCluster: some View {
    VStack(spacing: 6) {
      arrowButton(.arrowUp, systemImage: "arrowtriangle.up.fill")
      HStack(spacing: 6) {
        arrowButton(.arrowLeft, systemImage: "arrowtriangle.left.fill")
        Color.clear.frame(width: 28, height: 28)
        arrowButton(.arrowRight, systemImage: "arrowtriangle.right.fill")
      }
      arrowButton(.arrowDown, systemImage: "arrowtriangle.down.fill")
    }
  }

  private func shortcutButton(_ title: String, _ shortcut: RDPKeyboardShortcut) -> some View {
    Button {
      onSendShortcut(shortcut)
    } label: {
      Text(title)
        .font(.caption.weight(.semibold))
        .frame(width: 36, height: 28)
    }
    .buttonStyle(.bordered)
  }

  private func arrowButton(_ shortcut: RDPKeyboardShortcut, systemImage: String) -> some View {
    Button {
      onSendShortcut(shortcut)
    } label: {
      Image(systemName: systemImage)
        .frame(width: 28, height: 28)
    }
    .buttonStyle(.bordered)
  }
}
