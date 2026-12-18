<!-- APS: See docs/workflow.md → "Completion and Archival" for guidance -->
<!-- This document is an archive of completed task-level detail. -->

# Completed Work Archive

| Field   | Value      |
| ------- | ---------- |
| Scope   | ALL        |
| Status  | Active     |
| Updated | 2026-09-30 |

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
