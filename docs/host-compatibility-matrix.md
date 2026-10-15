# Host Compatibility Matrix

This matrix is the source of truth for host/session claims. Do not claim support without a tested row.

| Ubuntu | Desktop | Display server | RDP server | Session type | Dynamic resize | Clipboard | App launch visible in RDP | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 24.04 LTS | GNOME | Wayland | GNOME Remote Desktop | mirrored | TBD | TBD | TBD | untested | first target |
| 24.04 LTS | GNOME | X11 | xrdp | independent | TBD | TBD | TBD | untested | fallback target |
| 26.04 LTS (potna) | GNOME (GRD) | unknown for served RDP session | GNOME Remote Desktop, `*:3390` | unknown (mirrored vs independent unverified) | not attempted (letterbox/scale implemented instead; see 2026-10-15 rotation entry) | untested | companion launch/process pass; RDP visibility unconfirmed | partial: NLA+GFX device connect/input, certificate gate, background/reconnect, rotation/scale, and companion process launch verified | Physical iPhone 14 (`iPhone14,7`): connect/redraw, click, typing, End; certificate unknown/changed refuse+trust verified 2026-10-15; background disconnect/foreground reconnect and bounded-retry/Retry-button verified 2026-10-15; rotation scale-to-fit verified 2026-10-15; authenticated companion launched Files and Terminal processes, but their visibility in the GRD session still needs direct observation. Clipboard and display/session classification remain unproven. |

### 2026-10-15 — companion app-launch verification (potna)

- Built and ran `modebid` in potna's active GNOME user environment with `DISPLAY`, `WAYLAND_DISPLAY`, and `DBUS_SESSION_BUS_ADDRESS` present.
- Real pairing completed through the Unix control socket and `POST /v1/pair`; `/v1/capabilities` reported `appLaunch: supported`.
- Authenticated launch requests for `org.gnome.Nautilus.desktop` and `org.gnome.Ptyxis.desktop` both returned HTTP 200, and `nautilus` and `ptyxis` processes were observed running afterward.
- The agent did not directly observe the RDP framebuffer during this run, so visibility inside the GRD-served session remains unconfirmed.

### 2026-10-15 — companion terminal verification (potna)

- Created an authenticated terminal session only after the host-control acknowledgement and connected with a raw `tokio-tungstenite` WebSocket client over loopback.
- The real PTY shell returned the expected temporary home from `pwd`, listed a marker file with `ls`, and returned potna's Linux identity from `uname -a`.
- Sending `exit` closed the PTY path, released the single-session slot, and allowed a new terminal session to be created.
- This verifies companion PTY/WebSocket behavior; the native iOS terminal UI remains Phase 4 scope.

### 2026-10-15 — rotation/resize physical-device verification (potna, Linux-cross build)

- Host: potna itself, GNOME Remote Desktop at `100.114.196.114:3390` (Tailscale), NLA. Build: `apps/ios/ModebiLinuxApp`.
- Scope decision: letterbox/scale fallback only (no FreeRDP DISP-channel work) -- dynamic resize negotiation was not attempted, not merely untested.
- The vendored `RDPSessionViewController`'s existing `fitSessionViewToViewport`/`viewDidLayoutSubviews` scale-to-fit (present before this work, not new) was exercised directly: rotating portrait↔landscape repeatedly, the remote desktop visibly scaled to fit rather than stretching or cropping, tap-to-cursor mapping stayed correct after rotation, and the Keyboard/End overlay buttons remained reachable in landscape.
- New: a persistent on-screen label in the session overlay now reads the real negotiated resolution, confirmed on-device as `Fixed 3840x2160 — scaled to fit, not resized`, updating correctly across rotations.
- Not covered: whether GRD itself supports a real dynamic-resolution renegotiation remains genuinely untested either way (this run deliberately did not attempt one).

### 2026-10-15 — background/reconnect physical-device verification (potna, Linux-cross build)

- Host/build as above. `ConnectionCoordinator.handleScenePhase` wiring (previously nonexistent) confirmed working: backgrounding the app while connected produced a real server-side disconnect (`journalctl`: "Network or intentional disconnect, stopping session"), and foregrounding produced a full reconnect (RDPGFX/CLIPRDR/audio capability renegotiation observed server-side).
- Bounded-retry exhaustion and manual recovery verified by stopping potna's own GRD service for three background/foreground cycles: Modebi's Retry button appeared after retries were exhausted; restarting GRD and tapping Retry produced a full reconnected session (server-confirmed).
- This device run also caught and fixed two real bugs missed by unit tests alone -- see `fix(rdp): coordinate background and reconnect` commit message for the full account (a `.reconnecting`-state ambiguity that silently prevented any reconnect after backgrounding, and a retry-counting gap where real async connection failures never counted toward the retry budget).

### 2026-10-15 — certificate gate physical-device verification (potna, Linux-cross build)

- Host: potna itself (this workstation), GNOME Remote Desktop at `100.114.196.114:3390` (Tailscale), NLA.
- Build: `apps/ios/ModebiLinuxApp` (Linux-cross SwiftPM, `xtool install`), not the native XcodeGen/t640 target.
- Device: iPhone 14, `CJ's iPhone (2)`, UDID `00008110-000974400A23A01E`, freshly reinstalled (no carried-over certificate trust).
- Certificate result: unknown-certificate prompt showed the real TLS fingerprint; refuse cleanly aborted during NLA negotiation (server-confirmed, no RDPGFX/CLIPRDR exchange); trust produced a full session (server-confirmed RDPGFX/CLIPRDR/audio capability negotiation). Backgrounding the app with the prompt still unanswered survived foreground with the prompt intact, no crash. The RDP TLS cert/key were then rotated server-side (original backed up, later restored); reconnecting showed a distinct "Certificate changed" prompt with both old and new fingerprints; refuse and trust-replacement behaved the same as the unknown-certificate case.
- Full narrative and server-log excerpts: `docs/certificate-bridge-limitations.md`'s 2026-10-15 entry and `docs/security.md`'s matching update.
- Not covered by this run: resize, reconnect-after-background, clipboard, app-launch visibility, and the native XcodeGen/t640 build path (still blocked on t640 reproduction).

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
