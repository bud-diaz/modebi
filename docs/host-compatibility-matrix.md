# Host Compatibility Matrix

This matrix is the source of truth for host/session claims. Do not claim support without a tested row.

| Ubuntu | Desktop | Display server | RDP server | Session type | Dynamic resize | Clipboard | App launch visible in RDP | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 24.04 LTS | GNOME | Wayland | GNOME Remote Desktop | mirrored | TBD | TBD | TBD | untested | first target |
| 24.04 LTS | GNOME | X11 | xrdp | independent | TBD | TBD | TBD | untested | fallback target |
| 26.04 LTS (potna) | GNOME (GRD) | unknown for served RDP session | GNOME Remote Desktop, `*:3390` | unknown (mirrored vs independent unverified) | untested | untested | untested | partial: NLA+GFX device connect/input only | Physical iPhone 14 (`iPhone14,7`): connect/redraw, click, typing, End; no rotation/reconnect or display/session classification proof. |

### 2026-10-14 — potna/current Linux host evidence reconciliation

- `cat /etc/os-release` reported `PRETTY_NAME="Ubuntu 26.04 LTS"`, `VERSION_ID="26.04"` on the current workstation. This is **not** the planned 24.04 target row.
- `systemctl is-active gnome-remote-desktop.service` → `active`; `ss -ltn '( sport = :3390 )'` → `LISTEN ... *:3390`. A listening GRD service is not by itself proof of mirrored vs independent RDP session.
- `loginctl list-sessions --no-legend` showed a `whotfisdude` user session on `seat0`, `tty3` (session 110); `loginctl show-session 110 -p Name -p Type -p State -p Remote -p Seat -p TTY -p Active` returned `Type=wayland`, `State=online`, `Active=no`, `Remote=no`, `Seat=seat0`, `TTY=tty3`. This identifies that local login session only; it does **not** establish the RDP-served display server or whether GRD mirrors it. Mark both unknown until GRD/session-specific evidence is captured.
- Device proof is historical 2026-10-13 physical iPhone 14 (`iPhone14,7`), not a new host compatibility sweep: `HANDOFF.md` lines 80–138 and device identifier near line 405; `docs/rdp-spike.md` lines 545–614 and its dated reconciliation section. NLA+GFX connect/redraw plus manual click/typing/End passed. Rotation, dynamic resize, reconnect, clipboard and app-launch visibility are untested.

## Test notes template

```markdown
### YYYY-MM-DD — host label

- Host:
- Ubuntu version:
- Desktop/session:
- RDP server/config:
- iPhone/device:
- RDP result:
- Resize result:
- Clipboard result:
- App launch result:
- Reconnect result:
- Notes/blockers:
```
