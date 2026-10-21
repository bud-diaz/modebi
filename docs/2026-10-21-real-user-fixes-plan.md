# Real-user fixes (App Store app + site `.deb`)

## Context
Distribution is the App Store (iOS app) and the project site (`.deb`). Users never build from source, so the signing/bundle ID, FreeRDP build path and dev scripts are out of scope here (see `docs/2026-10-21-open-source-scrub-plan.md`). What can still trip up real users: the app's LAN/VPN-only host check, a personal email and a possibly dead repo link inside the `.deb`, undocumented `.deb` platform limits, and no license/third-party notices shipped with the binaries.

## Changes

1. **Per-host "allow outside LAN/VPN" override (iOS)**
   - `apps/ios/ModebiCore/Sources/ModebiCore/Models/HostProfile.swift`: add `allowNonLocalHost: Bool?` (optional, like `phoneDisplayEnabled`, so older saved profiles still decode).
   - `RDPModels.swift` (`RDPConnectionProfile`): add `allowNonLocalHost` (default false), thread it through `init(savedHost:...)` and into `FreeRDPBookmarkDraft` (as `isTrustedViaPairing` is).
   - `FreeRDPAdapter.swift:108`: allow when `isLocalNetworkOnly || isTrustedViaPairing || allowNonLocalHost || certificatePolicy != .prompt`; update the `nonLocalHostRequiresExplicitTrust` message to point at the setting.
   - `ModebiAppState.swift` (~line 173): pass `profile.allowNonLocalHost ?? false`.
   - `Features/Hosts/HostSetupView.swift`: toggle "Allow connecting outside LAN/VPN" with a warning that raw RDP should not be exposed to the public internet; shown only when the host fails `isLocalNetworkOnly`.
   - Keep the default blocking behavior unchanged for everyone who doesn't flip it.

2. **`.deb` contact and links**
   - `host/packaging/debian/control`: change `Maintainer` to `Paperweight Systems LLC <public contact address>` (address needs your input; currently your personal Gmail).
   - `host/packaging/debian/modebid.service` `Documentation=` and `host/Cargo.toml` `repository`: point at the project site (or drop `repository`) if the GitHub repo stays private.

3. **Document `.deb` limits on the download page / README**
   - amd64 only; Ubuntu/GNOME on Wayland with GNOME Remote Desktop; systemd user session; the companion listens on `0.0.0.0:8765` (changeable in `/etc/modebi/modebid.env`) and doesn't open a firewall; one active desktop user at a time. Raw RDP must stay on LAN/VPN.
   - The site page is outside this repo, so this step is a short text block added to `README.md` that can be copied to the site.

4. **License and third-party notices (closed source)**
   - Add root `LICENSE`: proprietary "Copyright (c) 2026 Paperweight Systems LLC. All rights reserved." with short terms (use permitted, no redistribution/reverse engineering beyond law, no warranty). App Store users are covered by Apple's standard EULA; the text mainly governs the `.deb`. Have counsel confirm the wording.
   - Add `THIRD-PARTY-NOTICES.md`: FreeRDP (Apache-2.0, plus whatever it bundles such as OpenSSL/zlib) and Rust crates from `host/Cargo.lock` (generate with `cargo about` or `cargo license`; list each license and attribution).
   - iOS: add an "Acknowledgements" screen in settings showing those notices.
   - `.deb`: install `LICENSE` and `THIRD-PARTY-NOTICES.md` under `/usr/share/doc/modebi-host/` (find the package build script that stages `host/packaging/debian`; add them there).
   - Confirm FreeRDP's actual license files in the pinned checkout before writing the notices; don't rely on memory.

## Verification
- Add `HostScopeTests` cases: public host blocked by default; allowed with `allowNonLocalHost`; an old `HostProfile` JSON without the field decodes with the override off.
- `swift test` in `apps/ios/ModebiCore` (Linux). The SwiftUI toggle can't be built here (no Xcode), so it needs a Mac build to confirm.
- `cargo build` in `host/` and `dpkg-deb --info` on a rebuilt package to confirm the new maintainer/link.
- `dpkg-deb --contents` shows `LICENSE` and `THIRD-PARTY-NOTICES.md` in the package.
- Commit and push to `claude/remove-machine-specific-deps-jsiv4o` (no PR).
