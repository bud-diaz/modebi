# Host Compatibility Matrix

This matrix is the source of truth for host/session claims. Do not claim support without a tested row.

| Ubuntu | Desktop | Display server | RDP server | Session type | Dynamic resize | Clipboard | App launch visible in RDP | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 24.04 LTS | GNOME | Wayland | GNOME Remote Desktop | mirrored | TBD | TBD | TBD | untested | first target |
| 24.04 LTS | GNOME | X11 | xrdp | independent | TBD | TBD | TBD | untested | fallback target |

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
