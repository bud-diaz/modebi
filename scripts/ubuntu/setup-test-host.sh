#!/bin/bash
# Builds modebid + the modebi CLI (also exposed as gnomad), packages them
# as a .deb using host/packaging/debian/, installs the package, and verifies
# the companion is reachable. --stage-only builds the package without sudo
# or verification. Intended for a real Ubuntu test host (e.g. potna)
# with cargo/dpkg-deb/systemd/apt/dconf and a logged-in graphical session --
# not a headless build sandbox.
#
# modebid binds to 0.0.0.0:8765 by default (via /etc/modebi/modebid.env) so
# it's reachable from the iPhone over LAN; it still never touches the
# firewall and every endpoint past pairing requires a bearer token -- see
# docs/security.md.
set -euo pipefail

if [[ $# -gt 1 || ( $# -eq 1 && $1 != "--stage-only" ) ]]; then
  echo "Usage: $0 [--stage-only]" >&2
  exit 2
fi
STAGE_ONLY=false
if [[ $# -eq 1 ]]; then STAGE_ONLY=true; fi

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
mkdir -p "$STAGE_DIR/DEBIAN" "$STAGE_DIR/usr/bin" "$STAGE_DIR/usr/lib/systemd/user" \
  "$STAGE_DIR/usr/share/modebi" "$STAGE_DIR/etc/modebi" "$STAGE_DIR/usr/share/doc/$PACKAGE"

sed "s/^Version:.*/Version: ${VERSION}/" "$PACKAGING_DIR/control" > "$STAGE_DIR/DEBIAN/control"
install -m 755 "$PACKAGING_DIR/postinst" "$STAGE_DIR/DEBIAN/postinst"
install -m 755 "$PACKAGING_DIR/postrm" "$STAGE_DIR/DEBIAN/postrm"
install -m 644 "$PACKAGING_DIR/modebid.service" "$STAGE_DIR/usr/lib/systemd/user/modebid.service"
install -m 644 "$PACKAGING_DIR/dconf-modebi.ini" "$STAGE_DIR/usr/share/modebi/dconf-modebi.ini"
install -m 755 "$MODEBI_ROOT/scripts/ubuntu/probe-display-topology.py" \
  "$STAGE_DIR/usr/share/modebi/probe-display-topology.py"
install -m 644 "$PACKAGING_DIR/modebid.env" "$STAGE_DIR/etc/modebi/modebid.env"
install -m 755 "$HOST_DIR/target/release/modebid" "$STAGE_DIR/usr/bin/modebid"
install -m 755 "$HOST_DIR/target/release/modebi" "$STAGE_DIR/usr/bin/modebi"
install -m 755 "$PACKAGING_DIR/gnomad" "$STAGE_DIR/usr/bin/gnomad"
install -m 644 "$MODEBI_ROOT/LICENSE" "$STAGE_DIR/usr/share/doc/$PACKAGE/copyright"
install -m 644 "$MODEBI_ROOT/THIRD-PARTY-NOTICES.md" "$STAGE_DIR/usr/share/doc/$PACKAGE/THIRD-PARTY-NOTICES.md"
# Stage GNOMAD-owned GNOME Shell extension without enabling it for any user.
EXTENSION_DIR="gnomad-dock-placement@gnomad"
install -d "$STAGE_DIR/usr/share/gnome-shell/extensions/$EXTENSION_DIR"
for source in extension.js placement.js metadata.json; do
  install -m 644 "$HOST_DIR/gnome-shell/$EXTENSION_DIR/$source" \
    "$STAGE_DIR/usr/share/gnome-shell/extensions/$EXTENSION_DIR/$source"
done

OUTPUT="${MODEBI_PACKAGE_OUTPUT:-$MODEBI_ROOT/${PACKAGE}_${VERSION}_${ARCH}.deb}"
dpkg-deb --root-owner-group --build "$STAGE_DIR" "$OUTPUT"
echo "==> Built $OUTPUT"

if [[ "$STAGE_ONLY" == true ]]; then exit 0; fi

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
