import SwiftUI

/// First-run screen shown while `ModebiAppState.hostProfile == nil`. Once
/// `HostSetupView` saves a profile, `RootView` swaps to the real `TabView`
/// automatically (see its `hostProfile == nil` branch).
struct OnboardingView: View {
  var body: some View {
    NavigationStack {
      VStack(spacing: 24) {
        Spacer()

        VStack(spacing: 12) {
          Image(systemName: "display")
            .font(.system(size: 56))
            .foregroundStyle(.blue)
          Text("Connect to your Ubuntu computer")
            .font(.title2.weight(.semibold))
            .multilineTextAlignment(.center)
          Text("Modebi gives your iPhone a mobile-first way to use one Ubuntu desktop over RDP.")
            .font(.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)

        Label("Use a LAN or VPN connection only. Do not expose RDP to the public internet.", systemImage: "lock.shield")
          .font(.footnote)
          .foregroundStyle(.secondary)
          .padding()
          .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .padding(.horizontal, 24)

        Spacer()

        NavigationLink {
          HostSetupView()
        } label: {
          Label("Add your Ubuntu host", systemImage: "plus.circle.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
      }
    }
  }
}
