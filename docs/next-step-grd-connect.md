# Next step: get Modebi past `reason=128` on potna (GNOME Remote Desktop)

Status: ready to run locally. Created 2026-10-13.

## Goal

Connect Modebi on the iPhone 14 to **potna**: GNOME Remote Desktop (GRD) on Tailscale `100.114.196.114:3390`.

The run is a success when either of these happens:
- the debug log shows `sessionDidConnect` followed by at least one `needsRedraw`; or
- it fails with a precise FreeRDP `lastError` that names the remaining blocker, instead of the generic `reason=128`.

## What changed since the last device run (commit `fix(rdp): advertise GFX…`)

- **GFX enabled.**
  - What changed: `ModebiFreeRDPLauncher.m` now sets `perf_gfx=YES`, so iFreeRDP sends `/gfx`.
  - Why: GRD closes any connection whose client doesn't advertise the graphics pipeline (`grd-session-rdp.c`: "Client did not advertise support for the Graphics Pipeline, closing connection"). That disconnect happens inside `freerdp_connect`, so iFreeRDP reports it as `MF_EXIT_CONN_FAILED=128`. RDM advertises GFX by default.
  - `perf_h264` (`/gfx:AVC444`) is still off.
- **Diagnostics.** `ModebiFreeRDPDiagnosticSessionViewController.m` now writes two new lines to `Documents/ModebiRDPDebug.log`:
  - `negotiation …`, logged on connect and on failure. It shows the port, the rdp/tls/nla/ext security flags, gfx/nsc/rfx, and whether user, domain and password are set. Values are never logged.
  - `lastError=0x… name=… description=…`, logged on failure, from `freerdp_get_last_error`.
  - The red on-screen failure banner shows the same FreeRDP error text.
- These changes **have not been compiled yet**. This runbook's build is the first compile.

Notes on what doesn't need fixing:
- GRD is **NLA-only**: it sets `RdpSecurity=FALSE`, `TlsSecurity=FALSE` and `NlaSecurity=TRUE`. Testing `TLS` or `RDP` mode against potna is pointless.
- The `OpenSSL LEGACY provider failed to load, no md4 support available!` warning is **probably harmless**. The iOS superbuild (`client/iOS/cmake/ExternalFreeRDP.cmake`) already builds FreeRDP with `WITH_INTERNAL_MD4=ON` and `WITH_INTERNAL_RC4=ON`, so NTLM doesn't need OpenSSL's legacy provider. Step 2 confirms this.

---

## Step 0: Prereqs on potna

```bash
# Which GRD mode owns :3390, and which RDP username does it expect?
grdctl status --show-credentials          # user "desktop sharing" mode
sudo grdctl --system status               # system "remote login" mode (if enabled)
ss -ltnp | grep -E ':3389|:3390'
```

- GRD RDP credentials are **separate from the Ubuntu login**. Use exactly the username and password RDM uses. If in doubt, reset them:
  `grdctl rdp set-credentials <user> <password>`
- Keep a server log open during the test:

```bash
journalctl --user -u gnome-remote-desktop -f     # desktop-sharing mode
# or: sudo journalctl -u gnome-remote-desktop -f # remote-login mode
```

## Step 1: Sync to the t640

```bash
cd /home/bud/modebi
git pull origin claude/project-onboarding-lu93l9
# scripts/t640/sync-to-t640.sh targets 10.0.0.141. Use the direct link if LAN is down:
rsync -az --delete --exclude '.git/' --exclude 'apps/ios/Modebi.xcodeproj/' --exclude 'apps/ios/build/' \
  /home/bud/modebi/ bud-diaz@192.168.77.2:~/modebi/
```

## Step 2: Pre-build sanity checks on the t640 (SSH is fine)

```bash
cd ~/modebi
/usr/bin/python3 scripts/validate_structure.py
/usr/bin/python3 scripts/validate_freerdp_spike.py

B=~/freerdp-ios-spike/FreeRDP/build/ios-device-nosign.client.build
# Internal MD4/RC4 should be ON (so NTLM/NLA doesn't depend on the OpenSSL legacy provider)
grep -rn "WITH_INTERNAL_MD4\|WITH_INTERNAL_RC4" $B/freerdp-prefix/src/freerdp-build/CMakeCache.txt \
  || find $B -name config.h -path '*winpr*' | xargs grep -n "INTERNAL_MD4\|INTERNAL_RC4"
# The GFX client channel must be built in
grep -rn "CHANNEL_RDPGFX_CLIENT" $B/freerdp-prefix/src/freerdp-build/CMakeCache.txt
```

Expected: both MD4 and RC4 are `ON`, and `CHANNEL_RDPGFX_CLIENT` is `ON`. Write down anything unexpected, but carry on to the device test anyway; the runtime log decides.

## Step 3: Build and install (Terminal.app on the t640 console, needed for signing)

```bash
cd ~/modebi/apps/ios
LOG=modebi-gfx-diagnostics-build-install.log
DEVICE=D06B2531-DB9A-56C5-9264-B81F4935BFE5
DEVICETL=/Applications/Xcode.app/Contents/Developer/usr/bin/devicectl
{
  echo "START:$(date)"
  ~/.local/bin/xcodegen generate
  xcodebuild -project Modebi.xcodeproj -scheme Modebi -configuration Debug \
    -destination 'generic/platform=iOS' -allowProvisioningUpdates \
    -derivedDataPath build/device build
  echo "XCODEBUILD_EXIT:$?"
  "$DEVICETL" list devices
  "$DEVICETL" device install app --device "$DEVICE" build/device/Build/Products/Debug-iphoneos/Modebi.app
  echo "INSTALL_EXIT:$?"
  echo "END:$(date)"
} 2>&1 | tee "$LOG"
```

If `ModebiFreeRDPDiagnosticSessionViewController.m` fails to compile, check these spots first:

- **`modebiLastError`.** It reads the `@private` `_freerdp` ivar via `class_getInstanceVariable`/`ivar_getOffset` (`<objc/runtime.h>`). If the `__bridge` cast complains under MRC, use a plain `(uint8_t *)self`.
- **FreeRDP settings-key types.** `ModebiSettingPresence` intentionally accepts `size_t` so it does not depend on `FreeRDP_Settings_Keys_String` being exported by the staged FreeRDP headers.
- **Format warnings treated as errors.** Negotiation logging casts `UINT32`/`BOOL` values to `%u`/`%d`-compatible types; keep that pattern for any added fields.

## Step 4: Device test (iPhone unlocked, Tailscale VPN **on**)

Target `100.114.196.114`, port `3390`, with the GRD credentials from step 0.

Test these modes, each in a fresh app launch, in this order:

1. **NLA** (`security=3`)
2. **Automatic** (`security=0`)

Skip TLS and RDP; GRD rejects them by design.

To test manually, open Modebi and enter the host, port, credentials and Security mode. **Accept the certificate prompt.** Rejecting it gives reason `129`, which tells you nothing.

To test from a script, use the autolaunch environment hook. Credentials passed this way are visible in process listings, so use it on the lab device only:

```bash
"$DEVICETL" device process launch --device "$DEVICE" --terminate-existing \
  --environment-variables '{"MODEBI_RDP_AUTOLAUNCH_HOST":"100.114.196.114","MODEBI_RDP_AUTOLAUNCH_PORT":"3390","MODEBI_RDP_AUTOLAUNCH_SECURITY":"3","MODEBI_RDP_AUTOLAUNCH_USERNAME":"<grd-user>","MODEBI_RDP_AUTOLAUNCH_PASSWORD":"<grd-pass>"}' \
  systems.paperweight.modebi
```

The scripted path can't tap "accept" on a certificate prompt; if one appears, accept it on the phone.

## Step 5: Collect evidence

```bash
"$DEVICETL" device copy from --device "$DEVICE" \
  --domain-type appDataContainer --domain-identifier systems.paperweight.modebi \
  --source Documents/ModebiRDPDebug.log --destination ./ModebiRDPDebug-gfx.log
grep -n "negotiation\|lastError\|didFailToConnect\|sessionDidConnect\|needsRedraw" ModebiRDPDebug-gfx.log
```

Also save the GRD journal lines from potna for the same time window.

## Step 6: Decide the next move

| What the log shows | Meaning | Next action |
| --- | --- | --- |
| `negotiation … gfx=0` | The GFX change didn't take effect | Confirm the build picked up the new `ModebiFreeRDPLauncher.m` (re-run xcodegen and a clean build). |
| `sessionDidConnect`, then `needsRedraw` lines | **Render path reached** | Record it in HANDOFF. Move on to the input round trip and disconnect/cleanup proof. |
| `sessionDidConnect`, black screen, no `needsRedraw` | Connected, but the GFX surface isn't drawing | Check the GRD journal for the negotiated codec (progressive/RFX; H264 is off). The next fix is GFX surface/codec handling. |
| `ERRCONNECT_LOGON_FAILURE`, `ERRCONNECT_AUTHENTICATION_FAILED` or `ERRCONNECT_WRONG_PASSWORD` | NLA reached; credentials rejected | Re-set them with `grdctl rdp set-credentials`. Use a bare username with no `DOMAIN\` and an empty domain. Retry. |
| CredSSP/NTLM error, or `ERRCONNECT_SECURITY_NEGO_CONNECT_FAILED` | NLA handshake broke | Only now suspect MD4/RC4. Re-check step 2. If either is OFF, rebuild only the inner `freerdp` ExternalProject with `-DWITH_INTERNAL_MD4=ON -DWITH_INTERNAL_RC4=ON`, not OpenSSL. |
| `ERRCONNECT_TLS_CONNECT_FAILED` | TLS layer, possibly the certificate or TLS version | Make sure the certificate was accepted. Compare with RDM's settings and check the GRD journal. |
| `ERRCONNECT_CONNECT_TRANSPORT_FAILED`, DNS or connect-failed | Transport | Recheck Tailscale on the phone and use the raw `100.x` IP. |
| GRD journal says "Client did not advertise support for the Graphics Pipeline" | GFX still off | Same as the `gfx=0` row. |

## Step 7: Record results

- Add the log excerpt and the outcome to `HANDOFF.md` (top of "Completed") and `docs/rdp-spike.md`.
- Keep `render_control=not_proven` in `scripts/validate_freerdp_spike.py` until you have seen a rendered frame **and** an input round trip.
