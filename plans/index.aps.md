# APS Roadmap

| Field   | Value      |
| ------- | ---------- |
| Status  | Active     |
| Owner   | @aneki     |
| Created | 2025-12-31 |
| Updated | 2026-12-24 |

## Problem

APS needs continued development to:

1. **Lower adoption barriers** — New users should get value in minutes, not hours
2. **Improve tooling** — Validation, search, and integration with existing workflows
3. **Build ecosystem** — Examples, templates, and community contributions

## Success Criteria

- [x] New user can try APS in under 5 minutes
- [x] CLI validates APS documents in CI pipelines
- [x] Documentation covers common workflows with examples
- [x] Knowledge compounds across projects via solution library

## Constraints

- No runtime dependencies — APS remains pure markdown
- No vendor lock-in — Specs stay portable across tools
- No breaking changes without migration path

## Modules

### Shipped (v0.2 — Usability)

| Module                                    | Purpose                               | Status   |
| ----------------------------------------- | ------------------------------------- | -------- |
| [scaffold](./modules/scaffold.aps.md)     | One-command setup for new projects    | Complete |
| [templates](./modules/templates.aps.md)   | Reduce friction, mark optional fields | Complete |
| [docs](./modules/docs.aps.md)             | Workflow guide, improved onboarding   | Complete |
| [validation](./modules/validation.aps.md) | CLI tool to validate APS documents    | Complete |

### Shipped (v0.3 — Distribution)

| Module                              | Purpose                                                   | Status                  |
| ----------------------------------- | --------------------------------------------------------- | ----------------------- |
| [install](./modules/install.aps.md) | Global binary install, project config contract, migration | Complete |
| [agents](./modules/agents.aps.md)   | APS Planner + Librarian agents, multi-harness             | Complete             |

### Shipped (v0.4 — Orchestration & UX)

| Module                                      | Purpose                                                 | Status   |
| ------------------------------------------- | ------------------------------------------------------- | -------- |
| [orchestrate](./modules/orchestrate.aps.md) | CLI orchestration, dependency resolution, state machine | Complete |
| [tui](./modules/tui.aps.md)                 | Ratatui TUI customization wizard for project setup      | Complete |
| [dogfood](./modules/dogfood.aps.md)         | Keep this repo's own APS plans accurate and validated   | Complete |
| [conductor](./modules/conductor.aps.md)     | New module type for cross-module concerns               | Complete |

### Conductor / Crosscutting (Adopted)

<!-- Modules listed here carry `Type: Conductor` (they coordinate work across
     vertical modules). The `conductor` module that *introduces* the type is a
     normal feature module and lives under v0.4 above. `aps lint` enforces the
     Type marker on entries in this section (W006). -->

| Module                                                                  | Purpose                                                     | Status      |
| ----------------------------------------------------------------------- | ----------------------------------------------------------- | ----------- |
| [release-planning](./modules/release-planning.aps.md)                   | Release plan template, scaffold, `aps lint` rules, and docs | In Progress |
| [continuous-improvement](./modules/continuous-improvement-backlog.aps.md) | Standing intake for small cross-module correctness fixes    | In Progress |

### Compound-Engineering (Complete)

| Module                                | Purpose                                                          | Status   |
| ------------------------------------- | ---------------------------------------------------------------- | -------- |
| [compound](./modules/compound.aps.md) | Review/Learn phase tooling (solution library, completed archive) | Complete |

Task-level history rolls up in [`plans/completed.aps.md`](./completed.aps.md);
release narratives live in [`plans/releases/`](./releases/).

### Near Term

| Module                                        | Purpose                                                   | Status   |
| --------------------------------------------- | --------------------------------------------------------- | -------- |
| [spec](./modules/spec.aps.md)                 | Canonical vocabulary + schema (status reconciliation)     | Complete |
| [tasks](./modules/tasks.aps.md)               | Claude Code Tasks integration                             | Complete |
| [examples](./modules/examples.aps.md)         | Additional worked examples                                | Complete    |
| [prompts](./modules/prompts.aps.md)           | Tool-specific prompt variants                             | Complete    |
| [integrations](./modules/integrations.aps.md) | JSON export, GitHub Action, lint/rollup CI surface        | Complete    |
| [team-coordination](./modules/team-coordination.aps.md) | Multi-human, multi-agent claims, handoffs, and visibility | Draft |
| [progress-journal](./modules/progress-journal.aps.md) | Standing modules, create-only progress journals, computed counts | Draft |
| [work-surfaces](./modules/work-surfaces.aps.md) | GitHub/Linear/Jira tracker interoperability, Slack/Teams overlays, optional adoption | Draft |
| [proactive-promotion](./modules/proactive-promotion.aps.md) | Opt-in promotion of eligible Draft items to keep a Ready backlog | In Progress |
| [cli-redesign](./modules/cli-redesign.aps.md)         | Solo/team CLI command rethink, binary upgrade, harness expansion | In Progress |
| [monorepo](./modules/monorepo.aps.md)         | Nested index.aps.md plans, federated lint + orchestration | Complete |
| [package-views](./modules/package-views.aps.md) | CLI tooling for the tagged monorepo tier (`Packages:` lint, next filter, generated views) | Complete |
| [ci-parity](./modules/ci-parity.aps.md)       | Behavioural pwsh + cross-CLI parity checks in CI          | Complete |

### Long Term

| Module    | Purpose                          | Status   |
| --------- | -------------------------------- | -------- |
| ecosystem | GitHub Action, VS Code extension | Proposed |

## Non-Goals

These are explicitly out of scope:

- **Execution engines** — APS describes intent; it doesn't run code
- **Mandatory vendor plugins** — No vendor dependency in APS core; optional provider-neutral patterns and separately installed adapters must preserve portable Markdown and local/offline use
- **AI training** — Not a dataset for model fine-tuning
- **Hosted services** — No cloud component; everything runs locally

## Risks

| Risk                                     | Impact | Mitigation                                       |
| ---------------------------------------- | ------ | ------------------------------------------------ |
| Scope creep into PM territory            | High   | Maintain non-goals, reject out-of-scope requests |
| Template changes break existing specs    | Medium | Keep field names stable, add optional markers    |
| Tooling complexity undermines simplicity | Medium | CLI stays optional; markdown-first always        |

## Decisions

- **D-001:** Rename "Leaf" to "Module" — _decided: yes, improves clarity_
- **D-002:** Use `ID` instead of `SCOPE` in templates — _decided: yes, less confusing_
- **D-003:** Add aps-rules.md as portable agent guide — _decided: yes, travels with templates_
- **D-004:** Adopt compound engineering philosophy — _decided: yes, planning lifecycle_
- **D-005:** Quickstart as default entry point — _decided: no, keep template choices_
- **D-006:** Tool-specific prompt variants — _decided: yes, need variants or stubs pointing to generic AGENTS.md_
- **D-007:** Validation approach — _decided: standalone CLI first, then GitHub Action wrapper_
- **D-008:** Solution docs organization — _decided: per-project with monorepo support_
- **D-009:** npm init module — _decided: merged into scaffold module, no separate npm package_
- **D-010:** Claude Code Tasks integration — _decided: yes, APS as planning layer + Tasks as execution layer_
- **D-011:** `.aps/` as tooling root — _decided: yes, CLI + scripts + config + ephemeral under `.aps/`_
- **D-012:** CLI location — _decided: `.aps/bin/aps` with PATH hint (direnv or shell). Amended 2026-06-15: global release binary on PATH is primary; `.aps/bin/` optional (see install D-034)_
- **D-034:** Global binary-first install — _decided: default distribution is the release `aps` binary (Mac/Linux/Windows) via GitHub releases, install script, crates.io, and Scoop; `aps init` scaffolds project content only. See [install.aps.md](./modules/install.aps.md) INSTALL-014..018_
- **D-035:** `.aps/config.yml` project contract — _decided: `cli_version` pins the toolchain; `plans_dir` / `docs_dir` / `tooling_root` are runtime defaults discovered by global `aps`. Explicit flags override_
- **D-036:** Install-channel semver alignment — _decided: all distribution channels publish the same release version; per-project pin is `cli_version` in `.aps/config.yml`_
- **D-013:** Skill format per tool — _decided: `.claude/skills/` as cross-tool path (Claude Code + Copilot + OpenCode auto-discover), `.agents/skills/` for Codex + Gemini (both require explicit install/link cmd); instruction files per tool (AGENTS.md, GEMINI.md). Harness set amended by D-040 (Gemini out, Grok in; Grok discovers `.agents/skills/` natively)_
- **D-014:** Agent model defaults — _decided: Planner on Opus, Librarian on Sonnet_
- **D-015:** Commands deprecated — _decided: yes, fold `/plan` and `/plan-status` into skill_
- **D-016:** Agent scope split — _decided: Planner = planning + execution + status + waves; Librarian = archiving + cross-refs + orphans_
- **D-017:** Agent path references — _decided: agents reference `plans/` and `.aps/scripts/`, not `.aps/config.yml`_
- **D-018:** Shared core vs per-tool rewrite — _decided: shared core prompt, tool-specific frontmatter/packaging_
- **D-019:** Agent format per tool — _decided: 4/5 tools have native agent mechanisms (Claude Code `.claude/agents/`, Copilot `.github/agents/`, OpenCode `.opencode/agents/`, Codex standalone `.codex/agents/*.toml` roles); Gemini was skill-only. Port to each tool's native format, not just skills. Harness set amended by D-040 (Gemini out, Grok in; Grok consumes the Codex-shared `.agents/skills/` assets). Codex registration snippets were retired by AGENT-008 after standalone role auto-discovery became canonical._
- **D-022:** External planning repo reversed — _decided: plans move back to main repo_
- **D-023:** Commands fully dropped — _decided: yes, skills only, no `.claude/commands/` shipped_
- **D-024:** aps-rules.md split — _decided: `aps-rules.md` (APS-managed) + `project-context.md` (user-owned)_
- **D-025:** designs/ and issues.md into plans/ — _decided: single planning content root_
- **D-026:** Promote `spec` module from Long Term to Near Term — _decided: yes; status vocabulary resolved via SPEC-001 (see D-037)_
- **D-037:** Status vocabulary aliases — _decided 2026-06-15: Approach A — canonical `Draft / Ready / In Progress / Complete / Blocked`; accept `Proposed→Draft` and `Done→Complete` as aliases without rewriting files. See [spec.aps.md](./modules/spec.aps.md)_
- **D-027:** Promote `compound` from Draft to Ready — _decided: yes, anvil-001 surveyed prior art (completed/ archive, releases/ narrative, completed-index roll-up) makes the work concrete; see [compound.aps.md](./modules/compound.aps.md)_
- **D-028:** Add release planning as an APS addon — _decided: yes, extract pattern from anvil-001 trial (`plans/releases/v0.3.0-beta.md`); see `release-planning.aps.md`_
- **D-029:** Introduce conductor / crosscutting module type — _decided 2026-06-18: adopt. Trial concluded via COND-001 — release-planning carries `Type: Conductor`, cross-module references resolve clean, the marker is lint-safe. Remaining work: COND-002 (schema/template) + COND-003 (linter awareness)_
- **D-030:** Deeper monorepo support via nested indexes — _decided: yes, as a new Draft module. Tagged modules (docs/monorepo.md) stay the default tier; nested `index.aps.md` plans are the federated tier for packages with independent owners/lifecycles. See [monorepo.aps.md](./modules/monorepo.aps.md) — its D-001..D-004 (child location, ID namespacing, child autonomy, coexistence) resolved 2026-06-26: co-located child plans, bare per-tree IDs with path-qualified cross-tree refs, standalone children, tags-default coexistence; module promoted to Ready (MONO-001 complete 2026-06-27, module now In Progress)_
- **D-038:** Promote `prompts` from Draft to Ready — _decided 2026-06-27: yes. Work broken out into PROMPTS-001 (normalize existing variants), PROMPTS-002 (variant-vs-stub policy), PROMPTS-003 (stubs for Copilot/Codex/Gemini, closing the D-006 coverage gap). See [prompts.aps.md](./modules/prompts.aps.md)_
- **D-039:** CLI three-way lockstep — _decided 2026-07-01: the `aps` CLI has three independent implementations of one command surface — Rust (`cli/src/`, the primary distributed binary), bash (`bin/aps` + `lib/*.sh`, the zero-dependency Unix reference/fallback), and PowerShell (`bin/aps.ps1` + `lib/*.psm1`, the Windows fallback). They do not call each other, so a rule added to one is absent from the others until ported by hand. **Policy:** all three stay in lockstep — a lint/`next`/orchestration change is not `Complete` until it lands in all three and the shared parity suite (`test/fixtures/**`) confirms identical behaviour. This supersedes orchestrate D-006's "bash is feature-frozen after parity" clause (bash is a maintained peer, not frozen) and extends the PowerShell-parity rule to Rust. See tui D-031, orchestrate D-006, and monorepo MONO-007 (the first parity debt this policy retires)._
- **D-040:** Harness set revision — Gemini out, Grok in — _decided 2026-07-16: the supported harness set becomes **Claude Code, Copilot, Codex, OpenCode, Grok** (amends the five fixed by D-013/D-019). xAI's Grok Build reads the `AGENTS.md` instruction-file family and discovers Agent Skills from `.agents/skills/` (and `.claude/` assets) natively, so it slots into the existing Codex-shared paths with no bespoke assets — no `GROK.md`, no handwritten skill copies. Gemini scaffolding (`.gemini/skills/`, the `gemini` tool option in init/setup/wizard) is removed from all three CLIs and the installers; existing user installs are untouched and `GEMINI.md` stays on the migrate "protected, never removed" list. See [prompts.aps.md](./modules/prompts.aps.md) PROMPTS-003 and [agents.aps.md](./modules/agents.aps.md)._
- **D-041:** Explore a team coordination plane — _decided 2026-07-19: add TEAM as a Draft module to design optional actor/run identity, atomic claim leases, handoffs, conflict-aware selection, and delivery visibility for multi-human projects running separate agent processes. Durable APS markdown remains the source of planning intent; transient coordination must not require hosted state, expand the canonical status vocabulary, or add mandatory fields to minimal templates. See [team-coordination.aps.md](./modules/team-coordination.aps.md) and [the draft design](./designs/2026-07-19-team-coordination.design.md)._
- **D-042:** Managed skill markers are a three-CLI parity surface — _decided 2026-07-20: `.aps-managed.json` is written on skill install and reconciled on update by Rust, bash, and PowerShell alike, byte-identical across producers; PowerShell is first-class (adopting audience), bash is the deliberate fallback. Extends D-039 lockstep to the install/update surface. See [install.aps.md](./modules/install.aps.md) INSTALL-019/020_
- **D-043:** Curl entrypoints always deliver the current layout — _decided 2026-07-20: `scaffold/update` / `update.ps1` bring v1 and v2 projects to the latest layout (skill trees, `.aps/scripts/`, `.aps/config.yml`, markers) from the packaged `scaffold/aps-planning/` payload; they never maintain v1 in place. See [install.aps.md](./modules/install.aps.md) INSTALL-021_
- **D-044:** Single on-disk version surface — _decided 2026-07-20: `cli_version` in `.aps/config.yml` is the only version stamp APS writes into a project; `plans/.aps-version` is retired and the skill staleness check compares config against the running CLI. See [install.aps.md](./modules/install.aps.md) INSTALL-022_
- **D-045:** CLI redesign + harness expansion — _decided 2026-07-23 (proposed 2026-07-22): rethink the `aps` command surface so it reads coherently for solo and team users (profile-aware vocabulary over `.aps/config.yml` `profile:`), ship it as a binary upgrade, and widen the harness set beyond the D-040 core (Claude Code, Copilot, Codex, OpenCode, Grok). Additions gated by the native-discovery test (reads the `AGENTS.md` family + `.agents/skills/` natively → zero-asset add like Grok). Candidates for the CLI-005 spike: Antigravity, Hermes, OpenClaw, and others. Accepted with the CLI-001 redesign map on 2026-07-23 (D-CLI-a…d accepted, OQ-1 routed to CLI-003/CLI-006); CLI-005 evaluated the candidates and CLI-006/CLI-007 added seven harnesses in v0.8.0, taking the supported set to twelve. CLI-002 (profile-aware vocabulary) is the remaining item and is gated on TEAM. See [cli-redesign.aps.md](./modules/cli-redesign.aps.md)._
- **D-047:** `Model:` / `Reasoning:` routing hints — _decided 2026-09-07: optional-but-preferred work-item fields plus inheritable module metadata columns telling a harness which AI model should execute an item and at what reasoning level (`low | medium | high | max`, W023-validated; `Model` free-form). Surfaced by `aps next` and `aps export`, landed three-way per D-039. See [spec.aps.md](./modules/spec.aps.md) SPEC-002_
- **D-048:** Explore optional work surfaces — _decided 2026-10-22; expanded 2026-10-23: Draft SURF evaluates GitHub Issues/optional Projects as the technical reference, Linear as the usability benchmark and Jira Cloud as enterprise interoperability, with Slack and Microsoft Teams as independent conversational overlays. Real-user tests and a common safety/UX scorecard determine whether a team should adopt a preferred tracker; no winner, live migration, agent runtime or provider-specific adapter is pre-authorised. Public APS must not bundle eddaskills, Anvil, a hosted controller or a required vendor integration. See [work-surfaces.aps.md](./modules/work-surfaces.aps.md) and [the draft design](./designs/2026-10-22-work-surfaces.design.md)._
- **D-049:** Optional `Merged` work-item state — _decided 2026-12-19: `Merged` (merged to the integration branch, not yet released) becomes an optional work-item state recognised by orchestration in Rust and bash, matching anvil-001's lifecycle. It satisfies dependencies like `Complete`, cannot be restarted, is verified by `aps audit` like `Complete`, is set with `aps complete <ID> --merged`, and advances to `Complete` via a plain `aps complete` or `aps release close`. The canonical flow and minimal templates are unchanged; projects that do not separate merge from completion never see it. `Released` / `Shipped` stay compaction markers. PowerShell has no orchestration surface, so lint (which already treated `Merged` as terminal) is its whole share. See [continuous-improvement-backlog.aps.md](./modules/continuous-improvement-backlog.aps.md) CIB-014._
- **D-050:** Explore opt-in proactive promotion — _decided 2026-12-24: add PROMO as a Draft module. A `proactive_promote` setting, off by default, acts as a standing human approval: Draft items that pass a fixed eligibility check become `Ready`, including items drafted by agents, but only inside modules a human has already approved. `aps next` stays read-only. See [proactive-promotion.aps.md](./modules/proactive-promotion.aps.md) and [the draft design](./designs/2026-12-24-proactive-promotion.design.md)._
