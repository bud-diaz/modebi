# Phone-display geometry: investigation and safe next gate (2026-10-20)

## What was observed, without changing the display

The prior live hand-built `ApplyMonitorsConfig` call crashed GNOME Shell, ejecting the local session to GDM (HANDOFF.md). The journal confirms **`GNOME Shell crashed with signal 11` at 2026-10-20 02:23:05 -05:00**. There is not enough evidence to attribute the segmentation fault to a particular field of that call; no reproducible payload or backtrace is preserved here. Do not replay it.

Read-only `/usr/bin/python3 /usr/bin/gdctl show` and `scripts/ubuntu/probe-display-topology.py` both report one current physical output, `HDMI-2`, `3840x2160@30.000`, scale ~2.6667, normal transform, primary. The mode advertises scale 3.75. GRD is currently `screen-share-mode='mirror-primary'`. **No virtual output exists in this snapshot**, so no conclusion about its connector, modes, scales, primary flag, or dock behavior is possible yet. The probe calls only `GetCurrentState` and has a 5-second timeout. In this shell, bare `gdctl` uses the Hermes venv Python and fails importing `gi`; invoke it via `/usr/bin/python3 /usr/bin/gdctl`.

The installed GNOME `gdctl` implementation is the native utility for display config: `show`, and `set` with explicit `--monitor`, `--mode`, `--scale`, `--transform`, `--primary`, `--logical-monitor`, plus `--verify` (configuration validation, **still sends ApplyMonitorsConfig**) and default temporary apply. The D-Bus payload comprises **all logical monitors**, their origins, modes, scales, transforms and primary flags, and a fresh serial. A one-off partial hand-written tuple is not a safe substitute. `gdctl set` is **not cleared for use on Bud's live screen**, even with `--verify`, until a separate test/recovery gate is agreed.

Ubuntu Dock's read-only settings currently say `multi-monitor false`, `preferred-monitor-by-connector 'primary'`, `preferred-monitor -2`. This is a plausible explanation for a missing dock on an extended virtual output, **not a proven causal diagnosis**. Making the virtual output primary might move the dock, but also moves primary-screen behavior away from HDMI-2 and does not itself change RDP framebuffer size or rotate the virtual output. A dock preference that renders it on all monitors is a lower-risk experiment, but it has **not** been changed/tested here.

## Geometry and hypothesis gates

- GRD `extend` controls whether the RDP client gets a separate output. RDP connection/display-control requests determine its framebuffer; changing Mutter's primary flag cannot by itself set its resolution. Capture the final settled RDP bitmap, not the initial transient size.
- A 3840×2160 mode rotated 90°/270° has a 2160×3840 logical orientation **before scale**; a label of `3840x2160` together with “Portrait Right” is ambiguous about pixel orientation. Confirm whether Bud means a portrait *phone framebuffer* (likely 2160×3840), or a landscape framebuffer with rotated content, and check what the RDP virtual output actually advertises while connected. Do not force the physical HDMI output into portrait just to satisfy phone geometry.
- `375%` is a **Mutter logical-monitor scale** (3.75); RDP's client DesktopScaleFactor/DeviceScaleFactor is separate. The physical HDMI mode advertises 3.75, but virtual-output support has not been measured. GNOMAD intentionally halves its requested phone pixel buffer and currently uses RDP scale factor 100 after the last on-device fix. Do not layer another 200% hint on top.
- The dock claim can be falsified independently: if the normal extended phone session exists and the dock is absent while `multi-monitor=false`, a reversible **dock-only** change/test can be discussed first, with the exact old setting saved. Only if that fails should virtual-primary be considered. Neither requires changing physical HDMI mode or scale.

## Read-only next step

When Bud voluntarily connects using the **already-installed** Phone Display setting (normal GRD `extend` flow, not a direct D-Bus mutation), run before, during, and after the connection:

```sh
/usr/bin/python3 scripts/ubuntu/probe-display-topology.py
/usr/bin/python3 /usr/bin/gdctl show
```

Record the new connector, current mode and available scales, logical primary/transform/position, actual phone framebuffer/bitmap after settling, and a screenshot of the dock. If the virtual monitor is absent from Bud's DisplayConfig even during the extended session, stop: this method cannot target it. Reading the topology does not prove a future apply will be safe.

## Mutating experiments — not authorized or performed here

First, agree on a local recovery path with Bud at the machine (physical screen and keyboard usable, no unsaved work, clear reconnect/login plan), a saved *complete* baseline topology, and a timed rollback independent of the controlling RDP session. Never do a live hand-crafted `gdbus ApplyMonitorsConfig`. Try only one variable at a time: dock preference (lowest risk) before primary promotion; display scale/mode/transform only on a sacrificial separate compositor or equivalent low-stakes test fixture. Restore a setting only if this experiment owned it; don't overwrite intervening changes. Require an explicit opt-in before any live display-config apply or automated on-connect/off-disconnect geometry. Verify HDMI-2 and the settled phone framebuffer after each test, not only return codes. If the compositor crashes or the physical screen disappears, stop all experiments and use the local recovery path.

**Status:** read-only inventory and offline probe tests done; exact-resolution/orientation, virtual-primary, dock-on-phone, and rollback remain **unverified**. No host setting, app binary, or phone installation changed in this investigation.

## 2026-11-07 update: opt-in "Rotate · this monitor" for Not-Desk

Not-Desk now lets the user choose between **Extend** (the default; GRD
`extend`, unchanged) and **Rotate · this monitor** when they turn it on. Rotate
keeps GRD in `mirror-primary` and rotates the physical primary 90° for the
session. It is the mutating path this note gated, so it is built to those
gates (`host/gnomadd/src/rotate.rs`):

- Uses `gdctl` only -- never a hand-built `ApplyMonitorsConfig`. Every
  monitor field is restated from a fresh read; only the primary's transform
  changes. `--verify` first; real apply only if it passes; never
  `--persistent`; no retry.
- Single-monitor layouts only (rotating one of several would change its
  logical size and overlap neighbours). Refuses if already rotated.
- The complete pre-rotation layout is written to
  `$XDG_STATE_HOME/gnomad/rotate-restore.json` before applying. Restore runs
  on `mirror`/`phone` requests, at gnomadd start-up, and from a watchdog once
  no RDP client has been connected for 60 s. Restore is skipped (and the
  record dropped) if the user changed the rotation meanwhile.
- Every step is logged to `geometry-apply.log`.
- Kill switch: `GNOMAD_PRIMARY_ROTATE=off`; `verify-only` for the first live
  test.

**Not yet tested on a real host.** Before claiming it works: with Bud at the
machine and a local recovery path agreed, run `verify-only` first, then
`apply`; record `gdctl show` + the probe before/during/after; confirm HDMI-2
is byte-identical after disconnect; force-quit the app mid-session and
confirm the 60 s restore; and check what framebuffer GRD streams after the
rotation (expected 2160x3840-ish, unverified).
