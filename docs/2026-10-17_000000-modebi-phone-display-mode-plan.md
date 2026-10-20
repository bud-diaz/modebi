# Phone display mode: a virtual monitor shaped like the iPhone

## Context
Right now GNOME Remote Desktop (GRD) on potna runs in **mirror** mode. The phone gets the fixed 3840x2160 physical monitor, scaled down to fit (the overlay label reads "Fixed 3840x2160 — scaled to fit, not resized"). Mirror mode ignores client resize requests, so asking for a 9:16 size from the phone can't work on its own. The user's choices:
- **Virtual phone monitor.** Switch GRD to `screen-share-mode=extend`, which makes GRD create a virtual monitor sized to the client. The physical monitor is left alone.
- **Match the iPhone exactly.** Use the phone's real aspect ratio (about 9:19.5 on an iPhone 14) at a touch-friendly scale, and swap width/height on rotation.

## Approach

### 1. Host: `modebid` display-mode service (Rust, `host/modebid/src/display.rs`, new)
- Model it on `session.rs` / `launch.rs`: a `DisplayModeSupport` enum with `detect()`, `status()`, and `reason()`.
  - Detect: is `gsettings` present? Does the schema `org.gnome.desktop.remote-desktop.rdp` have the key `screen-share-mode`? Is GRD active (`systemctl --user is-active gnome-remote-desktop`)? If any check fails, report `unsupported` with the reason.
- Operations go behind a small trait so tests can fake them. This is the same pattern `launch.rs` uses for `gtk-launch`.
  - `enable_phone_mode()`: save the current value to `$XDG_STATE_HOME/modebi/display-restore.json`, run `gsettings set ... screen-share-mode 'extend'`, then restart GRD with `systemctl --user restart gnome-remote-desktop`. The new mode only applies to new connections.
  - `restore()`: write back the saved value (default `mirror-primary`) and restart GRD.
  - On startup, if a restore file exists from a crash and no RDP client is connected, restore it.
- Routes in `lib.rs` `router()`:
  - `GET /v1/display/mode` returns `{status, mode, reason}`.
  - `POST /v1/display/mode` takes `{mode: "phone" | "mirror"}`.
  - Both need a bearer token, like the existing routes.
- Add `display_mode` to the `/v1/capabilities` response.
- Update `shared/api/modebi-openapi.yaml` to match.
- Tests: `host/modebid/tests/display.rs`, using the fake runner. Cover: enable saves and sets the value, restore round-trips, the unsupported reason, and crash recovery.

### 2. iOS client: request the phone's size and follow rotation
- **Initial size.** `sizeForFitScreenForSession:` in `RDPSessionViewController.mm` (and its twin in `apps/ios/Modebi/RDP/Bridge/`) is already the hook used when width/height are 0.
  - In phone mode, return the screen's native pixel size divided by a scale factor. Start with 1170x2532 / 2, which gives 585x1266 logical pixels, then round to even numbers.
  - Also set `FreeRDP_DesktopScaleFactor` / `DeviceScaleFactor` (200%) so GNOME renders the UI at touch size. The `DesktopWidth`/`Height` bounds check in `ios_freerdp.mm:131` already allows this range.
- **Display Control (DISP) channel.**
  - Set `FreeRDP_SupportDisplayControl=TRUE` (and keep `DynamicResolutionUpdate` on).
  - Subscribe to the `ChannelConnected` event for `DISP_DVC_CHANNEL_NAME` and store the `DispClientContext` on the `mfInfo` struct.
  - Add `ios_send_monitor_layout(mfi, w, h, orientation)`, which calls `disp->SendMonitorLayout`.
  - Call it from `viewWillTransitionToSize:` (replacing the deprecated `didRotateFromInterfaceOrientation:`). Debounce for about 300 ms.
  - Check that the FreeRDP build in `scripts/linux-cross` / the `freerdp-patches` already compiles the disp client channel. If it doesn't, enable `CHANNEL_DISP` in the cross-build config.
- **Server-driven resize.** `ios_ui_resize_window` (`DesktopResize`) already exists. Confirm it reallocates the display buffer and re-runs `centerSessionViewInViewport`.
  - Change the overlay label in `ModebiFreeRDPDiagnosticSessionViewController.m:259` to read "Phone display 585x1266" when the size was negotiated. Keep the "Fixed … scaled to fit" text otherwise.
- **Swift side.**
  - Make `FreeRDPAdapter.resize` actually forward the request (through a new bridge callback, like `toggleKeyboard`) instead of only recording it. Update its doc comment.
  - Add a `ModebiCore` client method for `/v1/display/mode` next to the existing capability/launch client.
  - Update `RDPClientContractTests` and `FakeRDPClient`.

### 3. UX flow
- Add a "Phone display" toggle in Settings / the host profile. It's only enabled when capabilities report `display_mode: supported`.
- Connect flow with the toggle on: `POST /v1/display/mode {phone}`, wait for GRD to restart (poll `GET` until `ready`), then open RDP with the phone size.
- On explicit disconnect (End), send `POST {mirror}`. If the app is backgrounded or killed, the host doesn't restore (the session can resume); restoring is a manual Settings action, or happens automatically the next time the phone connects in mirror mode.
- If the companion is unavailable, fall back to today's mirror + scale-to-fit without errors. Basic RDP must keep working without `modebid`.

### 4. Known limitations (to note in `docs/host-compatibility-matrix.md`)
- The virtual monitor *extends* the desktop. Windows already open on the physical monitor stay there. The earlier assumption that new windows always open where the pointer is is **not reliable**: in Bud's live extended-session test, the dock appeared on the phone after enabling Ubuntu Dock's `multi-monitor` setting, but a **fresh** Files launch from that phone dock still opened on the physical primary. GNOME's `Super+Shift+Right` successfully moved Files to the phone; remote rendering and move-window both work, but initial placement does not. No automatic phone-window placement has been verified.
- The `screen-share-mode` change and GRD restart drop any active RDP connection, so the toggle has to happen before connecting.
- Whether GRD honors the client's scale factor on the virtual monitor is unverified. If it doesn't, have `modebid` set the virtual monitor's scale through Mutter's `org.gnome.Mutter.DisplayConfig`. That's a follow-up, only if needed.

## Critical files
- `host/modebid/src/display.rs` (new), `host/modebid/src/lib.rs`, `host/modebid/tests/display.rs` (new), `shared/api/modebi-openapi.yaml`
- `apps/ios/ModebiLinuxApp/Sources/ModebiRDPBridge/{RDPSessionViewController.mm, RDPSession.mm, ios_freerdp.mm, ios_freerdp_ui.mm, ModebiFreeRDPDiagnosticSessionViewController.m}`, plus the mirrored copies under `apps/ios/Modebi/RDP/Bridge/`
- `apps/ios/ModebiCore/Sources/ModebiCore/RDP/FreeRDPAdapter.swift`, the companion client, and the Settings feature in `ModebiUI`
- `docs/host-compatibility-matrix.md`, `HANDOFF.md`

## Verification
- `cargo test -p modebid` (new display tests) and `python3 scripts/validate_structure.py` / the existing script tests, all here on Linux.
- On potna:
  - `curl` `POST /v1/display/mode {phone}`, then `gsettings get org.gnome.desktop.remote-desktop.rdp screen-share-mode` should print `'extend'`.
  - After `{mirror}`, it should print `'mirror-primary'`.
- On the iPhone 14 (Linux-cross build):
  - Connect with Phone display on. The overlay should show a portrait size and potna's physical monitor should be unchanged.
  - Rotate the phone. The overlay should show the swapped size and the GNOME layout should reflow.
  - Press End. The setting should be restored.
- Record the result as a dated entry in the compatibility matrix ("Dynamic resize" column).
