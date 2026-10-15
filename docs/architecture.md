# Modebi Architecture

## Goal

Build a native iPhone front end for one Ubuntu host that preserves a dependable RDP desktop fallback while adding mobile-first workflows through an optional companion.

## System components

```text
Modebi iOS app
├── SwiftUI shell
├── Host profile + Keychain credentials
├── RDP adapter boundary
├── Modebi Bridge client
├── Native Home / Files / Terminal / Settings
└── Desktop fallback
        │
        ├── RDP server on Ubuntu
        │
        └── Optional modebid companion
            ├── pairing/authentication
            ├── capability detection
            ├── .desktop app discovery
            ├── app launch requests
            ├── file browsing
            └── terminal sessions
```

## Boundaries

### iOS shell

The iOS app owns mobile navigation, host setup, Home, and native workflows. It must not assume the companion exists.

### RDP transport

RDP code must stay behind `RDPClient`. The UI should talk to connection state, resize, keyboard shortcuts, and input events, not to a concrete RDP library.

### Companion API

`modebid` exposes authenticated capabilities only after pairing. It should report unsupported host/session behavior rather than pretending every Ubuntu setup can mirror, resize, launch, or preserve sessions.

The first companion slice is intentionally narrow and localhost-first:

- Rust workspace under `host/` with `modebid` and `modebi` CLI crates.
- `GET /v1/health` is public so the iOS app and scripts can detect a running host.
- `GET /v1/capabilities` and `GET /v1/apps` require `Authorization: Bearer <token>`.
- The `.desktop` app discovery parser ignores hidden, `NoDisplay`, and terminal-only entries until launch safety is proven.
- The OpenAPI contract lives at `shared/api/modebi-openapi.yaml`; pairing,
  allowlisted app launch, and home-rooted read-only file access are implemented,
  along with one authenticated PTY terminal session. RDP session-control
  endpoints stay unavailable until their host-specific semantics are tested.

## MVP flow

1. User creates one host profile.
2. User connects to RDP desktop.
3. User can switch Home ↔ Desktop.
4. User optionally pairs `modebid`.
5. Home loads discovered apps.
6. Tapping a host app sends launch request and opens Desktop fallback.
7. Files and Terminal use the companion for narrow native workflows.

## Stop/go gate

RDP viability is the first hard gate. The project should not spend significant time on custom mobile views until a real iPhone can render and control an Ubuntu desktop acceptably.
