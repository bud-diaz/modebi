// swift-tools-version: 6.0
import PackageDescription
import Foundation

// Points at a pinned, patched FreeRDP checkout that has ALREADY been built via
// scripts/linux-cross's CMake toolchain (client/iOS CMakeLists -> OpenSSL +
// freerdp3/freerdp-client3/winpr3 dylibs + headers under build/deps). See
// scripts/linux-cross/README.md for how to produce that checkout; this
// package only consumes its prebuilt headers/dylibs, it doesn't build them.
//
// Override with the MODEBI_FREERDP_LINUX_ROOT environment variable if your
// checkout lives somewhere other than the documented default.
let freerdpRoot =
  ProcessInfo.processInfo.environment["MODEBI_FREERDP_LINUX_ROOT"]
  ?? "\(ProcessInfo.processInfo.environment["HOME"] ?? "")/freerdp-ios-spike-linux/FreeRDP"
let depsFrameworks = "\(freerdpRoot)/build/deps/Frameworks"
let depsInclude = "\(freerdpRoot)/build/deps/include"

let package = Package(
  name: "ModebiLinuxApp",
  platforms: [.iOS(.v17)],
  products: [
    .library(name: "ModebiLinuxApp", targets: ["ModebiLinuxApp"])
  ],
  dependencies: [
    .package(path: "../ModebiCore"),
    .package(path: "../ModebiUI"),
  ],
  targets: [
    .target(
      name: "ModebiRDPBridge",
      cSettings: [
        .unsafeFlags([
          "-fno-objc-arc",
          "-DMODEBI_LINUX_BRIDGE=1",
          "-I", "\(depsInclude)/freerdp3",
          "-I", "\(depsInclude)/winpr3",
          "-I", depsInclude,
        ])
      ],
      linkerSettings: [
        .unsafeFlags([
          "-L", depsFrameworks,
          "-lfreerdp3", "-lfreerdp-client3", "-lwinpr3",
          // Forces the linker to load every object file from this target's
          // static archive, not just ones with externally-referenced
          // symbols. Without it, Objective-C categories with no other
          // referenced symbols in their .o (e.g. TSXAdditions.m's
          // NSDictionary(mutableDeepCopy) category) get dead-stripped,
          // and the category's methods silently never register --
          // "unrecognized selector" at runtime, not a link error.
          "-Xlinker", "-ObjC",
        ]),
        .linkedFramework("Metal"),
        .linkedFramework("QuartzCore"),
        .linkedFramework("Security"),
        .linkedFramework("SystemConfiguration"),
        .linkedFramework("WebKit"),
        .linkedFramework("GameController"),
      ]
    ),
    .target(
      name: "ModebiLinuxApp",
      dependencies: ["ModebiCore", "ModebiUI", "ModebiRDPBridge"]
    ),
  ]
)
