# Modebi iOS Device Build Runbook

## Pinned FreeRDP integration (Task 0.2) — RESOLVED 2026-10-19

**The path/layout mismatch below is fixed.** `apps/ios/project.yml` now
resolves `../../../freerdp-ios-spike/FreeRDP-task02-makefiles` (the clone the
Makefiles-generator runbook actually produced, not the never-built
`FreeRDP-task02-bounded` path this doc previously described), with the
`Debug-iphoneos/` segment removed from the framework/`FRAMEWORK_SEARCH_PATHS`
entries (the Makefiles generator's output lands at
`build/ios-device-nosign.client.build/iFreeRDP.app/Frameworks/*.framework`
directly — there is no `Debug-iphoneos/` subdirectory the way the old
Xcode-generator layout had). `xcodegen generate` plus an unsigned
`CODE_SIGNING_ALLOWED=NO` build of the `Modebi` scheme now **succeeds**
end-to-end on t640, confirmed via SSH against `~/modebi` (not
`~/modebi-task02` — any Modebi checkout directly under `$HOME` resolves the
same three-`..` relative path).

Two more fixes were needed beyond the path rename, both already applied:
- `apps/ios/Modebi/RDP/Bridge/RDPSessionViewController.h` was missing from
  the native target entirely (only the `.mm` existed there) — the quote
  `#import "RDPSessionViewController.h"` was silently falling through to the
  *vendor* FreeRDP checkout's unmodified header via `HEADER_SEARCH_PATHS`,
  which doesn't declare `ModebiInputMode`/`ModebiTouchTransportState`. Fixed
  by copying the already-correct header from the Linux-cross mirror
  (`apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/RDPSessionViewController.h`)
  — the two should be kept in sync like the `.mm` files already were.
- `scripts/t640/sync-to-t640.sh` didn't exclude local build-cache directories
  (`apps/ios/ModebiCore/.build/`, `host/target/`), so permission errors on
  those interrupted rsync's `--delete` pass partway through, leaving stale
  pre-refactor files (`Modebi/Services/`, `Modebi/Features/`, `Modebi/Models/`)
  on the Mac that no longer exist in this repo and caused duplicate-symbol
  build failures. Now excluded; re-running the sync script cleans a
  previously-poisoned `~/modebi` checkout on next run.

**Historical context, now resolved** (kept for anyone debugging a similar
mismatch in the future): `python3 scripts/t640/stage-freerdp-ios-spike-runbook.py`
prints the fresh-checkout → verified-patch → unsigned-framework build script;
it requires macOS 15.7.9, Xcode 26.3, CMake 4.4.4 at
`~/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin/cmake`,
pkgconf 3.0.8 (`~/.local/bin/pkg-config`), and XcodeGen 2.46.0
(`~/.local/bin/xcodegen`). OpenSSL is built as an external dependency; do not
disable it. The separate Linux/xtool iOS build path at
`scripts/linux-cross/README.md` is unrelated and does not prove this t640/
XcodeGen path. The patch guard refuses wrong SHA, dirty trees, wrong patch
hash/paths, and mismatched preimages; it does not overwrite them. Never point
the project at the historical dirty `FreeRDP` checkout, or copy its built
frameworks into the clean build. **Do not start another heavy FreeRDP rebuild
without Bud's approval** — the OpenSSL nested `make -j1` pin exists because an
earlier unbounded attempt froze the host three times; this doesn't apply to
the now-completed build above, only to rebuilding FreeRDP itself from scratch.

The unsigned build does not establish device install or live RDP behavior.
For signed builds use GUI-unlocked Terminal.app, verify the current Xcode team,
provisioning profile and bundle ID in Xcode, and connect/unlock the phone. Do
not export signing material over SSH. `CODE_SIGNING_ALLOWED=NO` must be removed
for that separate signed step. The device identifier and IP below are historical
examples, **not** discovery of a currently connected device.

Separately: plain `xcodebuild` (even `-version`) was observed to hang
indefinitely over a bare SSH session on this specific Hackintosh, every time,
regardless of Spotlight/login state — but completes normally within a couple
seconds run directly in Terminal.app at the console. Likely some
Security-framework self-validation call scoped to the console's security
session, not reachable from a plain SSH bootstrap context. The actual
`xcodegen`/`cmake`/unsigned-`xcodebuild`-build commands above were run
successfully over SSH regardless (launched detached via `nohup ... &` so a
flaky SSH reconnect doesn't kill the build); only a bare interactive
`xcodebuild -version`-style invocation was ever seen to hang. If a future
signed/archive build run over SSH hangs similarly, don't fight it — it needs
the console the same way codesigning already does.

Use this after the iOS scaffold is synced to the t640 Hackintosh.

## Constraints from `/home/bud/t640-hackintosh`

- t640 LAN IP: `10.0.0.141`, user `bud-diaz`.
- Tailscale name `pal` is often offline; prefer LAN IP.
- Use `/home/bud/t640-hackintosh/scripts/ssh_run.py` for SSH automation from this Linux box.
- Codesigning builds must run in Terminal.app on the Mac console or Screen Sharing session, not plain SSH, because signing keys live in the GUI-unlocked Local Items keychain.
- SSH is fine for staging files, static checks, dependency install, and log polling.
- The t640 can reboot/drop network unexpectedly; ping before assuming SSH failure is a build failure.
- iPhone device install requires USB connection and unlocked phone.
- If `xcrun devicectl` hangs, use `/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl` directly.

## Signed build command

The project-dependency path/layout issue is resolved (see above) and the
unsigned build succeeds. This signed step still needs the console session
(GUI-unlocked keychain for codesigning; see the constraints above) — run it
there:

```bash
cd "$HOME/modebi/apps/ios"
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
else
  echo "xcodegen is required for this scaffold. Install it before building."
  exit 1
fi

set -o pipefail
xcodebuild   -project Modebi.xcodeproj   -scheme Modebi   -configuration Release   -destination 'generic/platform=iOS'   -allowProvisioningUpdates   -derivedDataPath build   build 2>&1 | tee modebi-release-build.log
```

## Install/launch after build succeeds

```bash
DEVICE="D06B2531-DB9A-56C5-9264-B81F4935BFE5"
APP="$HOME/modebi/apps/ios/build/Build/Products/Release-iphoneos/Modebi.app"
DEVICETL="/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl"

"$DEVICETL" device install app --device "$DEVICE" "$APP"
"$DEVICETL" device process launch --device "$DEVICE" systems.paperweight.modebi
```

## Current limitation

Linux cannot run XcodeGen/Xcode signing here, but `ModebiCore` runs native
Swift tests and `ModebiLinuxApp` cross-builds with `xtool` using the separate
FreeRDP Linux artifacts. See `scripts/linux-cross/README.md` for prerequisites,
patch sequence, NIB compilation on a Mac, assembly and limitations. Local
structural validation remains available:

```bash
cd /home/bud/modebi
python3 scripts/validate_structure.py
```
