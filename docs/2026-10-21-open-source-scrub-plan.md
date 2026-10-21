# Open-source scrub plan (only if modebi goes public)

> **Not needed for the current distribution** (App Store app + `.deb` from the project site): end users never build from source, and the App Store build *must* keep the real team ID and bundle ID. Run this only if the repo is opened up. The user-facing fixes live in `docs/2026-10-21-real-user-fixes-plan.md`.
> Item 4 (scope override) is already covered there; skip it here if that plan has landed.

## Context
The repo has your Apple team ID, bundle ID, `/home/bud/...` paths, a LAN IP + username in a sync script, and a build that depends on a sibling `~/freerdp-ios-spike` directory. Anyone else cloning it can't build or run the scripts. The "IP not in scope" block you remember is the iOS app's local/VPN-only host check (`FreeRDPBookmarkDraft.isLocalNetworkOnly`): it's a safety feature, not tied to you, but there's no way for another user to override it.

Decisions (from you): code + README only (leave HANDOFF.md, `.hermes/`, historical `docs/` alone); keep the scope check but add a user override; signing via gitignored local override; leave the Debian maintainer email / GitHub URL as is.

## Changes

1. **Signing / bundle ID**
   - `apps/ios/project.yml`, `apps/ios/Config/Base.xcconfig`, `apps/ios/Modebi/ExportOptions.plist`: replace `6PA43G2WVX` with empty/placeholder team and `systems.paperweight.modebi` with `com.example.modebi` (plus `.tests`).
   - `Base.xcconfig`: add `#include? "Local.xcconfig"` at the end so a local file overrides.
   - Add `apps/ios/Config/Local.xcconfig.example` (team ID + bundle ID with comments); add `apps/ios/Config/Local.xcconfig` to `.gitignore`.
   - Check `project.yml` uses the xcconfig values rather than its own literals (route `DEVELOPMENT_TEAM`/bundle ID through xcconfig), and that the release workflow still gets team/bundle from secrets/inputs.

2. **Scripts / README paths**
   - `scripts/t640/sync-to-t640.sh`: take `SRC` (default: repo root via `dirname`) and `DEST` from env (`MODEBI_SYNC_DEST`, required, with a usage message).
   - `scripts/t640/stage-rdp-spike-runbook.py:6`, `install-launch-ios.sh:4`, `stage-freerdp-ios-spike-runbook.py`: derive repo root from the script location / `$MODEBI_*` env vars instead of `/home/bud` and `$HOME/modebi-task02`.
   - `README.md:81`: replace `cd /home/bud/modebi` with `cd <repo-root>`; reword the "t640 Hackintosh" line as generic "a Mac".

3. **FreeRDP build layout**
   - `apps/ios/project.yml` (~25 `../../../freerdp-ios-spike/...` paths): introduce a `FREERDP_ROOT` build setting (default same relative path) and reference it, documented in `docs/ios-device-build.md`/README as "set `FREERDP_ROOT` in `Local.xcconfig`". Don't try to vendor FreeRDP.
   - Linux-cross: already env-overridable (`MODEBI_FREERDP_LINUX_ROOT`); just document, and make `ios-linux-cross.cmake` honor env overrides for the swiftly/clang paths.

4. **Scope override (user-facing)**
   - Add `allowNonLocalHost: Bool` (default false, Codable-decoding with default so saved profiles keep working) to `HostProfile`/`RDPConnectionProfile` alongside `isTrustedViaPairing`.
   - `FreeRDPAdapter.swift:108`: allow when `isLocalNetworkOnly || isTrustedViaPairing || allowNonLocalHost || certificatePolicy != .prompt`.
   - `ModebiAppState.swift:173` + host edit UI: add an explicit "Allow this host outside LAN/VPN" toggle with a warning that raw RDP shouldn't be exposed publicly.
   - Update error text in `FreeRDPAdapterError` to mention the toggle; add cases to `HostScopeTests` (default blocked, override allowed, old profile JSON decodes).

5. **Test fixtures (neutral samples)**
   - `apps/ios/ModebiCore/Tests/...` and `FakeModebiBridgeClient.swift`: replace `/home/bud`, `potna.local`, `potna.tail88a859.ts.net`, `100.114.196.114`, `bud` with `user`, `example.local`, `example.ts.net`, etc.

6. **Repo hygiene**
   - `.gitignore`: add `.vscode/`, `.idea/`, `.claude/settings.local.json`, `Local.xcconfig`.
   - Add `.env.example` documenting `MODEBID_BIND`, `MODEBID_URL`, `MODEBI_SYNC_DEST`, `MODEBI_FREERDP_LINUX_ROOT`, `FREERDP_ROOT`.
   - Not adding a LICENSE (your call, not mine).

Out of scope: HANDOFF.md, `.hermes/`, `docs/*` evidence logs (still contain your IPs/hostnames/device UDID, e.g. `docs/certificate-bridge-limitations.md`), Debian maintainer email, git history.

## Verification
- `rg -n "6PA43G2WVX|systems\.paperweight|/home/bud|bud-diaz@|10\.0\.0\.141|192\.168\.77|100\.114\.196" --glob '!HANDOFF.md' --glob '!.hermes/**' --glob '!docs/**'` returns only intended hits (README/`control`/Cargo repo URL).
- `swift test` in `apps/ios/ModebiCore` (Linux) incl. new `HostScopeTests`.
- `cargo test` in `host/`; `python3 scripts/validate_structure.py`; `bash -n` on edited shell scripts.
- Can't build iOS here (no Xcode); note the xcconfig/`FREERDP_ROOT` change is unverified on a Mac.
- Commit and push to `claude/remove-machine-specific-deps-jsiv4o` (no PR).
