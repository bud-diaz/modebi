# GNOMAD host on Windows

GNOMAD's Windows host companion targets x64 Windows 10 version 22H2 and Windows 11, including Home editions. It runs as the signed-in user's Scheduled Task at logon, not as a Windows service, because desktop capture and app launch require the interactive session.

## Install

From PowerShell, review the installer source before running it. The release script downloads `gnomad-host-windows-x64.msi` and its `.sha256` sidecar from the `gnomad` release in `bud-diaz/paper-packs`, checks the SHA-256 digest, installs the MSI, registers/starts the current user's `GNOMAD` logon task, then runs `gnomad pair` to print the one-time pairing code:

```powershell
irm https://github.com/bud-diaz/paper-packs/releases/download/gnomad/install.ps1 | iex
```

Do not share the pairing code. To pair another device, run `& "$env:ProgramFiles\GNOMAD\gnomad.exe" pair` in the user's interactive session.

The installer creates one inbound Windows Defender Firewall rule named `GNOMAD`, TCP ports 8765 and 3390, Private profile only, remote addresses restricted to `LocalSubnet`. It does not open these ports on Public networks. MSI removal removes both the per-user logon task and its firewall component.

## Desktop behavior and limits

GNOMAD serves a mirror of the currently logged-in desktop; the PC monitor shows the same activity. It is not an independent virtual desktop. Normal user processes cannot capture or inject input into the secure desktop: UAC consent prompts, Ctrl+Alt+Del, and the lock screen may appear black/frozen or be non-interactive. A SYSTEM helper would be required to change that and is not part of this release.

Windows Pro users may separately enable Microsoft's built-in Remote Desktop (RDP, normally port 3389) instead of GNOMAD's mirrored server. That is a distinct option: Windows Home cannot host Microsoft's built-in RDP server, built-in RDP takes over/locks the console session, and Microsoft-account sign-in requires the account password rather than a Windows Hello PIN. Do not expose either protocol directly to the public internet; use a trusted LAN or user-managed VPN.

### Not-Desk primary mirror (phone-sized stream, not a virtual display)

Before a Not-Desk RDP connection, the iPhone posts one authenticated,
short-lived `POST /v1/desktop/session` request naming the portrait stream
size it wants. If accepted, that single next RDP connection serves a
phone-sized **stream** of the same primary desktop, letterboxed to preserve
aspect ratio, instead of the native monitor resolution. This never creates,
extends, or promotes a Windows display: the physical monitor's resolution,
scaling, orientation, and primary flag are unchanged before, during, and
after the session, and ordinary Desktop connections keep using the native
mirror unchanged. A landscape monitor shown in a portrait stream is
letterboxed, not rotated; GNOMAD never claims otherwise.

The request expires after 30 seconds, is consumed by at most one RDP
connection, and is cleared on disconnect, listener restart, or pairing
rotation -- a stale or unconsumed request can never attach itself to a later
connection. Secure-desktop limits (UAC, lock screen) apply exactly as they do
to the native mirror. The implementation has **not yet been verified on a
physical Windows host and iPhone together**; it is not a release claim of a
usable portrait Windows workspace. See `docs/host-compatibility-matrix.md`
for the dated, observed-device evidence.

## Unsigned beta / SmartScreen

Beta MSI files may be unsigned. Windows SmartScreen can display an unrecognized-app warning. Only proceed if the MSI was obtained from the project release and its SHA-256 sidecar matches. On the warning choose **More info**, verify the publisher is reported as unknown (expected for an unsigned build), then **Run anyway** only if you trust the source. Code signing is a release-readiness gate, not implied by checksum verification.

## Uninstall and validation

Uninstall GNOMAD Host from Installed Apps or with `msiexec /x {product-code}`. Windows Installer removes the task and firewall rule along with the binaries. Verify task and firewall removal on Windows before public release.
