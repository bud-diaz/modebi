#!/usr/bin/env python3
"""Print the pinned, non-destructive t640 FreeRDP/Modebi build runbook."""

print(r'''# Task 0.2 — clean FreeRDP iOS reproduction (t640 macOS)
# Run from the Mac; Modebi source must be staged separately at ~/modebi-task02.
# Never reset or build in ~/freerdp-ios-spike/FreeRDP (historical dirty checkout).
set -euo pipefail
ORIGINAL="$HOME/freerdp-ios-spike/FreeRDP"
FREERDP="$HOME/freerdp-ios-spike/FreeRDP-task02-bounded"
MODEBI="$HOME/modebi-task02"
LOGS="$HOME/freerdp-ios-spike/task02-bounded-logs"
export PATH="$HOME/.local/bin:$HOME/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin:$PATH"
test -d "$MODEBI/scripts/t640/freerdp-patches" || { echo 'Stage a Modebi source snapshot at ~/modebi-task02 first' >&2; exit 1; }
test ! -e "$FREERDP" || { echo "Refusing existing clone: $FREERDP; choose a new clean path and update project.yml" >&2; exit 1; }
mkdir -p "$LOGS"
git clone --no-local "$ORIGINAL" "$FREERDP"
cd "$FREERDP"
git checkout --detach d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3
python3 "$MODEBI/scripts/t640/apply-freerdp-patch.py" "$FREERDP" 2>&1 | tee "$LOGS/01-patch.log"
cmake -S client/iOS -B build/ios-device-nosign.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" -DPLATFORM=OS64 \
  -DDEPLOYMENT_TARGET=17.0 -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO \
  -DWITH_FFMPEG=OFF -DWITH_VIDEO_FFMPEG=OFF -DWITH_OPENH264=OFF \
  -DWITH_CJSON=OFF -DWITH_OPUS=OFF -DWITH_PNG=OFF -DWITH_WEBP=OFF \
  -DWITH_JPEG=OFF -DWITH_URIPARSER=OFF -G Xcode \
  2>&1 | tee "$LOGS/02-configure.log"
# Fail closed before compilation: Xcode-generated OpenSSL scripts must bound make.
python3 - <<'PY'
from pathlib import Path
scripts = list(Path('build/ios-device-nosign.client.build/build/iFreeRDP.build/Debug-iphoneos/openssl.build').glob('Script-*.sh'))
if not scripts or any('make -j1 build_sw' not in s.read_text() or 'make -j build_sw' in s.read_text() for s in scripts):
    raise SystemExit('Refusing unbounded OpenSSL build: inspect generated scripts before proceeding')
print(f'OPENSSL_PARALLELISM_OK scripts={len(scripts)} jobs=1')
PY
cmake --build build/ios-device-nosign.client.build --config Debug --parallel 1 -- -quiet \
  2>&1 | tee "$LOGS/03-framework-build.log"
for name in freerdp3 freerdp-client3 winpr3 ssl crypto; do
  test -d "$FREERDP/build/ios-device-nosign.client.build/Debug-iphoneos/iFreeRDP.app/Frameworks/$name.framework" || {
    echo "Missing $name.framework; inspect $LOGS/03-framework-build.log" >&2; exit 1;
  }
done
cd "$MODEBI/apps/ios"
xcodegen generate 2>&1 | tee "$LOGS/04-xcodegen.log"
xcodebuild -project Modebi.xcodeproj -scheme Modebi -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build/task02-nosign \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build \
  2>&1 | tee "$LOGS/05-modebi-nosign.log"
# Signed install is SEPARATE: GUI-unlocked Terminal.app + connected unlocked phone.
# Do not put provisioning credentials or RDP passwords into logs.
''')
