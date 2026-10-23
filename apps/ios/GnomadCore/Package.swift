// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "ModebiCore",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [
    .library(name: "ModebiCore", targets: ["ModebiCore"])
  ],
  targets: [
    .target(name: "ModebiCore"),
    .testTarget(name: "ModebiCoreTests", dependencies: ["ModebiCore"]),
  ]
)
