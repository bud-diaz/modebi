# Third-party notices

GNOMAD / gnomad-host include third-party software. Each component is licensed under its own terms, listed below. Nothing in `LICENSE` restricts your rights under them.

## FreeRDP (iOS app)

The iOS app embeds the FreeRDP / iFreeRDP library (https://github.com/FreeRDP/FreeRDP), pinned at version 3.32.2-dev0, git revision `d66f15c331fa0e9c9a343bbb1930a71e6ff3d9b3` (see `apps/ios/GnomadLinuxApp/Sources/GnomadRDPBridge/include/freerdp/version.h` and `docs/ios-device-build.md`), licensed under the Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0). Copyright the FreeRDP authors, including Jay Sorg, Thincast Technologies GmbH and others, as stated in the individual source files.

The pinned CMake build (`scripts/t640/stage-freerdp-ios-spike-runbook.py`) explicitly disables the optional codec/format dependencies: `WITH_FFMPEG=OFF`, `WITH_VIDEO_FFMPEG=OFF`, `WITH_OPENH264=OFF`, `WITH_CJSON=OFF`, `WITH_OPUS=OFF`, `WITH_PNG=OFF`, `WITH_WEBP=OFF`, `WITH_JPEG=OFF`, `WITH_URIPARSER=OFF` — none of FFmpeg, OpenH264, cJSON, Opus, libpng, libwebp, libjpeg, or uriparser are linked into the iOS build. The one dependency confirmed as linked is OpenSSL, built via FreeRDP's iOS CMake `ExternalProject` path at version **4.0.1** (Apache License 2.0; see `docs/rdp-spike.md`), not system-provided.

**Still open:** whether zlib is linked as FreeRDP's own vendored copy or as the iOS SDK's system zlib — no `WITH_ZLIB` flag is set in the pinned configure command, and the full FreeRDP source tree (with its `CMakeLists.txt` zlib-detection logic) lives only in a sibling checkout (`~/freerdp-ios-spike/FreeRDP-task02-makefiles` on the Mac used for the build), not in this repo. Confirm from that checkout's CMake cache/log before relying on this notice as complete; if FreeRDP vendors its own zlib, add its license/copyright text here too (zlib's own license is permissive but still requires attribution).

## Rust crates (gnomad-host: `gnomadd`, `gnomad`)

Full crate list, declared licenses, and the complete text of every license in use (MIT/Apache-2.0/BSD require reproducing the text, not just the name) are in [`THIRD-PARTY-LICENSES-RUST.md`](THIRD-PARTY-LICENSES-RUST.md), generated from `host/Cargo.lock` via `cargo about` (374 crates, including the vendored `ironrdp-server` fork described below). Where a crate offers a choice (`OR`), you may use it under any listed option. Regenerate after any `host/Cargo.lock` change with `python3 scripts/gen_rust_third_party_licenses.py` (requires `cargo install cargo-about --features cli`).

`host/vendor/ironrdp-server` is a patched fork of the upstream `ironrdp-server` crate (dual MIT/Apache-2.0, same as the rest of the `ironrdp-*` family), applied workspace-wide via `[patch.crates-io]`. The patch adds a `DvcChannelFactory` hook for MS-RDPEI touch support; see `host/vendor/GNOMAD-PATCH.md` for the diff and the intent to upstream it and drop the vendored copy once a release includes it.
