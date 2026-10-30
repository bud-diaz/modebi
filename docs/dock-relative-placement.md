# GNOMAD dock-relative window placement (enabled by default)

The GNOMAD host package includes a **GNOMAD-owned** GNOME Shell extension (`gnomad-dock-placement@gnomad`). It is installed as a system extension but **not enabled by the package itself** -- `gnomadd` (the already-running per-user daemon) enables it automatically instead, the first time it becomes visible to a logged-in session, and never touches it again afterward. No Ubuntu Dock files, GNOME global window-placement settings, or compositor binaries are patched. The Rust host CLI (`gnomad`) can still check or override the extension for the logged-in desktop user:

```sh
gnomad dock-placement status
gnomad dock-placement enable
gnomad dock-placement disable
```

After first installing/upgrading the package, **log out and back in** so GNOME Shell discovers the extension; there is no safe live Shell reload on the tested Wayland desktop. Do not log out while remotely using the phone display unless someone can sign back in at the host. Once you're back in, `gnomadd` notices the extension is now visible and enables it itself within moments (see `host/gnomadd/src/dock_placement.rs`) -- no manual `enable` needed. If you disable it yourself afterward with `gnomad dock-placement disable`, it stays disabled: `gnomadd` only ever acts once per install (tracked by a marker file, `$XDG_STATE_HOME/gnomad/dock-placement-default-applied`), and never re-enables a choice you made. Enabling/disabling changes only the current desktop user's Shell extension state; pairing and RDP work without it. If you see a GNOME version mismatch, disable it and report the distro/Ubuntu Dock version rather than forcing a load.

## Scope / behavior

This is now an **unconditional** policy, decided fresh at every new window's `first-frame`: it
is no longer tied to Ubuntu Dock or to any click at all. Any newly created window lands on the
phone's monitor while Phone Display is active, regardless of whether it was launched from the
phone's own dock, the physical dock, or GNOMAD's iOS Home-grid app launcher (`gtk-launch`) --
the last of these has no dock click to correlate against, so it was unreachable by the old
design entirely.

- At each new window's `first-frame`, the extension asks Mutter live whether a virtual
  (non-physical) monitor currently exists, by scanning connector names `Meta-0`, `Meta-1`, ...
  up to a generous bound. Mutter assigns these names sequentially for the lifetime of the
  GNOME session and never reuses one, so a Phone Display reconnected several times without a
  logout will not still be `Meta-0` -- the scan, not a hard-coded index, is what makes this
  work on a long-running session or any other GNOMAD host. If none exist, Phone Display isn't
  active and nothing happens.
- If a virtual monitor exists and the window is eligible (`Meta.WindowType.NORMAL`, not
  transient, not skip-taskbar) and not already on that monitor, it is moved there with
  `move_to_monitor()`.
  Dialogs, transient children, utility windows, and windows already on the phone monitor are
  left untouched -- the latter makes repeated connects idempotent, never re-moving a window
  it already placed.
- Pre-existing windows are never touched -- only windows that fire `window-created` after the
  extension is enabled are considered.
- There is no longer any dependency on Ubuntu Dock internals (`dashtodockContainer`, icon
  `monitorIndex`, `app.get_id()`); the policy only ever queries Mutter/Meta APIs.

**Two accepted tradeoffs of this broader policy:**
1. While Phone Display is connected, there's no way to launch a new window onto the *physical*
   monitor on purpose, short of manually moving it back (e.g. with the Super+Shift+Left/Right
   utility-pad button). This is intentional.
2. The eligibility filter (normal + non-transient + non-skip-taskbar) is not a safe proxy for
   "user-launched app window." A system-originated dialog that happens to satisfy all three
   checks -- e.g. a polkit authentication/admin-password prompt -- could get moved onto the
   phone's virtual monitor away from whoever is at the physical keyboard. This is a known,
   accepted risk of the unconditional policy, not a bug.

To validate manually after installing and logging back in: reconnect extended Phone Display,
launch a new app window from (a) the phone's dock, (b) the physical dock, and (c) GNOMAD's iOS
Home grid, and confirm each lands on the phone's monitor. Confirm a window already open
*before* Phone Display connects is never moved, and that reconnecting Phone Display never
re-moves a window already on the phone monitor. If this behavior is ever unwanted live, disable
it immediately with `gnomad dock-placement disable` (or
`gnome-extensions disable gnomad-dock-placement@gnomad`) -- no logout required, and it stays
disabled afterward. The pure eligibility/placement policy is tested with
`node --experimental-default-type=module --test scripts/tests/test_dock_placement.mjs`; the
package smoke test is `python3 -m pytest scripts/tests/test_gnomad_host_cli.py`; the
auto-enable-once behavior is tested with `cargo test -p gnomadd --offline`
(`tests/dock_placement.rs`).
