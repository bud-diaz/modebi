#!/usr/bin/env bash
# Builds apps/ios/ModebiLinuxApp via xtool, then assembles a runnable .app:
# copies the FreeRDP dylibs, rewrites their absolute-path install
# names/dependencies to @rpath (no install_name_tool on Linux), and copies in
# the ibtool-compiled .nib files (see README.md -- these still have to be
# compiled on a real Mac; this script does not do that step).
#
# Usage: scripts/linux-cross/assemble-modebi-app.sh [path-to-compiled-nibs-dir]
#
# Requires MODEBI_FREERDP_LINUX_ROOT (or the default
# ~/freerdp-ios-spike-linux/FreeRDP) to be a FreeRDP checkout already built
# per this directory's README, and the Swift toolchain (swiftly) to be on PATH.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
APP_PACKAGE="$REPO_ROOT/apps/ios/ModebiLinuxApp"
FREERDP_ROOT="${MODEBI_FREERDP_LINUX_ROOT:-$HOME/freerdp-ios-spike-linux/FreeRDP}"
DEPS_FRAMEWORKS="$FREERDP_ROOT/build/deps/Frameworks"
NIBS_DIR="${1:-$FREERDP_ROOT/build/iFreeRDP.app}"

test -d "$DEPS_FRAMEWORKS" || {
  echo "Missing $DEPS_FRAMEWORKS -- build FreeRDP first per README.md" >&2
  exit 1
}
test -f "$NIBS_DIR/RDPSessionView.nib" || {
  echo "Missing $NIBS_DIR/RDPSessionView.nib -- compile the xibs with ibtool on a Mac first, see README.md" >&2
  exit 1
}

command -v xtool >/dev/null || { echo "xtool not on PATH" >&2; exit 1; }

cd "$APP_PACKAGE"
xtool dev build
APP="$APP_PACKAGE/xtool/ModebiLinuxApp.app"
test -d "$APP" || { echo "Build did not produce $APP" >&2; exit 1; }

mkdir -p "$APP/Frameworks"
for lib in libfreerdp3.3.dylib libfreerdp-client3.3.dylib libwinpr3.3.dylib libssl.4.dylib libcrypto.4.dylib; do
  cp "$DEPS_FRAMEWORKS/$lib" "$APP/Frameworks/"
done

# --auto-rpath rewrites whatever absolute path is actually embedded (not
# necessarily $DEPS_FRAMEWORKS -- that only matches if FreeRDP was built at
# its current location; moving a prebuilt checkout leaves the old path
# baked in, which exact-string matching would silently miss).
for lib in libfreerdp3.3.dylib libfreerdp-client3.3.dylib libwinpr3.3.dylib libssl.4.dylib libcrypto.4.dylib; do
  python3 "$SCRIPT_DIR/fix_install_names.py" --auto-rpath "$APP/Frameworks/$lib" \
    libssl.4.dylib libcrypto.4.dylib
done

cp "$NIBS_DIR/RDPSessionView.nib" "$NIBS_DIR/RDPConnectingView.nib" "$APP/"

echo "Assembled $APP"
echo "Install with: xtool install $APP"
