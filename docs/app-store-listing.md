# GNOMAD App Store listing — draft, not published

## Proposed metadata (English)

- **App name:** GNOMAD’s Not On My Actual Desk
- **Subtitle:** Your Linux desktop, anywhere
- **Primary category:** Productivity (proposed; confirm in App Store Connect)
- **Secondary category:** Utilities (proposed, if available and appropriate)
- **Keywords (proposed, 98/100 characters):** ubuntu,rdp,remote,terminal,files,gnome,wayland,computer,access,vpn,lan,host,monitor,display,screen

The full name is exactly 30 characters including the curly apostrophe and has **no trailing period**. Do not silently substitute a straight apostrophe or add punctuation. It is at the App Store name character limit; localized names and copy may need different wording. Confirm category availability, keyword limits, policy fit, and final metadata in App Store Connect. Avoid duplicating words from the name and subtitle (`GNOMAD`, `desk`, `linux`, `desktop`) in keywords; review the final terms for relevance and Apple’s metadata rules.

## Promotional text — draft (170 characters max; 160 used)

Not-Desk gives your iPhone its own dedicated display on your Ubuntu computer. Pair over your LAN or VPN, then use host apps, Files and Terminal from your phone.

## Full description — draft

What desk?

GNOMAD’s Not On My Actual Desk (GNOMAD for short) lets you use your own Ubuntu computer from your iPhone. Not-Desk is the headline feature.

NOT-DESK: A DISPLAY FOR YOUR PHONE
With the optional GNOMAD host companion, Not-Desk creates a dedicated virtual display on your Ubuntu computer for your iPhone. It sits next to your main monitor as an extra screen, instead of mirroring your whole desktop onto a phone. Your main monitor stays as it is, and ending the session restores your original display setup.
• Turn it on in Settings once your host is paired
• Not-Desk is optional; ordinary mirrored RDP is always available as a fallback

HOST APPS, FILES AND TERMINAL
Pair the companion with a short-lived, one-time code generated on your Ubuntu computer. Then you can:
• Browse and launch the apps installed on your computer
• Browse files in your home directory (read-only)
• Open a terminal
Prefer the whole desktop? GNOMAD also connects over RDP, with touch input modes and keyboard shortcuts, and the desktop scales to fit when you rotate your iPhone.

If the companion isn’t installed or can’t be reached, the RDP desktop still works. Features that need the companion, including Not-Desk, show as unavailable instead of pretending to work.

LOCAL NETWORK OR YOUR OWN VPN
GNOMAD connects directly to your computer over your local network or a VPN you manage. There is no GNOMAD cloud relay or public remote-access service, and by default the app refuses hosts outside your LAN or VPN. RDP credentials and the companion pairing token are stored in the iOS Keychain. Never expose RDP or the companion directly to the public internet.

WHAT YOU’LL NEED
• An Ubuntu computer you own, with GNOME on Wayland and GNOME Remote Desktop set up for RDP (tested on Ubuntu 26.04 LTS)
• Your iPhone and computer on the same network, or connected through your own VPN
• For Not-Desk, apps, Files and Terminal: the GNOMAD host companion (amd64 Ubuntu, one active desktop user at a time)

GOOD TO KNOW
GNOMAD is not a Linux emulator or an Ubuntu Touch replacement. Desktop apps stay desktop apps, so they won’t reflow into mobile layouts. New windows may open on your main monitor rather than on the Not-Desk display; the companion includes an optional, best-effort dock placement setting, and you can always move a window across. Features vary with your host and session setup.

## Release gates

- **Not reserved or published:** This file is proposed copy only. Check App Store Connect title availability and Apple’s acceptance before making any availability claim; prior name searches are preliminary, not legal clearance.
- **Rights and policy:** Complete legal/trademark review of GNOMAD and the expanded title, and secure rights/approval for icon and marketing artwork before submission. Confirm screenshots and claims against the shipping build, privacy disclosures, Apple metadata rules, and current host compatibility evidence.
- **Product validation:** Verify the release build’s display name and icon on device, both build paths as applicable, live pairing (`gnomad pair` and retained `modebi pair`), supported host behavior, and upgrade-in-place with saved host/Keychain state before using this description publicly. Do not infer this from a source-only documentation change.
- **Localization:** Review name, subtitle, description, and keywords per storefront. The English name is at the limit and may not fit or be accepted elsewhere.
- **Copy claims verified against the repo (2026-10-21):** Host support is stated as GNOME/Wayland/GNOME Remote Desktop, tested on Ubuntu 26.04 LTS, because the 24.04 rows in `host-compatibility-matrix.md` are still untested. Not-Desk is described as a separate extended display with the original setup restored on end; "sized for your iPhone" and Not-Desk portrait/landscape are not claimed because exact geometry and rotation are not live-verified. The reconnect claim is omitted because background auto-reconnect is unverified on device. Files are described as read-only per the companion capabilities. "Free" and "no account" are not claimed; the repo has no pricing or account statement and the LICENSE is proprietary. Re-verify after each host/iOS change, and before submission confirm pricing, screenshots, privacy policy URL and App Privacy answers.

## App Review notes — draft

**Approach:** the reviewer tests the RDP desktop against a dedicated test host. Companion features (Home apps, Files, Terminal, Not-Desk) are shown in a demo video, because pairing codes last 5 minutes and are single-use (`host/modebid/src/pairing.rs`), so a reviewer cannot pair without us present. A reviewer is also not on our LAN or VPN.

### Reviewer host checklist

- Dedicated throwaway Ubuntu VM (GNOME on Wayland, GNOME Remote Desktop), with its own RDP user and a strong password. Nothing personal on it; firewall allows only RDP.
- Always on for the whole review window and reachable from outside our network. Test from a phone on cellular before submitting.
- Do not run `gnomad pair` against it casually: pairing again replaces the single active companion token.

### Notes text for App Store Connect (fill in the placeholders)

> GNOMAD connects to the user's own Ubuntu computer over RDP. A test host is provided and left running: host `<ADDRESS>`, RDP username `<USER>`, password `<PASSWORD>` (also entered in the Sign-in fields).
>
> To test: add a host with the address above and the RDP credentials. Because the test host is not on a local network, turn on "Allow connecting outside LAN/VPN" for that machine (the toggle appears for hosts that are not LAN, .local or Tailscale addresses), then connect to see the Ubuntu desktop.
>
> Home apps, Files, Terminal and Not-Desk require the optional host companion. It is paired with a one-time code generated on the host that expires after 5 minutes, so these features are shown in the demo video instead: `<VIDEO LINK>`. The RDP desktop works without the companion.

### Demo video shot list

1. Run `gnomad pair` on the host and enter the code in the app.
2. Home: list and launch a host app; Files (read-only); Terminal.
3. Not-Desk on in Settings, an app used on the phone display, then Not-Desk off with the original display setup restored.
4. Show only behaviour confirmed on the shipping build. New-window placement on the phone display and exact phone geometry are not live-verified.
