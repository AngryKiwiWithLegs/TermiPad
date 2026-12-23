# TermiPad documents

The code is authoritative. **Current** documents are kept in step with it. **Design records** explain why something was built the way it is; their status line says what became of them, and details in them may be outdated.

## Current

| Document | What it is for |
|---|---|
| [../README.md](../README.md) | What TermiPad does, how to build, use, and test it |
| [iphone-guide.md](iphone-guide.md) | Install, pair, and use the iPhone companion |
| [m6-remote-terminal.md](m6-remote-terminal.md) | The remote terminal: behaviour, protocol, security model, acceptance list |
| [t2-local-mcp-user-guide.md](t2-local-mcp-user-guide.md) | Connect an agent on the same Mac over MCP |
| [product-roadmap.md](product-roadmap.md) | Architecture, stages, red lines, and what is open |
| [task-intent-data-dictionary.md](task-intent-data-dictionary.md) | Stored data, and what enters backups and diagnostics |
| [task-result-minimal-spec.md](task-result-minimal-spec.md) | What a task result may reveal, and to whom |
| [update-check-contract.md](update-check-contract.md) | What the update check does |
| [release-build.md](release-build.md) | Signing, notarization, and distribution (not possible yet) |
| [stable-product-identity.md](stable-product-identity.md) | Version code names |
| [../todo.md](../todo.md) | What is done and what is open |
| [../.github/](../.github/) | Issue and pull request templates, and the CI workflow |

## Design records of features that exist

| Document | Feature |
|---|---|
| [p2-product-security-design.md](p2-product-security-design.md) | Project discovery, install review, environment report |
| [t0-development-preparation-checklist.md](t0-development-preparation-checklist.md), [t0-task-policy-design.md](t0-task-policy-design.md), [t1-local-task-executor-design.md](t1-local-task-executor-design.md) | Local tasks |
| [t2-local-mcp-design.md](t2-local-mcp-design.md), [t2-mcp-protocol-research.md](t2-mcp-protocol-research.md) | Local MCP |
| [m0-m1-mobile-entry-design.md](m0-m1-mobile-entry-design.md) | Phone permissions per tool, and pairing |
| [m2-secure-remote-session-design.md](m2-secure-remote-session-design.md) | Access over Tailscale |
| [m2b-remote-task-console-design.md](m2b-remote-task-console-design.md) | Tasks on the phone, protection against theft |
| [m3-remote-allow-window-design.md](m3-remote-allow-window-design.md) | Today's remote window |
| [m4-interactive-session-design.md](m4-interactive-session-design.md) | Live task output and questions |
| [mobile-companion-security-design.md](mobile-companion-security-design.md), [mobile-companion-product-decision.md](mobile-companion-product-decision.md), [mobile-agent-task-architecture-comparison.md](mobile-agent-task-architecture-comparison.md) | Early decisions on the phone app |

## Ideas that were not built

| Document | Idea |
|---|---|
| [icloud-sync-design-gate.md](icloud-sync-design-gate.md), [research/icloud-sync-prerequisites-2026-08-25.md](research/icloud-sync-prerequisites-2026-08-25.md) | iCloud sync |
| [telegram-companion-security-design.md](telegram-companion-security-design.md), [telegram-mini-app-icon-design.md](telegram-mini-app-icon-design.md), [private-telegram-icon-tools-guide.md](private-telegram-icon-tools-guide.md) | Telegram |
| [launchpad-independent-project-plan.md](launchpad-independent-project-plan.md), [launchpad-handoff-from-termipad.md](launchpad-handoff-from-termipad.md), [launchpad-effort-assessment.md](launchpad-effort-assessment.md), [launcher-ui-testing-topic-plan.md](launcher-ui-testing-topic-plan.md) | A separate launcher for graphical apps |

## Dated records

| Document | Date |
|---|---|
| [m1-g4-verification-guide.md](m1-g4-verification-guide.md) | Pairing accepted on a real iPhone, September 2026 |
| [private-beta-release-audit.md](private-beta-release-audit.md) | Release audit, 2026-08-27 |
| [roadmap-completion-audit.md](roadmap-completion-audit.md) | State of the Mac app before tasks and the phone |
| [phase-two-product-value-assessment.md](phase-two-product-value-assessment.md) | Product assessment, since overruled on the phone app |
| [post-takeover-plan.md](post-takeover-plan.md) | Progress up to 2026-09-06 |
| [ui-ux-backlog.md](ui-ux-backlog.md) | Icon system and early UI notes |
