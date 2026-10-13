# Modebi iOS Device Build Runbook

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
