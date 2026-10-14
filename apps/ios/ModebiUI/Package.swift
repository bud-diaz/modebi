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
    .target(name: "ModebiUI", dependencies: ["ModebiCore"])
  ]
)
