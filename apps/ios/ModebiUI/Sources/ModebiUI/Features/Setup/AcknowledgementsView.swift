import SwiftUI

/// Third-party software notices (mirrors the app-relevant part of the repo's
/// `THIRD-PARTY-NOTICES.md`).
struct AcknowledgementsView: View {
  private static let text = """
    GNOMAD includes third-party software, each licensed under its own terms.

    FreeRDP / iFreeRDP
    https://github.com/FreeRDP/FreeRDP
    Licensed under the Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0). Copyright the FreeRDP authors, including Jay Sorg and Thincast Technologies GmbH.

    OpenSSL
    https://www.openssl.org
    Linked through FreeRDP. Licensed under the Apache License, Version 2.0.

    Full notices: THIRD-PARTY-NOTICES.md in the GNOMAD host package.
    """

  var body: some View {
    ScrollView {
      Text(verbatim: Self.text)
        .font(GnomadTypography.caption)
        .foregroundStyle(GnomadPalette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, GnomadSpacing.screenGutter)
        .padding(.vertical, GnomadSpacing.s5)
    }
    .gnomadScreenBackground()
    .navigationTitle("Acknowledgements")
    .navigationBarTitleDisplayMode(.inline)
    .toolbarBackground(GnomadPalette.bg, for: .navigationBar)
  }
}
