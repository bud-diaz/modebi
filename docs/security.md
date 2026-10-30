# GNOMAD Security Notes

## Hard rules

- Do not recommend exposing raw RDP to the public internet.
- MVP connectivity is LAN or user-configured VPN only.
- Basic RDP credentials belong in iOS Keychain, not plain files.
- Companion features require pairing and bearer-token authentication.
- `gnomadd` should not open a firewall automatically. Binding to the LAN is the packaged default (see below), but every endpoint past pairing stays bearer-token gated.
- File and terminal APIs are privileged host-control surfaces; they must be unavailable before pairing.

## Pairing model

MVP pairing flow:

1. User runs `gnomad pair` on Ubuntu.
2. CLI prints a one-time pairing code and local host URL.
3. iOS app submits the code.
4. Host returns a long random token.
5. iOS stores token in Keychain.
6. Code expires after five minutes or first use.

## Companion API authentication

- `GET /v1/health` may be unauthenticated.
- `POST /v1/pair` is unauthenticated and accepts only a five-minute,
  single-use, high-entropy pairing code created by the local CLI.
- Every other endpoint requires an authorization token.
- Missing, expired, or invalid tokens must return a structured auth error.
- Tokens should be revocable in a later version.
- `gnomad pair` uses the `gnomadd` user-only Unix control socket. It neither mints a bearer token itself nor exposes an unauthenticated LAN control endpoint. Older package versions need to be updated before using the GNOMAD CLI.
- The MVP keeps one active paired-device token. Pairing again replaces it.
- `gnomadd` persists only the token hash in a mode-`0600` state file.
- The packaged `.deb` ships `/etc/gnomad/gnomad.env` with `GNOMAD_BIND=0.0.0.0:8765`, since pairing requires the iPhone to reach `gnomadd` over LAN. `main.rs` detects the host's own LAN IPv4 address at startup for the pairing URL rather than requiring a static `GNOMAD_PUBLIC_URL`. A user who wants loopback-only can edit or remove that env file. This is a deliberate change from the dev-era default of `127.0.0.1`; it does not open a firewall rule, and `POST /v1/pair` remains the only unauthenticated endpoint, gated by a five-minute single-use code.

## Files API safety

- Start in the user's home directory.
- Reject path traversal outside allowed roots.
- Hide dotfiles by default.
- Add explicit user configuration before exposing additional roots.

## Terminal API safety

- Terminal is disabled before pairing.
- Creating a terminal session requires the authenticated client to acknowledge
  that it displayed the host-control warning.
- Only one PTY session may exist at a time; disconnecting its WebSocket
  terminates the child shell and releases the slot.
- No generic unauthenticated command execution endpoint.

## RDP certificate stop gate (2026-10-14)

Do not call Phases 0–2 secure or complete yet. The existing app composition root
chooses `allowUnverifiedForLocalSpikeOnly`, and the embedded iFreeRDP verifier
(`client/iOS/FreeRDP/ios_freerdp_ui.m` in the pinned checkout) checks a global
`security.accept_certificates` UserDefaults switch before displaying any prompt.
The callback also puts `subject` into the `fingerprint` prompt parameter instead
of the actual fingerprint. A changed certificate currently goes through the same
unknown-certificate prompt without distinguishing the changed identity. The
host-scope predicate now parses private IPv4 ranges and the `100.64/10` CGNAT
range used by Tailscale, but membership in that range alone does **not** prove
a VPN is active or that the resolved endpoint stays in scope; the network path
must be checked before calling the LAN/VPN restriction enforced. Remove
certificate bypasses, show the real fingerprint and changed-certificate warning,
and verify reject/accept/change on a physical device before closing this gate. The
Linux unit tests and a successful LAN RDP spike do not establish certificate
safety. A saved password is not permission to expose raw RDP publicly.

### 2026-10-15 update: physical-device verification closes this gate for the Linux-cross build

The `security.accept_certificates` bypass and the subject/fingerprint mix-up
were removed from the compiled callback (both the native target's checked-in
copy and the Linux-cross SwiftPM mirror), and changed certificates now get a
distinct prompt showing both fingerprints. All of unknown-refuse,
unknown-trust, changed-refuse, changed-trust, and backgrounding a pending
prompt were exercised on the physical iPhone 14 against potna's own GRD, with
a fresh app install (no carried-over trust) and a real certificate rotation —
see `docs/certificate-bridge-limitations.md`'s 2026-10-15 entry for the full
evidence. This closes the gate for `apps/ios/GnomadLinuxApp`, the build that
was actually installed and exercised.

**Still open:** `apps/ios/Gnomad/App/GnomadApp.swift` still constructs its
`FreeRDPAdapter` with `certificatePolicy: .allowUnverifiedForLocalSpikeOnly`.
That Swift-level enum is never read by the Objective-C launcher (confirmed by
inspection — it's stored on `FreeRDPBookmarkDraft` and nothing else touches
it), so it has no actual effect given the fixes above, but it is misleading
composition-root code that should be changed to `.prompt` so the source
doesn't contradict the enforced behavior. The native XcodeGen/t640 target has
not itself been built and exercised on a device with these fixes (it shares
the same checked-in certificate-callback source, enforced by
`scripts/test_certificate_bridge.py`, but has not been separately proven) —
that remains blocked on the same t640 reproduction issue tracked elsewhere.

## Windows desktop-session (Not-Desk primary mirror) safety

- `POST /v1/desktop/session` requires the same companion bearer token as
  every other post-pairing endpoint; it opens no second port and changes no
  firewall rule, bind address, or TLS pinning.
- Exactly one reservation may exist at a time, memory-only (never persisted
  to disk), and it expires after 30 seconds from an injected/monotonic clock
  independent of wall-clock changes.
- It is consumed at most once, by the next successfully authenticated RDP
  connection only -- a raw TCP connection that never completes authentication
  cannot consume it, and a credential rotation mid-handshake cannot retract a
  size already reported to the RDP acceptor before authentication completed.
- Listener restart, RDP disconnect, process restart, or pairing-credential
  rotation all clear any pending or in-flight reservation; none can survive
  to a later connection.
- The endpoint never changes a Windows display mode, resolution, scaling, or
  orientation. It only selects the logical size of the next RDP connection's
  encoded stream; DXGI continues to capture the real primary monitor at its
  native resolution.

## Open security questions

- Whether `gnomadd` should run as a user service or system service for the MVP.
- How to bind to LAN safely when host has multiple interfaces.
- How to rotate/revoke paired device tokens.
- Whether RDP credentials and companion token should be unlocked by Face ID before connect.
