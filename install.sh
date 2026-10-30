#!/usr/bin/env bash
# GNOMAD host installer.
#
#   curl -fsSL https://<public-host>/install.sh | bash
#
# Downloads the latest gnomad-host .deb, installs it via apt (so its one
# declared dependency, libc6, resolves automatically), makes sure gnomadd is
# running in the current graphical session, and finishes by running
# `gnomad pair` so the user has a pairing code on screen immediately.
#
# Safe to re-run: apt no-ops on an already-current version, and `gnomad pair`
# always just issues a fresh code (see host/gnomadd/src/pairing.rs -- issuing
# a code never invalidates an already-paired phone).
set -euo pipefail

# Hosted in bud-diaz/paper-packs (a public, multi-product release repo --
# the main bud-diaz/modebi source repo is private). Deliberately NOT
# .../releases/latest/... : that always means "the most recent release in
# the whole repo," and paper-packs hosts other products' releases too.
# "gnomad" is a stable tag dedicated to this package; new builds overwrite
# its assets in place rather than minting a new tag each time.
#
# Override to point at a different release without editing this file, e.g.
# for a pinned version or a private mirror:
#   GNOMAD_INSTALL_URL=https://example.com/gnomad-host_0.2.0_amd64.deb bash install.sh
DEFAULT_RELEASE_BASE="https://github.com/bud-diaz/paper-packs/releases/download/gnomad"
INSTALL_URL="${GNOMAD_INSTALL_URL:-$DEFAULT_RELEASE_BASE/gnomad-host_amd64.deb}"
CHECKSUM_URL="${GNOMAD_INSTALL_CHECKSUM_URL:-$DEFAULT_RELEASE_BASE/gnomad-host_amd64.deb.sha256}"

say() { printf '==> %s\n' "$1"; }
die() { printf 'error: %s\n' "$1" >&2; exit 1; }

[ "$(uname -s)" = "Linux" ] || die "GNOMAD's host package only supports Linux (Ubuntu/Debian) today."
command -v apt-get >/dev/null 2>&1 || die "apt-get not found -- GNOMAD's host package only supports Debian/Ubuntu today."
command -v systemctl >/dev/null 2>&1 || die "systemd not found -- required to run gnomadd."
[ "$(uname -m)" = "x86_64" ] || die "Only amd64/x86_64 builds are published today (found $(uname -m))."
[ "${EUID:-$(id -u)}" -ne 0 ] || die "Run this as your normal desktop user, not root -- it calls sudo itself where needed."

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
DEB_PATH="$WORKDIR/gnomad-host.deb"

say "Downloading GNOMAD host package"
curl -fsSL "$INSTALL_URL" -o "$DEB_PATH" || die "download failed: $INSTALL_URL"

if curl -fsSL "$CHECKSUM_URL" -o "$WORKDIR/gnomad-host.deb.sha256" 2>/dev/null; then
  EXPECTED="$(awk '{print $1}' "$WORKDIR/gnomad-host.deb.sha256")"
  ACTUAL="$(sha256sum "$DEB_PATH" | awk '{print $1}')"
  [ "$EXPECTED" = "$ACTUAL" ] || die "checksum mismatch -- downloaded file does not match $CHECKSUM_URL. Not installing."
  say "Checksum verified."
else
  say "No checksum published at $CHECKSUM_URL -- skipping verification."
fi

say "Installing (you may be asked for your password)"
sudo apt-get install -y "$DEB_PATH"

say "Starting gnomadd in this session"
systemctl --user daemon-reload || true
systemctl --user start gnomadd 2>/dev/null || true
sleep 1

if ! systemctl --user is-active --quiet gnomadd; then
  echo
  echo "gnomadd didn't start automatically in this shell's session (this can happen"
  echo "outside a real graphical login, e.g. over plain SSH). Log out and back in at"
  echo "the desktop, then run: gnomad pair"
  exit 0
fi

say "gnomadd is running. Generating a pairing code"
echo
gnomad pair
echo
echo "Open the GNOMAD app on your phone, choose 'Pair Host', and enter the code above."
