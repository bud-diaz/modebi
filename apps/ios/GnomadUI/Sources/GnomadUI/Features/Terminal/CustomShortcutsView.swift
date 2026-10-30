import GnomadCore
import SwiftUI

/// Lists user-defined "launch GNOMAD Terminal, then run this command"
/// shortcuts. A plain, non-nested `List` -- unlike the machine-card
/// carousel, there's no outer `ScrollView` fighting it, so native
/// `.swipeActions` works cleanly here with no hand-rolled gesture needed.
struct CustomShortcutsView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss
  var onSelectShortcut: (CustomTerminalShortcut) -> Void

  @State private var isPresentingForm = false
  @State private var editingShortcut: CustomTerminalShortcut?

  var body: some View {
    NavigationStack {
      List {
        if appState.customShortcuts.isEmpty {
          Section {
            Text("No shortcuts yet. Create one to launch GNOMAD Terminal and run a command automatically.")
              .font(GnomadTypography.caption)
              .foregroundStyle(GnomadPalette.textMuted)
          }
          .listRowBackground(GnomadPalette.surface)
        } else {
          Section("Shortcuts") {
            ForEach(appState.customShortcuts) { shortcut in
              Button {
                onSelectShortcut(shortcut)
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(shortcut.name)
                    .font(GnomadTypography.bodyStrong)
                    .foregroundStyle(GnomadPalette.text)
                  Text(shortcut.command)
                    .font(GnomadTypography.plexMono(12, relativeTo: .caption))
                    .foregroundStyle(GnomadPalette.textMuted)
                    .lineLimit(1)
                }
              }
              .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                  appState.deleteShortcut(shortcut)
                } label: {
                  Label("Delete", systemImage: "trash")
                }
                Button {
                  editingShortcut = shortcut
                } label: {
                  Label("Edit", systemImage: "pencil")
                }
                .tint(GnomadPalette.secondary)
              }
            }
          }
          .listRowBackground(GnomadPalette.surfaceDeep)
        }

        Section {
          Button {
            isPresentingForm = true
          } label: {
            Label("New Shortcut", systemImage: "plus")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.gnomadPrimary)
        }
        .listRowBackground(Color.clear)
      }
      .scrollContentBackground(.hidden)
      .gnomadScreenBackground()
      .tint(GnomadPalette.primary)
      .navigationTitle("Terminal Shortcuts")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }
        }
      }
      .sheet(isPresented: $isPresentingForm) {
        CustomShortcutFormView(shortcut: nil)
      }
      .sheet(item: $editingShortcut) { shortcut in
        CustomShortcutFormView(shortcut: shortcut)
      }
    }
  }
}

/// Create/edit form for one shortcut. `shortcut == nil` means "new."
struct CustomShortcutFormView: View {
  @Environment(GnomadAppState.self) private var appState
  @Environment(\.dismiss) private var dismiss
  var shortcut: CustomTerminalShortcut?

  @State private var name: String
  @State private var command: String

  init(shortcut: CustomTerminalShortcut?) {
    self.shortcut = shortcut
    _name = State(initialValue: shortcut?.name ?? "")
    _command = State(initialValue: shortcut?.command ?? "")
  }

  private var isValid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField("Claude", text: $name)
        }
        .listRowBackground(GnomadPalette.surfaceDeep)

        Section("Command") {
          TextField("claude", text: $command)
            .font(GnomadTypography.plexMono(15, relativeTo: .body))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        }
        .listRowBackground(GnomadPalette.surfaceDeep)

        Section {
          Button(shortcut == nil ? "Create" : "Save") {
            let saved = CustomTerminalShortcut(
              id: shortcut?.id ?? UUID(),
              name: name.trimmingCharacters(in: .whitespacesAndNewlines),
              command: command.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            appState.addOrUpdateShortcut(saved)
            dismiss()
          }
          .buttonStyle(.gnomadPrimary)
          .disabled(!isValid)
          .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.clear)
      }
      .scrollContentBackground(.hidden)
      .gnomadScreenBackground()
      .tint(GnomadPalette.primary)
      .navigationTitle(shortcut == nil ? "New Shortcut" : "Edit Shortcut")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
      }
    }
  }
}
