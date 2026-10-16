# MVP Dogfood Results (Task 6.3)

**Date:** 2026-10-16
**Host:** potna, Ubuntu 26.04 LTS, GNOME Remote Desktop (`*:3390`)
**Device:** Bud's physical iPhone, same session as the Task 6.2 journey in
`docs/host-compatibility-matrix.md`
**Generic baseline:** RDM (Microsoft Remote Desktop), connected directly to
potna with the same host/port/credentials Modebi uses

## Method

Immediately after completing the full Task 6.2 journey in Modebi, Bud
connected RDM to the same host and repeated three of the same core tasks
through the full remote-desktop UI (as a generic RDP client forces you to
do -- there is no native-shell shortcut). Tap counts are approximate, counted
by Bud in the moment, not frame-by-frame video analysis; they're accurate
enough to show the order of magnitude, which is what matters for this gate.

## Results

| Task | Modebi (native) | RDM (generic RDP) | Notes |
| --- | --- | --- | --- |
| Launch Calculator | ~1 tap | ~8 taps | Modebi: tap the Home grid icon, which launches the host app *and* switches to Desktop in one motion. RDM: navigate the remote GNOME desktop by touch to find and open it. |
| Run `pwd` / `uname -a` | ~1 tap to open, then type | ~5 taps to open a terminal app on the remote desktop | RDM's output was **tiny and hard to read** -- native terminal font rendering at full remote-desktop scale on a phone screen, vs. Modebi's native-sized `TerminalView`. |
| Browse home directory | ~1 tap to open | ~6 taps to open a file manager on the remote desktop | Bud **had to zoom in** to read filenames in RDM; Modebi's native `FilesBrowserView` renders at legible native scale directly. |

Tasks not re-tested here (already covered honestly in the Task 6.2 entry,
and not generic-RDP-comparable): background/reconnect (a real regression was
found on Modebi's side this session, see the matrix), explicit
disconnect/reconnect (works on both, not a differentiator), clipboard (broken
on Modebi this session; not tested on RDM for comparison -- out of scope for
this pass).

## Decision gate

The plan's gate: *"If Modebi is not obviously easier for at least app launch
+ terminal/files workflows, do not expand scope. Fix those flows before
adding adaptations or relay."*

**Verdict: yes, obviously easier, for exactly the two workflows the gate
names.**

- **App launch**: ~1 tap vs. ~8 taps. Not a marginal win -- RDM requires
  treating a 390pt-wide phone screen as a full desktop, finding a small
  icon, and double-tap/click-equivalent gestures that a touch screen wasn't
  designed for. Modebi collapses this to the same gesture as launching any
  other iOS app.
- **Terminal/files**: both workflows work on RDM, but the *output* is the
  problem, not the navigation -- desktop-scale UI rendered into a phone-sized
  RDP viewport is small enough that Bud had to zoom to read filenames and
  found terminal text "tiny and hard to read." Modebi's native views render
  at normal mobile text scale because they're native views, not a remote
  framebuffer. This is the core differentiation the whole MVP bet on, and it
  held up under a real side-by-side test, not just inspection.

This does not mean Modebi is problem-free -- the same session found a real
background/reconnect regression and a non-working clipboard (both recorded
in `docs/host-compatibility-matrix.md`'s 2026-10-16 entries). Those are
correctness bugs to fix, not evidence against the scope decision: on the two
specific workflows this gate is about, Modebi still won decisively even
with those bugs present. Proceed; fix the background-reconnect regression
and clipboard before considering either "done," but the scope bet underlying
the whole MVP is validated.
