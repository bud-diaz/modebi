# Modebi iOS Device Build Runbook

## Pinned FreeRDP integration (Task 0.2)

Use `python3 scripts/t640/stage-freerdp-ios-spike-runbook.py` for the complete
fresh-checkout → verified patch → unsigned framework → XcodeGen → unsigned app
sequence. It requires macOS 15.7.9, Xcode 26.3, CMake 4.4.4 at
`~/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin/cmake`,
pkgconf 3.0.8 (`~/.local/bin/pkg-config`), and XcodeGen 2.46.0
(`~/.local/bin/xcodegen`). OpenSSL is built as an external dependency;
do not disable it. There is no Linux-native iOS build gate.

`apps/ios/project.yml` intentionally resolves `../../../freerdp-ios-spike/FreeRDP-task02-bounded`
from `~/modebi-task02/apps/ios` (or any Modebi directory directly under the
same `$HOME`). This bounded clone has **not** been created or built yet; the
prior `FreeRDP-task02-clean` build was stopped after its nested OpenSSL `make -j`
spawned excessive compiler processes. The revised patch uses `make -j1`; the
runbook fails closed if the generated OpenSSL script is not bounded. Do not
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

## Build command to run in Terminal.app on t640

From the console session:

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

This Linux workstation cannot run `xcodebuild`, `xcodegen`, or Swift compilation. Local validation is structural only:

```bash
cd /home/bud/modebi
python3 scripts/validate_structure.py
```
