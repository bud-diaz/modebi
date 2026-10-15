# Linux cross-build for the FreeRDP iOS client (experimental)

Proven 2026-10-14: FreeRDP's own `client/iOS` demo app (`iFreeRDP`, bundle
`com.freerdp.ifreerdp`) was compiled, linked, and bundled for a real
arm64 iPhone **entirely on Linux** — no macOS, no Xcode, no t640 — then
signed, installed, and launched successfully via `xtool` against a
USB-connected physical device. This was a side investigation while t640
(the normal build host) was down; it has **not** been applied to the real
Modebi app yet, and the official Task 0.2 patch/build still targets t640's
Xcode/XcodeGen flow. See `HANDOFF.md`'s 2026-10-14 "Linux cross-build" entry
for the full narrative and what's still unverified.

## What this needs

- A Swift toolchain (`swiftly`) and a Darwin SDK artifact bundle at
  `~/.swiftpm/swift-sdks/darwin.artifactbundle`, provisioned via
  `xtool sdk build` from a real `Xcode.xip`. This bundle ships clang,
  `ld64.lld`, and `libclang_rt.ios.a` — enough to link real Mach-O
  arm64-apple-ios binaries, including ones linking Foundation/UIKit/etc.
- `cmake` and `ninja` (plain upstream releases, no Xcode generator —
  Xcode's own build system does per-file compile scheduling that `cmake
  --build --parallel 1` can't constrain, which is part of why this uses
  the Unix Makefiles/Ninja path instead; see the CMake generator note in
  `HANDOFF.md`'s third-freeze entry for why that distinction mattered on
  t640).
- `ios-linux-cross.cmake` (this directory): the CMake toolchain file.
  Check its header comment if the Darwin SDK bundle version changes.
- `freerdp-linux-overrides.patch` (this directory): **not yet merged**
  into `scripts/t640/freerdp-patches/0001-ios-integration.patch`. Apply
  this on top of the official patch (after it's applied) when doing a
  Linux build; it's inert (host-gated, `CMAKE_HOST_SYSTEM_NAME STREQUAL
  "Linux"`) on macOS, so folding it into the official patch should be
  safe once t640 is stable enough to regenerate+verify the combined
  patch there (the verification in `apply-freerdp-patch.py` requires a
  byte-identical `git diff` regeneration, which has historically been
  sensitive to the git version/object count on whatever machine produces
  it — see HANDOFF.md's patch-fix entry).
- `fix_install_names.py`: a from-scratch Mach-O load-command patcher.
  Needed because there's no `install_name_tool` on Linux (it's a native
  macOS binary); OpenSSL's and FreeRDP's own dylibs get built with
  absolute build-path install names/dependencies, which this rewrites to
  `@rpath/...` in place (safe because the replacement strings are always
  shorter than the originals, null-padded to the same length).
- **One step that still needs an actual Mac**: compiling `.xib` files to
  `.nib` via `ibtool`. There is no Linux/open-source equivalent for the
  modern Interface Builder 3 XIB format. This is cheap and low-risk
  though — `ibtool --compile` on a handful of small XIBs is near-instant,
  nothing like a sustained build, so it doesn't carry the same freeze risk
  documented elsewhere for actual compilation on t640. Any machine with
  Xcode command line tools works; it doesn't have to be t640.

## Recipe (what was actually run)

1. Clone FreeRDP from GitHub directly (not from t640's mirror), checkout
   the pinned SHA `d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3`.
2. Apply `scripts/t640/freerdp-patches/0001-ios-integration.patch`, then
   `freerdp-linux-overrides.patch` on top.
3. `cmake -S client/iOS -B build -G Ninja -DCMAKE_TOOLCHAIN_FILE=ios-linux-cross.cmake -DPLATFORM=OS64 -DDEPLOYMENT_TARGET=17.0 -DCMAKE_BUILD_TYPE=Debug -DWITH_FFMPEG=OFF -DWITH_VIDEO_FFMPEG=OFF -DWITH_OPENH264=OFF -DWITH_CJSON=OFF -DWITH_OPUS=OFF -DWITH_PNG=OFF -DWITH_WEBP=OFF -DWITH_JPEG=OFF -DWITH_URIPARSER=OFF`
4. `cmake --build build` — builds OpenSSL, then FreeRDP/winpr, then the
   `iFreeRDP` app target itself, fully single-threaded by nature of using
   plain `make`/`ninja` with real dependency tracking (no explicit `-j1`
   needed in the way t640's Xcode-generator path required).
5. `fixup_bundle`'s CMake step (`FixupBundle.cmake`) does not support
   `.app` bundles for non-Xcode generators ("*NOT* handled - .app
   directory case"); it's an Xcode-build-phase replacement that isn't
   finished for this path. Worked around by hand: copy the needed
   `.dylib`s from `build/deps/Frameworks` into `build/iFreeRDP.app/Frameworks`,
   then run `fix_install_names.py` on each (app executable +
   freerdp3/freerdp-client3/winpr3/ssl/crypto) to rewrite absolute-path
   dependency/ID load commands to `@rpath/...`.
6. Copy every `.xib` out, `ibtool --compile` each on any Mac, copy the
   resulting `.nib` files back into the bundle (alongside the raw `.xib`s
   — harmless to leave both, `NSBundle` only looks for the compiled one).
7. `xtool install path/to/iFreeRDP.app` — signs (via xtool's own Apple
   Developer Services auth), provisions, and installs over USB.
8. `xtool launch com.freerdp.ifreerdp` hung on a debugserver attach step
   every time; launching by tapping the icon on the device worked fine.

## What this does NOT prove

- Nothing about Modebi's own app, `ModebiCore`/`ModebiUI`, or the Modebi
  bridge (`ModebiFreeRDPLauncher`/`ModebiFreeRDPDiagnosticSessionViewController`)
  was built this way. Modebi's bridge also loads `RDPSessionView.xib` via
  nib the same way the demo app's `BookmarkListView.xib` was loaded, so
  the ibtool step would be needed there too, but the rest of the Modebi
  app target (XcodeGen project, ModebiCore/ModebiUI SwiftPM packages, the
  ObjC bridge files under `apps/ios/Modebi/RDP/Bridge/`) has not been
  attempted through this pipeline.
- `ld64.lld` explicitly warns it doesn't fully support linking for
  platform iOS ("Proceed at your own risk"). It worked for this binary;
  that is not a guarantee it handles every linking scenario (e.g. bitcode,
  more exotic Objective-C runtime metadata, Swift).
- The certificate/signing identity used here is whatever `xtool auth`
  already had configured (an ASC API key), not Modebi's own team/bundle
  ID/provisioning setup.
