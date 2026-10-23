#!/bin/bash
# Builds gnomadd + the gnomad CLI, packages them
# as a .deb using host/packaging/debian/, installs the package, and verifies
# the companion is reachable. --stage-only builds the package without sudo
# or verification. Intended for a real Ubuntu test host (e.g. potna)
# with cargo/dpkg-deb/systemd/apt/dconf and a logged-in graphical session --
# not a headless build sandbox.
#
# gnomadd binds to 0.0.0.0:8765 by default (via /etc/gnomad/gnomad.env) so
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

GNOMAD_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
HOST_DIR="$GNOMAD_ROOT/host"
PACKAGING_DIR="$HOST_DIR/packaging/debian"
VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$HOST_DIR/gnomadd/Cargo.toml" | head -1)"
ARCH="amd64"
PACKAGE="gnomad-host"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT
chmod 755 "$STAGE_DIR"

echo "==> Building gnomadd and gnomad (release)"
(cd "$HOST_DIR" && cargo build --release -p gnomadd -p gnomad-cli)

echo "==> Staging ${PACKAGE}_${VERSION}_${ARCH}.deb"
mkdir -p "$STAGE_DIR/DEBIAN" "$STAGE_DIR/usr/bin" "$STAGE_DIR/usr/lib/systemd/user" \
  "$STAGE_DIR/usr/share/gnomad" "$STAGE_DIR/etc/gnomad" "$STAGE_DIR/usr/share/doc/$PACKAGE"

sed "s/^Version:.*/Version: ${VERSION}/" "$PACKAGING_DIR/control" > "$STAGE_DIR/DEBIAN/control"
install -m 755 "$PACKAGING_DIR/postinst" "$STAGE_DIR/DEBIAN/postinst"
install -m 755 "$PACKAGING_DIR/postrm" "$STAGE_DIR/DEBIAN/postrm"
install -m 644 "$PACKAGING_DIR/gnomad.service" "$STAGE_DIR/usr/lib/systemd/user/gnomad.service"
install -m 644 "$PACKAGING_DIR/dconf-gnomad.ini" "$STAGE_DIR/usr/share/gnomad/dconf-gnomad.ini"
install -m 755 "$GNOMAD_ROOT/scripts/ubuntu/probe-display-topology.py" \
  "$STAGE_DIR/usr/share/gnomad/probe-display-topology.py"
install -m 644 "$PACKAGING_DIR/gnomad.env" "$STAGE_DIR/etc/gnomad/gnomad.env"
install -m 755 "$HOST_DIR/target/release/gnomadd" "$STAGE_DIR/usr/bin/gnomadd"
install -m 755 "$HOST_DIR/target/release/gnomad" "$STAGE_DIR/usr/bin/gnomad"
install -m 644 "$GNOMAD_ROOT/LICENSE" "$STAGE_DIR/usr/share/doc/$PACKAGE/copyright"
install -m 644 "$GNOMAD_ROOT/THIRD-PARTY-NOTICES.md" "$STAGE_DIR/usr/share/doc/$PACKAGE/THIRD-PARTY-NOTICES.md"
# Stage GNOMAD-owned GNOME Shell extension without enabling it for any user.
EXTENSION_DIR="gnomad-dock-placement@gnomad"
install -d "$STAGE_DIR/usr/share/gnome-shell/extensions/$EXTENSION_DIR"
for source in extension.js placement.js metadata.json; do
  install -m 644 "$HOST_DIR/gnome-shell/$EXTENSION_DIR/$source" \
    "$STAGE_DIR/usr/share/gnome-shell/extensions/$EXTENSION_DIR/$source"
done

OUTPUT="${GNOMAD_PACKAGE_OUTPUT:-$GNOMAD_ROOT/${PACKAGE}_${VERSION}_${ARCH}.deb}"
dpkg-deb --root-owner-group --build "$STAGE_DIR" "$OUTPUT"
echo "==> Built $OUTPUT"

if [[ "$STAGE_ONLY" == true ]]; then exit 0; fi

echo "==> Installing (requires sudo)"
sudo apt-get install -y "$OUTPUT"

echo "==> Verifying"
sleep 1
if systemctl --user is-active gnomadd >/dev/null 2>&1; then
  echo "gnomadd is active (systemctl --user)."
else
  echo "gnomadd is not active in this session yet. Either log out and back in, or run:"
  echo "  systemctl --user daemon-reload && systemctl --user start gnomadd"
fi

if curl -fsS http://127.0.0.1:8765/v1/health >/dev/null 2>&1; then
  echo "GET /v1/health responded OK."
else
  echo "GET /v1/health did not respond -- start the service first (see above), then retry."
fi
