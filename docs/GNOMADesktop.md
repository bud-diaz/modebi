# GNOMAD Desktop (Windows + Linux) — personal companion client

## Context
Bud wants GNOMAD usable from a desktop as well as the iPhone. There's no Mac in the setup (potna = Ubuntu, plus a Windows laptop), so the SwiftUI/UIKit iOS app (`apps/ios`) can't be reused. Its RDP viewer is a UIKit/FreeRDP bridge (`apps/ios/Gnomad/RDP/Bridge/*.mm`), and SwiftUI only runs on Apple platforms. Decision: build a **separate desktop client with Tauri (Rust backend + web UI)** that talks to the existing `gnomadd` companion API and **embeds the RDP desktop through an IronRDP client**. iOS code and the host stay as they are, apart from one small host tweak (see step 5). Scope: full parity — machines/pairing, apps grid + launch, files, terminal, embedded Desktop.

## Layout
New directory `apps/desktop/` (its own Cargo workspace, **not** a member of `host/Cargo.toml`, the same way `host/gnomad-desktop-spike` keeps itself out so it can't break the Linux host build):
```
apps/desktop/
  src-tauri/        Rust: Tauri 2 app, API client, token store, terminal WS, RDP session
    src/main.rs, api.rs, store.rs, terminal.rs, rdp/{mod,session,input}.rs
  ui/               Vite + TypeScript (no heavy framework; or Svelte), xterm.js for terminal
  README.md
```

## Steps
1. **Scaffold** — Tauri 2 app, window titled GNOMAD, reuse branding from `assets/gnomad/` (logo SVGs, `app-icon-1024.png`) and the GNOMAD  "Field Notes" palette (port the colour tokens from `apps/ios/GnomadUI/Sources/GnomadUI/DesignSystem/GnomadPalette.swift` into CSS variables).
2. **API client (Rust, `api.rs`)** — `reqwest` + `serde` types that mirror `shared/api/gnomad-openapi.yaml` / `GnomadBridgeModels.swift`: health, pair, capabilities, display/mode, desktop/session, apps, apps/{id}/launch, files, files/read. Exposed to the UI as Tauri commands. Same method set as `GnomadBridgeClient.swift`.
3. **Machine profiles + secrets (`store.rs`)** — profiles (name, companion URL, RDP host/port/username, platform) in a JSON file under the app config dir; bearer token and RDP password in the OS keychain via the `keyring` crate (Windows Credential Manager / Secret Service). Same split as `HostProfileStore` vs `CompanionTokenStore` / `KeychainCredentialStore`.
4. **Screens (UI)** — Machines list → Machine detail (pair with code, health/capabilities badges), Apps grid (icon + launch), Files (browse + text preview, read-only like iOS), Terminal (host-control acknowledgement prompt like iOS, then xterm.js ↔ Tauri ↔ `tokio-tungstenite` binary WS to `/v1/terminal/sessions/{id}/stream`).
5. **Embedded Desktop (IronRDP client)** — `ironrdp-client`-style connector (`ironrdp-connector`, `ironrdp-session`, `ironrdp-graphics`, `ironrdp-tls`) in `rdp/session.rs`. Pipeline: connect with NLA/CredSSP using the stored RDP credentials → decode bitmap updates into an RGBA framebuffer → push dirty rects to the UI (Tauri event / binary channel) → draw on `<canvas>`. Input: canvas mouse/keyboard events → `rdp/input.rs` → fastpath input PDUs (scancode map for keys). Window resizes trigger reconnect at the new size, or Display Control DVC where the server supports it.
   - Before connecting to a **Windows host**, call `POST /v1/desktop/session` like iOS does. That endpoint currently rejects non-portrait dimensions (`host/gnomadd/src/desktop_server/` validation). **Host tweak:** allow landscape (even) dimensions in that validation, plus a test. Linux/GNOME Remote Desktop hosts need no reservation.
   - Cert handling: show the fingerprint on first connect and pin it per profile (mirrors `CompanionCertificatePinStore`).
   - Out of scope for v1: Not-Desk virtual-monitor mode, RDPEI touch, audio, clipboard. The plain-RDP fallback stays the system client (mstsc / Remmina), launched from a "Open in system RDP client" menu item.
6. **CI** — `.github/workflows/desktop.yml`: `cargo build` + `cargo test` for `apps/desktop/src-tauri` on ubuntu-latest and windows-latest, plus `npm ci && npm run build` for the UI. Make sure `scripts/validate_structure.py` stays happy (add `apps/desktop` to its allowlist if it enforces a layout).
7. **Docs** — `apps/desktop/README.md` (build: `npm install`, `npm run tauri build` → .msi / .deb / AppImage), and a short "Desktop client (personal build)" section in the root `README.md`. Add a HANDOFF.md entry in the repo's existing style.

## Phasing (each phase is a separate commit)
A. Scaffold + API client + profiles/pairing + Apps/Files. B. Terminal. C. Embedded RDP (Linux GRD first, then Windows host + landscape tweak). D. CI + docs.

## Verification
- `cargo test` in `apps/desktop/src-tauri`: unit tests for the API client against a mock server (axum, as in `host/gnomadd/tests`), plus a store round-trip.
- Run against a real `gnomadd` in this container: `cargo run -p gnomadd` from `host/`, `gnomad pair` → pair from the desktop app (Tauri dev build headless, driven with Playwright against the Vite UI with Tauri commands mocked, or a direct Rust integration test calling the commands).
- RDP: integration test connecting the IronRDP client to the in-repo `ironrdp-server`-based desktop server where it builds on Linux. Otherwise a live check on potna (GRD port 3390, user `bud`) and on the Windows laptop. Note: final on-device checks need Bud's machines; this container can't reach them.
- `cargo test --workspace` in `host/` stays green after the landscape tweak; `python3 scripts/validate_structure.py` → `VALIDATION_OK`.

