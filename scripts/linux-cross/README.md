# Linux cross-build for Gnomad's iOS app (experimental, but real)

Proven 2026-10-14 in two stages, both end to end on a physical iPhone, with
no macOS/Xcode/t640 involved except one cheap `ibtool` step:

1. FreeRDP's own `client/iOS` demo app (`iFreeRDP`) — compiled, linked,
   bundled, signed, installed, and launched via `xtool`.
2. **The real Gnomad app** (`apps/ios/GnomadLinuxApp/`) — `GnomadCore` +
   `GnomadUI` + the actual Gnomad FreeRDP bridge
   (`GnomadFreeRDPLauncher`/`GnomadFreeRDPDiagnosticSessionViewController`)
   + FreeRDP's vendor Objective-C classes it depends on
   (`RDPSession`/`ComputerBookmark`/`RDPSessionViewController`/etc.) — same
   result: installed and launched successfully.

This is a second, real build path for Gnomad, alongside (not replacing) the
official `apps/ios/project.yml` XcodeGen/Xcode path that targets t640. See
`HANDOFF.md`'s 2026-10-14 entries for the full narrative, including why this
was started (t640 was repeatedly freezing/dropping off the network that
session — a pre-existing hardware issue, not caused by either build).

## Quick path: typecheck `GnomadCore`/`GnomadUI` against the real iOS SDK, no FreeRDP needed

If you just changed Swift in `apps/ios/GnomadCore` or `apps/ios/GnomadUI`
and want real confirmation it compiles against actual SwiftUI/Foundation
on iOS -- not just `scripts/validate_structure.py`'s needle check, and not
`swift test` on Linux (which can't see `GnomadUI` at all: `import SwiftUI`
has no module on Linux, full stop) -- you don't need FreeRDP, t640, or a
device. Found 2026-10-15 while implementing Phase 4's Task 4.2, by reading
how `xtool` itself invokes `swift build` on Linux
(`xtool`'s own `Sources/PackLib/BuildSettings.swift`): on Linux, a plain
`swift build --swift-sdk darwin --triple arm64-apple-ios` fails ("unable to
find platform for 'iphoneos'") because the native SwiftPM build system
doesn't know how to resolve an Xcode platform SDK outside of macOS. `xtool`
works around this by using SwiftPM's alternate `swiftbuild` build system
plus two environment variables that point it at the provisioned Darwin SDK
bundle:

```bash
BUNDLE="$HOME/.swiftpm/swift-sdks/darwin.artifactbundle"  # from `xtool sdk build`
cd apps/ios/GnomadCore   # or apps/ios/GnomadUI
XCODE_EXTRA_PLATFORM_FOLDERS="$BUNDLE/Developer/Platforms" \
PATH="$BUNDLE/toolset/bin:$PATH" \
SDKROOT= \
swift build --configuration debug --build-system swiftbuild \
  --triple arm64-apple-ios --toolset "$BUNDLE/toolset-swb.json" --package-path .
```

This really compiles every source file in the target against the real
iOS 27 SDK shipped in the artifact bundle (confirmed: `GnomadUI` fails with
`no such module 'SwiftUI'` under plain Linux `swift build`, and succeeds
under this recipe). It only *compiles* -- `swift test` under this recipe
won't run, since an `arm64-apple-ios` binary can't execute on an
`x86_64-unknown-linux-gnu` host with no simulator/device attached. For
actually running tests, use Docker's `swift:6.0-noble` image against
`GnomadCore` alone (see `HANDOFF.md`'s 2026-10-15 Task 4.1 entry) -- that
covers everything in `GnomadCore`, which is where this plan keeps all
testable logic. `GnomadUI` itself still has no test target and no way to
execute anything in this sandbox; this recipe only proves it *compiles*.

## Two things to build, in order

### 1. FreeRDP itself (`~/freerdp-ios-spike-linux/FreeRDP` by default)

This is **not** part of the Gnomad repo — it's a separate checkout you build
once (rebuild only when the pinned FreeRDP commit or patch changes).

Needs:
- A Swift toolchain (`swiftly`) and a Darwin SDK artifact bundle at
  `~/.swiftpm/swift-sdks/darwin.artifactbundle`, provisioned via
  `xtool sdk build` from a real `Xcode.xip`. Ships clang, `ld64.lld`, and
  `libclang_rt.ios.a` — enough to link real Mach-O arm64-apple-ios
  binaries, including Foundation/UIKit/SwiftUI.
- `cmake` and `ninja` (plain upstream releases — **not** the Xcode
  generator. Xcode's own build system does per-file compile scheduling
  that `cmake --build --parallel 1` can't constrain; see the CMake
  generator note in `HANDOFF.md`'s third-t640-freeze entry for why that
  distinction mattered there).

Recipe (new, unused destination; fail immediately on any error):

```bash
set -euo pipefail
git clone https://github.com/FreeRDP/FreeRDP.git ~/freerdp-ios-spike-linux/FreeRDP
cd ~/freerdp-ios-spike-linux/FreeRDP
git checkout --detach d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3
GNOMAD_SRC=/path/to/checkout  # absolute path to this checkout
python3 "$GNOMAD_SRC/scripts/t640/apply-freerdp-patch.py" "$PWD"
OVERLAY="$GNOMAD_SRC/scripts/linux-cross/freerdp-linux-overrides.patch"
test "$(sha256sum "$OVERLAY" | cut -d' ' -f1)" = \
  6f708ea7d6661589ff7a98e764067f3bda1da91d9d94910b032d68076ed12917 \
  || { echo 'Linux overlay hash mismatch; stop' >&2; exit 1; }
git apply --index --check "$OVERLAY" && git apply --index "$OVERLAY"
git diff --cached --check
cmake -S client/iOS -B build -G Ninja \
  -DCMAKE_TOOLCHAIN_FILE="$GNOMAD_SRC/scripts/linux-cross/ios-linux-cross.cmake" \
  -DPLATFORM=OS64 -DDEPLOYMENT_TARGET=17.0 -DCMAKE_BUILD_TYPE=Debug \
  -DWITH_FFMPEG=OFF -DWITH_VIDEO_FFMPEG=OFF -DWITH_OPENH264=OFF \
  -DWITH_CJSON=OFF -DWITH_OPUS=OFF -DWITH_PNG=OFF -DWITH_WEBP=OFF \
  -DWITH_JPEG=OFF -DWITH_URIPARSER=OFF
cmake --build build --parallel 1
```

This builds OpenSSL, then FreeRDP/winpr, then the `iFreeRDP` demo app target
itself. **Keep `--parallel 1`** for resource-bounded reproduction: Ninja's
default is parallel, not single-threaded. The pinned upstream patch also
restricts OpenSSL's nested `make` to `-j1`. Produces `build/deps/Frameworks/*.dylib`
(freerdp3/freerdp-client3/winpr3/ssl/crypto) and `build/deps/include/`
(freerdp3, winpr3, openssl headers) — that's what `GnomadLinuxApp`'s
`Package.swift` actually consumes.

`freerdp-linux-overrides.patch` (this directory) is **not yet merged** into
the official `0001-ios-integration.patch` — it's host-gated
(`CMAKE_HOST_SYSTEM_NAME STREQUAL "Linux"`) so it's inert on macOS, meaning
folding it in should be safe, but doing so needs a stable-enough t640
session to regenerate+verify the combined patch's byte-identical `git diff`
self-check (see `HANDOFF.md`'s patch-fix entry for why that check is
sensitive to the git version/object count on whatever machine produces it).

`FixupBundle.cmake`'s `fixup_bundle` call doesn't support `.app` bundles for
non-Xcode generators ("*NOT* handled - .app directory case") — it's an
Xcode-build-phase replacement that isn't finished for this path. Doesn't
matter for our purposes: `GnomadLinuxApp` only needs the dylibs/headers
from `build/deps/`, not `build/iFreeRDP.app` itself (except for its
compiled `.nib` files, see below).

**ibtool (needs a real Mac, but cheap):** `.xib` files need `ibtool
--compile` to become runtime-loadable `.nib`s — there's no Linux/
open-source equivalent for the modern Interface Builder 3 format Xcode
normally handles as an automatic build step. This is near-instant on a
handful of small XIBs, nothing like a sustained build. Use a Mac with Xcode
and `xcrun ibtool` available. Gnomad only needs
`RDPSessionView.xib` and `RDPConnectingView.xib`
(`client/iOS/Resources/*.xib` in the FreeRDP checkout); compile those two
and keep the resulting `.nib`s somewhere `assemble-gnomad-app.sh` can find
(it defaults to looking in `build/iFreeRDP.app/`). On the Mac, with the
matching pinned/patched FreeRDP `client/iOS/Resources` staged locally, run:

```bash
mkdir -p compiled-nibs
xcrun ibtool --compile compiled-nibs/RDPSessionView.nib client/iOS/Resources/RDPSessionView.xib
xcrun ibtool --compile compiled-nibs/RDPConnectingView.nib client/iOS/Resources/RDPConnectingView.xib
```

Transfer both output `.nib`s to a directory on Linux, then invoke
`scripts/linux-cross/assemble-gnomad-app.sh /absolute/path/to/compiled-nibs`.
Do not assume CMake/Ninja generated these resources: the demo app target's
bundle fixup is incomplete on Linux, so verify both files before assembly.

### 2. `apps/ios/GnomadLinuxApp` (in this repo)

```bash
export GNOMAD_FREERDP_LINUX_ROOT=~/freerdp-ios-spike-linux/FreeRDP  # or omit, that's the default
scripts/linux-cross/assemble-gnomad-app.sh
xtool install apps/ios/GnomadLinuxApp/xtool/GnomadLinuxApp.app
```

`assemble-gnomad-app.sh` runs `xtool dev build`, then does what
`FixupBundle.cmake` doesn't: copies the 5 dylibs into the app's
`Frameworks/`, rewrites their absolute-path dependency/ID load commands to
`@rpath/...` (there's no `install_name_tool` on Linux — `fix_install_names.py`
is a from-scratch Mach-O load-command patcher; use its `--auto-rpath` mode,
which detects whatever absolute path is actually embedded rather than
assuming it matches your current `$GNOMAD_FREERDP_LINUX_ROOT`, since that
breaks the moment you rebuild FreeRDP somewhere else or move an existing
checkout), and copies in the two compiled `.nib`s.

**Structure, and why it looks like vendoring:**
- `Sources/GnomadLinuxApp/` — `GnomadApp.swift` + `GnomadFreeRDPSessionLauncher.swift`,
  copies of the real ones in `apps/ios/Gnomad/App/` and `apps/ios/Gnomad/RDP/`,
  adapted to `import GnomadRDPBridge` instead of relying on a bridging
  header (SwiftPM doesn't have per-target bridging headers the way Xcode
  does; a C target's public headers become directly importable instead).
- `Sources/GnomadRDPBridge/` — Gnomad's own two bridge files
  (`GnomadFreeRDPLauncher.m`, `GnomadFreeRDPDiagnosticSessionViewController.m`,
  copied unchanged from `apps/ios/Gnomad/RDP/Bridge/`) **plus** copies of
  the FreeRDP vendor Objective-C classes Gnomad's `project.yml` compiles
  directly into the app target (not into libfreerdp3/libwinpr3): the
  `Additions`/`FreeRDP`/`Misc`/`Models`/`Views` directories plus
  `Controllers/RDPSessionViewController.m` and
  `Controllers/EncryptionController.m`, renamed `.mm` (so clang treats them
  as Objective-C++ without needing Xcode's per-file `-x objective-c++`
  override, matching `project.yml`'s `compilerFlags` for those files).
- `Sources/GnomadRDPBridge/include/` — flat copies of every header those
  files need (both Gnomad's own and FreeRDP's), because SwiftPM's module
  dependency scanner (triggered by Swift's `import GnomadRDPBridge`) only
  resolves includes via the target's own public `include/` directory — it
  does **not** honor the target's private `cSettings` unsafe `-I` flags the
  way compiling the target's own sources does. Quote-includes
  (`#import "RDPSessionViewController.h"`) resolve relative to the
  including file's own directory first, so a flat copy satisfies them
  without needing those extra search paths at all; angle-includes
  (`#include <freerdp/freerdp.h>`) needed the real `freerdp/` and `winpr/`
  subdirectories copied in from `build/deps/include/`.

**Needs `-Xlinker -ObjC`** (already in `Package.swift`'s linker flags):
without it, `-Xlinker -dead_strip` drops object files whose only content is
an Objective-C category with no other externally-referenced symbol —
`TSXAdditions.m`'s `NSDictionary(mutableDeepCopy)` category hit exactly
this. The category's method never registers, and the crash is a runtime
"unrecognized selector," not a link error, so it only shows up when
something actually calls the dropped method (in this case, opening a real
RDP session). `-ObjC` forces the linker to pull in every object file from
the target's static archive regardless of whether anything else references
it.

**These are real copies, not symlinks, and will drift** if
`scripts/t640/freerdp-patches/0001-ios-integration.patch` changes, or if
Gnomad's own bridge files in `apps/ios/Gnomad/RDP/Bridge/` change. There is
no sync script yet. Treat this the way you'd treat any vendored dependency:
check both places when touching bridge/vendor code, until this gets a
proper regeneration script.

**Licenses / distribution:** FreeRDP's repository-level `LICENSE` is
Apache-2.0; the legacy upstream iOS Objective-C `.m` sources copied under
`GnomadRDPBridge` carry file-level MPL-2.0 headers. Keep those headers and
provide the corresponding source and required notices with distributions;
review licenses of linked OpenSSL and other dependencies separately before
release. Applying the pinned patch and Linux overlay does not replace that
notice obligation.

## What this does and doesn't prove

- Both apps launch on a physical iPhone, and **Gnomad's RDP session path
  was fully exercised end to end**: real connect, render, pointer
  click/select, keyboard input, and a clean disconnect via the End button
  all confirmed working on-device (the first crash attempt surfaced the
  `-ObjC` issue above; after that fix, the session worked completely).
  `xtool launch` (programmatic launch) hangs on a debugserver-attach step
  every time; tapping the icon on the device works fine.
- `ld64.lld` explicitly warns it doesn't fully support linking for
  platform iOS ("Proceed at your own risk"). It has worked for everything
  tried so far; that's not a guarantee for every linking scenario.
- Signing uses whatever `xtool auth` already had configured (an ASC API
  key), not Gnomad's own Apple team/bundle ID/provisioning setup from
  `apps/ios/project.yml`.
- The official Task 0.2 patch/build still targets t640's Xcode/XcodeGen
  flow; this doesn't replace it, and the two paths' FreeRDP patch sets have
  not been unified yet (see the overlay-patch note above).
