# RDP Engine Spike

## Purpose

Pick the least risky iOS RDP path before investing in a polished Modebi shell.

## Gate

Do not treat the MVP as feasible until a real iPhone can render and control an Ubuntu desktop acceptably through the chosen RDP path.

## Candidate paths

| Candidate | License/App Store | Build on t640 | Input support | Resize/reconnect | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| FreeRDP iOS/static library | TBD | untested | TBD | TBD | pending | First open-source candidate to inspect. |
| Commercial/maintained iOS RDP SDK | TBD | untested | TBD | TBD | pending | Consider only if licensing and cost are acceptable. |
| Temporary web/proxy fallback | TBD | untested | TBD | TBD | fallback only | May unblock UX comparison, but not target architecture. |

## Evaluation checklist

- Builds with current t640 Xcode.
- License permits App Store distribution.
- Renders Ubuntu desktop on device.
- Supports keyboard shortcuts and pointer/touch mapping.
- Handles portrait/landscape resize or clear fallback letterboxing.
- Survives background/foreground reconnect enough for MVP.
- Keeps RDP behind `RDPClient` adapter.

## Results log

### 2026-10-14 — Linux patch-only recheck (not a new build)

On Linux, a temporary detached checkout at
`d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3` cloned from the existing
external FreeRDP repository passed the pinned 12-path guard (`PATCH_OK`,
SHA-256 `a3ac6ce878b114a2ce680590c9641448cd7cf066bbd90a97f1a756ebc4e783e3`),
then `git apply --index --check` and `git apply --index` of the Linux-only
overlay (SHA-256 `6f708ea7d6661589ff7a98e764067f3bda1da91d9d94910b032d68076ed12917`).
Reverse check and `git diff --cached --check` passed; combined staged changes
cover 13 paths. This temporary clone was discarded after verification; the
pre-existing built external checkout was not reset or rebuilt.

The first fresh-clone guard run **failed** its byte-for-byte `git diff`
postcheck: this Git rendered longer blob abbreviations and different hunk
headers despite `git apply --index` succeeding. The guard now verifies staged
pre/post Git blob identities and worktree equality instead of Git's presentation
format. A regression test forces different diff settings. Linux recipe now
pins both patch digests, bounds Ninja with `--parallel 1`, and gives explicit
Mac `ibtool` commands for the two NIBs. The separate Linux build and actual
phone session are historical evidence in `scripts/linux-cross/README.md` and
`HANDOFF.md`, **not rerun in this check**. t640 Makefiles framework build and
XcodeGen/unsigned Modebi build remain open; the current runbook clone name and
`project.yml` framework paths differ, and the output layout is unverified.

### 2026-10-14 — Task 0.2 pinned integration inventory and clean reproduction

Upstream `FreeRDP/FreeRDP` at full commit
`d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3`. The historical t640 checkout
`~/freerdp-ios-spike/FreeRDP` had exactly **11 tracked** `client/iOS` modifications
and no reported untracked files; it was *not* reset, modified or built for this
task. The initial reviewed patch was `scripts/t640/freerdp-patches/0001-ios-integration.patch`
(SHA-256 `15e373d16dcca27e5e495afa18da45598b9314c0a95186ceac3c9137c544f0ee`),
containing 11 source/CMake paths. After the nested OpenSSL build overload was
isolated, the patch was superseded by a **12-path** version (SHA-256
`d6297ac4639e5b7bf7ee823a9ed2d40171803ae1f579ca72a6273839afffd2ac`)
adding only `client/iOS/cmake/ExternalOpenSSL.cmake`: `make -j build_sw` →
`make -j1 build_sw`. A read-only `git apply --check` against the untouched
ExternalOpenSSL preimage in the t640 checkout passed. This bounded version has
**not yet been configured or built**. The original 11 paths are
`Additions/TSXAdditions.m`,
`Controllers/BookmarkListController.m`, `Controllers/RDPSessionViewController.m`,
`FreeRDP/ios_freerdp.m`, `Misc/Utils.m`, `Models/Bookmark.m`,
`Models/Encryptor.m`, `Models/RDPSession.m`, `Views/AdvancedKeyboardView.m`,
`Views/RDPSessionView.m`, `cmake/ExternalDeps.cmake`. The CMake include and
Objective-C++ typed casts unblock the build; the indirect-pointer primary-tap
recognizer preserves the observed click path. The bookmark nil-session guard
and parse-error host-only log are diagnostic/defensive changes carried along
with the recorded working tree, not additional claims of functionality. No
passwords, keys, binaries, build products or machine-specific paths are in the
patch. `apply-freerdp-patch.py` enforces full upstream SHA, clean index/worktree
(including untracked files), patch hash and exact path list, `git apply --index
--check` against index and worktree preimages, and a byte-for-byte staged diff
postcheck; failure directs a new clean clone rather than discarding user work.

License inventory: the upstream repository `LICENSE` is Apache-2.0; all ten
modified `.m` files above carry **Mozilla Public License 2.0** source headers.
`ExternalDeps.cmake` and `ExternalOpenSSL.cmake` have no license header in their first 25 lines; do not infer
a file-specific exception. The Modebi build compiles upstream iOS files from
the external checkout, it does not copy them into this repository. Preserve
their MPL-2.0 notices and provide corresponding source/required notices when
distributing builds; review all linked dependency licenses before release.
The five expected generated frameworks in the historical unsigned arm64 app
were `freerdp3`, `freerdp-client3`, `winpr3`, `ssl`, and `crypto` (not vendored).

Run `python3 scripts/t640/stage-freerdp-ios-spike-runbook.py` for exact
non-signing commands/layout. t640 inventory: macOS 15.7.9, Xcode 26.3
(17C529), CMake 4.4.4, pkgconf 3.0.8, XcodeGen 2.46.0; OpenSSL is required
and built by the FreeRDP external project. `apps/ios/project.yml` now points
consistently to a **separate** `~/freerdp-ios-spike/FreeRDP-task02-bounded` from
`~/modebi-task02/apps/ios` for a future controlled run. Earlier evidence below
is from the unbounded `FreeRDP-task02-clean` attempt. Signing/install requires
a separate GUI-unlocked Terminal.app and connected/unlocked phone; unsigned
compilation proves neither.

Fresh t640 reproduction evidence (logs under
`/Users/bud-diaz/freerdp-ios-spike/task02-logs/`):

| Gate | Log | Exit / result |
| --- | --- | --- |
| Separate `git clone --no-local` and detached pinned checkout | `00-clone.log` (clone stderr/stdout) | clone 0; checkout 0; clean status |
| Verified 11-file patch | `01-patch.log` | 0; `PATCH_OK` full SHA and patch SHA-256 |
| Unsigned OS64 CMake configure | `02-configure.log` (8,963 bytes) | 0; Xcode project generated |
| First unsigned framework build | `03-framework-build.log` (0 bytes) | interrupted when t640 stopped answering ARP, ping and SSH; Mac required reboot; no build exit code captured |
| Approved single-job replay, `cmake --build ... --parallel 1 -- -quiet` | `03-single-job-framework-build.log` (24 bytes after cleanup, `** BUILD INTERRUPTED **`) | **not a build verdict**: local SSH was stopped after SSH banner timeouts, but the orphaned Mac build continued. Later read-only process inspection saw `xcodebuild -jobs 1` invoke an OpenSSL script containing `make -j build_sw`, whose nested `make _build_sw` launched many simultaneous `clang` processes (load average over 80). Verified process groups 1180 (OpenSSL) and 439 (outer build) were sent TERM; both exited, no `clang` remained, SSH recovered. No framework completion or app test. |
| XcodeGen | `04-xcodegen.log` | not run (framework missing) |
| Modebi unsigned app | `05-modebi-nosign.log` | not run (framework missing) |

The t640 later recovered enough for read-only inspection. The `-license status`
snapshot was not the final stage: the orphaned remote build continued after its
local SSH session was killed. `xcodebuild` did receive `-jobs 1`, but its nested
OpenSSL script ran `make -j build_sw` and a `make _build_sw` spawned many clang
processes. The Mac's load average exceeded 80; both verified FreeRDP-specific
process groups were terminated, after which no clang processes remained and
SSH was responsive. This is strong evidence of an **unbounded nested OpenSSL
build parallelism overload**, not a FreeRDP source compile failure; do not infer
the full host-freeze cause beyond that observation. The project manifest now
targets a **new** bounded clone, which has not yet been created; its five
frameworks therefore do not exist. The previous unbounded clone remains
preserved for evidence. The changed manifest cannot establish a runnable app
until the bounded framework gate passes. **Phase 0 reproduction gate remains
open.** The local 12-path patch now bounds the nested OpenSSL `make` to one
job; the runbook also rejects any generated script that does not contain this
bound. Obtain Bud's approval before another controlled heavy attempt. Then
capture the generated-script preflight, framework → XcodeGen → unsigned app
build exit codes. CoreDevice was unavailable during this run; no fresh signed
device install or on-device session is claimed.

### 2026-10-12 — Linux structural Phase 1 scaffold

- Added `RDPClient`, `RDPConnectionProfile`, `RDPConnectionState`, `RDPKeyboardShortcut`, and `FakeRDPClient`.
- Added `ConnectionCoordinator` and contract tests for fake connect/disconnect/reconnect behavior.
- Added `scripts/t640/stage-rdp-spike-runbook.py` to run the first Mac-side XcodeGen/Xcode test gate before vendoring a real RDP engine.
- Local Linux validation command:

```bash
cd /home/bud/modebi
python3 scripts/validate_structure.py
```

Result:

```text
VALIDATION_OK warnings=0
```

No real RDP engine has been compiled or tested yet. The next spike step is to run the t640 runbook and capture compiler/build output before choosing a FreeRDP/commercial/native adapter path.

### 2026-10-12 — t640 Mac-side XcodeGen/build validation pass

Validated against the t640 Hackintosh over the direct Ethernet path `192.168.77.2` after LAN IP `10.0.0.141` was unreachable.

Remote environment evidence:

```text
REMOTE_HOST=buds-MacBook-Pro.local
PWD=/Users/bud-diaz/modebi
macOS 15.7.9 (24G830)
Swift 6.2.4
XcodeGen 2.46.0
```

Successful source sync/generation gates:

```bash
rsync /home/bud/modebi/ bud-diaz@192.168.77.2:~/modebi/
cd ~/modebi/apps/ios
~/.local/bin/xcodegen generate
xcodebuild -list -project Modebi.xcodeproj
```

Observed output:

```text
Created project at /Users/bud-diaz/modebi/apps/ios/Modebi.xcodeproj
Information about project "Modebi":
    Targets:
        Modebi
        ModebiTests
    Schemes:
        Modebi
```

Compiler/project issues discovered and fixed in source:

1. `ModebiTests` had no generated Info.plist.
   - Fixed by adding `GENERATE_INFOPLIST_FILE: YES` and a test bundle identifier in `apps/ios/project.yml`.
2. Asset catalog build expected an `AppIcon` set that the scaffold does not include yet.
   - Fixed by setting `ASSETCATALOG_COMPILER_APPICON_NAME: ""` in `apps/ios/project.yml`.
3. Swift 6 actor isolation rejected `ModebiAppState` initializing the main-actor `ConnectionCoordinator`.
   - Fixed by marking `ModebiAppState` as `@MainActor`.
4. Swift 6 sendability rejected sending non-Sendable `any RDPClient` across actor boundaries.
   - Fixed by marking `RDPClient` as `@MainActor`.
5. Swift Testing macro expansion in `RDPClientContractTests` accessed main-actor-isolated fake-client state from a nonisolated test context.
   - Fixed by marking `RDPClientContractTests` as `@MainActor`.

Current Mac-side blocker:

- `xcodebuild test -destination 'platform=iOS Simulator,name=iPhone 17'` progressed through app/test compilation after the fixes, then timed out while trying to run tests on the simulator.
- A later `xcodebuild build-for-testing -destination 'generic/platform=iOS Simulator'` hung before producing build output; the process had to be killed.
- t640 CoreSimulator/Xcode command behavior is currently unstable over SSH. Treat the source/project fixes as real, but do **not** mark full iOS test validation complete yet.

Current local structural validation after fixes:

```bash
cd /home/bud/modebi
python3 scripts/validate_structure.py
```

```text
VALIDATION_OK warnings=0
```

### 2026-10-12 — FreeRDP/iFreeRDP iOS engine spike started on t640

Candidate selected for the real RDP engine spike: upstream FreeRDP's maintained iOS client (`client/iOS`, iFreeRDP), kept outside the Modebi app tree until the engine build is proven. The candidate remains behind the existing Modebi `RDPClient` seam; the next integration shape is a small UIKit bridge/`UIViewControllerRepresentable` wrapper around FreeRDP's `RDPSessionViewController`/`RDPSessionView` after the upstream build gate passes.

Why FreeRDP first:

- Upstream repository: `FreeRDP/FreeRDP`.
- Mac checkout path used for the spike: `/Users/bud-diaz/freerdp-ios-spike/FreeRDP`.
- Commit tested: `d66f15c`.
- Repo-level license evidence: Apache-2.0; note that several legacy iOS files carry MPL-2.0 headers, so notices/file-level licensing need a final review before copying any source into Modebi.
- iOS documentation says current requirements are Xcode >= 26.0, CMake, provisioning for device builds, and optional prebuilt media/crypto dependencies.

Mac/tool bootstrap performed over the direct Ethernet path `192.168.77.2`:

```text
macOS 15.7.9 (24G830)
Xcode 26.3 / build 17C529
Apple clang 17.0.0
FreeRDP commit d66f15c
CMake 4.4.4 installed user-local under ~/.local/opt/cmake-4.4.4-macos-universal
pkgconf 3.0.8 installed user-local under ~/.local/bin/pkgconf and symlinked as pkg-config
```

First configure command attempted:

```bash
cmake -S client/iOS -B build/ios-sim.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" \
  -DPLATFORM=SIMULATOR64 \
  -DDEPLOYMENT_TARGET=17.0 \
  -DWITH_FFMPEG=OFF \
  -DWITH_VIDEO_FFMPEG=OFF \
  -DWITH_OPENH264=OFF \
  -G Xcode
```

Result: configure reached iOS/Xcode detection successfully, then failed because the t640 did not have `pkg-config`:

```text
-- Using Xcode version: 26.3
-- CMake version: 4.4.4
system:     iOS
arch:       x86_64
target:     17.0
Could NOT find PkgConfig (missing: PKG_CONFIG_EXECUTABLE)
```

After installing `pkgconf`, the configure moved past pkg-config discovery, then exposed an upstream CMake/module issue under CMake 4.4.4:

```text
-- Found PkgConfig: /Users/bud-diaz/.local/bin/pkg-config (found version "3.0.8")
CMake Error at cmake/ExternalFreeRDP.cmake:47 (ExternalProject_Add):
  Unknown CMake command "ExternalProject_Add".
```

A local spike-only patch was applied in the external FreeRDP checkout to add `include(ExternalProject)` to `client/iOS/cmake/ExternalDeps.cmake`. This should be treated as evidence for a future pinned fork/patchset, not as vendored Modebi source yet.

Follow-up build attempt after the local patch started but did not complete: the SSH session ended with `Command PhaseScriptExecution failed with a nonzero exit code`, then the Mac became unreachable on both SSH and ping over the direct link. Local network state on this Linux machine still had `potna-t640-direct` active at `192.168.77.1/24`, so that was a t640/Mac availability blocker, not a Modebi source blocker.

### 2026-10-12 — FreeRDP/iFreeRDP simulator and no-sign device build validation

After the t640 came back up at `192.168.77.2`, the spike continued and produced real Mac-side build evidence.

The initial no-OpenSSL experiment was rejected by upstream FreeRDP itself:

```text
CMake Error ... Could NOT find OpenSSL ...
```

Conclusion: for FreeRDP 3.x, OpenSSL is not optional in practice for this iOS build path. The successful builds kept OpenSSL enabled and let FreeRDP's iOS CMake external-project path build OpenSSL `4.0.1` for the target platform.

Simulator build command family used:

```bash
cmake -S client/iOS -B build/ios-sim.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" \
  -DPLATFORM=SIMULATOR64 \
  -DDEPLOYMENT_TARGET=17.0 \
  -DWITH_FFMPEG=OFF \
  -DWITH_VIDEO_FFMPEG=OFF \
  -DWITH_OPENH264=OFF \
  -DWITH_CJSON=OFF \
  -DWITH_OPUS=OFF \
  -DWITH_PNG=OFF \
  -DWITH_WEBP=OFF \
  -DWITH_JPEG=OFF \
  -DWITH_URIPARSER=OFF \
  -G Xcode
cmake --build build/ios-sim.client.build --config Debug -- -quiet
```

Simulator validation result: **PASS**.

Evidence:

```text
** BUILD SUCCEEDED **
IFREERDP_APP_EXISTS
build/ios-sim.client.build/Debug-iphonesimulator/iFreeRDP.app/iFreeRDP
```

Generated simulator app:

```text
/Users/bud-diaz/freerdp-ios-spike/FreeRDP/build/ios-sim.client.build/Debug-iphonesimulator/iFreeRDP.app
```

The build produced the expected FreeRDP dynamic libraries, including:

```text
libfreerdp3.3.32.2.dylib
libfreerdp-client3.3.32.2.dylib
libwinpr3.3.32.2.dylib
libssl.4.dylib
libcrypto.4.dylib
```

Device-architecture no-sign build command family used:

```bash
cmake -S client/iOS -B build/ios-device-nosign.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" \
  -DPLATFORM=OS64 \
  -DDEPLOYMENT_TARGET=17.0 \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO \
  -DWITH_FFMPEG=OFF \
  -DWITH_VIDEO_FFMPEG=OFF \
  -DWITH_OPENH264=OFF \
  -DWITH_CJSON=OFF \
  -DWITH_OPUS=OFF \
  -DWITH_PNG=OFF \
  -DWITH_WEBP=OFF \
  -DWITH_JPEG=OFF \
  -DWITH_URIPARSER=OFF \
  -G Xcode
cmake --build build/ios-device-nosign.client.build --config Debug -- -quiet
```

Device-architecture compile/package validation result: **PASS for unsigned arm64 iPhone build**.

Evidence:

```text
freerdp-done
freerdp-install
IFREERDP_DEVICE_APP_EXISTS
/Users/bud-diaz/freerdp-ios-spike/FreeRDP/build/ios-device-nosign.client.build/Debug-iphoneos/iFreeRDP.app/iFreeRDP: Mach-O 64-bit executable arm64
```

Generated unsigned arm64 app:

```text
/Users/bud-diaz/freerdp-ios-spike/FreeRDP/build/ios-device-nosign.client.build/Debug-iphoneos/iFreeRDP.app
```

Size/count evidence:

```text
50 files
9.7M iFreeRDP.app
```

Current blocker/evidence status:

- FreeRDP/iFreeRDP is now validated as buildable on the t640 for:
  - x86_64 iOS Simulator
  - unsigned arm64 iPhoneOS package
- This is still **not** a real RDP render/control proof. No RDP server was connected, no screen was rendered, and no input was tested yet.
- A signed install/launch on the connected iPhone still needs the GUI-unlocked keychain / console-session signing path.
- Next implementation step should be a narrow Modebi adapter spike: keep FreeRDP external/pinned, add a Swift/UIKit bridge prototype behind `RDPClient`, and prove one connection to an Ubuntu RDP server.

Local structural/evidence validation added for this spike:

```bash
cd /home/bud/modebi
python3 scripts/validate_freerdp_spike.py
```

### 2026-10-12 — Modebi FreeRDP adapter seam started on Linux

Added the smallest Modebi-side adapter slice without vendoring or linking upstream FreeRDP yet:

- `apps/ios/Modebi/RDP/FreeRDPBookmarkDraft.swift`
  - Converts the existing `RDPConnectionProfile` into a transport-neutral iFreeRDP bookmark/session draft.
  - Keeps certificate behavior explicit with `.prompt`, `.pinnedSHA256`, and a clearly labeled spike-only unverified mode.
  - Adds a local/VPN scope check so the eventual engine bridge does not silently normalize public raw-RDP use.
- `apps/ios/Modebi/RDP/FreeRDPAdapter.swift`
  - Implements `RDPClient` behind the existing seam.
  - Fails closed with `engineUnavailable` until a real iFreeRDP launcher is injected.
  - Records pending resize/keyboard requests so the next bridge can route them into the rendered session.
- `apps/ios/ModebiTests/RDPClientContractTests.swift`
  - Adds contract coverage for bookmark draft creation and fail-closed behavior when the engine is not linked.

Local validation on Linux:

```bash
python3 scripts/validate_structure.py
python3 scripts/validate_freerdp_spike.py
```

Observed output:

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

Remote t640 availability during this pass:

- Ping to `192.168.77.2`: reachable.
- SSH command probe: blocked before banner with `Connection timed out during banner exchange`.

This means the Linux-side adapter seam advanced, and after Bud booted macOS the seam was synced to the t640 and compiled there. It is still not runtime RDP proof: no iFreeRDP session was embedded in Modebi and no Ubuntu desktop was rendered/controlled.

Follow-up t640 build evidence:

```text
ssh bud-diaz@192.168.77.2: REMOTE_OK, host buds-MacBook-Pro.local, macOS 15.7.9
rsync --delete /home/bud/modebi/ -> /Users/bud-diaz/modebi/
/usr/bin/python3 scripts/validate_structure.py -> VALIDATION_OK warnings=1
/usr/bin/python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
xcodegen generate -> Created project at /Users/bud-diaz/modebi/apps/ios/Modebi.xcodeproj
xcodebuild -list -project Modebi.xcodeproj -> targets Modebi, ModebiTests; scheme Modebi
xcodebuild -quiet -project Modebi.xcodeproj -scheme Modebi -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath build/iphoneos-nosign-quiet CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -> XCODEBUILD_EXIT:0
xcodebuild -quiet -project Modebi.xcodeproj -scheme Modebi -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim-testing-quiet build-for-testing -> XCODEBUILD_EXIT:0
```

Remote logs:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-adapter-iphoneos-nosign-build-quiet.log
/Users/bud-diaz/modebi/apps/ios/modebi-adapter-build-for-testing-quiet.log
```

### 2026-10-12 — Modebi launcher bridge installed on iPhone; runtime reaches iFreeRDP session path

Implemented the first real launcher bridge from Modebi into the external iFreeRDP client source/artifacts:

- Added `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.{h,m}`.
  - Builds iFreeRDP `ConnectionParams` and `ComputerBookmark` from Modebi's `FreeRDPBookmarkDraft` fields.
  - Creates `RDPSession` and presents upstream `RDPSessionViewController` full-screen from the SwiftUI app.
- Added `apps/ios/Modebi/RDP/ModebiFreeRDPSessionLauncher.swift` to cross the Swift/Objective-C boundary.
- Wired `ModebiAppState` to `FreeRDPAdapter` + launcher instead of the fake client for app runtime.
- Added a debug-only runtime smoke path via `MODEBI_RDP_AUTOLAUNCH_*` environment variables so device launches can exercise the bridge without typing into the phone.
- Updated `apps/ios/project.yml` to link the staged t640 FreeRDP/iFreeRDP frameworks from `/Users/bud-diaz/freerdp-ios-spike/FreeRDP/...` and include the necessary iFreeRDP Objective-C sources/resources.

External t640 FreeRDP checkout patch notes for this bridge pass:

- Kept FreeRDP external; did not vendor it into Modebi.
- Reused the existing staged device frameworks rather than rerunning the full OpenSSL/FreeRDP rebuild loop.
- Added small Objective-C++ compatibility casts in the external checkout so iFreeRDP sources compile when directly included by Modebi's Xcode target.
- Disabled `/gfx:AVC444` in Modebi-generated bookmark params for the smoke run after FreeRDP rejected that argument in the embedded context.

Validation evidence:

```text
Local Linux:
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven

Remote t640 no-sign linker build:
/Users/bud-diaz/modebi/apps/ios/modebi-launcher-autolaunch-nosign-build.log
START:Mon Oct 12 15:18:54 CDT 2026
XCODEBUILD_EXIT:0
END:Mon Oct 12 15:21:38 CDT 2026

Remote GUI signed build/install:
/Users/bud-diaz/modebi/apps/ios/modebi-launcher-autolaunch-gui-build-install.log
START:Mon Oct 12 15:24:07 CDT 2026
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/6E48BEB8-E24E-45BF-90F8-4BFADCA478F4/Modebi.app/
INSTALL_EXIT:0
END:Mon Oct 12 15:24:20 CDT 2026
```

Runtime smoke evidence on the connected iPhone 14:

```text
xcrun devicectl device process launch --device D06B2531-DB9A-56C5-9264-B81F4935BFE5 \
  --terminate-existing \
  --environment-variables '{"MODEBI_RDP_AUTOLAUNCH_HOST":"127.0.0.1","MODEBI_RDP_AUTOLAUNCH_PORT":"3389","MODEBI_RDP_AUTOLAUNCH_DISPLAY_NAME":"Modebi Launcher Smoke"}' \
  --console --timeout 25 \
  --json-output modebi-autolaunch-runtime-nogfx.json \
  --log-output modebi-autolaunch-runtime-nogfx.log \
  systems.paperweight.modebi
```

Observed runtime output:

```text
Launched application with systems.paperweight.modebi bundle identifier.
[ModebiRDPSpike] Autolaunch requested host=127.0.0.1 port=3389
[ModebiRDPSpike] Swift launcher presenting iFreeRDP session host=127.0.0.1 port=3389
[ModebiRDPSpike] ObjC launcher building ComputerBookmark host=127.0.0.1 port=3389
[WARN][com.freerdp.settings] [experimental] enabled GlyphSupportLevel GLYPH_SUPPORT_FULL...
[WARN][com.winpr.utils.ssl] OpenSSL LEGACY provider failed to load, no md4 support available!
[WARN][com.freerdp.core.nego] This build does not support AAD security, disabling.
process list: /private/var/containers/Bundle/Application/6E48BEB8-E24E-45BF-90F8-4BFADCA478F4/Modebi.app/Modebi
```

Honest status after this pass:

- **Launcher bridge proof: PASS.** Modebi launches on the physical iPhone, maps a `FreeRDPBookmarkDraft` into iFreeRDP bookmark/session objects, presents upstream `RDPSessionViewController`, and reaches FreeRDP runtime connection code without crashing.
- **Install/signing proof: PASS** through the t640 GUI console keychain path.
- **Real Ubuntu render/control proof: still NOT PROVEN.** The smoke target was `127.0.0.1:3389` only; no Ubuntu RDP server was connected, no desktop frame rendered, and no input round trip was tested.
- Remaining runtime issues before real target proof: missing iFreeRDP toolbar/cancel image resources in the Modebi bundle, FreeRDP context-size warnings from the embedded integration path, and no verified host credentials/known Ubuntu RDP endpoint in this pass.

### 2026-10-13 — Black-screen repro isolated to FreeRDP connection failure before bitmap/render

Bud reproduced the black screen after entering credentials for a `100.x.x.x:3390` endpoint. The `100.x.x.x` address range strongly suggests a Tailscale endpoint; the iPhone must have Tailscale VPN enabled and be on the same tailnet for this to be reachable.

Added `ModebiFreeRDPDiagnosticSessionViewController`, a small subclass of upstream `RDPSessionViewController`, to make the black-screen state observable:

- writes lifecycle evidence to `Documents/ModebiRDPDebug.log` in the app container;
- shows a diagnostic overlay on top of the RDP session view;
- records connect, bitmap, redraw, failure, and disconnect callbacks.

Overlay diagnostic build/install on the physical iPhone passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-overlay-diagnostic-gui-build-install.log
START:Tue Oct 13 12:59:19 CDT 2026
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/55862DDA-2B9A-4D41-909F-56E3B6AE48CC/Modebi.app/
INSTALL_EXIT:0
END:Tue Oct 13 13:16:59 CDT 2026
```

Pulled app-container log after the repro:

```text
[ModebiRDPDebug] overlayReady file=Documents/ModebiRDPDebug.log
[ModebiRDPDebug] sessionWillConnect
[ModebiRDPDebug] willConnect desktop=1280x720 depth=32 bitmap=0x0 bytesPerRow=0 data=no
[ModebiRDPDebug] didFailToConnect reason=128
[ModebiRDPDebug] didFailToConnect desktop=1280x720 depth=32 bitmap=0x0 bytesPerRow=0 data=no
```

Upstream iFreeRDP maps the observed reason code as:

```text
MF_EXIT_CONN_FAILED = 128
MF_EXIT_CONN_CANCELED = 129
MF_EXIT_LOGON_TIMEOUT = 130
```

Conclusion: the black screen is **not currently proven to be a framebuffer/rendering bug**. `sessionDidConnect` never fires, no bitmap context is created, and no redraw callbacks happen. The session view opens, then `freerdp_connect(instance)` fails before login/render. Current root-cause candidates are target/network reachability from the iPhone to `100.x.x.x:3390`, Tailscale VPN not active on the phone, target RDP service unavailable, wrong host/port, or security/credential negotiation failing before session establishment.

Patch applied after diagnosis: `MF_EXIT_CONN_FAILED=128` now surfaces a visible message instead of leaving a blank black session screen. Local validation passed:

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

The visible-error build compiled on the t640 but did not install because the iPhone became unavailable to CoreDevice:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-visible-error-gui-build-install.log
START:Tue Oct 13 13:23:00 CDT 2026
XCODEBUILD_EXIT:0
ERROR: CoreDeviceService was unable to locate a device matching the requested device identifier.
INSTALL_EXIT:1
END:Tue Oct 13 13:27:06 CDT 2026
```

Bud then confirmed RDM on the same iPhone connects to `potna` over Tailscale, which rules out a broad iPhone/Tailscale/host outage. Modebi now exposes iFreeRDP security negotiation choices in the RDP form and passes them to upstream iFreeRDP:

```text
Automatic -> upstream default/security=0
RDP       -> /sec:RDP/security=1
TLS       -> /sec:TLS/security=2
NLA       -> /sec:NLA/security=3
```

The same value is scriptable through `MODEBI_RDP_AUTOLAUNCH_SECURITY`.

Security-mode build/install evidence:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-security-modes-device-retry.log
START:Tue Oct 13 14:57:13 CDT 2026
DEVICES_BEFORE: CJ's iPhone (2) ... available (paired)
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/173DAE2D-970A-4C86-B1C3-854E5E6A69F8/Modebi.app/
INSTALL_EXIT:0
END:Tue Oct 13 15:04:17 CDT 2026
```

Remote launch after install was blocked only because the iPhone was locked:

```text
Unable to launch systems.paperweight.modebi because the device was not, or could not be, unlocked.
```

Next manual verification: unlock the iPhone, open Modebi, connect to `[REDACTED]:3390`, and test Security modes in order: `NLA`, then `Automatic`. Skip `TLS` and `RDP` against GNOME Remote Desktop; GRD rejects them by design.

### 2026-10-13 — GRD/GFX diagnostics integrated locally; Mac/device validation blocked

Pulled the GRD connect runbook/code branch into local `main` and made two compile-risk reductions before the first Mac build:

- `ModebiFreeRDPDiagnosticSessionViewController.m` now uses `size_t` for FreeRDP string settings keys instead of relying on `FreeRDP_Settings_Keys_String` being visible in the staged headers.
- Negotiation logging casts FreeRDP `UINT32`/`BOOL` values to match the Objective-C format string.
- The SwiftUI RDP form now tells the tester to use `NLA` first and `Automatic` second for GNOME Remote Desktop.

Local validation passed:

```text
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

Potna-side preflight was rechecked: GRD RDP is enabled with credential auth, `gnome-remote-desktop` is listening on `*:3390`, and Tailscale shows both `potna` and `iphone-14` active/direct. Secrets were intentionally not copied into this doc.

The t640/macOS build/install/device portion of `docs/next-step-grd-connect.md` resumed after the Mac came back on the direct link. Preflight passed on `192.168.77.2`:

```text
ssh bud-diaz@192.168.77.2 -> REMOTE_OK host=buds-MacBook-Pro.local mac=15.7.9
/usr/bin/python3 scripts/validate_structure.py -> VALIDATION_OK warnings=1
/usr/bin/python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
WITH_INTERNAL_MD4=ON
WITH_INTERNAL_RC4=ON
CHANNEL_RDPGFX_CLIENT=ON
```

The first signed build attempt exposed missing signing config in generated project settings. Source was fixed by adding `DEVELOPMENT_TEAM = 6PA43G2WVX` to `apps/ios/Config/Base.xcconfig` and `DEVELOPMENT_TEAM: "6PA43G2WVX"` to `apps/ios/project.yml`.

Signed device build then passed from Terminal.app:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-build-install.log
START:Tue Oct 13 20:35:07 CDT 2026
Signing Identity: "Apple Development: Cejaurrie Roberts (P26D4P49HS)"
Provisioning Profile: "iOS Team Provisioning Profile: *"
** BUILD SUCCEEDED **
XCODEBUILD_EXIT:0
END:Tue Oct 13 20:45:11 CDT 2026
```

Install was initially blocked because the iPhone was visible but unavailable to CoreDevice. After it was plugged in/unlocked, install and launch succeeded:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-install-retry.log
START:Tue Oct 13 21:18:29 CDT 2026
DEVICES_BEFORE: CJ’s iPhone (2) ... D06B2531-DB9A-56C5-9264-B81F4935BFE5 ... available (paired)
App installed: bundleID systems.paperweight.modebi
INSTALL_EXIT:0
Launched application with systems.paperweight.modebi bundle identifier.
LAUNCH_EXIT:0
END:Tue Oct 13 21:18:55 CDT 2026
```

Scripted NLA autolaunch to potna GRD `100.114.196.114:3390` then reached the render path. Credentials came from local `grdctl status --show-credentials` and were not written to docs/log excerpts.

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-autolaunch-nla.log
/Users/bud-diaz/modebi/apps/ios/ModebiRDPDebug-gfx-nla.log
[ModebiRDPDebug] negotiation port=3390 sec(rdp=0 tls=0 nla=1 ext=0) gfx=1 nsc=0 rfx=0 user=set domain=empty password=set
[ModebiRDPDebug] sessionDidConnect
[ModebiRDPDebug] needsRedraw rect={{0, 0}, {3840, 2160}}
[ModebiRDPDebug] needsRedraw rect={{2048, 960}, {64, 1088}}
```

Conclusion: the generic `reason=128` blocker is cleared for potna GRD when Modebi advertises GFX and uses NLA. Real RDP rendering has reached `sessionDidConnect` + redraw callbacks on the physical iPhone.

Follow-up input/cleanup fix after manual testing found pointer movement worked but click/select did not, leaving keyboard input untestable, and no obvious end/close button was available:

- Modebi now overlays explicit `Keyboard` and `End` buttons from `ModebiFreeRDPDiagnosticSessionViewController`.
  - `Keyboard` calls upstream `toggleKeyboard:`.
  - `End` calls upstream `disconnectSession:` and dismisses the Modebi modal.
- The external t640 FreeRDP checkout was patched at `/Users/bud-diaz/freerdp-ios-spike/FreeRDP/client/iOS/Controllers/RDPSessionViewController.m` to split direct touch taps from primary mouse/trackpad clicks:
  - direct taps: original recognizer constrained to `UITouchTypeDirect`;
  - primary pointer clicks: new `primaryPointerTapRecognizer` with `UIEventButtonMaskPrimary` + `UITouchTypeIndirectPointer`, calling the same `handleSingleTap:` path.

Build/install evidence for the input-fix build:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-input-fix-incremental-install.log
START:Tue Oct 13 21:38:17 CDT 2026
XCODEBUILD_EXIT:0
DEVICES: CJ’s iPhone (2) ... available (paired)
App installed: bundleID systems.paperweight.modebi
INSTALL_EXIT:0
LAUNCH_EXIT:1 because device locked before launch
END:Tue Oct 13 21:46:26 CDT 2026
```

Final manual validation on the physical iPhone passed:

- connected to potna/GRD with `NLA`;
- click/select works;
- keyboard input works;
- `End` closes/disconnects the RDP session.

Conclusion: the GRD/iFreeRDP spike is feasible for NLA+GFX with the current input/cleanup fixes. Keep `NLA` as the primary GRD mode and `Automatic` only as fallback; raw `TLS`/`RDP` remain rejected by GRD.

### 2026-10-14 — Reconciled physical-device proof

This is a **dated reconciliation of the 2026-10-12/13 evidence**, not a new iPhone run. Earlier `render_control=not_proven` output above records the state *at that time* and remains historical. The tested device is the physical iPhone 14 (`iPhone14,7`, `CJ’s iPhone (2)`), identified in `HANDOFF.md` (device identification near line 405, final validation lines 80–138). The target was potna GRD on port 3390. Distinct gates:

| Gate | Result | Evidence / limitation |
| --- | --- | --- |
| Simulator and unsigned arm64 compile/package | PASS | Earlier simulator and unsigned device-architecture build sections above; **not** physical interaction proof. |
| Signed build, install and launch | PASS | `modebi-gfx-diagnostics-build-install.log` (`XCODEBUILD_EXIT:0`) and `modebi-gfx-diagnostics-install-retry.log` (`INSTALL_EXIT:0`, `LAUNCH_EXIT:0`), excerpts above at lines 547–570; later input-fix build/install succeeded but its automated launch hit a locked phone (lines 594–605). |
| NLA+GFX connect and redraw | PASS | `ModebiRDPDebug-gfx-nla.log`: `nla=1`, `gfx=1`, `sessionDidConnect` and `needsRedraw`, excerpt above at lines 572–583. This is render callback evidence, not a pixel-quality or resize assessment. |
| Pointer click/select | PASS, manual | Final physical-device manual validation above (lines 607–612) and `HANDOFF.md` lines 117–138, after the indirect-pointer click fix. Movement alone was insufficient in the earlier run. |
| Keyboard typing | PASS, manual | Final physical-device manual validation above and `HANDOFF.md` lines 117–138 after click/select worked; not evidence for every shortcut. |
| End disconnect | PASS, manual | Final physical-device manual validation above and `HANDOFF.md` lines 118–138; `End` closes/disconnects the session. |
| Portrait/landscape rotation, dynamic resize | UNTESTED | No evidenced rotation/resize outcome. |
| Background/foreground and reconnect | UNTESTED | No evidenced reconnect outcome. |

Checker-readable markers below apply **only to this dated section**. They summarize the referenced artifacts/manual observations, not a fresh live device test:

Proof: signed_device_install=pass
Proof: nla_gfx_connect_redraw=pass
Proof: pointer_click=pass
Proof: keyboard_typing=pass
Proof: end_disconnect=pass
Proof: rotation=untested
Proof: reconnect=untested

### 2026-10-15 — Rotation and reconnect proof (supersedes the two `untested` markers above for this build/host)

The two gates left `UNTESTED` in the table above now have real evidence against the same potna GRD target, via `apps/ios/ModebiLinuxApp` (Linux-cross build), not the native XcodeGen/t640 target the 2026-10-14 table was about:

- **Rotation/resize**: scope decision was letterbox/scale only, not a FreeRDP DISP-channel dynamic-resolution request -- the latter was deliberately not attempted, not merely untested. The vendored `RDPSessionViewController`'s pre-existing `fitSessionViewToViewport` scale-to-fit was exercised by rotating portrait↔landscape repeatedly while clicking/typing: the desktop visibly scaled (not stretched/cropped), cursor-tap mapping stayed correct, and the overlay buttons stayed reachable in landscape. A new on-screen label confirms the real negotiated resolution live (`Fixed 3840x2160 — scaled to fit, not resized`, observed on-device).
- **Background/foreground and reconnect**: `ConnectionCoordinator.handleScenePhase` (previously unimplemented) was wired to SwiftUI's `scenePhase` and verified end to end: backgrounding produces a real server-side disconnect and foregrounding produces a real reconnect (both confirmed via potna's own `gnome-remote-desktop` session logs, not just local app state). Bounded retry-exhaustion and the resulting Retry button were also verified by stopping potna's GRD service for three background/foreground cycles, then confirming Retry recovers the session once the service is back.

Proof: rotation=scaled_to_fit_verified
Proof: reconnect=background_foreground_verified
