// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "GnomadCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "GnomadCore", targets: ["GnomadCore"])
  ],
  targets: [
    .target(name: "GnomadCore"),
    .testTarget(name: "GnomadCoreTests", dependencies: ["GnomadCore"]),
  ]
)
