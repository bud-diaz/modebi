Implement a user-facing rename of GNOMAD’s “Phone Display” feature to “Not-Desk.”

Brand direction:
- Feature name: “Not-Desk”
- CTA headline: “NOT-DESK.” (preceded by the “What Desk?” eyebrow)
- The name comes from “GNOMAD’s Not On My Actual Desk.”
- Keep the voice playful before connection, but calm and literal during connection, errors, and diagnostics.

Scope:
- Rename user-visible product copy only.
- Do not rename persisted properties, API values, protocol fields, bridge methods, host commands, or technical identifiers such as:
  - phoneDisplayEnabled
  - phoneDisplayAvailable
  - setPhoneDisplayEnabled
  - DisplayMode.phone
  - modebiPhoneDisplayEnabled
  - phone-display
- Do not introduce a profile migration or change serialized data.
- Existing saved profiles and host/client compatibility must remain unchanged.
- A private presentation-only component such as PhoneDisplayCTA may be renamed to NotDeskCTA if that improves clarity, but avoid broader internal churn.

Update the Machines CTA to use this exact copy:

Eyebrow:
What Desk?

Headline:
NOT-DESK.

Body:
Pair GNOMAD Host to create a dedicated Ubuntu display for your iPhone, plus access host apps, Terminal, and Files.

Button:
Set up Not-Desk

Update the Settings feature row:

Title:
Not-Desk

Available subtitle:
Creates a dedicated Ubuntu display for this iPhone. Ending the session restores your original display setup.

Unavailable subtitle:
Requires a paired GNOMAD Host with display support. Ordinary mirrored RDP remains available.

Accessibility label, where a more descriptive label is needed:
Not-Desk display mode

Also update other user-visible setup or pairing copy that currently calls the feature “phone display.” For example, the “Pair GNOMAD Host” description should refer to “Not-Desk.” Preserve the exact spelling and capitalization “Not-Desk”; do not use “Not Desk” or “Not-desk.”

Connection and diagnostic language:
- Keep truthful operational language such as “ADAPTING DESKTOP…” and “dedicated display.”
- Do not replace technical errors, logs, API terminology, or implementation documentation with playful language when precision is more important.
- “Phone display,” “virtual monitor,” and similar terms may remain in internal comments, historical investigation documents, protocol descriptions, and host diagnostics.

Documentation:
- Update active design/product documentation that prescribes the visible CTA or settings copy.
- Do not rewrite dated historical records or investigation notes merely to replace terminology.
- Update preview names, UI comments, and acceptance criteria when they describe the current visible product.

Likely primary files:
- apps/ios/ModebiUI/Sources/ModebiUI/Features/Machines/MachinesScreen.swift
- apps/ios/ModebiUI/Sources/ModebiUI/Features/Setup/SetupScreen.swift
- docs/gnomad-ubuntu-window-delta-spec.md
- Any tests or snapshots that assert the affected visible strings

Acceptance criteria:
1. The Machines CTA displays “What Desk?” above “NOT-DESK.” and “Set up Not-Desk.”
2. Settings displays “Not-Desk” with the new descriptive copy.
3. No shipped user-facing screen still presents “Phone Display” as the feature name.
4. Existing behavior, availability gating, pairing flow, display restoration, and saved profile decoding are unchanged.
5. No API, persistence, host protocol, or native bridge identifiers are renamed.
6. Relevant Swift tests and repository structure validation pass.
7. Run a targeted search afterward and classify any remaining “Phone Display” or “phone display” occurrences as intentionally technical/historical rather than blindly replacing them.

Before editing, inspect the repository instructions and the surrounding UI implementation. After editing, report:
- The visible copy changed
- Any intentionally retained technical occurrences
- Tests and validation run, with results
