GNOMAD: Product Concept & Feasibility

Status: Planning / concept validation
Version: 0.2
Working title: GNOMAD (mobile + Debian), not a finalized product name
Initial mobile platform: iOS; Android potentially later
Initial host: Ubuntu
Primary remote display protocol: RDP

Executive summary

GNOMAD is a mobile-first remote desktop environment that makes an existing Ubuntu or Windows computer usable from an iPhone through a touch-friendly, iOS-inspired interface. Rather than simply shrinking a desktop to fit a phone, GNOMAD combines conventional RDP with optional host-assisted application discovery, launching, and purpose-built mobile views.

Product promise: Your Ubuntu or Windows desktop, applications, and files, accessible through a mobile-first experience without installing a desktop OS on your phone.

GNOMAD is not an iOS Ubuntu emulator, an Ubuntu Touch replacement, or a claim that arbitrary Linux desktop applications can automatically become responsive mobile apps.

Inspiration and differentiation

• KDE Connect: device integration, clipboard and file workflows.
• Devolutions Remote Desktop Manager: remote connection profiles, RDP and session management.
• Ubuntu Touch: mobile-friendly Linux interaction patterns.
• iOS: familiar home screen, dock, gestures, native input and system integrations.

Existing tools address portions of this concept. GNOMAD’s proposed differentiation is the integrated mobile interaction layer and smooth fallback to a full desktop. The concept is not categorically unprecedented, and a comprehensive competitor or trademark clearance has not been completed.

Confirmed product decisions

|Decision                   |Selected direction                                                                            |
|---------------------------|----------------------------------------------------------------------------------------------|
|Overall interface          |Hybrid mobile and desktop experience (Q1: C)                                                  |
|Session type               |Mirrored **and** independent sessions, where supported (Q2: C)                                |
|App presentation           |Specialized mobile view when available; desktop fallback (Q3: C)                              |
|No-companion capability    |RDP, portrait sizing, touch and keyboard controls; companion unlocks enhanced features (Q4: B)|
|Connectivity               |LAN and user-configured VPN first; integrated remote access later (Q5: D)                     |
|Audience                   |General Linux users **and** developers/homelab owners (Q6: C)                                 |
|Disconnect behavior        |Choose disconnect/preserve, suspend where supported, or terminate (Q7: C)                     |
|Home-screen visual language|iOS-inspired (follow-up Q1: B)                                                                |
|Host count                 |One computer initially; multiple-host support later (follow-up Q2: C)                         |
|iOS integrations           |Broad integration where Apple APIs permit, delivered incrementally (follow-up Q3: A)          |
|Offline capability         |Remote-first, with local access to selected utilities/data (follow-up Q4: B)                  |

Naming: GNOMAD remains a placeholder. Branding, domain checks, app-store availability and trademark clearance are deferred.

Intended user experience

1. Open GNOMAD on an iPhone.
2. Connect to a configured Ubuntu computer over LAN or a secure VPN.
3. Land on an iOS-inspired home screen showing host applications and useful shortcuts when GNOMAD Host is installed.
4. Launch an application on Ubuntu.
5. Use a native mobile view if one exists, an assisted remote view where feasible, or standard desktop RDP otherwise.
6. Switch to the full Ubuntu desktop at any time.
7. Disconnect while preserving the remote session where the host/session backend supports it, or explicitly terminate it.

Three presentation levels

|Level   |Experience                                                            |Candidate examples            |
|--------|----------------------------------------------------------------------|------------------------------|
|Native  |Purpose-built iOS interface backed by host functionality              |Files, terminal, system status|
|Assisted|Desktop application with touch shortcuts, scaling, and navigation aids|Code editors, browsers        |
|Standard|Original graphical application streamed over RDP                      |GIMP, Blender, unadapted apps |

Design principle: Never promise automatic responsive conversion of arbitrary desktop software. Give users an explicit Open in Desktop fallback.

Session types

• Mirrored: access an existing desktop session, subject to host RDP-server capabilities.
• Independent: use a separate desktop session with its own resolution and windows, where supported.

Different Ubuntu versions, GNOME Remote Desktop configurations, xrdp configurations and Wayland/X11 setups may behave differently. Session capabilities must be detected rather than assumed.

Proposed system architecture

```text
GNOMAD Mobile (iOS / SwiftUI)
├── Connection manager
│   ├── Local-network RDP
│   ├── User-configured VPN / secure tunnel
│   └── Built-in remote connectivity (future)
├── Native mobile shell
│   ├── Home / app launcher
│   ├── Files / terminal / settings
│   └── App switcher and desktop fallback
├── Input and iOS integration
│   ├── Touch, gestures, keyboard and pointer
│   ├── Keychain, clipboard, Files and Share Sheet
│   └── Shortcuts / biometric access (as feasible)
├── RDP transport and renderer
└── Authenticated GNOMAD Bridge client
                │
                ▼
Ubuntu Host
├── Existing RDP server
│   ├── Mirrored session (if supported)
│   └── Independent session (if supported)
└── Optional GNOMAD Host companion
    ├── Pairing / authentication
    ├── Host capability detection
    ├── App discovery and launching
    ├── Session and display management
    ├── File and terminal services
    └── Authenticated GNOMAD Bridge API
```

Architectural preference: Keep the RDP transport separate from the host API and native iOS shell. Basic RDP must still function without the companion.

Important refinement: For the first version, render the mobile home screen natively on iOS, not as a custom Ubuntu desktop environment. The Ubuntu host executes apps and serves remote windows; the iOS client provides the mobile navigation layer. A host-side graphical mobile shell is an optional later investigation, not an MVP dependency.

Candidate technology choices (not yet locked)

|Layer                  |Candidate                                                                                   |
|-----------------------|--------------------------------------------------------------------------------------------|
|iOS UI                 |SwiftUI                                                                                     |
|RDP                    |Evaluate FreeRDP and other iOS-capable implementations; validate licensing and compatibility|
|Ubuntu companion       |Rust                                                                                        |
|Companion communication|Authenticated local API / WebSocket or comparable secure channel                            |
|Linux integration      |D-Bus, desktop portals, freedesktop `.desktop` entries                                      |
|File transfer          |SFTP or authenticated host service                                                          |
|Credentials            |iOS Keychain                                                                                |
|Host distribution      |`.deb` package initially                                                                    |
|Remote network access  |Existing user VPN first; managed relay later                                                |

Feature inventory

Basic mode: no host companion

• Connect to a compatible Ubuntu RDP server.
• Save a single host profile initially.
• Portrait and landscape display modes, with resolution negotiation where supported.
• Touch controls, virtual trackpad, gestures and mobile keyboard shortcuts.
• Clipboard sync where supported by the RDP implementation.
• Secure credential storage and reconnect handling.
• Conventional desktop view.

Enhanced mode: with GNOMAD Host

• Pairing and host capability detection.
• Installed application discovery and remote launching.
• iOS-inspired app grid, dock and search.
• Mobile file browser and terminal using secure host-side functionality.
• Session management and supported independent-session operations.
• Native/assisted/standard presentation selection.
• Quick transition between mobile views and desktop RDP.

iOS integrations, incrementally

• Files integration and file import/export.
• Share Sheet and clipboard.
• External keyboard, mouse and trackpad.
• Face ID / device authentication for locally stored credentials.
• Shortcuts automation where useful.
• Offline availability of saved connection profiles, downloaded files and selected local utilities.

Later opportunities

• Multiple host profiles and concurrent sessions.
• Built-in secure internet connectivity/relay.
• Android client.
• Notifications and richer device integration.
• Audio, microphone and camera forwarding.
• More application-specific adaptation profiles.
• Optional plugin or community profile ecosystem.
• Additional Linux distributions.

MVP scope: v0.1

Objective: Prove that GNOMAD is meaningfully easier to use on a phone than a standard RDP client, without overbuilding a new operating system.

In scope

1. One saved Ubuntu host.
2. Reliable RDP connection and reconnection.
3. Portrait/landscape rendering and input controls.
4. Native SwiftUI connection/home experience.
5. Optional host pairing and capability discovery.
6. Host app discovery and launching.
7. Basic mobile terminal and file browsing.
8. Full desktop fallback.
9. Session disconnect/terminate controls, with persistence only where verified.
10. Foundational security: authenticated host communication, secure credentials and no required public RDP exposure.

Out of scope

• Universal automatic conversion of Linux GUI applications.
• Building a new Linux compositor or complete desktop environment.
• Android release.
• Multiple simultaneous hosts.
• Managed cloud relay.
• Camera/microphone forwarding and complete notification sync.
• Universal independent-session support across all Ubuntu configurations.

Phased roadmap

|Phase  |Goal                |Exit criterion                                                              |
|-------|--------------------|----------------------------------------------------------------------------|
|POC 1  |Portrait RDP        |Usable iPhone-to-Ubuntu RDP connection with correct input and sizing        |
|POC 2  |Companion bridge    |Securely discover and launch installed Ubuntu applications                  |
|POC 3  |Hybrid UI           |Native iOS home screen can launch a host app and transition to RDP          |
|Phase 1|RDP foundation      |Reliable connection, input, orientation, saved profile and reconnect        |
|Phase 2|Mobile adaptation   |Better touch UX, keyboard toolbar, resolution handling and desktop switching|
|Phase 3|Host enhancements   |Pairing, app discovery, session capability management, files and terminal   |
|Phase 4|Adaptive experiences|Expanded native/assisted app views based on usage evidence                  |
|Future |Broader platform    |Android, multi-host, built-in secure remote access, more distros            |

The three POCs should precede substantial investment in the full mobile shell.

Engineering constraints and risks

1. iOS RDP integration: library maturity, binary packaging, input correctness, App Store compatibility and license compliance require hands-on validation.
2. Wayland and GNOME: window management and virtual sessions cannot assume unrestricted X11-style access.
3. Host RDP differences: mirroring, independent sessions, dynamic resizing, audio and persistence vary by server and configuration.
4. Responsive apps: resizing a remote display does not make desktop application interfaces touch-optimized.
5. Security: do not recommend exposing raw RDP publicly; use LAN/VPN first, with authenticated pairing and least-privilege host APIs.
6. iOS lifecycle: backgrounding and network changes require reconnect/resume design; persistent applications must be maintained by the host, not the phone.
7. Scope control: avoid rebuilding every desktop app as a mobile app; focus on high-value native views and dependable fallback.

Market positioning and feasibility

Potential early users include Linux enthusiasts, homelab operators, developers, and everyday Ubuntu users who want remote access without carrying a laptop.

Preliminary ratings (subjective, not market-validated)

|Dimension                |Score     |
|-------------------------|---------:|
|Technical feasibility    |8.5/10    |
|Practical usefulness     |9/10      |
|MVP feasibility          |8/10      |
|Differentiation potential|8/10      |
|Long-term scalability    |8/10      |
|Commercial viability     |7/10      |
|**Overall concept**      |**8.2/10**|

These are qualitative estimates, not measured benchmarks. The full vision is harder than the initial RDP-and-mobile-shell MVP. Commercial demand, pricing and competitor differentiation remain unvalidated.

Success criteria to define during POCs

• Time from opening the app to a usable remote session.
• Touch accuracy and readability in portrait mode.
• Connection recovery after iOS backgrounding or network transitions.
• Time and number of gestures required to launch an app or manipulate a file versus a baseline RDP client.
• Reliability of companion pairing and session preservation.
• Host compatibility matrix by Ubuntu version, desktop session and RDP server.

Open questions for implementation

• Which Ubuntu LTS versions and RDP-server configurations are officially supported first?
• Which iOS versions/devices are minimum targets?
• Is a mobile terminal better implemented through SSH or GNOMAD Bridge?
• Which file operations should work offline versus only while connected?
• How should GNOMAD handle applications launched into a different Linux session from the active RDP view?
• What pairing/authentication model provides a secure first-run experience?
• Which application adaptations are worth building after the generic RDP fallback?
• What evidence would justify built-in relay infrastructure or a paid tier?

Product principles

1. Mobile-first, not desktop-shrunk.
2. Remote-first, not phone-hosted Linux.
3. Works as basic RDP without a companion.
4. Enhanced functionality is optional and secure.
5. Never hide the original desktop fallback.
6. Support only session behaviors that the host can actually provide.
7. Validate usability before expanding scope.
8. Keep the name provisional until the product is proven.

────────

This document consolidates the initial GNOMAD brainstorming, the user’s answers to all eleven product-direction questions, and the proposed architecture, MVP, feasibility analysis and roadmap. It is a planning document, not a completed technical validation or trademark clearance.
