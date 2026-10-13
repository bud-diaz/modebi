#!/bin/bash
set -euo pipefail
DEVICE="${DEVICE:-D06B2531-DB9A-56C5-9264-B81F4935BFE5}"
APP="$HOME/modebi/apps/ios/build/Build/Products/Release-iphoneos/Modebi.app"
DEVICETL="/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl"

"$DEVICETL" device install app --device "$DEVICE" "$APP"
"$DEVICETL" device process launch --device "$DEVICE" systems.paperweight.modebi
