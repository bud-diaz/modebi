# GNOMAD Targeted Branding Implementation Plan

> **For Hermes:** Use subagent-driven-development skill to implement this plan task-by-task. This document is a plan; nothing below is yet implemented.

**Goal:** Publicly brand the iPhone app as **GNOMAD’s Not On My Actual Desk**, use **GNOMAD** on-device/in-app, document `gnomad pair` as the host command, and retain `modebi pair` compatibility without changing the functioning app’s identity or stored data.

**Architecture:** The App Store title/subtitle are App Store Connect metadata, not Swift package names. Change only presentation surfaces, bundle *display* names, icon resources, documentation and a thin host-CLI alias. Keep the existing binary, daemon, package, app bundle ID, API, storage and service paths stable. Work in small verified increments; do not run the host installation script on a live machine as part of a build-only test.

**Tech stack:** SwiftUI; iOS Info.plist/XcodeGen plus xtool’s `xtool.yml`; Rust `modebi-cli`; Debian staging shell script; Python structural/pytest checks.

---

## Fixed decisions and boundaries

- Intended App Store **name**: `GNOMAD’s Not On My Actual Desk` (30 characters including the curly apostrophe; no trailing period). Suggested subtitle: `Your Linux desktop, anywhere` (confirm in App Store Connect). Store metadata itself is not currently represented in this repo; create a concise `docs/app-store-listing.md` draft, do not claim a listing was published.
- Home-screen/device **display name**, UI short name, and icon wordmark: `GNOMAD`. Keep full recursive expansion in README/listing, not every small UI label.
- Preserve `systems.paperweight.modebi` (both configurations), `ModebiCore`, `ModebiUI`, `ModebiLinuxApp`, `ModebiApp` symbols, `modebi-cli` crate, `modebid` unit/executable, `modebi-host` Debian package, `/etc/modebi`, `modebi` runtime socket/storage paths, protocol URLs, `modebi.inputMode`, `systems.paperweight.modebi.hostProfiles.v2`, and Keychain service strings. Keep `modebi-phone` host account and its files unchanged. No repository rename or historical-doc mass replacement.
- `modebi pair` **must continue to work**, including the same socket and daemon. Public instructions prefer `gnomad pair`; explain the old spelling as a compatibility alias. Do not turn an in-app instruction into a command absent from the package.
- Treat prior name searches as preliminary, not legal clearance. Do not submit/store-publish or claim the title was reserved in this plan.
- Existing untracked `docs/renaming_candidates.md` is unrelated user work. Do not modify or stage it.

## Task 1 — Add regression guards for the identity boundary (RED)

**Files:** Create `scripts/tests/test_gnomad_branding.py`; inspect existing `scripts/tests/test_track_c_bridge.py` for conventions.

1. Add narrow tests that inspect `apps/ios/Modebi/Info.plist`, `apps/ios/ModebiLinuxApp/xtool.yml`, `apps/ios/project.yml`, and Swift stores: both bundle IDs remain `systems.paperweight.modebi`, UserDefaults/Keychain service names remain unchanged, and display names become `GNOMAD`. Assert the host package stages both `/usr/bin/gnomad` and `/usr/bin/modebi`, pairing text uses `gnomad pair`, and the README/store draft contain the exact title.
2. Run `python3 -m pytest scripts/tests/test_gnomad_branding.py -q`; expect failure on the *new branding* assertions, not missing fixtures or Python syntax. Snapshot the existing identity keys before any edit and require exact matching afterward.

## Task 2 — Store draft and iOS device labels (GREEN)

**Files:** Create `docs/app-store-listing.md`; modify `apps/ios/Modebi/Info.plist:5-6`, `apps/ios/ModebiLinuxApp/xtool.yml:1-3`. Check `apps/ios/project.yml:73-79` only if Xcode display-name inference overrides Info.plist; do **not** rename the `Modebi` target/product or bundle ID. The xtool app product deliberately remains `ModebiLinuxApp`, so its *built* Info.plist must be inspected, not merely the source config.

1. Record name/subtitle, app category/description TODOs, keywords guidance (do not waste a keyword on `GNOMAD` already in title), and a gate for Apple title acceptance/rights review. Note that full name is exactly at the limit and localization may differ.
2. Set native `CFBundleDisplayName` to `GNOMAD`. xtool’s config presently has `bundleID` and `infoPath` but no display override; inspect the *installed version’s* `xtool` schema/help and packer before choosing the smallest supported config/Info override. Add `CFBundleDisplayName=GNOMAD` to the xtool override plist if packer preserves it; otherwise use supported `displayName` configuration or a narrowly scoped post-pack plist update before signing. Do not rename the SwiftPM product just to change the icon label.
3. Re-run focused branding tests; inspect both *built* Info.plists when the toolchains are available. Verify `CFBundleDisplayName=GNOMAD` and `CFBundleIdentifier=systems.paperweight.modebi` separately for both builds; a source-only check is not a device-label claim.

## Task 3 — Replace visible app copy, without replacing identifiers

**Files:** Modify `apps/ios/ModebiUI/Sources/ModebiUI/Features/{Onboarding/OnboardingView.swift,Home/HomeView.swift,Home/AppGridView.swift,Hosts/PairHostView.swift,Desktop/SessionControlsView.swift,Files/FilesBrowserView.swift}` and `apps/ios/ModebiCore/Sources/ModebiCore/Bridge/ModebiBridgeError.swift`; review both `apps/ios/Modebi{,LinuxApp}/.../ModebiFreeRDPSessionLauncher.swift` files for genuinely user-visible errors. Preserve logs, class/type identifiers, environment keys, and persisted values.

1. New test expects user-facing copy to say `GNOMAD` / `GNOMAD Host`; pairing instructions say `gnomad pair` (and, if useful, mention the old alias in support/help). Run it and confirm RED.
2. Make minimal text-only edits. Leave `ModebiAppIcon.swift`'s type name alone: it is an internal SwiftUI component, not the installed application icon.
3. Run focused tests and `python3 scripts/validate_structure.py`; inspect the screens manually on a real iPhone before claiming visual correctness.

## Task 4 — Supply a real installed app icon to both build paths

**Files:** Create approved 1024×1024 source PNG under `apps/ios/branding/` and `apps/ios/Modebi/Assets.xcassets/AppIcon.appiconset/Contents.json` plus the necessary asset image(s); modify `apps/ios/project.yml:77-78` (`ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`) and `apps/ios/ModebiLinuxApp/xtool.yml` (`iconPath` pointing at the source PNG after verifying installed xtool schema). Confirm Info.plist/icon metadata in the built products.

1. Pick/approve icon art and rights first. This repo currently has *no* app icon asset set; `ModebiAppIcon.swift` is a grid-button view, not the launcher icon. Do not claim icon completion from updating this Swift file.
2. Create platform-appropriate icon resource(s), with no tiny illegible 30-character expansion on the icon. Ensure XcodeGen and xtool both consume the same approved visual source; check xtool `iconPath` requires a PNG and actual path resolution.
3. Build each available path; inspect both packaged assets and the device launcher icon. Distinguish build/pass from on-device visual approval; note native-Xcode target has a pre-existing external FreeRDP checkout dependency and may remain unbuildable until that dependency is present.

## Task 5 — Make `gnomad pair` real while retaining `modebi pair`

**Files:** Create executable `host/packaging/debian/gnomad` wrapper (`#!/bin/sh` followed by `exec /usr/bin/modebi "$@"`, or portable equivalent if tests stage the binary outside `/usr/bin`); modify `scripts/ubuntu/setup-test-host.sh:25-43` to stage/install both commands. Modify only user-facing help/header text in `host/modebi-cli/src/main.rs:42-46,82-86`; leave `MODEBID_CONTROL_SOCKET`, socket paths, protocol message and daemon name intact. Amend `host/packaging/debian/control` description for the advertised CLI; package name stays `modebi-host`.

1. Add a **no-sudo** package-staging/CLI smoke test (e.g. `scripts/tests/test_gnomad_host_cli.py`) ensuring package staging ships executable `usr/bin/{modebi,gnomad}`, both `--help` outputs advertise `gnomad pair` and old alias, and both commands reach the same control socket in a test fixture. Do not validate merely by text matching a nonexistent file. If wrapper absolute path makes isolated testing impractical, prefer a relative/same-directory exec and verify behavior after installation.
2. Confirm RED; implement smallest wrapper/staging change, and update help to say GNOMAD while explicitly documenting `modebi pair` as legacy alias. Do not rename the underlying Rust executable or crate.
3. Run `cargo test --workspace` in `host/`, `cargo build --release -p modebid -p modebi-cli`, `sh -n host/packaging/debian/gnomad`, and the isolated package-smoke test. On an explicitly approved Ubuntu test host only, install the resulting .deb and execute `gnomad --help`, `modebi --help`, `gnomad pair` and `modebi pair` against the live companion. `scripts/ubuntu/setup-test-host.sh` invokes **sudo apt-get install** and should not be used as a casual build test.

## Task 6 — Public README, pairing guide, final checks

**Files:** Modify `README.md:1-5,39-47` and current pairing/install guidance under `docs/` as appropriate; keep historical dated implementation reports as historical Modebi references. Update `HANDOFF.md` with exactly what implementation and verification actually occurred **when executing**, not before.

1. Introduce `GNOMAD` and its expansion; explain `modebid`/`modebi-host` as intentionally retained internal/compatibility names. Lead quickstart with `gnomad pair`, then list `modebi pair` as retained alias. Do not change the pairing network model.
2. Search tracked text for *visible* stale `Modebi` strings; triage each as user-facing or intentionally internal/historical rather than mass replacing. Re-run `python3 -m pytest scripts/tests -q`, `python3 scripts/validate_structure.py`, `cargo test --workspace` in `host/`, and applicable iOS build checks. Inspect `git diff --check`, `git diff --stat`, and `git status --short`; do not stage the pre-existing untracked candidates file.
3. Verify upgrade-in-place: same bundle ID and saved host/Keychain state, same daemon endpoint/socket, both CLI commands available from package, Store copy not mistaken for a published listing. Record unrun Mac/device/App Store gates honestly in HANDOFF.

**Acceptance:** Full listing text ready for App Store Connect (not published); GNOMAD icon and device label verified in the build used for release; visible UI says GNOMAD and tells users to run a *working* `gnomad pair`; existing `modebi pair` works; no persisted identifiers or protocol changes. If any of those gates is untested, mark it pending rather than complete.
