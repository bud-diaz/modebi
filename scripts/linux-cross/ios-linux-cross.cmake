# CMake toolchain for cross-compiling to arm64-apple-ios from Linux, using the
# Darwin SDK artifact bundle xtool provisions (xtool sdk build, extracted from
# a real Xcode.xip) plus the Swift toolchain's bundled clang/ld64.lld. See
# docs/linux-cross-build.md for the full recipe and what it proved/didn't prove.
#
# Paths below (SDK version, clang resource version "21") are specific to the
# Darwin SDK bundle version in use when this was written; check
# `find ~/.swiftpm/swift-sdks/darwin.artifactbundle -iname "iPhoneOS*.sdk" -maxdepth 6`
# and the clang lib/darwin directory if a newer bundle is installed.
set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(DARWIN_SDK_BUNDLE "$ENV{HOME}/.swiftpm/swift-sdks/darwin.artifactbundle")
set(CMAKE_OSX_SYSROOT "${DARWIN_SDK_BUNDLE}/Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS27.0.sdk")
set(CMAKE_OSX_DEPLOYMENT_TARGET "17.0")
set(CMAKE_OSX_ARCHITECTURES "arm64")

set(CMAKE_C_COMPILER "$ENV{HOME}/.local/share/swiftly/bin/clang")
set(CMAKE_CXX_COMPILER "$ENV{HOME}/.local/share/swiftly/bin/clang++")
set(CMAKE_C_COMPILER_TARGET "arm64-apple-ios17.0")
set(CMAKE_CXX_COMPILER_TARGET "arm64-apple-ios17.0")

set(LD64_LLD "${DARWIN_SDK_BUNDLE}/toolset/bin/ld64.lld")
set(CLANG_RT_IOS
    "${DARWIN_SDK_BUNDLE}/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/clang/21/lib/darwin/libclang_rt.ios.a"
)
# libclang_rt.ios.a provides __isPlatformVersionAtLeast, the runtime helper
# clang emits for @available(...) checks -- not in the SDK's own .tbd stubs.
set(_common_link_flags "-fuse-ld=${LD64_LLD} -Wl,-platform_version,ios,17.0,17.0 ${CLANG_RT_IOS}")
set(CMAKE_EXE_LINKER_FLAGS "${_common_link_flags}" CACHE STRING "" FORCE)
set(CMAKE_SHARED_LINKER_FLAGS "${_common_link_flags}" CACHE STRING "" FORCE)
set(CMAKE_MODULE_LINKER_FLAGS "${_common_link_flags}" CACHE STRING "" FORCE)

set(CMAKE_FIND_ROOT_PATH "${CMAKE_OSX_SYSROOT}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)

set(CMAKE_C_COMPILER_WORKS TRUE)
set(CMAKE_CXX_COMPILER_WORKS TRUE)
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
