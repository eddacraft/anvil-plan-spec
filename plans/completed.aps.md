<!-- APS: See docs/workflow.md → "Completion and Archival" for guidance -->
<!-- This document is an archive of completed task-level detail. -->

# Completed Work Archive

| Field   | Value      |
| ------- | ---------- |
| Scope   | ALL        |
| Status  | Active     |
| Updated | 2026-12-25 |

## Purpose

Historical record of all completed task-level work, grouped by release and
module area. Individual module specs in `plans/modules/` remain the
authoritative description of intent and decisions. This file preserves the
**task tables** for reference and traceability after a module has been
compacted.

Long-form implementation notes — when they exist — live in
`plans/completed/<release>-<module>.md` and are linked from the relevant
section below.

---

## Unreleased

The following fixes are merged on `main` after the `v0.9.0` tag; they are
not yet part of a published release.

| Task | Module | Description | Status |
| ---- | ------ | ----------- | ------ |
| CIB-007 | continuous-improvement | Fallback CLI version surface (PR #157) | Complete: 2026-09-29 |
| CIB-008 | continuous-improvement | Release-rule hardening and lint parity (PR #156) | Complete: 2026-09-29 |
| REL-005 | release-planning | `aps release` in Rust, bash and PowerShell (PR #169) | Complete: 2026-12-19 |
| PROMO-001 | proactive-promotion | Promotion rules and optional fields (PR #174) | Complete: 2026-12-24 |
| PROMO-002 | proactive-promotion | `aps promote` command (PR #174) | Complete: 2026-12-24 |
| PROMO-003 | proactive-promotion | `proactive_promote` setting (PR #174) | Complete: 2026-12-24 |
| PROMO-004 | proactive-promotion | Planner and conductor promotion rules (PR #174) | Complete: 2026-12-24 |
| PROMO-005 | proactive-promotion | Setting turned on in this repository (PR #178) | Complete: 2026-12-25 |

REL-005's Rust phase shipped in `v0.9.0`; the bash and PowerShell phases
(PR #169) completed it and, with it, the release-planning module.

---

## v0.9.0 — Self-update and trustworthy diagnostics

_See [`plans/releases/v0.9.0.md`](./releases/v0.9.0.md). Cut 2026-09-23._

| Task         | Module                 | Description                                      | Status               |
| ------------ | ---------------------- | ------------------------------------------------ | -------------------- |
| CLI-003      | cli-redesign           | `aps update --global` binary self-update         | Complete: 2026-09-23 |
| SPEC-002     | spec                   | `Model:` / `Reasoning:` routing hints            | Complete: 2026-09-07 |
| CIB-005      | continuous-improvement | plan-doctor rules realigned with aps-rules.md    | Complete: 2026-09-12 |
| CIB-006      | continuous-improvement | Release-plan lint rules in bash and PowerShell   | Complete: 2026-09-12 |
| CIB-011      | continuous-improvement | README Install first; honest Windows binary path | Complete: 2026-09-18 |
| CIB-012      | continuous-improvement | Accessible `eddacraft-tui` 0.5.3                 | Complete: 2026-09-18 |
| CIB-013      | continuous-improvement | Setup Left/Right step navigation                 | Complete: 2026-09-18 |
| PROMPTS-001  | prompts                | Normalize OpenCode + Claude Code prompt variants | Complete: 2026-08-03 |
| EXAMPLES-001 | examples               | Expand worked examples (four workflow shapes)    | Complete: 2026-09-12 |

---

## v0.8.1 — Skill-discovery fix

_See [`plans/releases/v0.8.1.md`](./releases/v0.8.1.md). Cut 2026-07-31; shipped 2026-08-01._

_Backfilled 2026-12-19 (ISS-012). Rows come from the release record's
`## What Ships`; rows marked † are not named by any release record and are
attributed by the first tag containing the commit that marked them Complete._

| Task          | Module  | Description                     | Status               |
| ------------- | ------- | ------------------------------- | -------------------- |
| INSTALL-025 † | install | Pin-vs-CLI gate on `aps update` | Complete: 2026-07-29 |

---

## v0.8.0 — Harness Expansion

_See [`plans/releases/v0.8.0.md`](./releases/v0.8.0.md). Cut 2026-07-28; shipped 2026-07-29._

_Backfilled 2026-12-19 (ISS-012). Rows come from the release record's
`## What Ships`; rows marked † are not named by any release record and are
attributed by the first tag containing the commit that marked them Complete._

| Task        | Module       | Description                                                | Status               |
| ----------- | ------------ | ---------------------------------------------------------- | -------------------- |
| CLI-001     | cli-redesign | Command-surface audit and redesign map                     | Complete: 2026-07-23 |
| CLI-004     | cli-redesign | Finish Gemini removal and confirm Grok end-to-end          | Complete: 2026-07-23 |
| CLI-005     | cli-redesign | Harness-expansion research spike                           | Complete             |
| CLI-006     | cli-redesign | Add approved harnesses to init/setup/wizard                | Complete: 2026-07-24 |
| CLI-007     | cli-redesign | Add Cursor                                                 | Complete: 2026-07-24 |
| DOCS-002 †  | docs         | Reposition APS around intent-first planning                | Complete: 2026-07-23 |
| INSTALL-024 | install      | Refresh embedded assistant assets from canonical packaging | Complete: 2026-07-28 |

---

## v0.7.0 — Team Foundations

_See [`plans/releases/v0.7.0.md`](./releases/v0.7.0.md) for theme, success
criteria, and risks._

### Team Rollout

| Task             | Module                 | Description                                      | Status               |
| ---------------- | ---------------------- | ------------------------------------------------ | -------------------- |
| VAL-002          | validation             | Fence-aware shared parser helpers                | Complete: 2026-07-16 |
| AGENT-007        | agents                 | Retire Gemini scaffolding, add Grok (D-040)      | Complete: 2026-07-16 |
| PROMPTS-002      | prompts                | Variant-vs-stub policy                           | Complete: 2026-07-16 |
| PROMPTS-003      | prompts                | Stub prompts for Copilot, Codex, Grok            | Complete: 2026-07-16 |
| INTEGRATIONS-001 | integrations           | JSON export shape                                | Complete: 2026-07-16 |
| INTEGRATIONS-002 | integrations           | `aps export --json`                              | Complete: 2026-07-16 |
| INTEGRATIONS-003 | integrations           | GitHub Action for lint + rollup                  | Complete: 2026-07-16 |
| EXAMPLES-002     | examples               | Team rollout guide + multi-owner example         | Complete: 2026-07-16 |
| CIB-002          | continuous-improvement | Public installer → native TUI handoff            | Complete: 2026-07-17 |
| CIB-003          | continuous-improvement | Monorepo shape seeds monorepo root index         | Complete: 2026-07-17 |
| CIB-004          | continuous-improvement | Native Windows PowerShell user journeys          | Complete: 2026-07-17 |

### Backfilled (ISS-012)

_Backfilled 2026-12-19 (ISS-012). Rows come from the release record's
`## What Ships`; rows marked † are not named by any release record and are
attributed by the first tag containing the commit that marked them Complete._

| Task          | Module  | Description                                                 | Status               |
| ------------- | ------- | ----------------------------------------------------------- | -------------------- |
| AGENT-008 †   | agents  | Update Codex agents to standalone role discovery            | Complete: 2026-07-16 |
| INSTALL-019 † | install | Managed skill freshness markers (Rust)                      | Complete: 2026-07-19 |
| INSTALL-020   | install | Port managed skill reconciliation to bash + PowerShell      | Complete: 2026-07-20 |
| INSTALL-021   | install | Rewrite curl updaters to deliver the current layout         | Complete: 2026-07-20 |
| INSTALL-022   | install | Retire `.aps-version`; single version surface               | Complete: 2026-07-21 |
| INSTALL-023   | install | Port `Invoke-ApsInit` (PowerShell) to the v2 minimal layout | Complete: 2026-07-20 |

---

## v0.6.0 — The Tagged Tier, For Real

_See [`plans/releases/v0.6.0.md`](./releases/v0.6.0.md). Shipped 2026-07-16._

_Backfilled 2026-12-19 (ISS-012). Rows come from the release record's
`## What Ships`; rows marked † are not named by any release record and are
attributed by the first tag containing the commit that marked them Complete._

| Task    | Module        | Description                          | Status               |
| ------- | ------------- | ------------------------------------ | -------------------- |
| PKG-001 | package-views | `aps next --package <name>`          | Complete: 2026-07-16 |
| PKG-002 | package-views | Lint `Packages:` values (typo guard) | Complete: 2026-07-16 |
| PKG-003 | package-views | Generated by-package view            | Complete: 2026-07-16 |

---

## v0.5.0 — Federated Plans & Full-Lifecycle Tooling

_See [`plans/releases/v0.5.0.md`](./releases/v0.5.0.md). Shipped 2026-07-13._

_Backfilled 2026-12-19 (ISS-012). Rows come from the release record's
`## What Ships`; rows marked † are not named by any release record and are
attributed by the first tag containing the commit that marked them Complete._

| Task     | Module    | Description                                                       | Status               |
| -------- | --------- | ----------------------------------------------------------------- | -------------------- |
| MONO-001 | monorepo  | Define the nested plan convention                                 | Complete: 2026-06-27 |
| MONO-002 | monorepo  | Lint traversal of nested plans                                    | Complete: 2026-06-30 |
| MONO-003 | monorepo  | Orchestration across nested plans                                 | Complete: 2026-07-01 |
| MONO-004 | monorepo  | Root roll-up view                                                 | Complete: 2026-07-01 |
| MONO-005 | monorepo  | Scaffold support for nested layouts                               | Complete: 2026-07-01 |
| MONO-006 | monorepo  | Documentation and worked example                                  | Complete: 2026-07-01 |
| MONO-007 | monorepo  | Rust CLI parity for nested-plan lint                              | Complete: 2026-07-13 |
| MONO-008 | monorepo  | Child-scope module status across trees                            | Complete: 2026-07-10 |
| COND-007 | conductor | Backport W002 and W006 to the bash + PowerShell linters           | Complete             |
| CIP-001  | ci-parity | Extend the behavioural PowerShell harness to the conductor corpus | Complete             |
| CIP-002  | ci-parity | Cross-CLI byte-diff parity harness                                | Complete             |

---

## v0.4.0 — Crosscutting Coordination & Binary-First Distribution

_See [`plans/releases/v0.4.0.md`](./releases/v0.4.0.md). Cut 2026-06-22._

_Backfilled 2026-12-19 (ISS-012). Rows come from the release record's
`## What Ships`; rows marked † are not named by any release record and are
attributed by the first tag containing the commit that marked them Complete._

| Task        | Module           | Description                                                       | Status               |
| ----------- | ---------------- | ----------------------------------------------------------------- | -------------------- |
| COND-001    | conductor        | Run release-planning trial as the first conductor module          | Complete: 2026-06-18 |
| COND-002    | conductor        | Define `Type: Conductor` schema and template                      | Complete: 2026-06-18 |
| COND-003    | conductor        | Linter support for conductor modules                              | Complete: 2026-06-18 |
| COND-004    | conductor        | Index treatment for conductor modules                             | Complete: 2026-06-19 |
| COND-005    | conductor        | Documentation + worked example                                    | Complete: 2026-06-19 |
| COND-006    | conductor        | Identify additional candidates from existing modules              | Complete: 2026-06-19 |
| REL-001     | release-planning | Extract release.template.md from anvil-001 trial                  | Complete: 2026-05-22 |
| REL-002     | release-planning | Add `plans/releases/` to scaffold                                 | Complete: 2026-06-17 |
| REL-003     | release-planning | Lint rules for release plan files                                 | Complete: 2026-06-17 |
| REL-004     | release-planning | Document the release planning workflow                            | Complete: 2026-06-17 |
| INSTALL-010 | install          | Split install, init, setup, agent bootstrap, and upgrade          | Complete: 2026-06-14 |
| INSTALL-011 | install          | Make `aps init` minimal by default                                | Complete: 2026-06-15 |
| INSTALL-012 | install          | Add `aps setup` picker and shortcuts                              | Complete: 2026-06-15 |
| INSTALL-013 | install          | Add safe upgrade cleanup for existing projects                    | Complete: 2026-06-15 |
| INSTALL-014 | install          | Extend `.aps/config.yml` as the project contract                  | Complete: 2026-06-15 |
| INSTALL-015 | install          | Ship global binary-first install channels                         | Complete: 2026-06-22 |
| INSTALL-016 | install          | Runtime project config discovery (alternate `plans_dir`)          | Complete: 2026-06-15 |
| INSTALL-017 | install          | Migration path from vendored CLI to global binary                 | Complete: 2026-06-15 |
| INSTALL-018 | install          | Binary-first project init (no default local CLI vendoring)        | Complete: 2026-06-15 |
| SPEC-001    | spec             | Resolve status vocabulary                                         | Complete: 2026-06-15 |
| TASKS-001   | tasks            | Document APS-to-Tasks mapping                                     | Complete: 2026-06-07 |
| TUI-010     | tui              | Add bracketed paste support to wizard text entry                  | Complete: 2026-06-08 |
| TUI-011     | tui              | Wizard input hardening — key-release filter and index exclusivity | Complete: 2026-06-09 |

---

## Pre-v0.7.0 — compacted by theme

_These task tables were archived by theme before the per-release roll became
routine, so they are grouped by concern rather than by release. Per-release
attribution lives in the narratives under [`plans/releases/`](./releases/).
Rows are preserved as originally written (see Conventions: don't rewrite
history)._

### Compound-Engineering Library

| Task         | Module   | Description                    | Status               |
| ------------ | -------- | ------------------------------ | -------------------- |
| COMPOUND-001 | compound | Solution library workflow      | Complete: 2026-05-15 |
| COMPOUND-002 | compound | Completed-work archive pattern | Complete: 2026-05-22 |
| COMPOUND-003 | compound | Release narrative convention   | Complete: 2026-05-22 |

### Dogfood (plan hygiene)

| Task        | Module  | Description                                | Status               |
| ----------- | ------- | ------------------------------------------ | -------------------- |
| DOGFOOD-001 | dogfood | Reconcile roadmap module links             | Complete: 2026-06-07 |
| DOGFOOD-002 | dogfood | Plan hygiene lint checks + `aps audit`     | Complete: 2026-06-08 |
| DOGFOOD-003 | dogfood | Contribution guidance for APS plan updates | Complete: 2026-06-08 |

### Orchestration

| Task     | Module      | Description                                  | Status               |
| -------- | ----------- | -------------------------------------------- | -------------------- |
| ORCH-001 | orchestrate | `aps next` — dependency resolution           | Complete: 2026-04-26 |
| ORCH-002 | orchestrate | `aps start` / `aps complete` — state machine | Complete             |
| ORCH-003 | orchestrate | Context packaging (`.aps/context/`)          | Complete             |
| ORCH-004 | orchestrate | `aps graph` — dependency visualization       | Complete             |
| ORCH-005 | orchestrate | Conductor agent (multi-harness)              | Complete: 2026-05-12 |
| ORCH-006 | orchestrate | MCP server (`mcp/`)                          | Complete: 2026-06-08 |

### TUI Onboarding

| Task    | Module | Description                                       | Status               |
| ------- | ------ | ------------------------------------------------- | -------------------- |
| TUI-001 | tui    | Project setup + eddacraft-tui integration         | Complete: 2026-04-26 |
| TUI-002 | tui    | Core wizard sections (profile, shape, AI tooling) | Complete: 2026-05-16 |
| TUI-003 | tui    | Template, path, and component sections            | Complete: 2026-06-08 |
| TUI-004 | tui    | Native scaffold execution + summary               | Complete: 2026-06-08 |
| TUI-005 | tui    | Non-interactive flags + config replay             | Complete: 2026-06-08 |
| TUI-006 | tui    | Cross-compilation release pipeline                | Complete: 2026-06-08 |
| TUI-007 | tui    | `aps setup` mode picker + shortcuts               | Complete: 2026-06-08 |
| TUI-008 | tui    | Agent bootstrap flow (`--agent`)                  | Complete: 2026-06-08 |
| TUI-009 | tui    | Rust parser + native `lint`/`next` parity         | Complete: 2026-06-08 |

---

## v0.3.0 — Orchestration & Multi-Agent Reach

_See [`plans/releases/v0.3.0.md`](./releases/v0.3.0.md) for theme, success
criteria, and risks._

### Multi-Agent Distribution

| Task      | Module | Description                              | Status               |
| --------- | ------ | ---------------------------------------- | -------------------- |
| AGENT-001 | agents | APS Planner agent (Claude Code)          | Complete: 2026-02-21 |
| AGENT-002 | agents | APS Librarian agent (Claude Code)        | Complete: 2026-02-21 |
| AGENT-003 | agents | Port agents to Codex format              | Complete: 2026-02-21 |
| AGENT-004 | agents | Port agents to Copilot, OpenCode, Gemini | Complete: 2026-02-21 |
| AGENT-005 | agents | Agent documentation                      | Complete: 2026-03-24 |
| AGENT-006 | agents | Cross-harness testing                    | Complete: 2026-03-28 |

### Backfilled (ISS-012)

_Backfilled 2026-12-19 (ISS-012). No release record names these items (†),
so each is attributed by the first tag containing the commit that marked it
Complete._

| Task          | Module  | Description                                   | Status               |
| ------------- | ------- | --------------------------------------------- | -------------------- |
| INSTALL-003 † | install | Build shell-prompt install wizard             | Complete: 2026-03-28 |
| INSTALL-004 † | install | Convert commands to skill                     | Complete: 2026-03-28 |
| INSTALL-005 † | install | Package APS Planner agent                     | Complete: 2026-03-28 |
| INSTALL-006 † | install | Package Librarian agent                       | Complete: 2026-03-28 |
| INSTALL-007 † | install | Add multi-tool instruction generation         | Complete: 2026-03-28 |
| INSTALL-008 † | install | Build migration from v1 to v2                 | Complete: 2026-03-28 |
| INSTALL-009 † | install | Split aps-rules.md and add project-context.md | Complete: 2026-03-28 |

---

## v0.2.0 — First Release

_Foundational templates, validation, scaffolding, and documentation. The
release that turned the idea into a usable convention._

### Templates & Scaffolding

| Task         | Module    | Description                                 | Status   |
| ------------ | --------- | ------------------------------------------- | -------- |
| TPL-001      | templates | Mark optional fields and simplify templates | Complete |
| SCAFFOLD-001 | scaffold  | Create starter plan scaffold                | Complete |

### Validation

| Task    | Module     | Description                | Status   |
| ------- | ---------- | -------------------------- | -------- |
| VAL-001 | validation | Implement APS lint command | Complete |

### Documentation

| Task     | Module | Description                      | Status   |
| -------- | ------ | -------------------------------- | -------- |
| DOCS-001 | docs   | Publish onboarding documentation | Complete |

### Backfilled (ISS-012)

_Backfilled 2026-12-19 (ISS-012). No release record names these items (†),
so each is attributed by the first tag containing the commit that marked it
Complete._

| Task          | Module  | Description                        | Status               |
| ------------- | ------- | ---------------------------------- | -------------------- |
| INSTALL-001 † | install | Define `.aps/` directory structure | Complete: 2026-02-19 |
| INSTALL-002 † | install | Create `config.yml` schema         | Complete: 2026-02-19 |

---

## Conventions

- **Status column stays Complete.** This file is an archive; anything not
  Complete belongs in [`plans/index.aps.md`](./index.aps.md).
- **Don't rewrite history.** When a module ships, copy its task table as-is.
  If a task was later renamed or scoped down, note it inline rather than
  rewriting the original row.
- **Releases match `plans/releases/<version>.md`.** Use the same version
  string so the narrative and the task roll-up cross-reference cleanly.
- **Module specs stay in `plans/modules/`** by default. Move them into
  `plans/archive/modules/` only when the module is unlikely to be revisited
  and the active `modules/` directory needs to stay readable.
