# Modebi Handoff

## Current status

Modebi is in early MVP implementation. The product plan lives in:

- `Modebi_Product_ Concept.md`
- `.hermes/plans/2026-10-12_003519-modebi-mvp-implementation-plan.md`

The repo is now on GitHub at `bud-diaz/modebi`. The local working copy is still `/home/bud/modebi`, and it gets rsynced to the t640 for builds.

## Completed

### 2026-10-13 GRD connect runbook integrated; local gates pass; t640 currently unreachable

- Pulled the `claude/project-onboarding-lu93l9` branch into local `main`, bringing in the GRD/GFX diagnostics plan and code changes:
  - `docs/next-step-grd-connect.md`
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m`
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPDiagnosticSessionViewController.m`
- Kept the functional fix from the runbook: Modebi now sets `perf_gfx=YES` so iFreeRDP advertises the Graphics Pipeline required by GNOME Remote Desktop. `perf_h264` remains off.
- Hardened the new diagnostic code before Mac compilation by changing `ModebiSettingPresence` to accept `size_t` instead of the less-portable `FreeRDP_Settings_Keys_String`, and by casting negotiation log values to match their format specifiers.
- Updated the in-app helper text to match the GRD finding: use `NLA` first, `Automatic` as fallback; GRD rejects raw `TLS`/`RDP` modes.
- Verified current potna-side prerequisites without recording secrets: `grdctl` reports RDP enabled with credential auth, `ss` shows `gnome-remote-desktop` listening on `*:3390`, and Tailscale shows `potna` plus `iphone-14` active/direct.
- Local Linux validation after the changes:

```text
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

- Initial remote t640 validation was blocked while both known Mac paths were unreachable from potna; after the Mac came back, direct-link SSH worked at `192.168.77.2`.
- Synced `/home/bud/modebi/` to `/Users/bud-diaz/modebi/` with `.git/`, generated Xcode project, and build output excluded. Removed stale `apps/ios/Modebi.xcodeproj` before validation.
- t640/macOS preflight:

```text
ssh bud-diaz@192.168.77.2 -> REMOTE_OK host=buds-MacBook-Pro.local mac=15.7.9
/usr/bin/python3 scripts/validate_structure.py -> VALIDATION_OK warnings=1 (PyYAML unavailable; textual project.yml check)
/usr/bin/python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
WITH_INTERNAL_MD4=ON
WITH_INTERNAL_RC4=ON
CHANNEL_RDPGFX_CLIENT=ON
```

- First signed Xcode build attempt from Terminal.app failed because `DEVELOPMENT_TEAM` was empty in generated project settings. Fixed source by setting team `6PA43G2WVX` in `apps/ios/project.yml` and `apps/ios/Config/Base.xcconfig`, then re-synced.
- Signed device build from Terminal.app passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-build-install.log
START:Tue Oct 13 20:35:07 CDT 2026
Signing Identity: "Apple Development: Cejaurrie Roberts (P26D4P49HS)"
Provisioning Profile: "iOS Team Provisioning Profile: *"
** BUILD SUCCEEDED **
XCODEBUILD_EXIT:0
END:Tue Oct 13 20:45:11 CDT 2026
```

- Install was initially blocked because CoreDevice saw the iPhone as unavailable. After the phone was plugged in/unlocked, install and launch succeeded:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-install-retry.log
START:Tue Oct 13 21:18:29 CDT 2026
DEVICES_BEFORE: CJ’s iPhone (2) ... D06B2531-DB9A-56C5-9264-B81F4935BFE5 ... available (paired)
App installed: bundleID systems.paperweight.modebi
INSTALL_EXIT:0
Launched application with systems.paperweight.modebi bundle identifier.
LAUNCH_EXIT:0
END:Tue Oct 13 21:18:55 CDT 2026
```

- Ran the scripted NLA autolaunch against potna GRD `100.114.196.114:3390` using the GRD credentials from `grdctl` without recording them. This passed the key runbook success condition: `sessionDidConnect` followed by `needsRedraw`.

```text
/Users/bud-diaz/modebi/apps/ios/modebi-gfx-diagnostics-autolaunch-nla.log
/Users/bud-diaz/modebi/apps/ios/ModebiRDPDebug-gfx-nla.log
[ModebiRDPDebug] negotiation port=3390 sec(rdp=0 tls=0 nla=1 ext=0) gfx=1 nsc=0 rfx=0 user=set domain=empty password=set
[ModebiRDPDebug] sessionDidConnect
[ModebiRDPDebug] needsRedraw rect={{0, 0}, {3840, 2160}}
[ModebiRDPDebug] needsRedraw rect={{2048, 960}, {64, 1088}}
```

- User then verified that pointer movement works, but click/select did not work, so keyboard input could not be selected/tested. The embedded iFreeRDP session also had no obvious close/end control in Modebi.
- Added Modebi overlay controls in `ModebiFreeRDPDiagnosticSessionViewController`:
  - `Keyboard` button calls upstream `toggleKeyboard:` and logs `overlayKeyboardButtonTapped`.
  - `End` button calls upstream `disconnectSession:`, dismisses the modal, and logs `overlayEndButtonTapped`.
- Patched the external t640 FreeRDP checkout at `/Users/bud-diaz/freerdp-ios-spike/FreeRDP/client/iOS/Controllers/RDPSessionViewController.m` so primary mouse/trackpad clicks have an explicit indirect-pointer tap recognizer:
  - direct touches stay on the original `singleTapRecognizer` via `UITouchTypeDirect`;
  - a new `primaryPointerTapRecognizer` uses `UIEventButtonMaskPrimary` and `UITouchTypeIndirectPointer`, then calls `handleSingleTap:`.
- Re-synced Modebi to the t640 and rebuilt using the previous `build/gfx-device` DerivedData path to avoid repeating the slow full xib path. Build/install passed; launch was blocked only because the phone locked before the launch step:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-input-fix-incremental-install.log
START:Tue Oct 13 21:38:17 CDT 2026
XCODEBUILD_EXIT:0
DEVICES: CJ’s iPhone (2) ... available (paired)
App installed: bundleID systems.paperweight.modebi
INSTALL_EXIT:0
ERROR: Unable to launch systems.paperweight.modebi because the device was not, or could not be, unlocked.
LAUNCH_EXIT:1
END:Tue Oct 13 21:46:26 CDT 2026
```

- Honest status: the input-fix build is installed on the phone. It needs manual launch/unlock validation: verify left-click selection works, tap `Keyboard` after selecting a text field, type a few characters, then tap `End` and confirm the session closes/disconnects. Keep `render_control=not_proven` until that manual input/cleanup proof is recorded.

### 2026-10-13 negotiation analysis vs GNOME Remote Desktop: two concrete causes for `reason=128`

This analysis compared upstream iFreeRDP at FreeRDP `d66f15c` with the current `gnome-remote-desktop` source (`src/grd-session-rdp.c`). The follow-up local integration pass above has been run; device validation is still pending.

1. **GRD requires the Graphics Pipeline, and Modebi did not advertise it.**
   - GRD's post-connect check refuses clients without GFX: `"[RDP] Client did not advertise support for the Graphics Pipeline, closing connection"`.
   - Modebi passed `perf_gfx=NO`. That makes `RDPSession initWithBookmark:` emit `/nsc` and no `/gfx`.
   - The server drops the connection during activation, which is still inside `freerdp_connect`, so iFreeRDP reports `MF_EXIT_CONN_FAILED=128`. RDM advertises GFX by default.
   - **Fixed in Modebi:** `ModebiFreeRDPLauncher.m` now sets `perf_gfx=YES`, which emits plain `/gfx`. `perf_h264` (`/gfx:AVC444`) stays off.
2. **GRD is NLA-only.**
   - GRD sets `RdpSecurity=FALSE`, `TlsSecurity=FALSE` and `NlaSecurity=TRUE`. The `TLS` and `RDP` security modes can never work against GRD; test `NLA` and `Automatic` only.
   - iOS has no Kerberos, so NLA falls back to NTLM, which needs MD4/RC4.
   - *Correction:* `client/iOS/cmake/ExternalFreeRDP.cmake` already builds FreeRDP with `WITH_INTERNAL_MD4=ON` and `WITH_INTERNAL_RC4=ON`, so the `OpenSSL LEGACY provider failed to load` warning is probably harmless and a rebuild is unlikely to be needed. Verify this with step 2 of `docs/next-step-grd-connect.md`.
3. **GRD credentials are separate from the Ubuntu login.** They are set with `grdctl rdp set-credentials` (or in GNOME Settings → Remote Desktop). Modebi must send the same username and password RDM uses.

Diagnostics added to `ModebiFreeRDPDiagnosticSessionViewController.m`. These have not been compiled yet:
- On `sessionWillConnect` and `didFailToConnect` it logs the negotiation settings: port, the RDP/TLS/NLA/EXT security flags, gfx/nsc/rfx, and whether username, domain and password are set. Values are never logged.
- On failure it logs `freerdp_get_last_error` (code, name and description). This uses an `RDPSession` category that reads the protected `_freerdp` ivar.
- The on-screen failure text now shows the real FreeRDP error instead of the Tailscale hint.

**Next device test:** build and install, then connect to potna `:3390` with Security=`NLA`, then `Automatic`. Pull `Documents/ModebiRDPDebug.log`.
- Full runbook and decision table: `docs/next-step-grd-connect.md`.

### Modebi launcher bridge — installed on iPhone; runtime reaches iFreeRDP session path

- Added the first real Modebi → iFreeRDP UIKit launcher bridge:
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.h`
  - `apps/ios/Modebi/RDP/Bridge/ModebiFreeRDPLauncher.m`
  - `apps/ios/Modebi/RDP/ModebiFreeRDPSessionLauncher.swift`
- `ModebiFreeRDPLauncher` maps `FreeRDPBookmarkDraft` fields into upstream iFreeRDP `ConnectionParams`/`ComputerBookmark`, creates `RDPSession`, and presents `RDPSessionViewController` from the SwiftUI shell.
- `ModebiAppState` now wires `ConnectionCoordinator` to `FreeRDPAdapter` + `ModebiFreeRDPSessionLauncher` for app runtime instead of the fake client.
- Added `MODEBI_RDP_AUTOLAUNCH_*` runtime-smoke environment support in `RootView` so `devicectl` launches can exercise the bridge without typing into the phone.
- Updated `apps/ios/project.yml` to wire the Swift/Objective-C bridging header, include the minimal upstream iFreeRDP Objective-C sources/resources, and link staged FreeRDP/iFreeRDP frameworks from the external t640 checkout.
- Kept FreeRDP external under `/Users/bud-diaz/freerdp-ios-spike/FreeRDP`; did not vendor it into Modebi.
- External checkout patch notes from this pass:
  - retained the earlier nil-session guard/log patch in `BookmarkListController.m`/`RDPSession.m`;
  - added small Objective-C++ compatibility casts in the external iFreeRDP files so Modebi can include those sources directly;
  - disabled Modebi-generated `/gfx:AVC444` for the smoke run after FreeRDP rejected that flag in the embedded path.
- Local validation after bridge updates:

```text
python3 scripts/validate_structure.py -> VALIDATION_OK warnings=0
python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

- t640 no-sign bridge build passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-launcher-autolaunch-nosign-build.log
START:Mon Oct 12 15:18:54 CDT 2026
XCODEBUILD_EXIT:0
END:Mon Oct 12 15:21:38 CDT 2026
```

- t640 GUI signed build/install on connected iPhone 14 passed:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-launcher-autolaunch-gui-build-install.log
START:Mon Oct 12 15:24:07 CDT 2026
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/6E48BEB8-E24E-45BF-90F8-4BFADCA478F4/Modebi.app/
INSTALL_EXIT:0
END:Mon Oct 12 15:24:20 CDT 2026
```

- Device runtime smoke with `MODEBI_RDP_AUTOLAUNCH_HOST=127.0.0.1` reached the iFreeRDP session path without crashing:

```text
Launched application with systems.paperweight.modebi bundle identifier.
[ModebiRDPSpike] Autolaunch requested host=127.0.0.1 port=3389
[ModebiRDPSpike] Swift launcher presenting iFreeRDP session host=127.0.0.1 port=3389
[ModebiRDPSpike] ObjC launcher building ComputerBookmark host=127.0.0.1 port=3389
[WARN][com.freerdp.settings] [experimental] enabled GlyphSupportLevel GLYPH_SUPPORT_FULL...
[WARN][com.winpr.utils.ssl] OpenSSL LEGACY provider failed to load, no md4 support available!
[WARN][com.freerdp.core.nego] This build does not support AAD security, disabling.
process list: /private/var/containers/Bundle/Application/6E48BEB8-E24E-45BF-90F8-4BFADCA478F4/Modebi.app/Modebi
```

- Honest status: launcher/install/runtime-smoke proof passed, but real Ubuntu render/control is still not proven because the smoke target was localhost with no RDP server.

### 2026-10-13 black-screen diagnostic evidence

- User reproduced a black screen after submitting credentials to a `100.x.x.x:3390` target. The `100.x.x.x` range strongly suggests a Tailscale endpoint; the iPhone must have Tailscale VPN active and be on the same tailnet for that address to be reachable.
- Added `ModebiFreeRDPDiagnosticSessionViewController` as a small subclass of upstream `RDPSessionViewController` to record RDP lifecycle events into `Documents/ModebiRDPDebug.log` and show a debug overlay on top of the session view.
- Installed overlay diagnostic build on the physical iPhone:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-overlay-diagnostic-gui-build-install.log
START:Tue Oct 13 12:59:19 CDT 2026
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/55862DDA-2B9A-4D41-909F-56E3B6AE48CC/Modebi.app/
INSTALL_EXIT:0
END:Tue Oct 13 13:16:59 CDT 2026
```

- Pulled `Documents/ModebiRDPDebug.log` from the app container after the black-screen repro:

```text
[ModebiRDPDebug] overlayReady file=Documents/ModebiRDPDebug.log
[ModebiRDPDebug] sessionWillConnect
[ModebiRDPDebug] willConnect desktop=1280x720 depth=32 bitmap=0x0 bytesPerRow=0 data=no
[ModebiRDPDebug] didFailToConnect reason=128
[ModebiRDPDebug] didFailToConnect desktop=1280x720 depth=32 bitmap=0x0 bytesPerRow=0 data=no
```

- FreeRDP/iFreeRDP mapping from upstream `client/iOS/FreeRDP/ios_freerdp.h`:

```text
MF_EXIT_CONN_FAILED = 128
MF_EXIT_CONN_CANCELED = 129
MF_EXIT_LOGON_TIMEOUT = 130
```

- Root-cause boundary: this is **not yet a framebuffer/rendering black-frame bug**. `sessionDidConnect` never fires, no bitmap is created, and no redraw events arrive. The session view is presented, then `freerdp_connect(instance)` fails before login/render. Most likely causes now are network reachability to the `100.x.x.x:3390` Tailscale target from the iPhone, wrong host/port, target RDP service unavailable, or credentials/security negotiation failure before connection completion.
- Added a visible-error patch so `MF_EXIT_CONN_FAILED=128` shows a user-facing message instead of a black screen. Local validation passed afterward:

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

- The visible-error build compiled on the t640 but did not install because the iPhone became unavailable to CoreDevice:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-visible-error-gui-build-install.log
START:Tue Oct 13 13:23:00 CDT 2026
XCODEBUILD_EXIT:0
ERROR: CoreDeviceService was unable to locate a device matching the requested device identifier.
INSTALL_EXIT:1
END:Tue Oct 13 13:27:06 CDT 2026
xcrun devicectl list devices -> CJ's iPhone (2) ... unavailable
```

- User then confirmed RDM on the same iPhone connects to `potna` successfully over Tailscale. That means the general iPhone→Tailscale→host RDP path is viable, so Modebi/iFreeRDP should be compared against RDM's connection/security settings rather than assuming network outage.
- Confirmed live on `potna` that Tailscale and the target RDP service are up:

```text
HOSTNAME=potna
DATE=2026-10-13T16:07:06-05:00
tailscaled.service: active, enabled
Status: Connected; bud-diaz@github; 100.114.196.114 fd7a:115c:a1e0::ad34:c473

tailscale status --self: potna linux present on tailnet
tailscale status: iphone-14 iOS visible/idle on tailnet
tailscale ping iphone-14: pong via DERP(ord), then pong via direct IPv6 path

ss -ltnp:
LISTEN *:3390 users:(("gnome-remote-de",pid=21090,fd=19))
LISTEN *:3389
```

- Therefore the current `didFailToConnect reason=128` repro is **not** explained by Tailscale being down on potna, potna being absent from the tailnet, the iPhone being absent from the tailnet, or potna not listening on `3390`. Continue treating the failure as Modebi/iFreeRDP-specific connection negotiation/certificate/auth/security-mode behavior versus RDM.
- Added an explicit Modebi security selector and wired it through Swift → Objective-C → iFreeRDP bookmark params:
  - `Automatic` = upstream iFreeRDP default (`security=0`)
  - `RDP` = `/sec:RDP` (`security=1`)
  - `TLS` = `/sec:TLS` (`security=2`)
  - `NLA` = `/sec:NLA` (`security=3`)
  - Added `MODEBI_RDP_AUTOLAUNCH_SECURITY` for scripted runs.
- Security-mode build installed on the physical iPhone:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-security-modes-device-retry.log
START:Tue Oct 13 14:57:13 CDT 2026
DEVICES_BEFORE: CJ's iPhone (2) ... available (paired)
XCODEBUILD_EXIT:0
App installed: bundleID systems.paperweight.modebi
installationURL: file:///private/var/containers/Bundle/Application/173DAE2D-970A-4C86-B1C3-854E5E6A69F8/Modebi.app/
INSTALL_EXIT:0
END:Tue Oct 13 15:04:17 CDT 2026
```

- Remote launch immediately after install was denied because the iPhone was locked:

```text
Unable to launch systems.paperweight.modebi because the device was not, or could not be, unlocked.
```

- Next verification (superseded by the 2026-10-13 negotiation analysis above): unlock the iPhone, open Modebi manually, connect to `[REDACTED]:3390`, and test Security modes `NLA` then `Automatic`. GRD rejects `TLS` and `RDP` by design.

### Modebi-side FreeRDP adapter seam started — local structural gate PASS

- Added a non-vendored Modebi adapter seam for the next iFreeRDP bridge:
  - `apps/ios/Modebi/RDP/FreeRDPBookmarkDraft.swift`
  - `apps/ios/Modebi/RDP/FreeRDPAdapter.swift`
- The adapter implements `RDPClient`, builds a transport-neutral bookmark/session draft from `RDPConnectionProfile`, fails closed while no real iFreeRDP launcher is linked, and keeps certificate policy explicit (`prompt`, pinned SHA-256, or spike-only unverified mode).
- Extended `apps/ios/ModebiTests/RDPClientContractTests.swift` with contract coverage for bookmark draft creation and engine-unavailable fail-closed behavior.
- Updated `scripts/validate_structure.py` so the local structural gate now checks the FreeRDP adapter seam.
- Remote t640 status initially: ICMP ping to `192.168.77.2` passed, but SSH probe timed out during banner exchange. After Bud booted macOS on the t640, direct-link SSH worked and the seam was synced/built there.
- t640 validation after sync:
  - `/usr/bin/python3 scripts/validate_structure.py` passed with `VALIDATION_OK warnings=1` (`PyYAML unavailable`, so textual YAML checks only on macOS).
  - `/usr/bin/python3 scripts/validate_freerdp_spike.py` passed with `FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven`.
  - `xcodegen generate` recreated `Modebi.xcodeproj`.
  - `xcodebuild -list -project Modebi.xcodeproj` listed `Modebi` and `ModebiTests` targets/scheme.
  - Unsigned generic iPhoneOS build passed over SSH with `CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO`; log: `/Users/bud-diaz/modebi/apps/ios/modebi-adapter-iphoneos-nosign-build-quiet.log`, `XCODEBUILD_EXIT:0`.
  - Generic iOS Simulator `build-for-testing` passed; log: `/Users/bud-diaz/modebi/apps/ios/modebi-adapter-build-for-testing-quiet.log`, `XCODEBUILD_EXIT:0`.

### Phase 2 RDP engine spike — FreeRDP buildability validated, render/control still open

- Selected upstream FreeRDP/iFreeRDP iOS client as the first real RDP engine candidate.
- Bootstrapped the t640 over direct Ethernet `192.168.77.2` with user-local tools required for the FreeRDP iOS build:
  - CMake `4.4.4` under `~/.local/opt/cmake-4.4.4-macos-universal`
  - `pkgconf`/`pkg-config` `3.0.8` under `~/.local/bin`
- Cloned upstream FreeRDP to `/Users/bud-diaz/freerdp-ios-spike/FreeRDP` at commit `d66f15c`.
- Applied a local spike-only FreeRDP patch in the external checkout: `client/iOS/cmake/ExternalDeps.cmake` needs `include(ExternalProject)` before `ExternalProject_Add` under CMake 4.4.4.
- Validated the real iFreeRDP iOS build path on the t640:
  - x86_64 iOS Simulator app: **PASS** with `** BUILD SUCCEEDED **` and `Debug-iphonesimulator/iFreeRDP.app`.
  - unsigned arm64 iPhoneOS app: **PASS** with `Debug-iphoneos/iFreeRDP.app/iFreeRDP: Mach-O 64-bit executable arm64`.
- Evidence is recorded in `docs/rdp-spike.md`.
- Added repeatable runbook/script:
  - `scripts/t640/stage-freerdp-ios-spike-runbook.py`
  - `scripts/validate_freerdp_spike.py`
- Local validation currently passes:

```bash
python3 scripts/validate_structure.py
python3 scripts/validate_freerdp_spike.py
```

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

Current honest status: FreeRDP/iFreeRDP is buildable for simulator and unsigned arm64 iPhoneOS on the t640. This still is **not** a real RDP render/control proof: no RDP server was connected, no screen was rendered, and no input was tested yet. Next meaningful step is a narrow Modebi adapter spike behind `RDPClient`, then a signed install/launch/connection test from the Mac console session.

### Phase 0 foundation

- Created repo README and architecture/security/test docs.
- Created host compatibility matrix.
- Created RDP spike tracking doc.
- Created t640 iOS build runbook.
- Created Linux-safe XcodeGen SwiftUI scaffold.
- Created structural validation script: `scripts/validate_structure.py`.

### Phase 1 RDP POC scaffold

- Added initial RDP boundary:
  - `apps/ios/Modebi/RDP/RDPModels.swift`
  - `apps/ios/Modebi/RDP/RDPClient.swift`
  - `apps/ios/Modebi/RDP/FakeRDPClient.swift`
  - `apps/ios/ModebiTests/RDPClientContractTests.swift`
- Added minimal Desktop surface and input controls:
  - `apps/ios/Modebi/Features/Desktop/DesktopView.swift`
  - `apps/ios/Modebi/Features/Desktop/DesktopToolbar.swift`
  - `apps/ios/Modebi/Features/Desktop/InputMode.swift`
- Added connection lifecycle coordinator:
  - `apps/ios/Modebi/Services/ConnectionCoordinator.swift`
  - `apps/ios/ModebiTests/ConnectionCoordinatorTests.swift`
- Updated `ModebiAppState` to hold `inputMode` and `connectionCoordinator`.
- Added t640 RDP adapter/test runbook:
  - `scripts/t640/stage-rdp-spike-runbook.py`
- Updated `docs/rdp-spike.md` with Phase 1 scaffold evidence and t640 validation evidence.

## Mac/iPhone validation performed on 2026-10-12

Target reached over direct Ethernet fallback:

- t640 direct IP: `192.168.77.2`
- Remote host: `buds-MacBook-Pro.local`
- macOS: `15.7.9 (24G830)`
- Xcode: `26.3` build `17C529`
- Swift: `6.2.4`
- XcodeGen: installed user-local as `~/.local/bin/xcodegen`, version `2.46.0`
- Connected device: `CJ’s iPhone (2)`, iPhone 14 (`iPhone14,7`)
- Xcode destination ID: `00008110-000974400A23A01E`
- devicectl/CoreDevice ID: `D06B2531-DB9A-56C5-9264-B81F4935BFE5`
- Signing team: `6PA43G2WVX`, same Apple team used by Paper Holster

LAN IP `10.0.0.141` was unreachable; direct Ethernet worked.

### Successful commands/gates

```bash
rsync /home/bud/modebi/ bud-diaz@192.168.77.2:~/modebi/
cd ~/modebi/apps/ios
~/.local/bin/xcodegen generate
xcodebuild -list -project Modebi.xcodeproj
```

Observed output included:

```text
Created project at /Users/bud-diaz/modebi/apps/ios/Modebi.xcodeproj
Information about project "Modebi":
    Targets:
        Modebi
        ModebiTests
    Schemes:
        Modebi
```

### Desktop command staged on the Mac

The final device validation command is staged here:

```text
/Users/bud-diaz/Desktop/Run Modebi iPhone 14 Xcode Test.command
```

It writes its log here:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-iphone14-xcodebuild-test.log
```

### Issues found and fixed during Mac/iPhone validation

1. Test target lacked Info.plist generation.
   - Fixed in `apps/ios/project.yml` with `GENERATE_INFOPLIST_FILE: YES` and `PRODUCT_BUNDLE_IDENTIFIER: systems.paperweight.modebi.tests`.
2. Asset catalog expected missing `AppIcon` set.
   - Fixed in `apps/ios/project.yml` with `ASSETCATALOG_COMPILER_APPICON_NAME: ""` until a real app icon set exists.
3. Swift 6 actor isolation rejected main-actor `ConnectionCoordinator` initialization from `ModebiAppState`.
   - Fixed by marking `ModebiAppState` as `@MainActor`.
4. Swift 6 sendability rejected calls through non-Sendable `any RDPClient`.
   - Fixed by marking `RDPClient` as `@MainActor`.
5. Swift Testing macro expansion accessed main-actor fake client state from a nonisolated test type.
   - Fixed by marking `RDPClientContractTests` as `@MainActor`.
6. First iPhone command used the devicectl/CoreDevice ID, which `xcodebuild` rejected.
   - Fixed command file to use Xcode destination ID `00008110-000974400A23A01E`.
7. First iPhone install attempt failed with `MissingBundleExecutable` because the hand-written app `Info.plist` lacked executable/package metadata.
   - Fixed in `apps/ios/Modebi/Info.plist` with `CFBundleExecutable=$(EXECUTABLE_NAME)` and `CFBundlePackageType=$(PRODUCT_BUNDLE_PACKAGE_TYPE)`.

### Latest device test result: PASS

Latest checked log:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-iphone14-xcodebuild-test.log
```

The device build/test succeeded on the connected iPhone 14.

Key evidence:

```text
CodeSign /Users/bud-diaz/modebi/apps/ios/build/device/Build/Products/Debug-iphoneos/Modebi.app
Signing Identity: "Apple Development: Cejaurrie Roberts (P26D4P49HS)"
Provisioning Profile: "iOS Team Provisioning Profile: *"
```

```text
Test run with 5 tests in 2 suites passed after 0.001 seconds.
** TEST SUCCEEDED **
```

The five passing Swift Testing tests were:

- `ConnectionCoordinatorTests.connectMovesThroughConnectedState()`
- `ConnectionCoordinatorTests.foregroundReconnectsAfterTransientFailure()`
- `ConnectionCoordinatorTests.forceDisconnectClearsUserIntent()`
- `RDPClientContractTests.fakeClientConnectsAndDisconnects()`
- `RDPClientContractTests.fakeClientRecordsKeyboardShortcutsAndResizeRequests()`

Result bundle:

```text
/Users/bud-diaz/modebi/apps/ios/build/device/Logs/Test/Test-Modebi-2026.10.12_04-06-07--0500.xcresult
```

## Latest local and t640 validation evidence

Commands run from `/home/bud/modebi` after the Modebi-side FreeRDP adapter seam was added:

```bash
python3 scripts/validate_structure.py
python3 scripts/validate_freerdp_spike.py
```

Output:

```text
VALIDATION_OK warnings=0
FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
```

Remote direct-link/t640 validation after Bud booted macOS:

```text
ssh bud-diaz@192.168.77.2: REMOTE_OK, host buds-MacBook-Pro.local, macOS 15.7.9
rsync --delete /home/bud/modebi/ -> /Users/bud-diaz/modebi/
/usr/bin/python3 scripts/validate_structure.py -> VALIDATION_OK warnings=1
/usr/bin/python3 scripts/validate_freerdp_spike.py -> FREERDP_SPIKE_STATUS candidate=FreeRDP commit=d66f15c simulator=pass unsigned_arm64=pass render_control=not_proven
xcodegen generate -> Created project at /Users/bud-diaz/modebi/apps/ios/Modebi.xcodeproj
xcodebuild -list -project Modebi.xcodeproj -> targets Modebi, ModebiTests; scheme Modebi
xcodebuild -quiet -project Modebi.xcodeproj -scheme Modebi -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath build/iphoneos-nosign-quiet CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build -> XCODEBUILD_EXIT:0
xcodebuild -quiet -project Modebi.xcodeproj -scheme Modebi -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/sim-testing-quiet build-for-testing -> XCODEBUILD_EXIT:0
```

Remote log paths:

```text
/Users/bud-diaz/modebi/apps/ios/modebi-adapter-iphoneos-nosign-build-quiet.log
/Users/bud-diaz/modebi/apps/ios/modebi-adapter-build-for-testing-quiet.log
```

## Important constraints

This Linux workstation currently does not have these build tools installed:

- `swift`
- `xcodebuild`
- `xcodegen`
- `cargo`

So local verification is structural only. Do not claim iOS compilation from this Linux machine.

For future iOS build/signing, sync to the t640 Hackintosh and run build commands from Terminal.app in the GUI console session when possible. Codesigning depends on the GUI-unlocked Local Items keychain. See:

- `docs/ios-device-build.md`
- `/home/bud/t640-hackintosh/HANDOFF.md`
- `/home/bud/t640-hackintosh/paper-holster-release-build.md`

## Next work

1. ~~Build the smallest UIKit bridge/launcher.~~ Done (`ModebiFreeRDPLauncher`).
2. Follow `docs/next-step-grd-connect.md`: build and install the GFX + diagnostics change, then test potna with `NLA`/`Automatic`.
3. Act on the `lastError`/`negotiation` log lines according to that runbook's decision table. Avoid a full OpenSSL rebuild loop.
4. Connect to one known Ubuntu RDP target and capture proof of:
   - successful connection lifecycle,
   - first rendered frame,
   - pointer/keyboard input round trip,
   - disconnect/cleanup.
5. Only after real RDP rendering/input is proven should Rust companion work begin.

## Open blockers

- Real RDP rendering/input has not been proven yet; buildability is validated, runtime behavior is not.
- FreeRDP/iFreeRDP has not been installed/launched as a signed app on the connected iPhone from the t640 GUI console session.
- A signed build attempt was started with team `6PA43G2WVX` and bundle id `systems.paperweight.ifreerdp`, but the t640 froze during the Xcode/OpenSSL rebuild path. The Linux side could still ping `192.168.77.2`, and the local Hermes background job was killed. Follow-up avoided rebuilding FreeRDP/OpenSSL and directly signed the already-built app from the Mac GUI session.
- Direct GUI signing/install proof now passes for bundle `com.freerdp.ifreerdp` using team `6PA43G2WVX`:
  - signed app: `/Users/bud-diaz/freerdp-ios-spike/iFreeRDP-signed-direct.app`
  - install result: `App installed`, installation URL under `/private/var/containers/Bundle/Application/.../iFreeRDP-signed-direct.app/`
  - log: `/Users/bud-diaz/freerdp-ios-spike/retry-sign-frameworks-install-ifreerdp-gui.log`
- Direct launch proof now passes after unlocking the iPhone:
  - command: `xcrun devicectl device process launch --device D06B2531-DB9A-56C5-9264-B81F4935BFE5 --terminate-existing com.freerdp.ifreerdp --timeout 30`
  - result: `Launched application with com.freerdp.ifreerdp bundle identifier.`
  - process id: `30996`
  - log/json: `/Users/bud-diaz/freerdp-ios-spike/ifreerdp-launch-unlocked.log` and `/Users/bud-diaz/freerdp-ios-spike/ifreerdp-launch-unlocked.json`
- ~~Real RDP engine has not been linked into Modebi yet.~~ Superseded: iFreeRDP is linked through `ModebiFreeRDPLauncher`. The current blocker is `reason=128` against GRD; see the 2026-10-13 negotiation analysis.
- iFreeRDP crashes when attempting to connect. After the phone was replugged, device crash logs were successfully pulled to the t640 at `/Users/bud-diaz/freerdp-ios-spike/device-crashlogs-20261012-125231/`; relevant files include `iFreeRDP-2026-10-12-120812.ips`, `iFreeRDP-2026-10-12-120852.ips`, and `iFreeRDP-2026-10-12-121001.ips`.
- Crash root cause from all three reports: Objective-C exception `NSInvalidArgumentException`, reason `*** -[__NSArrayM insertObject:atIndex:]: object cannot be nil`. Backtrace points to `-[BookmarkListController tableView:didSelectRowAtIndexPath:]`, specifically the path that creates an `RDPSession` and then adds it to `_active_sessions`. `RDPSession initWithBookmark:` is returning `nil` before a session is pushed/connected, so this is not a FreeRDP protocol/render crash yet; it is an iFreeRDP wrapper crash from adding a nil session.
- Local external-checkout patch applied on the t640 FreeRDP source: `client/iOS/Controllers/BookmarkListController.m` now checks `if (session == nil)`, logs `[ModebiRDPSpike] Failed to create RDP session...`, shows a toast, and returns before `_active_sessions addObject:session`. `client/iOS/Models/RDPSession.m` was also patched to log FreeRDP command-line parse failures. Rebuild/reinstall was attempted but the generated Xcode project again started rebuilding OpenSSL/FreeRDP and exceeded the SSH timeout; do not rerun blindly. Next step is to build only the iFreeRDP app target without re-triggering external OpenSSL, or create a lightweight Xcode wrapper target.
- No real Ubuntu desktop has been rendered/controlled from Modebi yet.
- No Rust companion work has started.
