# GNOMAD: finish plan (Windows Steps 3–4 + "modebi" scrub)

Status: **ready to start once Windows Step 2 part F (`desktop_server`) is committed.** Written 2026-10-23. Replaces `docs/2026-10-23-modebi-scrub-plan.md` and Steps 3–4 of `HANDOFF-windows.md` / Phases 2–4 of `docs/2026-10-23-gnomad-windows-host-plan.md`.

## Why this order
The scrub goes first so that the Windows installer never ships modebi names into users' machines (binary, task, firewall rule) and the iPhone Windows work is written once, against `Gnomad*` modules. Step 2F stays on the old names because it's in progress locally; `git mv` carries the new `desktop_server/` folder along for free.

## Decisions (made by Bud, 2026-10-23)

| # | Decision | Effect |
| --- | --- | --- |
| 1 | Internal names (table below); daemon is **`gnomadd`** | — |
| 2 | **New bundle ID `systems.paperweight.gnomad`** (option b) | The app is a new app. No Keychain/UserDefaults migration is possible or written; Bud re-adds hosts once |
| 3 | **Clean break + one-time migration** (option a) | No `modebi` CLI, no `MODEBID_*` fallbacks, no old socket path, no old asset names. Host-side state is migrated once |
| 4 | **Leave history as written** (option b) | Historical docs stay untouched and are allowlisted in the guard |

### Name map

| Thing | Old | New |
| --- | --- | --- |
| Daemon crate, folder, binary | `host/modebid`, `modebid`(`.exe`) | `host/gnomadd`, `gnomadd`(`.exe`) |
| CLI crate, folder, binary | `host/modebi-cli`, `modebi` (+ `gnomad` wrapper) | `host/gnomad-cli`, `gnomad` only |
| Debian package / release assets | `modebi-host`, `modebi-host_amd64.deb(.sha256)` | `gnomad-host`, `gnomad-host_amd64.deb(.sha256)` |
| systemd user unit | `modebid.service` | `gnomad.service` |
| Env vars | `MODEBID_*`, `MODEBI_*` | `GNOMAD_*` |
| Linux state / runtime / config | `~/.local/state/modebi`, `$XDG_RUNTIME_DIR/modebi`, `/etc/modebi`, `/usr/share/modebi`, dconf `01-modebi` | `…/gnomad`, `01-gnomad` |
| `/v1/health` `service`; OpenAPI file | `modebid`; `modebi-openapi.yaml` | `gnomadd`; `gnomad-openapi.yaml` |
| iOS folders/modules/targets | `Modebi`, `ModebiCore`, `ModebiUI`, `ModebiLinuxApp`, `ModebiRDPBridge`, `ModebiTests` | `Gnomad`, `GnomadCore`, `GnomadUI`, `GnomadLinuxApp`, `GnomadRDPBridge`, `GnomadTests` |
| Xcode project + scheme | `Modebi.xcodeproj` / `Modebi` | `Gnomad.xcodeproj` / `Gnomad` |
| Bundle ID (+ tests) | `systems.paperweight.modebi(.tests)` | `systems.paperweight.gnomad(.tests)` |
| Keychain services, UserDefaults keys | `systems.paperweight.modebi.{rdp,companion,hostProfiles.v2}`, `modebi.inputMode`, `modebi.selectedThemeID` | `systems.paperweight.gnomad.*`, `gnomad.*` |
| Compile flag / ObjC prefixes | `MODEBI_LINUX_BRIDGE`, `_modebi*`, `kModebi*` | `GNOMAD_LINUX_BRIDGE`, `_gnomad*`, `kGnomad*` |
| Linux phone account (potna) | `modebi-phone` | `gnomad-phone` |
| Windows state dir, control pipe | `%LOCALAPPDATA%\GNOMAD`, `\\.\pipe\gnomad-<user>` | unchanged (already GNOMAD) |

### Still open (defaults assumed)
- **Windows firewall rule:** the installer adds one rule, TCP 8765 + 3390, Private profile, LocalSubnet, and removes it on uninstall (assumed).
- **Code signing:** ship the beta unsigned with documented SmartScreen steps (assumed).
- **App Store Connect:** confirm before Phase C that no record exists under `systems.paperweight.modebi`, or accept abandoning it.

## Before starting
- Commit and push Step 2F. Merge or close every other open branch and worktree (for example `codex/windows-step2-cde`), because the directory renames will conflict with them.
- Run the Linux baseline on potna: `cargo test --workspace`, `pytest scripts/tests`, `python3 scripts/validate_structure.py`. Linux hasn't been re-run since Step 2 A–E. Fix any failures before renaming, so rename breakage isn't confused with existing breakage.
- Do every directory rename as `git mv` in its own commit (no content edits), so `git log --follow` works.

## Phase A: user-facing text (hours; Windows + potna)
- CLI: the `gnomad-cli` crate builds one binary, `gnomad`, from `src/main.rs`. Delete `src/bin/gnomad.rs` (the `include!` shim) and the `modebi` `[[bin]]`. On Linux, `/usr/bin/gnomad` becomes the real binary, and the wrapper and `/usr/bin/modebi` are gone.
- Change wording in help text, `postinst`/`postrm` messages, `verify-rdp.sh`, `install.sh` output, `README.md`, `docs/security.md`, `docs/test-plan.md`, `docs/app-store-listing.md`, OpenAPI description text and `THIRD-PARTY-NOTICES.md`.
- `scripts/tests/test_gnomad_host_cli.py` and `scripts/validate_structure.py` currently *require* `modebi pair`; change them to `gnomad pair`.
- Verify: `cargo test --workspace` (Windows + potna); on potna, `pytest scripts/tests`, `validate_structure.py`, `setup-test-host.sh --stage-only`, and `dpkg-deb --contents` showing `gnomad` and no `modebi`.

## Phase B: host internals (about a day; Windows + potna)
- `git mv host/modebid host/gnomadd` and `git mv host/modebi-cli host/gnomad-cli`, then update the workspace `members`, package names and binary names. `modebid.exe` becomes `gnomadd.exe`.
- Env vars: `MODEBID_*`/`MODEBI_*` become `GNOMAD_*` in the daemon, CLI, scripts and build. No fallback. At startup, if any `MODEBID_*` variable is set, the daemon logs a warning naming its `GNOMAD_*` replacement. This is not an alias; it prevents a silent fall back to binding 127.0.0.1.
- Paths: `~/.local/state/gnomad`, `$XDG_RUNTIME_DIR/gnomad/gnomadd.sock`, `/etc/gnomad`, `/usr/share/gnomad`.
  - **One-time state migration** in `gnomadd` startup (Linux only): if `~/.local/state/gnomad` is missing and `~/.local/state/modebi` exists, rename it (fall back to copy + remove across filesystems), then log it. This covers `token.json` and the display/geometry restore files read by `display.rs`, `geometry.rs` and `dock_placement.rs`. The runtime socket is ephemeral and needs no migration.
  - Add a unit test with a temp `XDG_STATE_HOME`: old dir only → moved; both exist → new dir untouched and old dir left in place with a warning.
- Windows: no state migration. The state dir and pipe already use GNOMAD names. Update the spike's run scripts (`run-spike.ps1`) for the new binary and env names.
- Debian packaging:
  - package `gnomad-host` with `Replaces: modebi-host`, `Conflicts: modebi-host`, `Provides: modebi-host`
  - unit `gnomad.service`
  - `postinst`:
    - `systemctl --global disable modebid.service`, then enable `gnomad.service`
    - move `/etc/modebi/modebid.env` to `/etc/gnomad/gnomad.env`, rewriting `MODEBID_` to `GNOMAD_`
    - for each user with `~/.config/systemd/user/modebid.service.d/override.conf`, move it to `gnomad.service.d/` and apply the same rewrite; warn on anything it can't parse
    - replace dconf `01-modebi` with `01-gnomad` and run `dconf update`
  - `postrm`: clean up only the `gnomad` paths.
- API: `/v1/health` reports `"service":"gnomadd"`. Run `git mv shared/api/modebi-openapi.yaml shared/api/gnomad-openapi.yaml` and update the references. The iOS app doesn't read `service`.
- Scripts: `assemble-modebi-app.sh` becomes `assemble-gnomad-app.sh`, and `create-modebi-phone-account.sh` becomes `create-gnomad-phone-account.sh`. Also rename internals in `test_rdp_control_bridge.py` and the other tests.
- Release: `install.sh` downloads `gnomad-host_amd64.deb(.sha256)`. Publish those assets to the paper-packs `gnomad` release and delete the old ones (no overlap, per decision 3a).
- potna: rename the `modebi-phone` account to `gnomad-phone` (`usermod -l`, `-d -m`, group rename) during a window Bud picks, with its GNOME session logged out.
- Verify:
  - Windows: `cargo test --workspace`.
  - potna: `cargo test`, `pytest`, `validate_structure.py`, and a real `apt-get install ./gnomad-host_amd64.deb` **over the installed `modebi-host`**. Then confirm:
    - `modebi-host` is removed
    - `modebid.service` is gone and `gnomad.service` is active
    - the LAN bind from the migrated `override.conf` survived
    - the old phone token still authenticates (state migrated)
    - `gnomad pair` works
  - `git grep -i modebi -- host scripts install.sh shared` shows only the migration code.

## Phase C: iOS internals + new bundle ID (1–2 days; potna + Bud's iPhone)
- Precondition: register the App ID `systems.paperweight.gnomad` (+ `.tests`) in the Apple Developer account, and confirm the App Store Connect question above.
- Run `git mv` for the folders: `apps/ios/Modebi` → `Gnomad`, `ModebiCore` → `GnomadCore`, `ModebiUI` → `GnomadUI`, `ModebiLinuxApp` → `GnomadLinuxApp`, `ModebiRDPBridge` → `GnomadRDPBridge`, `ModebiTests` → `GnomadTests`. Rename the vendored FreeRDP headers' folder only, not their contents.
- Update `project.yml`, `Package.swift`, the `Makefile`, `Config/Base.xcconfig`, `GnomadLinuxApp/xtool.yml` and `.github/workflows/release-app-store.yml` (`-project Gnomad.xcodeproj -scheme Gnomad`, `Gnomad.app`).
- Rename identifiers mechanically in Swift/ObjC: `Modebi*` → `Gnomad*`, `_modebi*` → `_gnomad*`, `kModebi*` → `kGnomad*`, `MODEBI_LINUX_BRIDGE` → `GNOMAD_LINUX_BRIDGE`, plus header guards. Fix doubled names (`GnomadGnomad*`) by hand, and check the results with `git grep -n GnomadGnomad`.
- Bundle ID: switch everywhere to `systems.paperweight.gnomad` (+ `.tests`). Rename the Keychain services (`KeychainCredentialStore`, `CompanionTokenStore`), the UserDefaults keys (`HostProfileStore`, `GnomadAppState`, `GnomadThemeStore`) and the ObjC error domains (`…gnomad.freerdp-launcher`). **No migration code**: the new bundle ID has a fresh sandbox and Keychain group, so there's nothing to migrate from. Update `GnomadThemeTests`, which asserts the key list.
- Verify on potna:
  - unit tests and the Linux-cross build
  - `xtool install` on Bud's iPhone. It installs as a **separate app** beside the old one.
  - Re-add hosts, re-enter RDP passwords and re-pair the companion once.
  - Confirm Desktop, Home grid, Terminal, Files and theme persistence across relaunch.
  - Then delete the old modebi app from the phone.
  - CI dry run of `release-app-store.yml` archives `Gnomad.app`.

## Phase D: Windows Step 3, iPhone app (potna)
Written against `GnomadCore`/`GnomadUI`.
- `GnomadCore`: decode the optional `platform` (default `linux`) and `desktopServer` from `/v1/health` and `/v1/capabilities`. Add an optional `hostPlatform` to `HostProfile` (`GnomadCore/Sources/GnomadCore/Models/HostProfile.swift`).
- Pairing: when `desktopServer` is supported, use the `/v1/pair` response to fill in the RDP profile automatically: port 3390, the generated per-device credentials (stored in the Keychain) and the pinned TLS fingerprint, so the unknown-certificate prompt is skipped for GNOMAD-served hosts.
- Copy: route the roughly 12 hard-coded "Ubuntu" strings (`HostSetupView`, `PairHostView`, `SetupScreen`, `MachinesScreen`, `TerminalView`, …) through one platform-aware helper.
- Setup gets a host-type picker that shows the right install command (`install.sh` for Ubuntu, `irm …/install.ps1 | iex` for Windows) and the right RDP instructions.
- Windows apps use the generic fallback tile. `GET /v1/apps/:id/icon` comes later.
- Hide the Phone Display / display-mode controls when the capability is `unsupported`. Check whether the app already does this.
- Show the secure-desktop state ("Waiting on a Windows security prompt on the PC") if the host reports it.
- Verify: unit tests for decoding, including an old host without `platform` and with `desktopServer` absent, and for the pairing auto-fill. Then test on the device against the Windows Home PC and potna.

## Phase E: Windows Step 4, packaging, CI, docs
- Installer (`host/packaging/windows/`):
  - a WiX MSI built with `cargo wix`, installed to `%ProgramFiles%\GNOMAD\`, shipping `gnomadd.exe` and `gnomad.exe`
  - a per-user logon Scheduled Task named `GNOMAD`, not a Windows Service
  - one firewall rule named `GNOMAD` (TCP 8765 + 3390, Private, LocalSubnet), removed on uninstall
- `install.ps1`, mirroring `install.sh`: download the MSI, verify `.sha256`, install, start the task, run `gnomad pair`. Hosted in the paper-packs `gnomad` release next to `gnomad-host_amd64.deb`.
- CI:
  - `.github/workflows/host-windows.yml` (`windows-latest`): `cargo test --workspace` + an MSI artifact
  - add `host-linux.yml` (`ubuntu-latest`): `cargo test --workspace`, `pytest scripts/tests`, `validate_structure.py`
- Docs:
  - new `docs/windows-host.md`: Windows 10 22H2 / 11, x64, any edition including Home, the secure-desktop limit, mirroring, the Pro built-in RDP option and its gotchas, unsigned SmartScreen steps
  - `README.md`: "Install the host companion on your computer", with Ubuntu and Windows sections
  - `docs/security.md`: pipe ACL, firewall scope, task model
  - `THIRD-PARTY-NOTICES.md`: IronRDP, `windows` crate
  - `docs/app-store-listing.md`: "your own Ubuntu or Windows PC"
- Verify, using HANDOFF-windows.md's Definition of done:
  1. The MSI installs on Windows 11 Home and `gnomad pair` prints a code.
  2. The phone pairs, and `/v1/capabilities` shows `platform: windows`, `desktopServer`/`appLaunch`/`terminal` as `supported`, and `files: read_only`.
  3. The Desktop tab shows the desktop with no Windows password entered.
  4. Notepad and Calculator launch from the Home grid and appear in the Desktop tab.
  5. `whoami` works in the Terminal tab, and Files browses `Documents`.
  6. After a reboot, the task restarts `gnomadd` and the pairing still works.
  7. Linux CI is green.
  - Record the results in `docs/host-compatibility-matrix.md`.

## Phase F: living docs + guard (small; anywhere)
- Living docs: update `docs/architecture.md` and the current-state sections of `HANDOFF-windows.md`. `git mv "Modebi_Product_ Concept.md" GNOMAD_Product_Concept.md` and update its text. Change the compat-matrix **table** rows to GNOMAD names.
- History stays as written (decision 4b): `HANDOFF.md`, `.hermes/plans/**`, dated `docs/20*-*.md` plans (including this one), the history/log sections of the compat matrix and of `HANDOFF-windows.md`.
- Guard: add `scripts/tests/test_no_modebi.py`, which runs `git grep -il modebi` and fails on any file outside an explicit allowlist:
  - the repo URL `github.com/bud-diaz/modebi` and checkout paths `~/modebi` (allowed by pattern, in any file)
  - the history files above (allowed by path)
  - the migration code: the `gnomadd` state-migration function, the `MODEBID_*` warning, Debian `postinst` and `control` (`Replaces/Conflicts/Provides`). Each entry gets a comment saying it can be deleted, along with its code, once potna and every known host has upgraded.
  - Call it from `validate_structure.py` so it runs in `host-linux.yml`.
- Verify: the guard passes, and a deliberately added `modebi` string in a non-allowlisted file fails it.

## Effort and where it runs

| Phase | Effort | Runs on |
| --- | --- | --- |
| A text | hours | Windows + potna |
| B host internals | ~1 day | Windows + potna |
| C iOS + bundle ID | 1–2 days | potna + iPhone |
| D iPhone Windows support | 1–2 days | potna + iPhone |
| E packaging/CI/docs | 1–2 days | Windows + CI |
| F docs + guard | hours | anywhere |

Phases C and D both need potna and the iPhone, so schedule them back to back.

## Risks
- **Renamed directories** break any open branch or worktree. Clear them before Phase B.
- **potna's live services:** the `modebid.service` override, and the `modebi-phone` account and its GNOME session. Migrate in a window Bud picks, and keep a copy of `~/.config/systemd/user/modebid.service.d/` and `/etc/modebi/` until the upgrade is verified.
- **New bundle ID:** on Bud's phones, saved hosts, RDP passwords, companion pairing, input mode and theme reset once. Any existing App Store Connect record under the old ID is abandoned.
- **Vendored FreeRDP / IronRDP:** only folder names change, never contents.
