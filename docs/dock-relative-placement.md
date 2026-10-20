# GNOMAD dock-relative window placement (opt-in)

The GNOMAD host package includes a **GNOMAD-owned** GNOME Shell extension (`gnomad-dock-placement@gnomad`). It is installed as a system extension but **not enabled by the package**. No Ubuntu Dock files, GNOME global window-placement settings, or compositor binaries are patched. The Rust host CLI (`gnomad` / `modebi`) controls the extension for the logged-in desktop user:

```sh
gnomad dock-placement status
gnomad dock-placement enable
gnomad dock-placement disable
```

After first installing/upgrading the package, **log out and back in** so GNOME Shell discovers the extension before running `enable`; there is no safe live Shell reload on the tested Wayland desktop. Do not log out while remotely using the phone display unless someone can sign back in at the host. Enabling changes only the current desktop user's Shell extension state; pairing and RDP work without it. If you see a GNOME version mismatch, disable it and report the distro/Ubuntu Dock version rather than forcing a load.

## Scope / behavior

- Requires Ubuntu Dock's app icons, GNOME Shell's `Meta-0` virtual connector, and **exactly two** active monitors. A phone virtual display with a different connector name is currently unsupported, not guessed.
- Only a left-button press on a dock **application** icon records a five-second request. A matching **new, normal, non-transient** app window is corrected to that icon's monitor if GNOME placed it elsewhere. Already-correct windows, existing windows merely activated by a dock click, dialogs, unrecognized apps, and windows opened through GNOMAD's `gtk-launch` API are not moved.
- A second tap of the same app before its first window arrives is ambiguous and cancels correction. Disconnects, changed monitor indexes, other apps, or timeouts fall back to GNOME's default behavior. This is best-effort correlation, not a compositor launch token; unrelated same-app windows created immediately after a dock tap could still be misattributed. Disable the feature if that tradeoff is unacceptable.
- Without `Meta-0`, other display modes remain unchanged. Ubuntu Dock source internals (`dashtodockContainer`, icon's `monitorIndex`, `app.get_id()`) are dependencies and may change between GNOME/Ubuntu releases. Metadata lists GNOME Shell 46–50 for discovery; only GNOME 50.1 / Ubuntu Dock on the development host was inspected, and **no live enabled correction has been verified**.

To validate manually after installing and opting in: reconnect extended Phone Display, open *new* Files windows with a phone-dock tap and a physical-dock Shift-click, and verify each appears on the tapped dock's screen. Force a wrong-monitor placement separately before claiming the correction path itself has been proven. Disable via `gnomad dock-placement disable` to revert immediately. The pure matching/placement policy is tested with `node --experimental-default-type=module --test scripts/tests/test_dock_placement.mjs`; the package smoke test is `python3 -m pytest scripts/tests/test_gnomad_host_cli.py`.
