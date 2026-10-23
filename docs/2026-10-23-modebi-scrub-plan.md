# Plan: remove "modebi" from the codebase (keep only the repo/root folder name)

Status: **superseded** by `docs/2026-10-23-gnomad-finish-plan.md`, which has Bud's decisions baked in (`gnomadd`; new bundle ID `systems.paperweight.gnomad`; clean break + one-time migration; history left as written). Kept as history.

## Goal

"modebi" was a working title; the product is **GNOMAD**. After this work, `git grep -i modebi` should only find:
- the GitHub repo name and URLs (`github.com/bud-diaz/modebi`) and local checkout paths (`~/modebi`), and
- an explicit compatibility allowlist, if Bud keeps any (see decision 3).

Already done (2026-10-23, Windows only): `gnomad.exe` CLI, Windows help text, and the phone-visible expired-code message (see `HANDOFF-windows.md`).

## What's there today

Tracked files only, excluding `target/` and other build output:
- **Volume:** 205 files mention "modebi"; about 380 tracked paths contain it. Most are about 300 vendored FreeRDP headers that live under `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/include/`, where only the folder name matters.
- **iOS app (`apps/ios`):** about 2,100 occurrences. These are module, target and folder names (`Modebi`, `ModebiCore`, `ModebiUI`, `ModebiLinuxApp`, `ModebiRDPBridge`, `ModebiTests`, `Modebi.xcodeproj`), Swift and Objective-C types (`ModebiInputMode`, `ModebiAppState`, `FakeModebiBridgeClient`, …), and Objective-C ivars, methods and constants (`_modebiUtilityPad`, `modebiApplyCursorVisibilityPolicy`, `kModebiNodeDiameter`, …).
- **Host (`host/`):** the crates `modebid` and `modebi-cli`, the `modebi` binary, and the Debian packaging (`modebi-host`, `modebid.service`, `/etc/modebi`, `/usr/share/modebi`, `dconf-modebi.ini`).
- **Scripts and CI:** `scripts/` (test names, `assemble-modebi-app.sh`, `create-modebi-phone-account.sh`, and `validate_structure.py`, which *requires* modebi strings), `install.sh`, and `.github/workflows/release-app-store.yml` (`-project Modebi.xcodeproj -scheme Modebi`, `Modebi.app`).
- **Docs:** about 1,000 occurrences, mostly history: `HANDOFF.md` (476), `.hermes/plans` (183), dated `docs/20*` plans, the compatibility-matrix history, and `Modebi_Product_ Concept.md`.

### Identifiers that are contracts or persisted state

These need a migration, not just find-and-replace:

| Identifier | Where it lives | Risk if simply renamed |
| --- | --- | --- |
| Bundle ID `systems.paperweight.modebi` (+ `.tests`) | `project.yml`, `Base.xcconfig`, App Store workflow | A different bundle ID is a **different app**: no upgrade in place, separate App Store Connect record, separate Keychain access group |
| Keychain services `systems.paperweight.modebi.rdp`, `.companion` | `KeychainCredentialStore`, `CompanionTokenStore` | Saved RDP passwords and companion tokens vanish |
| UserDefaults keys `systems.paperweight.modebi.hostProfiles.v2`, `modebi.inputMode`, `modebi.selectedThemeID` | `HostProfileStore`, `ModebiAppState`, `GnomadThemeStore` | Saved hosts, input mode and theme reset |
| Other bundle-prefixed IDs (`.freerdp-launcher` and similar) | RDP bridge `.m` files | Check each: log subsystem vs. persisted |
| Debian package `modebi-host`, release assets `modebi-host_amd64.deb` / `.sha256` | packaging, `install.sh`, README, paper-packs release | Upgrades see a new package; `install.sh` URLs break |
| systemd user unit `modebid.service` (globally enabled; potna has a per-user `override.conf`) | packaging `postinst`/`postrm` | Old unit keeps running beside the new one, or neither starts |
| Linux state `~/.local/state/modebi/` (`token.json`), socket `$XDG_RUNTIME_DIR/modebi/modebid.sock` | `modebid/src/main.rs`, CLI, `display.rs`, `geometry.rs`, `dock_placement.rs` | Paired phones lose their token; the CLI can't find the daemon |
| `/etc/modebi/modebid.env`, `/usr/share/modebi/*`, `/etc/dconf/db/local.d/01-modebi` | packaging | Config is orphaned; dconf default duplicated |
| Env vars `MODEBID_BIND`, `_PUBLIC_URL`, `_TOKEN_PATH`, `_CONTROL_SOCKET`, `_TOKEN`, `_URL`, `_PHONE_GEOMETRY`, `MODEBI_*` (scripts and build) | daemon, scripts, `modebid.env`, potna's `override.conf` | Silent fallback to defaults (for example, binds to 127.0.0.1 again) |
| HTTP `/v1/health` `"service":"modebid"`, `shared/api/modebi-openapi.yaml` | `lib.rs`, OpenAPI | The iOS app doesn't read `service` (checked), so this is low risk |
| Linux account `modebi-phone` on potna | `create-modebi-phone-account.sh`, docs | Live account with a GNOME session; renaming needs `usermod` plus a home move |
| Compile flag `MODEBI_LINUX_BRIDGE`, header guards | iOS bridge | None, mechanical |

## Decisions for Bud

1. **New internal names.** Proposed:
   - daemon `gnomadd` (or `gnomad-host`)
   - package `gnomad-host`
   - unit `gnomad.service`
   - crates `gnomad-daemon` / `gnomad-cli`
   - Swift modules `GnomadCore`, `GnomadUI`, `GnomadLinuxApp`, `GnomadRDPBridge`
   - Xcode project/scheme `Gnomad`
   - env prefix `GNOMAD_`
   - paths `~/.local/state/gnomad`, `/etc/gnomad`
   - account `gnomad-phone`
2. **Bundle ID.** It's never shown to users.
   - (a) **Keep `systems.paperweight.modebi`** (recommended unless no App Store Connect record exists yet). Everything else can still be renamed.
   - (b) Change to e.g. `systems.paperweight.gnomad`. Only sensible *before* the first App Store submission. Existing installs on Bud's phones become a separate app, and saved hosts and passwords have to be re-entered once, because Keychain items can't move across bundle IDs.
3. **Compatibility window.** Nothing is public yet: the app isn't on the App Store, and the only installs are potna and Bud's phones.
   - (a) **Clean break + one-time migration** (recommended): rename everything, ship a small migration in the app and the .deb that moves old state once, and keep no `modebi` aliases afterward.
   - (b) Keep aliases (`modebi` CLI, `MODEBID_*` fallbacks, old socket path) for one release, then delete.
4. **Historical docs** (`HANDOFF.md`, `.hermes/plans`, dated `docs/20*` plans, compat-matrix history entries).
   - (a) **Rewrite mechanically** to GNOMAD names, with a note at the top saying "names updated 2026-xx-xx; originally written as modebi". Meets "thoroughly scrub", but the records no longer match old commits and logs.
   - (b) Leave history as written, and allowlist those files in the check.

## Phases

Each phase is its own commit (or PR), builds on the previous one, and ends green. "Windows" means this PC; "potna" means the Ubuntu box, which is needed for anything iOS or `.deb`.

### Phase 1: user-facing text (safe; no state or contracts)
- Linux CLI flip: build only `gnomad` (drop the `modebi` `[[bin]]`). On Linux, `/usr/bin/modebi` becomes a tiny wrapper that runs `gnomad`, only if decision 3b; otherwise remove it.
- Help text, `postinst`/`postrm` messages, `verify-rdp.sh` and `install.sh` output, README, `docs/security.md`, `docs/test-plan.md`, `docs/app-store-listing.md`, the OpenAPI description text, and `THIRD-PARTY-NOTICES.md`.
- Update `scripts/tests/test_gnomad_host_cli.py` and `scripts/validate_structure.py` (they currently *require* `modebi pair`).
- Verify: `cargo test --workspace` (Windows + potna), `pytest scripts/tests` and `validate_structure.py` (potna), `setup-test-host.sh --stage-only` + `dpkg-deb --contents`.

### Phase 2: host internals (Rust, packaging, scripts)
- Rename the crates and folders `host/modebid` → `host/gnomadd` and `host/modebi-cli` → `host/gnomad-cli`, the binary `modebid` → `gnomadd`, and the env vars `MODEBID_*` → `GNOMAD_*`.
- Rename the Linux state, runtime and config paths.
  - Add a startup migration in the daemon: if the new state dir is missing and the old one exists, move `token.json` and the display/geometry restore files across.
- Packaging:
  - rename the package to `gnomad-host` with `Replaces/Conflicts/Provides: modebi-host`
  - rename the unit `gnomad.service`
  - in `postinst`: `systemctl --global disable modebid.service`, enable `gnomad.service`, migrate `/etc/modebi/modebid.env` and any per-user `modebid.service.d/override.conf` (warn when they can't be migrated automatically), and swap the dconf `01-modebi` file for `01-gnomad`
- Rename `/v1/health` `service` → `gnomad` and `modebi-openapi.yaml` → `gnomad-openapi.yaml`.
- Rename the scripts (`assemble-modebi-app.sh`, `create-modebi-phone-account.sh`, `test_rdp_control_bridge.py` internals, and so on) and the `MODEBI_*` build/script env vars.
- `install.sh` and the paper-packs release: publish `gnomad-host_amd64.deb` + `.sha256`. Keep the old asset names for one release if 3b.
- Windows: `modebid.exe` → `gnomadd.exe`; the pipe name is already `gnomad-<user>`.
- Verify:
  - Windows: `cargo test --workspace`.
  - potna: `cargo test`, `pytest`, `validate_structure.py`, a real `apt-get install` **upgrade over the installed modebi-host**, then confirm the old phone token still authenticates, `gnomad pair` works, `modebid.service` is gone and `gnomad.service` is active, and the LAN bind survived.

### Phase 3: iOS internals (on potna; Linux-cross build + xtool install)
- Rename folders, targets and modules: `apps/ios/Modebi` → `Gnomad`, `ModebiCore` → `GnomadCore`, `ModebiUI` → `GnomadUI`, `ModebiLinuxApp` → `GnomadLinuxApp`, `ModebiRDPBridge` → `GnomadRDPBridge`, `ModebiTests` → `GnomadTests`, `Modebi.xcodeproj`/scheme → `Gnomad`.
  - Update `project.yml`, `Package.swift`, `Makefile`, the xtool config, and `release-app-store.yml`.
- Mechanical identifier rename in Swift/ObjC (`Modebi*` → `Gnomad*`, `_modebi*` → `_gnomad*`, `kModebi*` → `kGnomad*`, `MODEBI_LINUX_BRIDGE` → `GNOMAD_LINUX_BRIDGE`, header guards).
  - Watch out: `ModebiGnomadColor`-style names would come out as `GnomadGnomadColor`; rename those by hand.
- Persisted state, per decision 2:
  - (a) Keep the bundle ID. Add a one-time launch migration: copy the UserDefaults keys to `gnomad.*` / `systems.paperweight.gnomad.hostProfiles.v2`, and copy Keychain items from the `…modebi.rdp`/`.companion` services to `…gnomad.*`, deleting the old ones only after a successful write. Unit-test it with the existing `KeychainAccessing` fakes.
  - (b) Change the bundle ID: no migration is possible, so document a one-time re-add of hosts.
- Verify on potna: unit tests, the Linux-cross build, `xtool install` on Bud's iPhone **over the existing install**, then confirm saved hosts, RDP passwords, the companion pairing, the input mode and the theme all survive. Also confirm the App Store workflow still archives (CI dry run).

### Phase 4: docs and history
- Rename living docs (`docs/architecture.md`, `README.md`, `HANDOFF-windows.md`, the compat-matrix *table*, `Modebi_Product_ Concept.md` → `GNOMAD_Product_Concept.md`).
- Then handle history per decision 4.

### Phase 5: lock it in
- Add `scripts/tests/test_no_modebi.py`: it runs `git grep -i modebi` and fails on any hit outside an explicit allowlist (repo URL, decision 3b aliases, decision 4b files). Run it from `validate_structure.py` and CI.

## Order, effort, and where it runs

| Phase | Effort (rough) | Runs on |
| --- | --- | --- |
| 1 user-facing text | small (hours) | Windows + potna |
| 2 host internals | medium (about a day, mostly packaging/migration testing) | Windows (Rust) + potna (deb upgrade) |
| 3 iOS internals | large (1–2 days; big mechanical diff + migration + device test) | potna + Bud's iPhone |
| 4 docs | small (a) / trivial (b) | anywhere |
| 5 guard | small | anywhere |

Do Phase 2 before Step 2F (`desktop_server`) and the Windows installer (Step 4) land, so the Windows product never ships `modebid.exe`. Phase 3 can wait until after the Windows iPhone work (Step 3), but doing it first avoids renaming the new Step 3 code twice.

## Risks
- **Renamed directories** break open branches and worktrees (for example `codex/windows-step2-cde`). Merge or close them first; do each phase's renames as `git mv` in their own commit, so history and `git log --follow` still work.
- **potna's live services** (`modebid.service` override, `modebi-phone` account and GNOME session): migrate during a window Bud picks; the account rename is optional even under a full scrub (decision 1).
- **App Store:** if a record already exists under the current bundle ID, decision 2b creates a new app and abandons the old record.
- **Vendored FreeRDP / IronRDP** code is untouched except for folder names.
