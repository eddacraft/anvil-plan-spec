# Proactive Promotion Module

| ID    | Owner  | Priority | Status |
| ----- | ------ | -------- | ------ |
| PROMO | @aneki | high     | Complete |

**Last reviewed:** 2026-12-25

## Purpose

Keep a Ready backlog available without item-by-item approval. When a project
opts in, Draft items that meet a fixed eligibility check are promoted to Ready,
and agents prepare the ones that do not.

The contract is in the
[proactive promotion design](../designs/2026-12-24-proactive-promotion.design.md).

## In Scope

- `proactive_promote` project setting, off by default
- Obligation-to-method mapping:
  [PROMO.mapping.json](../verification/PROMO.mapping.json)
- Optional `Open questions:`, `Approval Gate:`, and `Promoted:` fields
- `aps promote` with a preview and a reason for every skipped item
- Promotion after `aps complete`
- Planner and conductor behaviour for preparing and promoting items

## Out of Scope

- Promoting modules automatically
- Background processes or schedulers
- Starting or executing work; `aps start` is unchanged
- Changing how `aps next` orders items
- Dedicated MCP routing for `aps promote`

## Interfaces

**Depends on:**

- ORCH — item resolution, dependency graph, and status writes
- VAL — lint results used by the eligibility check
- AGENT — planner and conductor prompts

**Exposes:**

- `aps promote` and the `proactive_promote` setting
- Eligibility rules and the three optional fields

## Ready Checklist

- [x] Purpose and scope are clear
- [x] Work items have observable validation
- [x] Design D-005 and D-006 are accepted
- [x] Design Q-001 and Q-002 are answered or their defaults accepted
- [x] Verification mapping has an independent `PASS` (PROMO@8)

## Work Items

### PROMO-001: Define the promotion rules and fields

- **Status:** Complete: 2026-12-24
- **Intent:** Give authors and tools one definition of when a Draft item may
  become Ready.
- **Expected Outcome:** `aps-rules.md` and `docs/usage.md` describe the
  eligibility rules, the three optional fields, and how to reverse a promotion.
  Text saying that only humans promote items, or that only `aps start` and
  `aps complete` change status, allows for the opt-in setting. All three lints
  accept the fields and warn on a Ready item with unresolved
  `Open questions:`. Required template fields are unchanged.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml`;
  `bash test/cli-parity.sh` over a fixture with a Ready item that has an open
  question; `npx markdownlint-cli "**/*.md"`
- **Verification mapping:** plans/verification/PROMO.mapping.json
- **Results:** The rules are in all three shipped `aps-rules` files and `docs/usage.md`.
  W024 matches across Rust, bash, and PowerShell. `templates/` is unchanged. Evidence:
  [PROMO.evidence.md](../execution/PROMO.evidence.md)
- **Files:** `scaffold/plans/aps-rules.md`, `plans/aps-rules.md`,
  `docs/usage.md`, `cli/src/lint.rs`, `lib/rules/workitem.sh`,
  `lib/rules/WorkItem.psm1`
- **Confidence:** high
- **Dependencies:** None

### PROMO-002: Add the promote command

- **Status:** Complete: 2026-12-24
- **Intent:** Promote every eligible Draft item in one step and explain the
  rest.
- **Expected Outcome:** `aps promote [module]` lists what it would promote and
  every condition each skipped Draft item fails, without writing. `--apply`
  sets eligible items to Ready with a `Promoted:` line. A second run changes
  nothing. `Dependencies: none` counts as no dependencies in any letter case, so
  a promoted item is also offered by `aps next`. Rust and bash agree.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml`;
  `bash test/orchestrate.sh`; `bash test/cli-parity.sh` over a fixture covering
  each eligibility condition, a dependency chain, and a reversed promotion
- **Verification mapping:** plans/verification/PROMO.mapping.json
- **Results:** Rust and bash match on output, exit codes, and files for every
  eligibility case and a multi-step scenario. Also fixed `Dependencies: none`
  (ISS-025); found ISS-026 to ISS-029. Evidence:
  [PROMO.evidence.md](../execution/PROMO.evidence.md)
- **Files:** `cli/src/{promote,main,orchestrate,next,parser}.rs`, `bin/aps`,
  `lib/orchestrate.sh`, `test/promote.sh`, `test/fixtures/`
- **Confidence:** medium
- **Dependencies:** PROMO-001

### PROMO-003: Add the proactive setting

- **Status:** Complete: 2026-12-24
- **Intent:** Let a project keep its queue filled by standing policy.
- **Expected Outcome:** With `proactive_promote: true`, a successful
  `aps complete` runs a promotion pass and prints what it promoted. With the
  setting absent or false, output and files are identical to today. An invalid
  value produces a warning and counts as off. `aps update` and `aps upgrade`
  preserve the setting in all three CLIs.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml`;
  `bash test/orchestrate.sh`; `bash test/cli-parity.sh` with the setting on,
  off, absent, and invalid
- **Verification mapping:** plans/verification/PROMO.mapping.json
- **Results:** With the setting off, absent, or invalid, 88 comparisons with the base
  revision found no difference in stdout or files. The setting survives
  `aps update` in all three CLIs and `scaffold/upgrade`. Evidence:
  [PROMO.evidence.md](../execution/PROMO.evidence.md)
- **Files:** `cli/src/{config,orchestrate}.rs`, `lib/orchestrate.sh`,
  `lib/scaffold.sh`, `lib/Scaffold.psm1`, `docs/usage.md`
- **Confidence:** medium
- **Dependencies:** PROMO-002

### PROMO-004: Teach agents to prepare and promote items

- **Status:** Complete: 2026-12-24
- **Intent:** Turn skipped Draft items into eligible ones, or into clear
  questions for a person.
- **Expected Outcome:** With the setting on, the planner prepares skipped items
  and runs a promotion pass after plan changes; the conductor runs one when
  `aps next` finds nothing. Both leave approval gates and module status alone,
  record every answered question, and bring remaining ones to the user with a
  proposed default. With the setting off, only a human decision promotes items.
  Every supported harness gets the same rules.
- **Validation:** `bash scaffold/agents/build.sh` leaves no uncommitted
  difference; `./test/run.sh`; one recorded planner run on a fixture where a
  gated item and an undecided item both stay Draft
- **Verification mapping:** plans/verification/PROMO.mapping.json
- **Results:** Two recorded planner runs behaved as specified: with the setting on only
  the preparable item became Ready; with it off nothing did. Evidence:
  [PROMO.evidence.md](../execution/PROMO.evidence.md)
- **Files:** `scaffold/agents/`, `scaffold/aps-planning/SKILL.md`
- **Confidence:** medium
- **Dependencies:** PROMO-002, PROMO-003

### PROMO-005: Turn it on in this repository

- **Status:** Complete: 2026-12-25
- **Intent:** Prove the setting on a real backlog before recommending it.
- **Expected Outcome:** Questions held in `Notes:` on this repo's Draft items
  are moved to `Open questions:` first. The setting is then enabled, eligible
  CIB items are promoted, and undecided items and items in Draft modules stay
  Draft. Any wrong promotion is logged in `plans/issues.md`.
- **Validation:** `./bin/aps promote` preview reviewed by the owner before
  enabling; `./bin/aps next` offers an item afterwards; `./bin/aps lint plans`
- **Verification mapping:** plans/verification/PROMO.mapping.json
- **Results:** The setting is on (PR #178). The seven items the owner approved were
  promoted, and nothing else was. Evidence:
  [PROMO.evidence.md](../execution/PROMO.evidence.md)
- **Files:** `.aps/config.yml`,
  `plans/modules/continuous-improvement-backlog.aps.md`
- **Approval Gate:** The owner approves the preview before the setting is
  enabled. Met on 2026-12-25: the owner approved CIB-016 to CIB-020, CIB-022,
  and CIB-023.
- **Confidence:** high
- **Dependencies:** PROMO-003, PROMO-004

## Decisions

Tracked as D-001 to D-008 in the
[design](../designs/2026-12-24-proactive-promotion.design.md#decisions).

## Notes

- Enabling the setting before undecided items use `Open questions:` would
  promote them. Adoption docs must say to preview first.
