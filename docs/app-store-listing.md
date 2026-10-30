# GNOMAD App Store listing — draft, close to submission-ready

**Status (2026-10-30):** the App Store Connect app record for `systems.paperweight.gnomad` now exists and the first build has uploaded successfully via `Release to App Store`. This file is still proposed copy, not a published listing — but it's now meant to be pasted directly into App Store Connect's submission form, field by field, not just read as background.

## Proposed metadata (English)

- **App name:** GNOMAD’s Not On My Actual Desk
- **Subtitle:** Your Linux or Windows desktop, anywhere
- **Primary category:** Productivity (proposed; confirm in App Store Connect)
- **Secondary category:** Utilities (proposed, if available and appropriate)
- **Keywords (proposed):** linux,ubuntu,windows,remote desktop,rdp,computer access,terminal,file browser
- **Copyright:** `2026 Paperweight Systems LLC`
- **Support URL:** `https://paperweighthq.com/gnomad` — confirmed live (resolves to `www.paperweighthq.com/gnomad`, HTTP 200).
- **Marketing URL:** optional; same page works.

The full name is exactly 30 characters including the curly apostrophe and has **no trailing period**. Do not silently substitute a straight apostrophe or add punctuation. It is at the App Store name character limit; localized names and copy may need different wording. Confirm category availability, keyword limits, policy fit, and final metadata in App Store Connect. Avoid duplicating `GNOMAD` in keywords because it already appears in the name; review the final terms for relevance and Apple’s metadata rules. Keywords string above is 79 characters, under the 100-character limit.

## Full description — draft

Reach your own Ubuntu or Windows computer from your iPhone: a native Home for common tasks and an RDP desktop when you need the full screen.

Save a host, connect to its desktop, and choose the input mode that works for you. With the optional host companion (Ubuntu or Windows), discover and launch host apps, browse files in your home directory, and open a terminal. If the companion is unavailable, you can still use the RDP desktop; features that depend on the companion are shown as unavailable rather than pretending to work.

GNOMAD connects over your local network or a VPN you manage. You provide your own computer, its remote-desktop setup, and credentials. Pairing the optional companion requires a short-lived, one-time code generated on that computer. GNOMAD does not provide a cloud relay or public remote-access service. Do not expose RDP directly to the public internet.

GNOMAD is not a desktop emulator or a replacement for your computer. Desktop apps remain desktop apps, and host/session capabilities vary with your setup and platform — for example, Windows hosts mirror your signed-in desktop and cannot interact with the lock screen, UAC prompts, or Ctrl+Alt+Del; see the in-app Setup screen for what's currently supported on each platform. GNOMAD’s Not On My Actual Desk is the expanded name; GNOMAD is the short name you’ll see in the app.

**Why this describes current reality, not aspiration:** Desktop, Home-grid app launch, Terminal, and read-only Files are all live-confirmed working against both an Ubuntu host and a Windows host as of this submission (see `HANDOFF.md`'s 2026-10-26 entries). Windows' own Phone Display / Not-Desk primary-mirror mode is explicitly gated off client-side ("Coming Soon") because live rendering quality isn't there yet — the description above deliberately doesn't claim it.

## Privacy Policy — already live, just use it

**Privacy Policy URL:** `https://paperweighthq.com/gnomad/privacy` — already published ("Last updated: October 2026"), confirmed live (HTTP 200). Paste this directly into App Store Connect's Privacy Policy field; no drafting needed. Its content matches `docs/security.md`'s actual documented behavior (local Keychain storage, no cloud relay, local-only session history, nothing sent to Paperweight Systems) and independently confirms the local-session-history behavior `SessionHistoryStore` actually implements.

One minor, non-blocking gap: the live page's wording still says "Ubuntu computer" / "Ubuntu host companion" throughout, same as this file's description did before this update. Worth a quick wording pass on the website to mention Windows too, same as below — but it's not inaccurate (nothing it says is false for Windows hosts too), so it doesn't need to block submission.

## App Privacy details (App Store Connect's data-collection questionnaire)

Based on the above, the straightforward answers: **"Data Not Collected"** — select that this app does not collect any data, across every category Apple asks about (Contact Info, Health & Fitness, Financial Info, Location, Browsing History, Identifiers, Usage Data, Diagnostics, etc.). This is accurate as long as no crash-reporting/analytics SDK is linked — confirm `apps/ios/Gnomad/project.yml` and the vendored FreeRDP tree don't silently pull one in before answering "none" with confidence.

## App Review notes — the real risk, address this directly

**This is the most likely reason a first submission gets rejected, not the metadata.** GNOMAD only works against a real host on the same LAN/VPN as the device testing it. Apple's reviewer has no such host, and a from-scratch install with nothing paired shows an empty "add a machine" screen — reviewers frequently reject apps they can't meaningfully exercise, unless told clearly why and shown it working.

Mitigation (do this before submitting, not after a rejection):
1. **Record a short screen capture** (60-90s is plenty) from your iPhone: open the app, pair a host (Ubuntu or Windows, your choice), connect to Desktop, launch an app from the Home grid, open Terminal, browse Files. iOS's built-in screen recording is enough.
2. **Host it somewhere reachable without a login** — an unlisted YouTube link is the standard, Apple-reviewer-friendly choice.
3. **Paste into App Review Information → Notes**, something like:

> GNOMAD is a local-network remote-desktop client — it only connects to a computer the user already owns and has set up on their own LAN or VPN, by design (no cloud relay; see the app's description and privacy policy). Because of this, a fresh install has nothing to pair to until a reviewer has their own host available. A demo video showing the full flow (pairing, Desktop, Home-grid app launch, Terminal, Files) against a real host is here: [YouTube link]. Happy to answer any questions or provide further detail.

Also fill in a reviewer contact email/phone in the same section so Apple can reach you directly if they have questions, rather than just rejecting.

## Age rating

Routine questionnaire — GNOMAD has no user-generated content, no social features, no objectionable material. Expect 4+. Answer every category "No"/"None" unless something in the connected remote desktop itself could surface unrated content, which is outside GNOMAD's own control and not typically how Apple scopes this for remote-desktop/utility clients — if unsure, this is a quick thing to sanity-check against similar apps already on the Store (Jump Desktop, Microsoft Remote Desktop) rather than guess.

## Screenshots — you need to provide these, I can't generate them

At minimum, the largest required size (6.9" / iPhone 16 Pro Max class, currently 1320×2868) — App Store Connect will tell you exactly which sizes are mandatory for your target devices. Easiest path: take them directly from the connected iPhone while live-testing (Your Machines, a connected Desktop session, Home grid, Terminal). Reuse the demo-video session above if convenient — same flow, just pause for stills.

## Release gates

- **Not reserved or published:** This file is proposed copy only. Check App Store Connect title availability and Apple’s acceptance before making any availability claim; prior name searches are preliminary, not legal clearance.
- **Rights and policy:** Complete legal/trademark review of GNOMAD and the expanded title, and secure rights/approval for icon and marketing artwork before submission. Confirm screenshots and claims against the shipping build, privacy disclosures, Apple metadata rules, and current host compatibility evidence. `docs/TODO-owner-actions.md` also flags `LICENSE` legal review and finishing `THIRD-PARTY-NOTICES.md` as still open — not submission-blocking, but worth closing out soon after, since the in-app Acknowledgements screen references it.
- **Product validation:** Done, live, this session — not just source-only. Display name/icon confirmed on device; pairing (`gnomad pair`) confirmed live against both an Ubuntu host (potna) and a Windows host (rwmedia); Desktop, Home-grid app launch, Terminal, and Files all confirmed working on both platforms; upgrade-in-place with saved host/Keychain state confirmed across an MSI uninstall/reinstall cycle. See `HANDOFF.md`'s 2026-10-24 through 2026-10-26 entries for the evidence trail.
- **Localization:** Review name, subtitle, description, and keywords per storefront. The English name is at the limit and may not fit or be accepted elsewhere. Not needed for a first English-only submission.
- **Still genuinely blocking a submit click, in order:** (1) screenshots, (2) the App Review demo video + notes. Everything else -- metadata, the privacy policy, Support URL, the build, and the App Store Connect app record itself -- is already in place.
