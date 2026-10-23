# GNOMAD Architecture

## Goal

Build a native iPhone front end for Ubuntu and Windows hosts. Preserve a dependable RDP desktop fallback while adding mobile-first workflows through an optional authenticated host companion.

## System components

```text
GNOMAD iOS app
├── SwiftUI shell and host profiles
├── Keychain credentials
├── RDP adapter boundary and desktop fallback
└── GNOMAD Bridge client: Home / Files / Terminal
        │
        ├── Ubuntu host: GNOME Remote Desktop or xrdp + gnomadd
        └── Windows host: GNOMAD mirrored desktop server + gnomadd
            ├── pairing and authenticated capabilities
            ├── app discovery and launch
            ├── files and terminal
            └── RDP desktop on TCP 3390
```

## Boundaries

### iOS shell

The iOS app owns mobile navigation, host setup, Home, and native workflows. Basic RDP must remain usable when the optional companion is absent.

### RDP transport

RDP code stays behind `RDPClient`. UI code should depend on connection state, resize, keyboard shortcuts, and input events—not a concrete RDP library.

### Companion API

`gnomadd` exposes authenticated capabilities after pairing. It reports host platform and unsupported behavior explicitly rather than assuming every desktop can mirror, resize, launch, or preserve sessions.

The Rust workspace under `host/` provides the daemon and `gnomad` CLI. `GET /v1/health` is public for discovery; capabilities and app listing require bearer authentication. The OpenAPI contract is in `shared/api/gnomad-openapi.yaml`. The service provides pairing, allowlisted app launch, home-rooted read-only files, and one authenticated PTY terminal session. Session-control endpoints remain unavailable unless host semantics are proven.

Linux app discovery uses `.desktop` metadata; Windows discovery uses Start Menu and AppsFolder sources. Windows runs in the interactive user session using a per-user logon Scheduled Task, not a service in Session 0. The Windows host mirrors the signed-in desktop; it does not provide an independent virtual desktop. UAC, lock-screen, and Ctrl+Alt+Del secure-desktop interaction is outside the normal-user process boundary.

## MVP flow

1. User creates a host profile for Ubuntu or Windows.
2. User connects to the host's RDP desktop.
3. User can switch Home ↔ Desktop.
4. User optionally pairs the GNOMAD host companion.
5. Home loads discovered applications.
6. Launching an app asks the companion, then opens the desktop view.
7. Files and Terminal use the companion for the narrow supported workflows.

## Network and packaging

Keep raw RDP and the companion on a trusted LAN or user-managed VPN; do not expose them directly to the internet. Windows packaging uses an x64 MSI under `%ProgramFiles%\\GNOMAD`, one Private-profile LocalSubnet firewall rule for TCP 8765 and 3390, and a per-user logon task. Linux packaging is a Debian package. Release installers verify published SHA-256 sidecars before installing.

## Compatibility discipline

Host/session behavior is evidence-driven and recorded in `docs/host-compatibility-matrix.md`. A build or unit test is not proof of real desktop capture, pairing, reboot persistence, or device behavior. Windows support claims require Windows interactive-session and phone validation; secure-desktop limitations remain explicit.
