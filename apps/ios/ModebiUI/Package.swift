// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "ModebiUI",
  platforms: [.iOS(.v17)],
  products: [
    .library(name: "ModebiUI", targets: ["ModebiUI"])
  ],
  dependencies: [
    .package(path: "../ModebiCore")
  ],
  targets: [
    .target(
      name: "ModebiUI",
      dependencies: ["ModebiCore"],
      // Geist + IBM Plex Mono TTFs (SIL OFL 1.1, licenses alongside).
      // Registered at runtime by `GnomadFonts`; see GnomadTypography.swift.
      resources: [.process("Resources")]
    )
  ]
)
