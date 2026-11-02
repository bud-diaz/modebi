# Owner action items (things only you can do)

Remaining items after the real-user fixes (`docs/2026-10-21-real-user-fixes-plan.md`).
If you ever open-source the repo, also see `docs/2026-10-21-open-source-scrub-plan.md`.

## Before shipping the next release

- [ ] **Build the iOS app on a Mac.** The "Allow connecting outside LAN/VPN" toggle (`HostSetupView.swift`), the Acknowledgements screen (`AcknowledgementsView.swift`, `SetupScreen.swift`) and the new `HostScopeTests` cases were written without a Swift toolchain and have not been compiled or run. Run `swift test` in `apps/ios/GnomadCore` and do a device build.
- [ ] **Try the override on a device.** Add a machine with a public DNS name: it should be refused by default, and connect once the toggle is on. Confirm a machine saved before this change still loads with the toggle off.
- [ ] **Finish `THIRD-PARTY-NOTICES.md`.**
  - [x] Replace the Rust crate table with `cargo about` output that embeds full license and copyright texts (MIT/Apache-2.0/BSD require them) -- done 2026-11-02: `THIRD-PARTY-LICENSES-RUST.md` (374 crates, full texts), regenerate via `scripts/gen_rust_third_party_licenses.py`.
  - [x] Confirm OpenSSL version (4.0.1) and that cJSON/Opus/libpng/libwebp/libjpeg/uriparser/FFmpeg/OpenH264 are NOT linked (all `WITH_*=OFF` in the pinned CMake configure) -- done 2026-11-02.
  - [ ] zlib is still unconfirmed (vendored vs. system) -- needs the Mac FreeRDP checkout's CMake cache/log, not resolvable from this repo alone.
  - [ ] Update the text in `AcknowledgementsView.swift` to match.
- [ ] **Legal review of `LICENSE`** (Paperweight Systems LLC proprietary terms). Also decide whether the `.deb` on your site needs its own EULA/terms page.
- [x] **App Store privacy policy link** -- resolved (2026-10-30): `https://paperweighthq.com/gnomad/privacy` is already live and accurate; used directly in `docs/app-store-listing.md`'s App Store Connect submission fields.
- [ ] **Post the `.deb` limits on https://paperweighthq.com/gnomad.** Copy the "Host package requirements and limits" section from `README.md` (amd64 only, Ubuntu/GNOME on Wayland, port 8765, one active desktop user, keep RDP on LAN/VPN).
- [ ] **Rebuild and re-upload the `.deb`.** The maintainer is now `Paperweight Systems LLC <rollingwoodsmedia@gmail.com>` and the service docs link points to the site; the package also now ships `copyright` and `THIRD-PARTY-NOTICES.md` under `/usr/share/doc/gnomad-host/`. Build with `scripts/ubuntu/setup-test-host.sh --stage-only`.
- [ ] **Decide whether that Gmail address should be public.** It now appears in the `.deb` metadata. If you'd rather use a business address, change `host/packaging/debian/control`.

## Known leftovers you chose to defer

- `HANDOFF.md`, `.hermes/plans/` and the `docs/` evidence logs still contain your IPs, hostnames, username and an iPhone UDID (`docs/certificate-bridge-limitations.md`). Fine while the repo is private; scrub before any publication.
- `host/Cargo.toml` no longer has a `repository` field; `apps/ios` still hardcodes your Apple team ID and bundle ID (correct for your App Store builds).
- Python host CLI tests (`scripts/tests/test_gnomad_host_cli.py`) need `pytest` installed to run.

## Open decisions

- Open-source or stay closed (affects licence choice; Apache-2.0 would match FreeRDP if you open it).
- Whether to later add a non-LAN story (built-in VPN guidance, TLS/cert pinning UX) beyond the per-host override.
