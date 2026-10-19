import SwiftUI

/// First-run screen shown while `ModebiAppState.hostProfile == nil`. Once
/// `HostSetupView` saves a profile, `RootView` swaps to the real `TabView`
/// automatically (see its `hostProfile == nil` branch).
struct OnboardingView: View {
  var body: some View {
    NavigationStack {
      VStack(spacing: GnomadSpacing.xLarge) {
        Spacer()

        VStack(spacing: GnomadSpacing.medium) {
          // The simplified mark here, not the full illustrated mascot --
          // that's deferred, separately-approved future work
          // (docs/redesign_concept.md section 2).
          GnomadMark()
            .frame(width: 72, height: 72)
          Text("Connect to your Ubuntu computer")
            .font(GnomadTypography.geist(22, weight: .semibold, relativeTo: .title2))
            .foregroundStyle(GnomadPalette.text)
            .multilineTextAlignment(.center)
          Text("GNOMAD gives your iPhone a mobile-first way to use one Ubuntu desktop over RDP.")
            .font(GnomadTypography.geist(16, relativeTo: .body))
            .foregroundStyle(GnomadPalette.text.opacity(0.7))
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)

        Label("Use a LAN or VPN connection only. Do not expose RDP to the public internet.", systemImage: "lock.shield")
          .font(GnomadTypography.geist(13, relativeTo: .footnote))
          .foregroundStyle(GnomadPalette.text.opacity(0.7))
          .padding()
          .gnomadCardBackground(cornerRadius: GnomadRadius.large)
          .padding(.horizontal, 24)

        Spacer()

        NavigationLink {
          HostSetupView()
        } label: {
          Label("Add your Ubuntu host", systemImage: "plus.circle.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(GnomadPalette.primary)
        .controlSize(.large)
        .padding(.horizontal, 24)
        .padding(.bottom, 32)
      }
      .background(GnomadPalette.background)
    }
  }
}
