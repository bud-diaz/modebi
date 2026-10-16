#!/bin/bash
# Task 6.1: read-only host checklist for the Ubuntu + RDP + companion
# assumptions this plan depends on. No sudo required. Prints a short
# pass/fail/unknown summary meant to be pasted straight into
# docs/host-compatibility-matrix.md.
#
# grdctl status's "Port:" line is the *configured* port, not necessarily
# the actual bind -- gnome-remote-desktop's "Negotiate port: yes" means it
# will bind the next free port if the configured one is taken (e.g. by a
# separate system-wide GRD instance). This script checks what's actually
# listening for *this user's own* GRD process, not the configured value.
set -uo pipefail

MODEBID_URL="${MODEBID_URL:-http://127.0.0.1:8765}"
MODEBID_TOKEN="${MODEBID_TOKEN:-}"

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; }
unknown() { printf 'UNKNOWN  %s\n' "$1"; }

echo "== Ubuntu version =="
if command -v lsb_release >/dev/null 2>&1; then
  lsb_release -ds
else
  cat /etc/os-release 2>/dev/null | grep PRETTY_NAME
fi
echo

echo "== Desktop / display server =="
echo "XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-<unset>}"
echo "XDG_CURRENT_DESKTOP=${XDG_CURRENT_DESKTOP:-<unset>}"
SESSION_ID="$(loginctl list-sessions --no-legend 2>/dev/null | awk -v u="$(id -u)" '$2==u && $4!="-" && $6=="user" {print $1; exit}')"
if [ -n "${SESSION_ID:-}" ]; then
  loginctl show-session "$SESSION_ID" -p Type -p State -p Remote 2>/dev/null
else
  echo "could not resolve a logind session for uid $(id -u)"
fi
echo

echo "== GNOME Remote Desktop =="
GRD_PID=""
for candidate in $(pgrep -u "$(id -u)" -f gnome-remote-desktop-daemon 2>/dev/null); do
  [ -d "/proc/$candidate" ] && GRD_PID="$candidate" && break
done
if [ -z "$GRD_PID" ]; then
  fail "no gnome-remote-desktop-daemon running for this user"
  GRD_PORT=""
else
  pass "gnome-remote-desktop-daemon running (pid $GRD_PID)"
  GRD_PORT="$(ss -ltnp 2>/dev/null | awk -v p="$GRD_PID" '$0 ~ ("pid="p",") {split($4,a,":"); print a[length(a)]}' | head -1)"
  if [ -n "$GRD_PORT" ]; then
    pass "listening on :$GRD_PORT (this user's own GRD instance)"
  else
    unknown "could not determine this user's GRD listening port via ss (try running as the same user, not sudo)"
  fi
fi
command -v grdctl >/dev/null 2>&1 && grdctl status 2>/dev/null | sed 's/^/  /'
echo

echo "== Companion (modebid) =="
HEALTH="$(curl -fsS -m 3 "$MODEBID_URL/v1/health" 2>/dev/null)"
if [ -n "$HEALTH" ]; then
  pass "GET /v1/health -> $HEALTH"
else
  fail "GET /v1/health did not respond at $MODEBID_URL"
fi

UNAUTH_CODE="$(curl -s -o /dev/null -w '%{http_code}' -m 3 "$MODEBID_URL/v1/capabilities" 2>/dev/null)"
if [ "$UNAUTH_CODE" = "401" ]; then
  pass "GET /v1/capabilities without a token correctly returns 401"
else
  fail "GET /v1/capabilities without a token returned $UNAUTH_CODE, expected 401"
fi

if [ -n "$MODEBID_TOKEN" ]; then
  CAPS="$(curl -fsS -m 3 -H "Authorization: Bearer $MODEBID_TOKEN" "$MODEBID_URL/v1/capabilities" 2>/dev/null)"
  if [ -n "$CAPS" ]; then
    pass "GET /v1/capabilities (authenticated) -> $CAPS"
  else
    fail "GET /v1/capabilities with MODEBID_TOKEN set did not respond"
  fi
else
  unknown "MODEBID_TOKEN not set -- skipped authenticated /v1/capabilities check (run 'modebi pair' then re-run with MODEBID_TOKEN=<token>)"
fi
echo

echo "== App launch into visible RDP session =="
unknown "not automatable from this script -- requires a connected RDP client watching the session while a companion launch request fires; see docs/host-compatibility-matrix.md for the manual verification record"
echo

echo "== Summary =="
echo "Ubuntu: $(lsb_release -sd 2>/dev/null || echo unknown)"
echo "Desktop: ${XDG_CURRENT_DESKTOP:-unknown} / ${XDG_SESSION_TYPE:-unknown}"
echo "RDP server: gnome-remote-desktop, port ${GRD_PORT:-unknown}"
echo "Companion: $([ -n "$HEALTH" ] && echo reachable || echo unreachable)"
