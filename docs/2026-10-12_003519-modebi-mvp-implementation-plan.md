# Modebi MVP Implementation Plan

> **For Hermes:** Use subagent-driven-development skill to implement this plan task-by-task.

> **2026-10-14 build-system update:** This plan assumes t640 (Xcode/XcodeGen) is
> the only way to build/install the iOS app. That's no longer true. There is
> now a proven, documented Linux-native alternative at
> `apps/ios/ModebiLinuxApp/` (a SwiftPM package built directly via `xtool`,
> no Xcode/macOS needed for compiling or linking) — see
> `scripts/linux-cross/README.md` for the full recipe and
> `HANDOFF.md`'s 2026-10-14 entries for how it was proven (FreeRDP's own
> demo app first, then the real Modebi app, including a full working RDP
> session: connect, render, click/select, keyboard, disconnect). t640 is
> still needed for exactly one step — compiling `.xib` files to `.nib` via
> `ibtool`, which has no Linux/open-source equivalent — but that's a
> near-instant operation on any Mac, not a sustained build, so it doesn't
> carry the freeze/network-instability risk t640 has shown repeatedly for
> actual compilation (see HANDOFF.md). Tasks 0.2, 5.2, and 5.3 below are
> annotated accordingly; treat the Linux path as the lower-risk default for
> anything that isn't signing with Modebi's own App Store team identity.

**Goal:** Build a v0.1 Modebi MVP that proves an iPhone can connect to one Ubuntu host, use a mobile-first native shell, launch host apps through an optional companion, and fall back to full RDP desktop reliably.

**Architecture:** Start with three thin, separable surfaces: a native SwiftUI iOS client, a Rust `modebid` Ubuntu companion, and an RDP adapter boundary that can run with or without the companion. The first implementation should validate RDP integration and mobile usability before investing in richer native app views.

**Tech Stack:** SwiftUI + Swift 6-style data modeling for iOS, Rust + Axum/Tokio for the Ubuntu companion, authenticated local HTTP/WebSocket API, system `freerdp`/`xfreerdp` or equivalent for host-side validation, and a later iOS RDP engine chosen by spike.

---

## Source context reviewed

- Product doc: `/home/bud/modebi/Modebi_Product_ Concept.md`
- iOS build context: `/home/bud/t640-hackintosh/paper-holster-release-build.md`, `/home/bud/t640-hackintosh/HANDOFF.md`
- Emil skills consulted from `/home/bud/repos/emilkowalski-skills/skills`:
  - `apple-design`: mobile-first direct manipulation, low latency, restrained native-feeling motion.
  - `emil-design-eng`: responsiveness, no decorative animation that slows frequent flows.
  - `write-swift`: value types, main-actor-first SwiftUI, Swift Testing, modern Swift defaults.
  - `animate-expo`: not directly used for code because this plan chooses native SwiftUI, but its mobile motion constraints apply conceptually: test on release build, real device, slow path.

## MVP definition

The MVP is **not** a full mobile Linux OS. It is a proof that Modebi is easier than a generic RDP client for common phone workflows.

### MVP must ship

1. One saved Ubuntu host profile.
2. Secure local credential storage on iOS.
3. RDP desktop connection with portrait/landscape handling.
4. Touch input modes: direct pointer, virtual trackpad, keyboard toolbar.
5. Reconnect after app background/foreground and transient network drop.
6. Optional Modebi Host pairing.
7. Host capability detection.
8. Installed app discovery from `.desktop` entries.
9. Launch host app from native iOS home grid/search.
10. Basic terminal and file browser through companion API.
11. Full desktop fallback always visible.
12. Disconnect / terminate controls with clear capability labels.
13. A test matrix for supported Ubuntu + RDP configurations.

### MVP must not ship

- Built-in cloud relay.
- Multi-host management.
- Android.
- Universal desktop-app responsive conversion.
- A custom Linux compositor/desktop shell.
- Camera/microphone/audio forwarding.
- App Store monetization/IAP.

## Key implementation principle

Build in this order:

1. **RDP viability first.** If iOS RDP rendering/input cannot be made good enough, the rest is premature.
2. **Companion second.** Host app discovery/launching is the differentiator, but basic RDP must work without it.
3. **Hybrid UX third.** Native home screen becomes valuable only once it can launch something and hand off to RDP.
4. **Mobile views last.** Terminal/files are narrow native views; do not start adapting arbitrary GUI apps.

---

## Proposed repository layout

Create this structure under `/home/bud/modebi`:

```text
/home/bud/modebi/
├── Modebi_Product_ Concept.md
├── README.md
├── docs/
│   ├── architecture.md
│   ├── security.md
│   ├── host-compatibility-matrix.md
│   ├── rdp-spike.md
│   └── test-plan.md
├── apps/
│   └── ios/
│       ├── Modebi.xcodeproj or Project.swift/project.yml
│       ├── Modebi/
│       │   ├── App/
│       │   ├── Models/
│       │   ├── Services/
│       │   ├── Features/
│       │   │   ├── Onboarding/
│       │   │   ├── Hosts/
│       │   │   ├── Home/
│       │   │   ├── Desktop/
│       │   │   ├── Files/
│       │   │   ├── Terminal/
│       │   │   └── Settings/
│       │   └── RDP/
│       └── ModebiTests/
├── host/
│   ├── Cargo.toml
│   ├── modebid/
│   │   ├── src/main.rs
│   │   └── tests/
│   ├── modebi-cli/
│   │   └── src/main.rs
│   └── packaging/debian/
├── shared/
│   └── api/modebi-openapi.yaml
└── scripts/
    ├── t640/
    │   ├── stage-ios-build-runbook.py
    │   ├── sync-to-t640.sh
    │   └── install-launch-ios.sh
    └── ubuntu/
        ├── setup-test-host.sh
        └── verify-rdp.sh
```

If the repo already gets scaffolded by another tool, keep the same logical boundaries even if paths change.

---

## Phase 0 — Project setup and decisions

### Task 0.1: Create baseline docs and README

**Objective:** Make the repo self-describing before code begins.

**Files:**
- Create: `/home/bud/modebi/README.md`
- Create: `/home/bud/modebi/docs/architecture.md`
- Create: `/home/bud/modebi/docs/security.md`
- Create: `/home/bud/modebi/docs/test-plan.md`

**Steps:**
1. Summarize the MVP scope from `Modebi_Product_ Concept.md`.
2. Declare the hard boundary: iOS native shell, RDP transport, companion API are separate.
3. Add a `Non-goals` section matching the MVP exclusions above.
4. Add the first compatibility target:
   - Ubuntu 24.04 LTS first.
   - LAN/VPN only.
   - One test iPhone first.
   - One host profile.
5. Add a decision log entry: “RDP engine must be validated before companion shell polish.”

**Verification:**
```bash
cd /home/bud/modebi
find . -maxdepth 3 -type f | sort
```
Expected: README and docs exist with the MVP boundaries.

---

### Task 0.2: Choose initial build system for iOS

**Objective:** Decide whether to use a plain Xcode project, XcodeGen, or Tuist before creating app files.

**Recommendation:** Use **XcodeGen** if already installed on t640; otherwise start with a standard checked-in Xcode project to reduce setup risk. The MVP should not depend on build-system cleverness.

**2026-10-14 update:** XcodeGen/`project.yml` is what actually got built (see
`apps/ios/project.yml`), and remains the official path. A second, proven
build path now exists alongside it for when t640 is unavailable or
unstable: `apps/ios/ModebiLinuxApp/`, a plain SwiftPM package built via
`xtool` on Linux, with no Xcode project generation step at all. The two
aren't unified — `ModebiLinuxApp` vendors copies of the FreeRDP bridge/
headers rather than sharing XcodeGen's source list — see
`scripts/linux-cross/README.md`.

**Files:**
- Create one of:
  - `/home/bud/modebi/apps/ios/project.yml` for XcodeGen, or
  - `/home/bud/modebi/apps/ios/Modebi.xcodeproj`

**Steps:**
1. On t640, check:
   ```bash
   command -v xcodegen || true
   xcodebuild -version
   ```
2. If XcodeGen exists, use `project.yml`; if not, use Xcode directly.
3. Set bundle ID placeholder: `systems.paperweight.modebi` unless Bud chooses otherwise.
4. Set minimum iOS target after checking the test phone OS; default to iOS 17+ if unknown.

**Verification:**
```bash
cd /home/bud/modebi/apps/ios
xcodebuild -list
```
Expected: scheme `Modebi` is visible.

---

### Task 0.3: Create compatibility matrix

**Objective:** Prevent vague “RDP works on Ubuntu” claims.

**Files:**
- Create: `/home/bud/modebi/docs/host-compatibility-matrix.md`

**Initial rows:**
```markdown
| Ubuntu | Desktop | Display server | RDP server | Session type | Dynamic resize | Clipboard | Status | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 24.04 LTS | GNOME | Wayland | GNOME Remote Desktop | mirrored | TBD | TBD | untested | first target |
| 24.04 LTS | GNOME | X11 | xrdp | independent | TBD | TBD | untested | fallback target |
```

**Verification:**
Matrix exists and every future claim maps to a row.

---

## Phase 1 — RDP POC

### Task 1.1: Define the iOS RDP adapter protocol before picking a library

**Objective:** Keep UI code independent from the RDP implementation.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/RDP/RDPClient.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/RDP/RDPModels.swift`
- Create: `/home/bud/modebi/apps/ios/ModebiTests/RDPClientContractTests.swift`

**Implementation sketch:**
```swift
struct RDPConnectionProfile: Equatable, Sendable, Codable {
  var host: String
  var port: Int
  var username: String
  var displayName: String
  var preferredWidth: Int
  var preferredHeight: Int
}

enum RDPConnectionState: Equatable, Sendable {
  case disconnected
  case connecting
  case connected
  case reconnecting
  case failed(message: String)
}

protocol RDPClient: AnyObject {
  var state: RDPConnectionState { get }
  func connect(_ profile: RDPConnectionProfile, password: String) async throws
  func disconnect() async
  func sendKeyboardShortcut(_ shortcut: RDPKeyboardShortcut) async
  func resize(width: Int, height: Int) async
}
```

**Swift rules:**
- Use structs/enums for state.
- Keep UI state main-actor isolated.
- Do not make async code concurrent unless profiling proves a hang.

**Verification:**
```bash
cd /home/bud/modebi/apps/ios
xcodebuild test -scheme Modebi -destination 'platform=iOS Simulator,name=iPhone 16'
```
Expected: contract tests compile even with a fake RDP client.

---

### Task 1.2: Run RDP library spike

**Objective:** Pick the least risky path for iOS RDP rendering/input.

**Files:**
- Create: `/home/bud/modebi/docs/rdp-spike.md`
- Create: `/home/bud/modebi/apps/ios/Modebi/RDP/FakeRDPClient.swift`
- If viable library found, create adapter under `/home/bud/modebi/apps/ios/Modebi/RDP/<LibraryName>RDPClient.swift`

**Spike candidates:**
1. FreeRDP iOS build or vendored static library.
2. A maintained commercial/open-source iOS RDP SDK if license allows App Store distribution.
3. Temporary fallback for POC only: host-side web/noVNC-like streaming is **not** the final architecture, but may help compare UX if native RDP stalls.

**Decision criteria:**
- App Store compatible license.
- Builds on t640 Xcode toolchain.
- Supports keyboard/pointer/touch mapping.
- Supports resize/reconnect enough for MVP.
- Does not require public RDP exposure.

**Verification:**
- Document exact build command attempted.
- Document binary/package result.
- Record pass/fail and blocker in `docs/rdp-spike.md`.

**Exit gate:**
Do not build the full shell until at least one RDP path can render a remote Ubuntu desktop on device or has a clearly bounded workaround.

---

### Task 1.3: Build the minimal desktop screen

**Objective:** Show RDP content full-screen with explicit fallback controls.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Desktop/DesktopView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Desktop/DesktopToolbar.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Desktop/InputMode.swift`

**UX requirements:**
- Always show a way back to native Home.
- Toolbar collapses; content gets priority.
- Press feedback is immediate.
- No decorative animation for high-frequency controls.
- Orientation changes trigger negotiated resize if supported; otherwise letterbox with clear state.

**Verification:**
- Simulator: view can render fake RDP surface.
- Device/release: toolbar remains tappable, no layout break in portrait/landscape.

---

### Task 1.4: Add connection lifecycle handling

**Objective:** Survive background/foreground and temporary network interruptions.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Services/ConnectionCoordinator.swift`
- Modify: `/home/bud/modebi/apps/ios/Modebi/App/ModebiApp.swift`
- Test: `/home/bud/modebi/apps/ios/ModebiTests/ConnectionCoordinatorTests.swift`

**Behavior:**
- Foreground opens connection if user asked to connect.
- Background disconnects or suspends according to RDP capability.
- Transient failure enters `.reconnecting` with a visible status.
- User can force disconnect.

**Verification:**
Use a fake RDP client test that simulates connect → failure → reconnect → disconnect.

---

## Phase 2 — iOS app shell

### Task 2.1: Create app model and local storage

**Objective:** Save one host profile and keep secrets in Keychain.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Models/HostProfile.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Services/HostProfileStore.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Services/KeychainCredentialStore.swift`
- Test: `/home/bud/modebi/apps/ios/ModebiTests/HostProfileStoreTests.swift`

**Rules:**
- `HostProfile` stores non-secret connection data only.
- Password/token goes to Keychain.
- One host only for MVP; do not design multi-host UI yet.

**Verification:**
- Unit test profile encode/decode.
- Unit test missing credential path returns visible error.

---

### Task 2.2: Build onboarding and host setup

**Objective:** Let Bud enter one Ubuntu host and test connectivity.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Onboarding/OnboardingView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Hosts/HostSetupView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Hosts/ConnectionTestView.swift`

**UX:**
- Plain language: “Connect to your Ubuntu computer.”
- Explicit warning: do not expose raw RDP to the public internet; use LAN/VPN.
- Test button validates host/port before saving.

**Verification:**
- Invalid host shows inline error.
- Valid fake profile reaches Home.

---

### Task 2.3: Build native Home grid and desktop fallback

**Objective:** Give Modebi its mobile-first identity without overpromising app adaptation.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Home/HomeView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Home/AppGridView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Home/HomeDockView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Home/ModebiAppIcon.swift`

**Home actions for MVP:**
- Desktop
- Terminal
- Files
- Settings
- Host apps discovered by companion when paired

**Design constraints from Emil/Apple skills:**
- Use native-feeling spacing and typography.
- Buttons scale subtly on press.
- Tabs/app grid changes should be instant or near-instant; no slow sliding tab animation.
- Keep animation under 300ms and purposeful.
- Honor Reduce Motion.

**Verification:**
- Home works with no companion: Desktop, Settings visible; companion-only rows show “Pair Modebi Host to unlock.”
- Home works with fake companion: app grid populates.

---

### Task 2.4: Add keyboard and input toolbar

**Objective:** Make desktop RDP usable on phone.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Desktop/KeyboardToolbar.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Desktop/VirtualTrackpadView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/RDP/RDPKeyboardShortcut.swift`

**MVP controls:**
- Esc
- Tab
- Ctrl
- Alt
- Super
- Arrow cluster
- Right click
- Show keyboard
- Toggle direct touch / trackpad

**Verification:**
- Fake RDP client records shortcut events.
- On-device, controls remain 44pt+ tappable.

---

## Phase 3 — Ubuntu companion

### Task 3.1: Scaffold Rust workspace

**Objective:** Create a small, testable companion before adding Linux integration.

**Files:**
- Create: `/home/bud/modebi/host/Cargo.toml`
- Create: `/home/bud/modebi/host/modebid/Cargo.toml`
- Create: `/home/bud/modebi/host/modebid/src/main.rs`
- Create: `/home/bud/modebi/host/modebi-cli/Cargo.toml`
- Create: `/home/bud/modebi/host/modebi-cli/src/main.rs`

**Dependencies:**
- `tokio`
- `axum`
- `serde`
- `serde_json`
- `uuid`
- `tracing`
- `tracing-subscriber`
- `anyhow` or `thiserror`

**Verification:**
```bash
cd /home/bud/modebi/host
cargo test
cargo run -p modebid
```
Expected: server starts on localhost with health endpoint.

---

### Task 3.2: Define companion API contract

**Objective:** Freeze the MVP API between iOS and host.

**Files:**
- Create: `/home/bud/modebi/shared/api/modebi-openapi.yaml`
- Create: `/home/bud/modebi/docs/security.md` updates

**Endpoints:**
```text
GET  /v1/health
GET  /v1/capabilities
GET  /v1/apps
POST /v1/apps/{id}/launch
GET  /v1/files?path=...
POST /v1/files/read
POST /v1/files/write
POST /v1/terminal/sessions
GET  /v1/terminal/sessions/{id}/stream
POST /v1/session/disconnect
POST /v1/session/terminate
```

**Security:**
- Bind to LAN interface only after explicit config; default localhost for dev.
- Pairing creates a random token.
- Token stored in iOS Keychain.
- No shell execution endpoint except scoped terminal session after pairing.
- No unauthenticated file access.

**Verification:**
- API doc checked into repo.
- Server rejects missing token for every non-health endpoint.

---

### Task 3.3: Implement pairing

**Objective:** Allow iOS to trust a local host without passwords in plaintext.

**Files:**
- Create: `/home/bud/modebi/host/modebid/src/pairing.rs`
- Create: `/home/bud/modebi/host/modebid/src/auth.rs`
- Modify: `/home/bud/modebi/host/modebid/src/main.rs`
- Test: `/home/bud/modebi/host/modebid/tests/pairing.rs`

**MVP pairing flow:**
1. User runs `modebi pair` on Ubuntu.
2. CLI prints one-time pairing code and host URL.
3. iOS user enters code.
4. Server returns long random token.
5. Pairing code expires after 5 minutes or first use.

**Verification:**
- Expired code rejected.
- Code cannot be reused.
- Token required after pairing.

---

### Task 3.4: Implement app discovery

**Objective:** Read installed desktop apps in a way that supports the native Home grid.

**Files:**
- Create: `/home/bud/modebi/host/modebid/src/apps.rs`
- Test: `/home/bud/modebi/host/modebid/tests/apps.rs`

**Discovery sources:**
- `/usr/share/applications/*.desktop`
- `~/.local/share/applications/*.desktop`

**Fields returned:**
```json
{
  "id": "org.gnome.Nautilus.desktop",
  "name": "Files",
  "genericName": "File Manager",
  "icon": "org.gnome.Nautilus",
  "categories": ["System", "FileManager"],
  "launchable": true
}
```

**Rules:**
- Ignore `NoDisplay=true` unless explicitly useful later.
- Ignore terminal-only apps for MVP unless launch command is safe.
- Never run arbitrary unsanitized command strings from the API.

**Verification:**
- Unit tests with fixture `.desktop` files.
- Manual test on Ubuntu host returns recognizable apps.

---

### Task 3.5: Implement app launching

**Objective:** Launch a discovered app into the active desktop/session where possible.

**Files:**
- Create: `/home/bud/modebi/host/modebid/src/launch.rs`
- Test: `/home/bud/modebi/host/modebid/tests/launch.rs`

**Approach:**
- Prefer `gtk-launch <desktop-id>` or desktop-portal-compatible command where available.
- Log command and result with `tracing`.
- Return structured result: launched, failed, unsupported.

**Risk:**
Wayland/session boundaries may prevent launching into the RDP-visible session. The API must report this clearly; iOS must offer Desktop fallback.

**Verification:**
- Launch Nautilus or Terminal on the target Ubuntu configuration.
- Confirm it appears in RDP view.
- Record outcome in compatibility matrix.

---

### Task 3.6: Implement basic files API

**Objective:** Provide a native mobile file browser for simple host file operations.

**Files:**
- Create: `/home/bud/modebi/host/modebid/src/files.rs`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Files/FilesView.swift`
- Test: Rust tests plus iOS fake API tests

**MVP operations:**
- List directory.
- Read text file with size limit.
- Download/export later; for MVP, showing file names and reading text is enough.

**Security:**
- Start at user home.
- Prevent path traversal outside allowed roots unless user explicitly configures roots later.
- Do not expose hidden files by default; add toggle later.

**Verification:**
- Rust tests for traversal rejection.
- iOS fake data renders folder/file rows.

---

### Task 3.7: Implement basic terminal API

**Objective:** Provide a native terminal view backed by host shell for developer/homelab users.

**Files:**
- Create: `/home/bud/modebi/host/modebid/src/terminal.rs`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Terminal/TerminalView.swift`

**MVP scope:**
- One terminal session.
- WebSocket stream for output/input.
- Clear disconnect behavior.
- No terminal multiplexing UI yet.

**Security:**
- Terminal only after pairing.
- Show clear warning first time: this controls your host shell.

**Verification:**
- Run `pwd`, `ls`, `uname -a` from iOS terminal view.
- Background app and return; terminal should either reconnect or clearly show closed.

---

## Phase 4 — iOS companion integration

### Task 4.1: Add Modebi Bridge client

**Objective:** Connect SwiftUI shell to companion API with testable service boundaries.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Services/ModebiBridgeClient.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Services/ModebiBridgeModels.swift`
- Test: `/home/bud/modebi/apps/ios/ModebiTests/ModebiBridgeClientTests.swift`

**Rules:**
- Use typed request/response structs.
- Keep token in Keychain.
- Surface host errors as user-readable states.

**Verification:**
- Unit tests against a local mock URLProtocol.
- Manual call to `/v1/health` from device over LAN.

---

### Task 4.2: Pair iOS app with host

**Objective:** Let user enter pairing code and store token.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Hosts/PairHostView.swift`
- Modify: `/home/bud/modebi/apps/ios/Modebi/Features/Settings/SettingsView.swift`

**UX:**
- Explain pairing code comes from `modebi pair` on Ubuntu.
- Show expiration/retry state.
- After success, show companion capabilities.

**Verification:**
- Pairing succeeds against local dev host.
- Reused/expired code shows specific error.

---

### Task 4.3: Wire app discovery to Home grid

**Objective:** Host apps appear as launchable icons in native Home.

**Files:**
- Modify: `/home/bud/modebi/apps/ios/Modebi/Features/Home/HomeView.swift`
- Modify: `/home/bud/modebi/apps/ios/Modebi/Features/Home/AppGridView.swift`
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Home/HostAppLauncher.swift`

**Behavior:**
- Pull apps from bridge.
- Search by name.
- Tap launches through companion.
- After launch, switch to Desktop view.
- If launch unsupported/fails, show error and “Open Desktop” fallback.

**Verification:**
- Fake app list renders.
- Launch request transitions to Desktop on success.
- Failure does not trap user.

---

### Task 4.4: Add session controls

**Objective:** Make disconnect semantics explicit.

**Files:**
- Create: `/home/bud/modebi/apps/ios/Modebi/Features/Desktop/SessionControlsView.swift`
- Modify: `/home/bud/modebi/host/modebid/src/session.rs`

**Controls:**
- Disconnect phone, preserve host session where supported.
- Terminate remote/session where supported.
- Show “unsupported on this host” if capability missing.

**Verification:**
- Capability matrix drives enabled/disabled UI.
- User cannot accidentally terminate without confirmation.

---

## Phase 5 — Packaging and local install

### Task 5.1: Package Ubuntu companion as `.deb`

**Objective:** Make host install repeatable.

**Files:**
- Create: `/home/bud/modebi/host/packaging/debian/control`
- Create: `/home/bud/modebi/host/packaging/debian/postinst`
- Create: `/home/bud/modebi/host/packaging/debian/modebid.service`
- Create: `/home/bud/modebi/scripts/ubuntu/setup-test-host.sh`

**Behavior:**
- Installs `modebid` binary.
- Creates user-level or system service; choose the least-privilege model that can access user session/app launching.
- Does not open firewall without explicit user action.

**Verification:**
```bash
cargo build --release
# package command TBD by chosen deb tooling
sudo apt install ./modebi-host_*.deb
systemctl --user status modebid || systemctl status modebid
```
Expected: service runs and `/v1/health` responds.

---

### Task 5.2: Create t640 iOS build runbook

**Objective:** Make device builds repeatable with the Hackintosh constraints already learned.

**2026-10-14 update:** For builds that don't need Modebi's own App Store
signing team, prefer `scripts/linux-cross/assemble-modebi-app.sh` instead —
it runs entirely on Linux via `xtool`, sidestepping every t640
reachability/freeze risk documented below except one: `.xib` files still
need `ibtool --compile` on an actual Mac (any Mac, not necessarily t640;
near-instant, not a sustained build). See `scripts/linux-cross/README.md`
for the full recipe; this t640 runbook remains the path for builds that do
need Modebi's real team/provisioning rather than `xtool`'s own Apple ID
auth.

**Files:**
- Create: `/home/bud/modebi/scripts/t640/stage-ios-build-runbook.py`
- Create: `/home/bud/modebi/scripts/t640/sync-to-t640.sh`
- Create: `/home/bud/modebi/scripts/t640/install-launch-ios.sh`
- Create: `/home/bud/modebi/docs/ios-device-build.md`

**Important constraints from `/home/bud/t640-hackintosh`:**
- t640 LAN IP: `10.0.0.141`, user `bud-diaz`; Tailscale `pal` is often offline.
- Use `/home/bud/t640-hackintosh/scripts/ssh_run.py` to run remote commands; it reads the password from `hackintosh.txt`.
- Codesigning builds must run in Terminal.app on the Mac console / Screen Sharing session, not plain SSH, because signing keys live in GUI-unlocked Local Items keychain.
- SSH is fine for syncing files, static checks, dependency installs, and log polling.
- Always check t640 reachability first; it can reboot/drop network unexpectedly.
- If the iPhone is used for device install, it must be USB-connected and unlocked.
- Prefer direct binary `/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl`, not `xcrun devicectl`, if `xcrun` hangs.

**Runbook content should include:**
```bash
cd ~/modebi/apps/ios
export SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
set -o pipefail
xcodebuild \
  -scheme Modebi \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates \
  -derivedDataPath build \
  build 2>&1 | tee modebi-release-build.log
```

If using a workspace/project, include the correct `-workspace` or `-project` flag after scaffolding.

**Verification:**
- Runbook is staged on t640 desktop.
- User can double-click/paste it in Terminal.app.
- Log is pollable over SSH.

---

### Task 5.3: Add device install/launch script

**Objective:** Install the built app on iPhone after console build succeeds.

**2026-10-14 update:** For a `ModebiLinuxApp` build, install/launch is just
`xtool install path/to/ModebiLinuxApp.app` — `xtool` handles signing,
provisioning, and installation itself over USB from Linux, no `devicectl`
or t640 console needed. `xtool launch <bundle-id>` reliably hangs on a
debugserver-attach step; tap the icon on the device instead. The
`devicectl` script below is still what the t640/XcodeGen path uses.

**Files:**
- Create: `/home/bud/modebi/scripts/t640/install-launch-ios.sh`

**Script sketch:**
```bash
#!/bin/bash
set -euo pipefail
DEVICE="D06B2531-DB9A-56C5-9264-B81F4935BFE5"
APP="$HOME/modebi/apps/ios/build/Build/Products/Release-iphoneos/Modebi.app"
DEVICETL="/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl"

"$DEVICETL" device install app --device "$DEVICE" "$APP"
"$DEVICETL" device process launch --device "$DEVICE" systems.paperweight.modebi
```

**Verification:**
- App installs.
- App launches.
- If DDI/device errors occur, confirm USB cable and unlocked phone first.

---

## Phase 6 — End-to-end MVP validation

### Task 6.1: Build Ubuntu test host checklist

**Objective:** Make host setup and RDP assumptions explicit.

**Files:**
- Create: `/home/bud/modebi/scripts/ubuntu/verify-rdp.sh`
- Update: `/home/bud/modebi/docs/host-compatibility-matrix.md`

**Checks:**
- Ubuntu version.
- GNOME/Wayland/X11.
- RDP server installed/enabled.
- Host reachable from iPhone LAN/VPN.
- Companion service reachable.
- App launch into visible RDP session.

**Verification:**
Script prints a short pass/fail report and matrix row can be filled.

---

### Task 6.2: Run full user journey test

**Objective:** Prove the product promise, not just individual components.

**Test script:**
1. Install `modebid` on Ubuntu test host.
2. Enable/configure RDP for LAN/VPN access.
3. Install Modebi on iPhone through t640.
4. Open Modebi.
5. Add one host.
6. Connect to desktop RDP.
7. Rotate portrait/landscape.
8. Use keyboard toolbar.
9. Background app for 30 seconds; foreground and reconnect.
10. Pair companion.
11. Discover apps.
12. Launch Files/Terminal/browser app from native Home.
13. Confirm launched app appears in Desktop fallback.
14. Use native terminal to run `pwd` and `uname -a`.
15. Browse home directory in native Files view.
16. Disconnect and reconnect.

**Success criteria:**
- Time from app open to usable desktop: record target and actual.
- No crash during rotate/background/reconnect.
- App launch requires fewer taps than generic RDP baseline.
- User can always get to Desktop fallback.
- No raw RDP/public-internet recommendation appears anywhere.

---

### Task 6.3: Dogfood against a generic RDP client baseline

**Objective:** Decide whether Modebi is meaningfully better.

**Files:**
- Create: `/home/bud/modebi/docs/mvp-dogfood-results.md`

**Compare:**
- Generic RDP client: connect, launch app, type command, find file.
- Modebi: same tasks via native shell + fallback.

**Metrics:**
- Tap count.
- Time to action.
- Readability in portrait.
- Error/reconnect clarity.
- Subjective friction notes.

**Decision gate:**
If Modebi is not obviously easier for at least app launch + terminal/files workflows, do not expand scope. Fix those flows before adding adaptations or relay.

---

## Suggested execution order

1. Phase 0 docs/repo decisions.
2. Phase 1 RDP adapter + RDP spike.
3. Stop/go review: can iOS render/control Ubuntu RDP acceptably?
4. Phase 2 iOS shell with fake services.
5. Phase 3 Rust companion with API tests.
6. Phase 4 integration.
7. Phase 5 t640 build/install automation.
8. Phase 6 end-to-end dogfood.

## Risks and mitigations

| Risk | Mitigation |
| --- | --- |
| iOS RDP library is immature or hard to package | Spike first; keep RDP behind `RDPClient`; document fallback options before shell work. |
| GNOME/Wayland launch/session behavior varies | Build compatibility matrix; report unsupported states instead of pretending. |
| Companion security becomes too broad | Token auth, least privilege, explicit pairing, no unauthenticated file/shell access. |
| Scope creeps into “mobile Linux OS” | Preserve Desktop fallback; only build Files/Terminal as native MVP views. |
| t640 codesigning blocks automation | Use console Terminal runbook; SSH only for staging/log polling/install after build. |
| UI polish slows core validation | Apply native Apple/Emil principles, but only to MVP flows; no decorative motion. |

## Open questions Bud should answer before App Store work

1. Final product name and bundle ID.
2. Minimum iOS version/test devices.
3. First official Ubuntu target: 22.04 LTS or 24.04 LTS.
4. Preferred first RDP server configuration: GNOME Remote Desktop or xrdp.
5. Whether terminal should use companion PTY or SSH first if companion PTY takes too long.
6. Whether this stays local/VPN-only for v0.1 or needs TestFlight users outside LAN.

## Done definition for MVP

Modebi MVP is complete when a real iPhone, connected over LAN/VPN to one Ubuntu host, can:

- save one host profile securely;
- connect to a visible Ubuntu desktop through RDP;
- survive rotate/background/reconnect tests;
- pair with `modebid`;
- show discovered host apps in native Home;
- launch at least one GUI app and show it in Desktop fallback;
- run a command in native Terminal;
- browse the host home directory in native Files;
- disconnect/terminate with clear semantics;
- pass the dogfood comparison against a generic RDP client with documented improvement.
