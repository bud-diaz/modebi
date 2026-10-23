import GnomadCore
import SwiftUI

/// Read-only directory browser. `path == nil` means the server's default
/// root (the host user's home directory); tapping a subdirectory pushes
/// another `FilesBrowserView` for that path.
struct FilesBrowserView: View {
  @Environment(GnomadAppState.self) private var appState
  var path: String?

  @State private var listing: DirectoryListing?
  @State private var isLoading = true
  @State private var errorMessage: String?

  var body: some View {
    List {
      if let errorMessage {
        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.red)
      } else if let listing {
        if listing.entries.isEmpty {
          Text("Empty directory.")
            .foregroundStyle(.secondary)
        } else {
          ForEach(listing.entries) { entry in
            row(for: entry)
          }
        }
      }
    }
    .overlay {
      if isLoading && listing == nil && errorMessage == nil {
        ProgressView()
      }
    }
    .navigationTitle(title)
    .task { await load() }
    .refreshable { await load() }
  }

  private var title: String {
    guard let path else { return "Files" }
    return URL(fileURLWithPath: path).lastPathComponent
  }

  @ViewBuilder
  private func row(for entry: FileEntry) -> some View {
    if entry.kind == "directory" {
      NavigationLink(entry.name) {
        FilesBrowserView(path: entry.path)
      }
    } else {
      NavigationLink(entry.name) {
        FilePreviewView(entry: entry)
      }
    }
  }

  private func load() async {
    guard let profile = appState.hostProfile else {
      errorMessage = "No host configured."
      isLoading = false
      return
    }
    isLoading = true
    if let result = await appState.filesCoordinator.listFiles(path: path, host: profile) {
      listing = result
      errorMessage = nil
    } else {
      errorMessage = appState.filesCoordinator.lastError?.userMessage ?? "Couldn't load this directory."
    }
    isLoading = false
  }
}

/// Read-only text preview. Per the Phase 4+ Terminal/Files plan, files
/// the host can't return as text (binary, oversized, non-UTF-8) show a
/// plain "can't preview" placeholder instead of an error -- the listing
/// itself already showed the entry, so this is just a read attempt that
/// didn't pan out, not a failure worth alarming over.
struct FilePreviewView: View {
  @Environment(GnomadAppState.self) private var appState
  var entry: FileEntry

  @State private var content: String?
  @State private var cannotPreview = false
  @State private var errorMessage: String?
  @State private var isLoading = true

  var body: some View {
    Group {
      if let content {
        ScrollView {
          Text(content)
            .font(.system(.body, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .padding()
        }
      } else if cannotPreview {
        unavailable(title: "Can't preview this file", systemImage: "doc.questionmark", message: "GNOMAD can't show \(entry.name) as text.")
      } else if let errorMessage {
        unavailable(title: "Couldn't open file", systemImage: "exclamationmark.triangle", message: errorMessage)
      } else if isLoading {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .navigationTitle(entry.name)
    .task { await load() }
  }

  private func unavailable(title: String, systemImage: String, message: String) -> some View {
    VStack(spacing: 12) {
      Image(systemName: systemImage)
        .font(.system(size: 36))
        .foregroundStyle(.secondary)
      Text(title)
        .font(.headline)
      Text(message)
        .font(.callout)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .padding(.horizontal)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func load() async {
    guard let profile = appState.hostProfile else {
      errorMessage = "No host configured."
      isLoading = false
      return
    }
    if let file = await appState.filesCoordinator.readFile(path: entry.path, host: profile) {
      content = file.content
    } else if case .server(let status, _, _)? = appState.filesCoordinator.lastError, status == 415 || status == 413 {
      cannotPreview = true
    } else {
      errorMessage = appState.filesCoordinator.lastError?.userMessage ?? "Couldn't open this file."
    }
    isLoading = false
  }
}
