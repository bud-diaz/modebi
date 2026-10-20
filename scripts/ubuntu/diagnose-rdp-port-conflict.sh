#!/bin/bash
# Read-only diagnostic for GNOME Remote Desktop's dual-instance port trap.
# No sudo required for the happy path; nothing here reconfigures the host.
#
# GNOME Remote Desktop can run as two independent instances on the same
# host: a *system* instance (gnome-remote-desktop.service, GDM "Remote
# Login", its own separate credentials, typically wants :3389) and a
# *user* instance (systemctl --user gnome-remote-desktop.service, "Desktop
# Sharing", the one `grdctl rdp set-credentials` actually configures, the
# one that mirrors your real live desktop). When both exist, the user
# instance negotiates onto the next free port -- commonly :3390 -- because
# :3389 is already taken by the system instance.
#
# `grdctl status`'s "Port:" line is the *configured* desired port, not
# necessarily the real bind. This script resolves the real bind for each
# running instance via `ss`, rather than trusting that line, so you know
# which port to actually put in GNOMAD's "Port" field.
set -uo pipefail

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; }
unknown() { printf 'UNKNOWN  %s\n' "$1"; }

# Resolves the first TCP port a given PID is listening on, via `ss`.
port_for_pid() {
  local pid="$1"
  ss -ltnp 2>/dev/null | awk -v p="$pid" '$0 ~ ("pid="p",") {split($4,a,":"); print a[length(a)]; exit}'
}

echo "== System instance (gnome-remote-desktop.service -- GDM Remote Login) =="
SYSTEM_ACTIVE="$(systemctl is-active gnome-remote-desktop.service 2>/dev/null)"
if [ "$SYSTEM_ACTIVE" = "active" ]; then
  SYSTEM_PID="$(systemctl show gnome-remote-desktop.service -p MainPID --value 2>/dev/null)"
  pass "system instance active (pid ${SYSTEM_PID:-unknown})"
  if [ -n "${SYSTEM_PID:-}" ] && [ "$SYSTEM_PID" != "0" ]; then
    SYSTEM_PORT="$(port_for_pid "$SYSTEM_PID")"
    if [ -n "$SYSTEM_PORT" ]; then
      pass "actually bound to :$SYSTEM_PORT"
    else
      unknown "could not resolve the system instance's bound port via ss (its socket may be owned by a different uid than this script; try 'sudo ss -ltnp | grep gnome-remote-de')"
    fi
  fi
  echo "  Credentials: separate from your Desktop Sharing password -- this is the GDM login-screen Remote Login account."
else
  unknown "system instance not active (or not installed) -- this host may not have Remote Login enabled at all"
fi
echo

echo "== User instance (systemctl --user gnome-remote-desktop.service -- Desktop Sharing) =="
USER_ACTIVE="$(systemctl --user is-active gnome-remote-desktop.service 2>/dev/null)"
if [ "$USER_ACTIVE" = "active" ]; then
  USER_PID="$(systemctl --user show gnome-remote-desktop.service -p MainPID --value 2>/dev/null)"
  pass "user instance active (pid ${USER_PID:-unknown})"
  USER_PORT=""
  if [ -n "${USER_PID:-}" ] && [ "$USER_PID" != "0" ]; then
    USER_PORT="$(port_for_pid "$USER_PID")"
    if [ -n "$USER_PORT" ]; then
      pass "actually bound to :$USER_PORT -- use this port in GNOMAD, not grdctl's configured value"
    else
      unknown "could not resolve the user instance's bound port via ss"
    fi
  fi
  echo "  Credentials: whatever 'grdctl rdp set-credentials' was last run with."
else
  fail "no Desktop Sharing instance active for this user -- GNOMAD can't mirror your live desktop without it"
  USER_PORT=""
fi
echo

echo "== grdctl (desired config, not necessarily the real bind) =="
if command -v grdctl >/dev/null 2>&1; then
  grdctl status 2>/dev/null | sed 's/^/  /'
else
  unknown "grdctl not found on PATH"
fi
echo

echo "== Firewall (ufw) =="
if command -v ufw >/dev/null 2>&1; then
  UFW_STATUS="$(ufw status verbose 2>&1)"
  if printf '%s' "$UFW_STATUS" | grep -qi "permission denied\|need to be root"; then
    unknown "ufw status requires root -- rerun as 'sudo $0' to check firewall rules"
  else
    printf '%s\n' "$UFW_STATUS" | sed 's/^/  /'
  fi
else
  unknown "ufw not installed -- check whatever firewall this host actually uses"
fi
echo

echo "== Addresses =="
echo "LAN/local: $(hostname -I 2>/dev/null | tr -s ' ')"
if command -v tailscale >/dev/null 2>&1; then
  TS_IP="$(tailscale ip -4 2>/dev/null)"
  if [ -n "$TS_IP" ]; then
    pass "Tailscale IP: $TS_IP -- put this in GNOMAD's \"Tailscale IP (optional)\" field"
  else
    unknown "tailscale installed but 'tailscale ip -4' returned nothing -- is it logged in and connected?"
  fi
else
  unknown "tailscale not installed on this host"
fi
echo

echo "== Summary =="
if [ -n "${USER_PORT:-}" ]; then
  echo "Use port $USER_PORT in GNOMAD's \"Port\" field (this user's own Desktop Sharing instance)."
elif [ "$USER_ACTIVE" = "active" ]; then
  echo "Desktop Sharing is active but its real port could not be confirmed -- see UNKNOWN above."
else
  echo "No active Desktop Sharing instance found. Enable RDP under Settings > System > Remote Desktop (or 'grdctl rdp enable'), then set credentials with 'grdctl rdp set-credentials <user> <password>'."
fi
if [ "$SYSTEM_ACTIVE" = "active" ] && [ -n "${USER_PORT:-}" ] && [ "${SYSTEM_PORT:-}" != "$USER_PORT" ]; then
  echo "Note: the system Remote Login instance is also active on a different port (${SYSTEM_PORT:-unknown}) with its own separate credentials -- don't point GNOMAD at that one."
fi
