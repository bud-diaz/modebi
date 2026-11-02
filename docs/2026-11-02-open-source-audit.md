# GNOMAD open-source readiness audit

Status: read-only audit, no code/license/repo-structure changes made. Written 2026-11-02 per `docs/GNOMAD-Open-Source.md` section 8 ("Read-only architecture audit: what to examine"). Nothing here is published or acted on; it's input for the founder decisions listed at the end.

This is not the first pass at the underlying question. `docs/TODO-owner-actions.md` already lists "Open-source or stay closed" as an open decision, and two prior self-directed plans already exist and are referenced throughout: `docs/2026-10-21-open-source-scrub-plan.md` (machine-specific scrub, for *if* the repo goes public) and `docs/2026-10-23-modebi-scrub-plan.md` (the "modebi" → "gnomad" internal rename, partially executed — see below).

## 1. Coupling between the iOS app and the Ubuntu companion

Protocol-level only, not source-level. `shared/api/gnomad-openapi.yaml` (OpenAPI 3.1, 490 lines) documents the full client-companion contract: default bind `http://127.0.0.1:8765` (the host binds `0.0.0.0:8765` for LAN pairing per `README.md`), global `bearerAuth` except the public `/v1/health` and `/v1/pair` endpoints, and the operational surface — `/v1/capabilities`, `/v1/display/mode`, `/v1/desktop/session`, `/v1/apps`, `/v1/apps/{id}/launch`, `/v1/files`, `/v1/files/read`, `/v1/files/write`, `/v1/terminal/sessions`, `/v1/terminal/sessions/{id}/stream`, `/v1/session/terminate`.

`.github/workflows/contracts.yml` enforces this contract in CI on every push/PR touching `apps/ios/**` or `shared/api/**`: it runs `swift test` in `GnomadCore` against the same paths, plus `scripts/validate_structure.py`. Neither codebase embeds the other's internals — the iOS app talks to the companion exclusively through this versioned REST surface, auth tokens stored in the iOS Keychain (`GnomadCore/Sources/GnomadCore/Services/SecurityKeychainAccess.swift`), never hardcoded.

**Implication:** opening the companion carries no source-coupling risk, and doing so doesn't foreclose opening the iOS app later — the clean boundary works in both directions.

## 2. Host companion (`host/`)

Rust workspace, two members: `gnomadd` (~7.8K LOC in `src/`, plus ~3.0K LOC of integration tests) and `gnomad-cli` (~224 LOC). Both currently inherit the proprietary root `LICENSE` via `license-file.workspace = true`.

One vendored dependency: `host/vendor/ironrdp-server`, an unmodified copy of `ironrdp-server` 0.13.0 from crates.io (dual MIT/Apache-2.0, license files included) plus one addition, applied workspace-wide via `[patch.crates-io]`. Per `host/vendor/GNOMAD-PATCH.md`: the stock crate hardcodes its dynamic virtual channels with no extension point, so the patch adds a `DvcChannelFactory` trait + `RdpServer::add_dvc_factory` to let GNOMAD serve the MS-RDPEI touch channel. The note explicitly says to offer this upstream to Devolutions/IronRDP and drop the vendored copy once a release includes it — this is a documented stopgap, not an undisclosed fork, and it's already license-compatible with an Apache-2.0 release of the companion.

No secrets, private keys, or certificates found committed under `host/` (checked for `.pem`/`.key`/`.p12`/`.crt`/`.pfx` and hardcoded credential strings — only legitimate auth/token-hashing code in `auth.rs`/`pairing.rs`, and RDP cert generation via `rcgen` in `desktop_server/credentials.rs`, not committed certs).

**Branding baked into packaging** (a trademark question, separate from code licensing): the Windows MSI (`host/packaging/windows/Gnomad.wxs`) hardcodes `Manufacturer="Paperweight Systems"` and registry path `HKLM\Software\Paperweight\GNOMAD`; the systemd unit's `Documentation=` points to `https://paperweighthq.com/gnomad`. None of this blocks opening the companion's source, but it means "GNOMAD" as a name/brand needs to be governed separately from whatever code license is chosen (the doc's section 4 already flags this distinction).

CI: `.github/workflows/host-linux.yml` and `host-windows.yml` run `cargo test`/build on every push/PR touching `host/**`; `host-windows.yml` also packages the WiX MSI.

## 3. iOS app (`apps/ios`)

Four SwiftPM packages + one app target, generated via XcodeGen. Original Swift/ObjC LOC (source only, excluding tests): `Gnomad` ~4.3K, `GnomadCore` ~3.1K (+ ~2.5K in `Tests/`), `GnomadUI` ~7.4K, `GnomadTests` ~0.4K — roughly 15K LOC of original app code.

`GnomadLinuxApp` is a separate concern: an xtool-based build target that compiles/tests the app on Linux. It embeds `GnomadRDPBridge`, which is ~30 original Obj-C++ bridge files (`RDPSessionViewController.mm`, `ios_freerdp.mm`, etc. — these mirror, byte-identical, the same files under the native `Gnomad/RDP/Bridge` target) plus **310 vendored FreeRDP/WinPR header files** under `GnomadRDPBridge/include/`. Only the vendored *headers* live in-repo; the actual framework binaries (`freerdp3.framework`, `winpr3.framework`, `ssl.framework`, `crypto.framework`) are referenced from a sibling checkout path (`../../../freerdp-ios-spike/...` in `apps/ios/project.yml`, ~25 references) that is not committed to this repo at all.

No SwiftPM third-party dependencies. No secrets/certs/provisioning profiles committed; App Store Connect signing credentials are referenced only as GitHub Actions secrets (`.github/workflows/release-app-store.yml`), never in-repo. `ExportOptions.plist`/`Config/Base.xcconfig` do contain the real Apple Developer Team ID (`6PA43G2WVX`) and bundle ID (`systems.paperweight.gnomad`) in plaintext — identifying, not secret, and necessary for the current App Store build; `docs/2026-10-21-open-source-scrub-plan.md` already has a concrete plan to make these overridable via a gitignored `Local.xcconfig` *if* the repo goes public — not executed here, since that's gated on the open-source decision itself.

CI: `.github/workflows/release-app-store.yml` is manual-only (`workflow_dispatch`), builds on `macos-26`, and depends on the FreeRDP framework being fetched from a GitHub Release asset at build time (not in-repo).

### FreeRDP license inventory (resolves part of the existing `THIRD-PARTY-NOTICES.md` TODO)

Confirmed from `apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/include/freerdp/version.h` and `docs/ios-device-build.md`/`docs/rdp-spike.md`:

- FreeRDP version **3.32.2-dev0**, git revision `d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3`, Apache License 2.0.
- The pinned CMake configure (`scripts/t640/stage-freerdp-ios-spike-runbook.py`) explicitly sets `WITH_FFMPEG=OFF -DWITH_VIDEO_FFMPEG=OFF -DWITH_OPENH264=OFF -DWITH_CJSON=OFF -DWITH_OPUS=OFF -DWITH_PNG=OFF -DWITH_WEBP=OFF -DWITH_JPEG=OFF -DWITH_URIPARSER=OFF` — none of FFmpeg, OpenH264, cJSON, Opus, libpng, libwebp, libjpeg, or uriparser are linked into the iOS build. This directly resolves the "cJSON etc." half of the TODO that was in `THIRD-PARTY-NOTICES.md`.
- OpenSSL **is** linked, built via FreeRDP's own CMake `ExternalProject` path, confirmed at version **4.0.1** (`docs/rdp-spike.md`), Apache License 2.0.
- **Still open:** whether zlib is FreeRDP's own vendored copy or the iOS SDK's system zlib. No `WITH_ZLIB` flag appears in the pinned configure command, and the full FreeRDP source tree (with its CMake zlib-detection logic) exists only in a sibling checkout on the Mac used for the build (`~/freerdp-ios-spike/FreeRDP-task02-makefiles`), not in this repo — this genuinely cannot be resolved from what's checked in here. `docs/TODO-owner-actions.md` has been updated to reflect exactly this remaining gap.

`THIRD-PARTY-NOTICES.md` and the new `THIRD-PARTY-LICENSES-RUST.md` (see below) have been updated with these findings as part of this audit's narrow execution scope.

## 4. Secrets and personal-data scan (repo-wide)

**Secrets:** none found. A grep for API-key/secret/password/token/PEM/certificate patterns across tracked files returns ~1500 hits, all of which are code or docs *referring to* the concept of tokens/auth (Keychain storage, bearer-token schemes, CI secret references) — no literal credential values. Git history (`git log --all` for files ever added with `.pem`/`.p12`/`.mobileprovision`/`.cer`/`.key`/`.env` extensions) surfaces exactly one hit, a historical `modebid.env` that was itself a non-secret systemd environment template, later renamed to the current non-secret `gnomad.env`.

**Personal/device data (not secret, but not public-repo-safe):** `HANDOFF.md` (356KB) and `.hermes/plans/` contain real device names, a real Tailscale IP, local filesystem paths, and the *path* (not contents) to an App Store Connect API key file. This is a known, already-flagged item — `docs/TODO-owner-actions.md` already says "Fine while the repo is private; scrub before any publication." Per explicit scoping for this audit, that scrub is **not** performed here; it stays exactly where the founder already deferred it, pending the actual publish decision.

## 5. Governance scaffolding

Missing entirely: `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, a root `SECURITY.md` (a narrower `docs/security.md` exists, covering pairing/network security model, not vulnerability disclosure process), `ROADMAP.md`, `GOVERNANCE.md`, issue/PR templates, `CODEOWNERS`. None of these are drafted as part of this audit — per scoping, they wait on the license/model decision below, so a draft doesn't have to be rewritten once that decision lands.

## 6. Naming consistency (incidental finding, not fixed here)

The modebi → gnomad rename (`docs/2026-10-23-modebi-scrub-plan.md`) is only partially complete. Top-level package folders and crate names are renamed (`Gnomad`, `GnomadCore`, `GnomadUI`, `GnomadLinuxApp`, `gnomadd`, `gnomad-cli`), but the *inner* Swift module/target names are still the old ones: `Sources/ModebiCore`, `Sources/ModebiUI`, `Sources/ModebiRDPBridge`, `Sources/ModebiLinuxApp`, test target `ModebiCoreTests`, confirmed by direct inspection (not just the plan doc, which predates this check). Worth finishing before any public release for consistency, but it's a pre-existing, separately-tracked item — not something this audit executes.

## Recommended model

Start with the doc's own initial proposal — **proprietary iOS app, Apache-2.0 companion, public protocol spec** — and the audit above supports it on its own merits, not just the original assumptions:

- The companion/iOS boundary is *already* a clean, CI-enforced API contract (section 1) — opening the companion has zero source-coupling risk and doesn't block opening the iOS app later if that's the eventual goal.
- The companion's one vendored dependency is already license-compatible with Apache-2.0, with an upstreaming intent already on record (section 2).
- The iOS app is comparatively unsafe to open *right now*: it carries ~310 vendored FreeRDP headers and links OpenSSL, and while this audit resolved most of the linked-library question (cJSON and friends confirmed absent, OpenSSL version confirmed), the zlib question is still open and can't be closed from this repo alone (section 3). Publishing before that's resolved risks redistributing code without a fully confirmed license chain.
- This sequencing doesn't override the founder's own still-open "open-source or stay closed" item in `docs/TODO-owner-actions.md` — it's offered as the lowest-risk way to make progress on a question that's already been sitting open, not a decision being made on the founder's behalf.

**Risks to weigh:**
- Third parties could build alternative clients against the public protocol while the official iOS app stays closed — likely acceptable/intended given the stated goal of a maintained official app, but worth naming explicitly.
- Trademark/branding (Windows MSI manufacturer field, systemd doc URL) is currently *inside* packaging artifacts that would ship with an open companion — needs separating from code-license language before any public release (the doc's section 4 already anticipates this).
- The companion's auth/pairing model (`auth.rs`, `pairing.rs`) would become publicly readable. It's designed for that posture already (LAN/VPN-only default, bearer-token gated, no firewall port opened), but deserves one explicit security-focused read before publishing — not just a license read.

**Migration path:** because the protocol boundary is already clean and public-shaped (an OpenAPI spec, not an ad hoc wire format), nothing about starting with "companion open, iOS closed" forecloses moving further later — fully open, open-core, or opening the iOS app once its FreeRDP/zlib license chain is fully confirmed. The public protocol spec is the main enabler either way, and it already exists.

## Founder decisions still open (maps to `docs/GNOMAD-Open-Source.md` section 10)

1. **Accept this recommended starting split**, or go fully open, or open-core instead — this audit found no technical blocker to any of the three; the choice is about community goals and risk appetite, not what's in the code.
2. **Monorepo vs. a split companion repo** — audit found no technical blocker either way given the clean API boundary; this is a contributor-workflow preference, not a feasibility question.
3. **Final license text per component** — Apache-2.0 for the companion remains a reasonable fit (matches FreeRDP's own license and the vendored `ironrdp-server`'s dual MIT/Apache-2.0), but still needs the legal review `docs/TODO-owner-actions.md` already flags as pending.
4. **DCO vs. CLA** for contribution sign-off.
5. **Timing of two already-deferred cleanup items** relative to actual publication: the `HANDOFF.md`/`.hermes/plans` personal-data scrub, and finishing the modebi→gnomad internal rename (section 6). Neither is newly discovered here — both were already on the founder's own list.
6. **Overall timing** — explicitly gated on the current App Store review outcome, per the doc itself.

## What this audit changed (narrow, decision-independent only)

- `THIRD-PARTY-NOTICES.md`: FreeRDP section updated with the confirmed version/commit, the confirmed-absent codec dependencies, confirmed OpenSSL version, and the still-open zlib question; Rust crate table replaced with a pointer to the new full inventory.
- `THIRD-PARTY-LICENSES-RUST.md` (new): full crate/license table (374 crates, up from the previous hand-written list of 124 — the old one was stale) and the complete text of every license in use, generated via `cargo about`.
- `scripts/gen_rust_third_party_licenses.py` (new): regenerates the above from `host/Cargo.lock` on demand.
- `docs/TODO-owner-actions.md`: checked off the sub-items of "Finish THIRD-PARTY-NOTICES.md" that this audit actually resolved, left the zlib and `AcknowledgementsView.swift` sub-items open.
- Nothing else: no `LICENSE` change, no governance file drafts, no repo-structure change, no personal-data scrub, no rename completion. All of those wait on the decisions above.
