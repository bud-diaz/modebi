GNOMAD: Open-Source and Business Strategy

Status: Planning / decisions provisional
Date: November 2, 2026
Product: GNOMAD (GNOMAD’s Not On My Actual Desk)
Company: Paperweight Systems LLC
Current private repository: https://github.com/bud-diaz/modebi

1. Why this discussion started

GNOMAD is an iOS-first way to use an Ubuntu desktop from an iPhone, combining a native SwiftUI shell, an RDP desktop fallback, and an optional Ubuntu companion for app discovery, launching, files, terminal access, and session capability reporting.

The original idea was to release GNOMAD as closed-source software. The goal has evolved: allow outside developers to inspect, improve, customize, and contribute to the project while continuing to provide a convenient, regularly updated App Store version for people who do not want to build or modify software themselves.

Important distinction: Open-source licensing governs access to and reuse of source code. App Store publication is a distribution method. An app can be open source and still have an official App Store release.

2. What we agreed on

• Product-led, community-supported governance is the preferred starting point. Paperweight Systems controls the official vision, roadmap, branding, releases, and acceptance of contributions. Community members can submit issues, ideas, and pull requests.
• Keep the existing repository private for now. GNOMAD was awaiting App Store review at the time of this discussion. Publication of source code should be a deliberate later step, not a side effect of launching the app.
• Inspect the actual codebase before deciding what to open. In particular, examine how tightly the iOS client and Ubuntu companion are coupled.
• Use AI-assisted review as support, not as a substitute for maintainer responsibility. Codex, Claude, and Hermes can help triage and review changes, but a human maintainer remains accountable for merges, security, and releases.
• Start with lightweight governance. Avoid premature committees or elaborate processes; revisit the model after approximately six months of real community activity.

3. Proposed architecture and licensing (NOT FINAL)

An initial recommendation was to open-source the Ubuntu companion, publish a documented client-companion protocol, and keep the SwiftUI iOS app proprietary:

|Component            |Initial proposal     |Function                                                                       |
|---------------------|---------------------|-------------------------------------------------------------------------------|
|GNOMAD iOS           |Proprietary          |Native SwiftUI experience, mobile interaction, RDP integration                 |
|GNOMAD Companion     |Apache License 2.0   |Ubuntu discovery, app launching, session reporting and related host integration|
|GNOMAD Protocol      |Public specification |Documented communication contract for interoperable clients                    |
|Potential GNOMAD Plus|Proprietary, if built|Optional future premium features or services                                   |

This is a candidate, not a locked design. The user’s central goal includes contributions to the iOS experience, so an open companion alone might be too restrictive. Evaluate at least these alternatives:

1. Fully open-source app and companion: Community can improve both. Official App Store builds, support, hosted services, or premium offerings may provide commercial value.
2. Open-core: A genuinely useful open foundation, with clearly separated optional proprietary functionality.
3. Proprietary iOS app + open companion/protocol: Smaller public maintenance surface, but contributors cannot directly improve the proprietary iOS UX.

Also evaluate monorepo vs. separate repositories. Do not split the code merely because it sounds cleaner. Let actual dependencies, build workflows, and contribution boundaries determine the structure.

4. Licensing and ownership considerations

Apache License 2.0 was proposed for the Ubuntu companion because it is permissive and includes explicit patent provisions. It permits reuse, modification, redistribution, and commercial use. It does not prohibit someone else from selling their own compliant fork.

Before publishing:

• Inventory direct and transitive dependencies, embedded assets, fonts, third-party code, and their licenses.
• Confirm Paperweight Systems has the rights needed to publish every included component and asset.
• Distinguish code licensing from GNOMAD trademarks, logos, app identity, and official distribution. An open-source code license is not a blanket trademark license.
• Decide whether Apache 2.0, MIT, GPL, or another license best fits the chosen community and commercial goals. If mixing open and proprietary code, verify compatibility and boundaries.
• Consider a Developer Certificate of Origin (DCO) for contribution sign-offs initially, rather than requiring a Contributor License Agreement (CLA). Reassess if future relicensing or ownership needs justify a CLA.
• Clearly explain what rights contributors grant and how contributions may be used in official releases.

5. Proposed governance and repository documents

Paperweight Systems remains the project steward. Outside contributors can propose improvements, but inclusion in official GNOMAD releases is at maintainer discretion.

Suggested initial files:

• README.md: what GNOMAD is, supported platforms, architecture, setup, build, and contribution entry points.
• LICENSE: applicable open-source license(s), with component-specific clarity if needed.
• CONTRIBUTING.md: how to file issues, propose features, test, submit PRs, and sign off contributions.
• CODE_OF_CONDUCT.md: community conduct and moderation process.
• SECURITY.md: private vulnerability reporting, supported versions, and disclosure expectations.
• ROADMAP.md: short public roadmap and clear distinction between planned, exploratory, and uncommitted work.
• Protocol/API documentation: message formats, authentication, versioning, compatibility, and failure behavior.
• Optional later: GOVERNANCE.md, TRADEMARKS.md, issue/PR templates, and maintainer review checklists.

Security-sensitive changes involving authentication, remote execution, file access, network exposure, and authorization require especially careful human review. Never expose credentials, certificates, signing keys, or private endpoints when publishing a repository.

6. Distribution and business model

The goal is a maintained, accessible official GNOMAD App Store app that follows upstream development without requiring users to compile code themselves. Community contributions can be integrated into reviewed releases after testing and App Store submission.

Potential commercial approaches to investigate, not commitments:

• A free official app with optional paid power-user workflows.
• Optional hosted connectivity or managed services, if there is genuine demand and a defensible cost structure.
• Paid support or organizational features.
• Sponsorships and community funding.

Do not paywall essential security fixes. Any paid feature boundaries should preserve a useful and trustworthy free experience. An App Store listing by itself is not an exclusive commercial moat if the underlying app is open source.

7. Current repository access issue

The user confirmed GitHub is connected to ChatGPT with Allow All access and provided:

https://github.com/bud-diaz/modebi

A read-only attempt to retrieve the repository contents via the connected GitHub integration returned 404 Not Found. This does not prove the repository is missing: a private repository may return 404 when the particular GitHub App installation lacks access. No repository files have been reviewed yet.

Next steps:

1. Open GitHub Settings → Applications → Installed GitHub Apps: https://github.com/settings/installations
2. Locate the app/integration used for the ChatGPT GitHub connection.
3. Verify that the installation covers the bud-diaz owner and grants access to the private modebi repository (or all repositories, as appropriate).
4. Reauthorize or update the installation if needed.
5. Retry a read-only repository inspection. If access still fails, provide a sanitized repository archive as a fallback.

No changes to the repository were made. Do not make the repository public solely to troubleshoot access.

8. Read-only architecture audit: what to examine

• Project tree, language/build configuration, iOS targets, and companion entry points.
• Boundaries and dependencies between SwiftUI, RDP viewer, terminal/files features, and Ubuntu companion.
• Network transport, discovery, authentication, permissions, pairing, and session lifecycle.
• Secrets and sensitive configuration accidentally tracked in Git history or files.
• Third-party license obligations and assets that cannot be redistributed.
• Existing CI, tests, code signing, release automation, and App Store deployment workflow.
• Suitability of a single monorepo versus a separately versioned companion.
• Small, safe, independently testable first contribution areas.
• Whether open-sourcing the iOS app better matches the original community goal.
• Practical upkeep: triage workload, PR review standards, contributor docs, and release cadence.

Audit output: Recommend a model, justify it, identify risks, propose a migration path, and mark which decisions still need founder approval. Do not edit or publish anything during the audit.

9. Action checklist

Immediate: before public release

☐ Wait for the current App Store review outcome; resolve any review issues before introducing unrelated licensing or architecture changes.
☐ Confirm the private bud-diaz/modebi repository is accessible through the GitHub connector.
☐ Perform a read-only architecture and dependency audit.
☐ Compare fully open source, open core, and proprietary-client/open-companion approaches against the actual implementation.
☐ Decide whether to keep a monorepo or extract a companion repository.
☐ Inventory licenses, code ownership, third-party assets, secrets, and security-sensitive functionality.

Before publishing any source

☐ Choose and document license(s) for each public component.
☐ Decide on contribution sign-off policy (DCO initially proposed; CLA not assumed).
☐ Define trademark and official-build rules.
☐ Add README.md, CONTRIBUTING.md, CODE_OF_CONDUCT.md, SECURITY.md, and ROADMAP.md.
☐ Document the companion protocol, if published, including authentication and compatibility rules.
☐ Establish CI checks, basic tests, and a human PR approval process.
☐ Audit Git history and tracked files for credentials, personal data, signing material, and material not licensed for public redistribution.
☐ Choose the first small, clearly scoped contribution opportunities.
☐ Prepare public-facing messaging that clearly distinguishes community source from the official GNOMAD app.

After launch

☐ Keep official App Store releases aligned with reviewed, tested changes.
☐ Publish clear release notes and a contribution/issue workflow.
☐ Use Codex, Claude, and Hermes to assist with review, never as automatic approval for sensitive changes.
☐ Track contribution volume, maintenance burden, bugs, and community interest.
☐ Test demand for optional paid offerings without prematurely locking core functionality behind a paywall.
☐ Revisit governance and commercial assumptions after roughly six months.

10. Decisions still open

1. Will the SwiftUI iOS app itself be open source?
2. Will GNOMAD use a monorepo or separate repositories?
3. Which license(s) are appropriate after dependency review?
4. What exact features, if any, belong in a future paid tier?
5. What is the release process for accepting community code into the official App Store build?
6. What support and maintenance commitments can Paperweight Systems realistically sustain?

────────

Working principle: Keep GNOMAD accessible to everyday users, genuinely useful to contributors, and under coherent product stewardship. Make the public/private boundary follow the product and its community goals, not the other way around.
