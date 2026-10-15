# Modebi iOS Device Build Runbook

## Pinned FreeRDP integration (Task 0.2)

Use `python3 scripts/t640/stage-freerdp-ios-spike-runbook.py` to print the
fresh-checkout → verified patch → unsigned framework **attempt** on t640.
It stops after inspecting the generated framework layout; XcodeGen and the
Modebi unsigned app build have **not** been reproduced with that layout.
It requires macOS 15.7.9, Xcode 26.3, CMake 4.4.4 at
`~/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin/cmake`,
pkgconf 3.0.8 (`~/.local/bin/pkg-config`), and XcodeGen 2.46.0
(`~/.local/bin/xcodegen`). OpenSSL is built as an external dependency;
do not disable it. The separate, exercised Linux/xtool iOS build path is at
`scripts/linux-cross/README.md`; it does not prove t640/XcodeGen reproduction.

`apps/ios/project.yml` currently resolves `../../../freerdp-ios-spike/FreeRDP-task02-bounded`
from `~/modebi-task02/apps/ios` (or any Modebi directory directly under the
same `$HOME`). **This does not match the current t640 runbook's separate
`FreeRDP-task02-makefiles` clone. Do not run XcodeGen against the manifest
until all its source/header/framework entries have been updated together to
the verified framework layout and actual clone location.** The bounded clone
has **not** been created or built yet; the
prior `FreeRDP-task02-clean` build was stopped after its nested OpenSSL `make -j`
spawned excessive compiler processes. The revised patch uses `make -j1`;
the runbook checks that source for the bound before configuration. Do not
start another heavy t640 run without Bud's approval. Sources, generated
headers, and five unsigned frameworks must
all come from that *same* clean clone. This is a relative layout assumption,
not a portable dependency resolver: if you move either checkout, update **all**
source/header/framework entries together and regenerate the project. Never
point the project at the historical dirty `FreeRDP` checkout, or copy its built
frameworks into the clean build. The patch guard refuses wrong SHA, dirty trees,
wrong patch hash/paths, and mismatched preimages; it does not overwrite them.

The unsigned build does not establish device install or live RDP behavior.
For signed builds use GUI-unlocked Terminal.app, verify the current Xcode team,
provisioning profile and bundle ID in Xcode, and connect/unlock the phone. Do
not export signing material over SSH. `CODE_SIGNING_ALLOWED=NO` must be removed
for that separate signed step. The device identifier and IP below are historical
examples, **not** discovery of a currently connected device.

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

## Legacy signed build command (only after project dependencies are fixed)

**Do not run yet** with the current `project.yml` dependency paths. Once the
framework path/layout issue above is resolved and unsigned build succeeds,
run from the console session:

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
