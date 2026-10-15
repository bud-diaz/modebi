#!/bin/bash
# Builds modebid + the modebi CLI, packages them as a .deb using
# host/packaging/debian/{control,postinst,modebid.service}, installs the
# package, and verifies the companion is reachable. Intended for a real
# Ubuntu test host (e.g. potna) with cargo/dpkg-deb/systemd/apt and a
# logged-in graphical session -- not a headless build sandbox.
#
# modebid binds to 127.0.0.1:8765 by default and never touches the
# firewall; see docs/security.md. This script doesn't change that.
set -euo pipefail

MODEBI_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HOST_DIR="$MODEBI_ROOT/host"
PACKAGING_DIR="$HOST_DIR/packaging/debian"
VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$HOST_DIR/modebid/Cargo.toml" | head -1)"
ARCH="amd64"
PACKAGE="modebi-host"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
chmod 755 "$STAGE_DIR"

echo "==> Building modebid and modebi (release)"
(cd "$HOST_DIR" && cargo build --release -p modebid -p modebi-cli)

echo "==> Staging ${PACKAGE}_${VERSION}_${ARCH}.deb"
mkdir -p "$STAGE_DIR/DEBIAN" "$STAGE_DIR/usr/bin" "$STAGE_DIR/usr/lib/systemd/user"

sed "s/^Version:.*/Version: ${VERSION}/" "$PACKAGING_DIR/control" > "$STAGE_DIR/DEBIAN/control"
install -m 755 "$PACKAGING_DIR/postinst" "$STAGE_DIR/DEBIAN/postinst"
install -m 644 "$PACKAGING_DIR/modebid.service" "$STAGE_DIR/usr/lib/systemd/user/modebid.service"
install -m 755 "$HOST_DIR/target/release/modebid" "$STAGE_DIR/usr/bin/modebid"
install -m 755 "$HOST_DIR/target/release/modebi" "$STAGE_DIR/usr/bin/modebi"

OUTPUT="$MODEBI_ROOT/${PACKAGE}_${VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$STAGE_DIR" "$OUTPUT"
echo "==> Built $OUTPUT"

echo "==> Installing (requires sudo)"
sudo apt-get install -y "$OUTPUT"

echo "==> Verifying"
sleep 1
if systemctl --user is-active modebid >/dev/null 2>&1; then
  echo "modebid is active (systemctl --user)."
else
  echo "modebid is not active in this session yet. Either log out and back in, or run:"
  echo "  systemctl --user daemon-reload && systemctl --user start modebid"
fi

if curl -fsS http://127.0.0.1:8765/v1/health >/dev/null 2>&1; then
  echo "GET /v1/health responded OK."
else
  echo "GET /v1/health did not respond -- start the service first (see above), then retry."
fi
