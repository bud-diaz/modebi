#!/usr/bin/env python3
"""Print the pinned, non-destructive t640 FreeRDP/Modebi build runbook.

Uses the Unix Makefiles CMake generator instead of Xcode. The Xcode
generator's `--parallel 1` only throttles target-level scheduling; Xcode's
own build system still compiles files within a target using every core by
default, which froze t640 three times even with the OpenSSL build already
pinned to `make -j1` at the source level. Plain `make` honors `-j1` for
every compile unit directly, with no Xcode scheduler involved.

This only takes the build through the framework build + existence check.
Run stage-ios-xcodebuild-runbook.py separately once the Makefiles-generator
output layout is known and apps/ios/project.yml has been updated to match
(it currently still assumes the old Xcode-generator path layout).
"""

print(r'''# Task 0.2 — clean FreeRDP iOS reproduction (t640 macOS), Makefiles generator
# Run from the Mac; Modebi source must be staged separately at ~/modebi-task02.
# Never reset or build in ~/freerdp-ios-spike/FreeRDP (historical dirty checkout).
set -euo pipefail
ORIGINAL="$HOME/freerdp-ios-spike/FreeRDP"
FREERDP="$HOME/freerdp-ios-spike/FreeRDP-task02-makefiles"
MODEBI="$HOME/modebi-task02"
LOGS="$HOME/freerdp-ios-spike/task02-makefiles-logs"
export PATH="$HOME/.local/bin:$HOME/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin:$PATH"
test -d "$MODEBI/scripts/t640/freerdp-patches" || { echo 'Stage a Modebi source snapshot at ~/modebi-task02 first' >&2; exit 1; }
test ! -e "$FREERDP" || { echo "Refusing existing clone: $FREERDP; choose a new clean path" >&2; exit 1; }
mkdir -p "$LOGS"
git clone --no-local "$ORIGINAL" "$FREERDP"
cd "$FREERDP"
git checkout --detach d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3
python3 "$MODEBI/scripts/t640/apply-freerdp-patch.py" "$FREERDP" 2>&1 | tee "$LOGS/01-patch.log"
# Fail closed right after patching, at the source level (generator-independent):
# OpenSSL's own BUILD_COMMAND must be pinned to -j1, not derived from any outer
# --parallel flag.
python3 - <<'PY'
from pathlib import Path
text = Path('client/iOS/cmake/ExternalOpenSSL.cmake').read_text()
if 'make -j1 build_sw' not in text or 'make -j build_sw' in text.replace('make -j1 build_sw', ''):
    raise SystemExit('Refusing unbounded OpenSSL build: ExternalOpenSSL.cmake is not pinned to -j1')
print('OPENSSL_SOURCE_PINNED_TO_J1_OK')
PY
cmake -S client/iOS -B build/ios-device-nosign.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" -DPLATFORM=OS64 \
  -DDEPLOYMENT_TARGET=17.0 -DCMAKE_BUILD_TYPE=Debug \
  -DWITH_FFMPEG=OFF -DWITH_VIDEO_FFMPEG=OFF -DWITH_OPENH264=OFF \
  -DWITH_CJSON=OFF -DWITH_OPUS=OFF -DWITH_PNG=OFF -DWITH_WEBP=OFF \
  -DWITH_JPEG=OFF -DWITH_URIPARSER=OFF \
  2>&1 | tee "$LOGS/02-configure.log"
grep -q '^CMAKE_GENERATOR:INTERNAL=Unix Makefiles$' build/ios-device-nosign.client.build/CMakeCache.txt || {
  echo 'Refusing: configure did not select the Unix Makefiles generator' >&2; exit 1;
}
cmake --build build/ios-device-nosign.client.build --parallel 1 -- -j1 \
  2>&1 | tee "$LOGS/03-framework-build.log"
echo "FRAMEWORK_BUILD_DONE; inspect output layout before updating project.yml:"
find build/ios-device-nosign.client.build -iname '*.framework' -maxdepth 6 -print
''')
