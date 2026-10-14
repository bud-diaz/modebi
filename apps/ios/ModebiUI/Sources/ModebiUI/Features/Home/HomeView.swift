import SwiftUI

struct HomeView: View {
  @Environment(ModebiAppState.self) private var appState

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          VStack(alignment: .leading, spacing: 8) {
            Text("Modebi")
              .font(.largeTitle.weight(.bold))
            Text("Your Ubuntu computer, shaped for iPhone.")
              .font(.body)
              .foregroundStyle(.secondary)
          }

          LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 16)], spacing: 16) {
            HomeShortcut(title: "Desktop", systemImage: "display") {
              appState.selectedTab = .desktop
            }
            HomeShortcut(title: "Terminal", systemImage: "terminal") {}
            HomeShortcut(title: "Files", systemImage: "folder") {}
            HomeShortcut(title: "Pair Host", systemImage: "link") {}
          }

          Text("Host app discovery will appear here after pairing Modebi Host.")
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .padding(20)
      }
      .navigationTitle("Home")
    }
  }
}

private struct HomeShortcut: View {
  var title: String
  var systemImage: String
  var action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 10) {
        Image(systemName: systemImage)
          .font(.title2)
          .frame(width: 52, height: 52)
          .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        Text(title)
          .font(.caption.weight(.medium))
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 12)
    }
    .buttonStyle(PressScaleButtonStyle())
  }
}
