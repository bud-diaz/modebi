import SwiftUI

/// First-run screen shown while `GnomadAppState.hostProfile == nil` -- the
/// spec 7.6 empty state. Once `HostSetupView` saves a profile, `RootView`
/// swaps to the dashboard automatically (see its `hostProfile == nil` branch).
struct OnboardingView: View {
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: GnomadSpacing.s8) {
          GnomadLogo(.full, markSize: 44)
            .padding(.top, GnomadSpacing.s6)

          StatusIllustration(kind: .empty, mascotSize: 112)

          GnomadInlineMessage(
            text: "Use a LAN or VPN connection only. Do not expose RDP to the public internet.",
            tone: .info
          )
          .padding(GnomadSpacing.s4)
          .frame(maxWidth: .infinity, alignment: .leading)
          .gnomadCard()

          NavigationLink {
            HostSetupView()
          } label: {
            Text("Add a machine")
          }
          .buttonStyle(.gnomadPrimary)
        }
        .padding(.horizontal, GnomadSpacing.s6)
        .padding(.bottom, GnomadSpacing.s8)
      }
      .scrollContentBackground(.hidden)
      .gnomadScreenBackground()
    }
  }
}
