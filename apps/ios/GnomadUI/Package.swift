// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "GnomadUI",
  platforms: [.iOS(.v17)],
  products: [
    .library(name: "GnomadUI", targets: ["GnomadUI"])
  ],
  dependencies: [
    .package(path: "../GnomadCore")
  ],
  targets: [
    .target(
      name: "GnomadUI",
      dependencies: ["GnomadCore"],
      // Geist + IBM Plex Mono TTFs (SIL OFL 1.1, licenses alongside).
      // Registered at runtime by `GnomadFonts`; see GnomadTypography.swift.
      resources: [.process("Resources")]
    )
  ]
)
