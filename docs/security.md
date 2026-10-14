# Modebi Security Notes

## Hard rules

- Do not recommend exposing raw RDP to the public internet.
- MVP connectivity is LAN or user-configured VPN only.
- Basic RDP credentials belong in iOS Keychain, not plain files.
- Companion features require pairing and bearer-token authentication.
- `modebid` should bind conservatively during development and should not open a firewall automatically.
- File and terminal APIs are privileged host-control surfaces; they must be unavailable before pairing.

## Pairing model

MVP pairing flow:

1. User runs `modebi pair` on Ubuntu.
2. CLI prints a one-time pairing code and local host URL.
3. iOS app submits the code.
4. Host returns a long random token.
5. iOS stores token in Keychain.
6. Code expires after five minutes or first use.

## Companion API authentication

- `GET /v1/health` may be unauthenticated.
- Every other endpoint requires an authorization token.
- Missing, expired, or invalid tokens must return a structured auth error.
- Tokens should be revocable in a later version.
- Development builds use `MODEBI_DEV_TOKEN` as the temporary bearer-token source until the expiring pairing-code store is implemented.
- `modebid` binds to `127.0.0.1:8765` by default; LAN binding must be an explicit configuration change.

## Files API safety

- Start in the user's home directory.
- Reject path traversal outside allowed roots.
- Hide dotfiles by default.
- Add explicit user configuration before exposing additional roots.

## Terminal API safety

- Terminal is disabled before pairing.
- First use should warn that Modebi can control the host shell.
- No generic unauthenticated command execution endpoint.

## Open security questions

- Whether `modebid` should run as a user service or system service for the MVP.
- How to bind to LAN safely when host has multiple interfaces.
- How to rotate/revoke paired device tokens.
- Whether RDP credentials and companion token should be unlocked by Face ID before connect.
