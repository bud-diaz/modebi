# GNOMAD App Store listing — draft, not published

## Proposed metadata (English)

- **App name:** GNOMAD’s Not On My Actual Desk
- **Subtitle:** Your Linux desktop, anywhere
- **Primary category:** Productivity (proposed; confirm in App Store Connect)
- **Secondary category:** Utilities (proposed, if available and appropriate)
- **Keywords (proposed, 98/100 characters):** ubuntu,rdp,remote,terminal,files,gnome,wayland,computer,access,vpn,lan,host,monitor,display,screen

The full name is exactly 30 characters including the curly apostrophe and has **no trailing period**. Do not silently substitute a straight apostrophe or add punctuation. It is at the App Store name character limit; localized names and copy may need different wording. Confirm category availability, keyword limits, policy fit, and final metadata in App Store Connect. Avoid duplicating words from the name and subtitle (`GNOMAD`, `desk`, `linux`, `desktop`) in keywords; review the final terms for relevance and Apple’s metadata rules.

## Promotional text — draft (170 characters max; 162 used)

Not-Desk gives your iPhone its own dedicated Ubuntu display, sized for your phone. Pair over your LAN or VPN, then run host apps, browse files and use a terminal.

## Full description — draft

What desk?

GNOMAD’s Not On My Actual Desk (GNOMAD for short) puts your own Ubuntu computer on your iPhone, and Not-Desk is the way to do it.

NOT-DESK: A DISPLAY JUST FOR YOUR PHONE
Not-Desk creates a dedicated display on your Ubuntu computer, sized for your iPhone. It’s a real extra screen next to your main one, so you aren’t squeezing a 4K monitor onto a 6-inch screen. Open what you want on it and use it from your phone while your main monitor stays as it is.
• A display that fits your iPhone, in portrait or landscape
• Touch input modes and keyboard shortcuts
• Reconnects after a dropped connection
• Switch to the full desktop at any time

MORE THAN A SCREEN
Install the free GNOMAD host companion on your Ubuntu computer and pair it with a short-lived, one-time code. Then you can:
• Browse and launch the apps installed on your computer
• Browse files in your home directory
• Open a terminal
Prefer the whole desktop? GNOMAD also connects over RDP and shows your Ubuntu desktop as it is.

If the companion isn’t installed or can’t be reached, the RDP desktop still works. Features that need the companion, including Not-Desk, show as unavailable instead of pretending to work.

PRIVATE BY DESIGN
GNOMAD connects directly to your computer over your local network or a VPN you manage. There is no GNOMAD cloud relay and no account to create. Your RDP credentials and pairing token are stored in the iOS Keychain. Never expose RDP or the companion directly to the public internet.

WHAT YOU’LL NEED
• An Ubuntu computer you own, with RDP configured (Ubuntu 24.04 LTS with GNOME on Wayland is the first supported setup)
• Your iPhone and computer on the same network, or connected through your own VPN
• For Not-Desk, apps, Files and Terminal: the GNOMAD host companion (amd64 Ubuntu)

GOOD TO KNOW
GNOMAD is not a Linux emulator or an Ubuntu Touch replacement. Desktop apps stay desktop apps, so they won’t reflow into mobile layouts. Features vary with your host and session setup.

## Release gates

- **Not reserved or published:** This file is proposed copy only. Check App Store Connect title availability and Apple’s acceptance before making any availability claim; prior name searches are preliminary, not legal clearance.
- **Rights and policy:** Complete legal/trademark review of GNOMAD and the expanded title, and secure rights/approval for icon and marketing artwork before submission. Confirm screenshots and claims against the shipping build, privacy disclosures, Apple metadata rules, and current host compatibility evidence.
- **Product validation:** Verify the release build’s display name and icon on device, both build paths as applicable, live pairing (`gnomad pair` and retained `modebi pair`), supported host behavior, and upgrade-in-place with saved host/Keychain state before using this description publicly. Do not infer this from a source-only documentation change.
- **Localization:** Review name, subtitle, description, and keywords per storefront. The English name is at the limit and may not fit or be accepted elsewhere.
- **Copy claims to verify:** the companion is described as free with no account required; confirm against distribution and pricing. Confirm the Ubuntu 24.04 / GNOME on Wayland line against `host-compatibility-matrix.md`, Not-Desk behaviour on single-monitor and headless hosts, and portrait/landscape for Not-Desk specifically. Screenshots should lead with Not-Desk.
