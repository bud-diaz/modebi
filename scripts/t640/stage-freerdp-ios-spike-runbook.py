#!/usr/bin/env python3
from __future__ import annotations

runbook = r"""# Modebi FreeRDP iOS Engine Spike Runbook

Run this on the t640 Hackintosh console/Terminal session, or over SSH for the
non-signing simulator gate. It builds the real upstream iFreeRDP iOS client as
Modebi's first RDP engine candidate before vendoring anything into the SwiftUI
shell.

## Why this path

- Candidate: upstream `FreeRDP/FreeRDP` iOS client (`client/iOS`).
- License: repo-level Apache-2.0, App-Store-compatible; several iOS source files
  carry MPL-2.0 headers, so preserve notices and re-check file-level licensing
  before copying source into Modebi.
- Scope: prove the engine compiles on this Xcode/macOS first; only then wrap it
  behind `RDPClient` / a SwiftUI `UIViewControllerRepresentable` surface.

## One-time tool bootstrap

```bash
set -euo pipefail
mkdir -p "$HOME/.local/opt" "$HOME/.local/src" "$HOME/freerdp-ios-spike"

# CMake is not installed on the t640 by default. Install user-local CMake.
cd "$HOME/.local/opt"
if [ ! -x "$HOME/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin/cmake" ]; then
  curl -L --fail -o cmake-4.4.4-macos-universal.tar.gz \
    https://github.com/Kitware/CMake/releases/download/v4.4.4/cmake-4.4.4-macos-universal.tar.gz
  tar -xzf cmake-4.4.4-macos-universal.tar.gz
fi
export PATH="$HOME/.local/bin:$HOME/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin:$PATH"

# FreeRDP's iOS CMake currently requires pkg-config/pkgconf.
cd "$HOME/.local/src"
if [ ! -x "$HOME/.local/bin/pkgconf" ]; then
  curl -L --fail -o pkgconf-3.0.8.tar.xz \
    https://github.com/pkgconf/pkgconf/releases/download/pkgconf-3.0.8/pkgconf-3.0.8.tar.xz
  tar -xf pkgconf-3.0.8.tar.xz
  cd pkgconf-3.0.8
  ./configure --prefix="$HOME/.local" \
    --with-pkg-config-dir="$HOME/.local/lib/pkgconfig:$HOME/.local/share/pkgconfig"
  make -j"$(sysctl -n hw.ncpu)"
  make install
  ln -sf "$HOME/.local/bin/pkgconf" "$HOME/.local/bin/pkg-config"
fi
```

## Fetch and configure/build upstream iFreeRDP for simulator

```bash
set -euo pipefail
export PATH="$HOME/.local/bin:$HOME/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin:$PATH"
mkdir -p "$HOME/freerdp-ios-spike"

if [ ! -d "$HOME/freerdp-ios-spike/FreeRDP/.git" ]; then
  git clone --depth 1 https://github.com/FreeRDP/FreeRDP.git "$HOME/freerdp-ios-spike/FreeRDP"
fi

cd "$HOME/freerdp-ios-spike/FreeRDP"

echo "FreeRDP commit: $(git rev-parse --short HEAD)" | tee "$HOME/freerdp-ios-spike/evidence.log"
cmake --version | head -1 | tee -a "$HOME/freerdp-ios-spike/evidence.log"
xcodebuild -version | tee -a "$HOME/freerdp-ios-spike/evidence.log"

# Upstream client/iOS/cmake/ExternalDeps.cmake currently calls ExternalProject_Add
# without including the module under CMake 4.4.4. Keep this as a local spike patch;
# do not vendor it into Modebi unless we pin a FreeRDP fork/patchset.
python3 - <<'PY'
from pathlib import Path
p = Path('client/iOS/cmake/ExternalDeps.cmake')
s = p.read_text()
if 'include(ExternalProject)' not in s:
    p.write_text(s.replace('include(GNUInstallDirs)\n', 'include(GNUInstallDirs)\ninclude(ExternalProject)\n', 1))
PY

rm -rf build/ios-sim.client.build
cmake -S client/iOS -B build/ios-sim.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" \
  -DPLATFORM=SIMULATOR64 \
  -DDEPLOYMENT_TARGET=17.0 \
  -DWITH_FFMPEG=OFF \
  -DWITH_VIDEO_FFMPEG=OFF \
  -DWITH_OPENH264=OFF \
  -DWITH_OPENSSL=OFF \
  -DWITH_CJSON=OFF \
  -DWITH_OPUS=OFF \
  -DWITH_PNG=OFF \
  -DWITH_WEBP=OFF \
  -DWITH_JPEG=OFF \
  -DWITH_URIPARSER=OFF \
  -G Xcode 2>&1 | tee "$HOME/freerdp-ios-spike/cmake-ios-sim.log"

cmake --build build/ios-sim.client.build --config Debug -- -quiet \
  2>&1 | tee "$HOME/freerdp-ios-spike/build-ios-sim.log"
```

## Device follow-up after simulator build succeeds

Device signing must run from the GUI-unlocked console session because the signing
key is in Local Items. Use team `6PA43G2WVX` only if Xcode still shows it as the
active team for this machine.

```bash
set -euo pipefail
export PATH="$HOME/.local/bin:$HOME/.local/opt/cmake-4.4.4-macos-universal/CMake.app/Contents/bin:$PATH"
cd "$HOME/freerdp-ios-spike/FreeRDP"
rm -rf build/ios.client.build
cmake -S client/iOS -B build/ios.client.build \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/cmake/ios.toolchain.cmake" \
  -DPLATFORM=OS64 \
  -DDEPLOYMENT_TARGET=17.0 \
  -DCMAKE_XCODE_ATTRIBUTE_DEVELOPMENT_TEAM=6PA43G2WVX \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=YES \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=YES \
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_STYLE=Automatic \
  -DWITH_FFMPEG=OFF -DWITH_OPENH264=OFF \
  -G Xcode 2>&1 | tee "$HOME/freerdp-ios-spike/cmake-ios-device.log"
cmake --build build/ios.client.build --config Debug -- -quiet \
  2>&1 | tee "$HOME/freerdp-ios-spike/build-ios-device.log"
```

## Record back into Modebi

Copy the exact status into `docs/rdp-spike.md` and `HANDOFF.md`:

- FreeRDP commit SHA.
- Tool versions.
- Whether CMake configure passed.
- Whether simulator build passed.
- Whether device build/install passed.
- Any upstream patches/dependencies required.
"""

print(runbook)
