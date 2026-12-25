# Release Planning Module

| ID  | Type      | Owner  | Priority | Status      |
| --- | --------- | ------ | -------- | ----------- |
| REL | Conductor | @aneki | medium   | In Progress |

**Last reviewed:** 2026-12-24

## Purpose

Add release planning as a first-class APS concern. Provide templates, a
`plans/releases/` location, and lightweight CLI support so projects can plan,
track, and ship releases using the same markdown-first approach as modules
and work items.

The pattern is already in production trial in `EddaCraft/anvil-001`
(`plans/releases/v0.3.0-beta.md`) — this module is about extracting the
working pattern, codifying it as an APS addon, and shipping it via the
scaffold/installer.

## Background

Release planning sits awkwardly between modules and external tooling:

- Modules are scoped to a domain concern (auth, ingestion). Releases cut
  across modules — they are slices of completed work bundled into a versioned
  artifact.
- GitHub releases / CHANGELOG.md are downstream — they record what shipped,
  not what was planned.
- Roadmaps describe direction but not the bundle of work that constitutes a
  specific version.

The anvil-001 trial uses a single markdown file per release with:

- Header: target version, branch, previous release, commit count, date
- "Release Theme" — the narrative
- "What Ships" — table of completed modules and their work items
- Cross-references to module spec files

This produces a useful planning artifact that doubles as draft release notes.
The pattern is generic enough to extract.

## In Scope

- Canonical `plans/releases/` directory layout
- `release.template.md` — release plan template aligned with anvil-001 trial
- Index entry / linking convention so releases reference completed modules
  and work items
- `aps lint` rules for release files (front-matter table, required sections)
- Scaffold integration: `plans/releases/` created on `aps init` (optional via
  prompt)
- Release status flow (Planning → Cutting → Shipped → Archived)
- Optional `aps release` subcommand: `new`, `status`, `notes` (generates
  draft release notes by enumerating completed work items since last release)
- Documentation and example based on the anvil-001 v0.3.0-beta plan
- Optional release-intent fields that keep merged work out of a release (REL-006)

## Out of Scope

- Actual release automation (changelog generation, tagging, publishing) —
  those belong in cargo-dist, semantic-release, or project-specific tooling
- Versioning policy (semver vs calver) — APS records what the project
  decides; it doesn't prescribe
- Cross-project release coordination (monorepo release trains) — single
  project for v1
- Backporting / hotfix workflow

## Interfaces

**Depends on:**

- VAL (Complete) — extend linter with release file rules
- ORCH (Complete) — `aps release notes` reuses dependency/work-item parser
- INSTALL (Complete) — installer wires up `plans/releases/` and
  template

**Exposes:**

- `templates/release.template.md` — release plan template
- `scaffold/plans/releases/README.md` + `.release.template.md` — release
  directory scaffolded on init (was planned as a bare `.gitkeep`; REL-002
  ships a README that points at the embedded template instead)
- `aps release new <version>` — create new release file from template
- `aps release status [version]` — show release readiness (work items
  Complete vs In Progress vs Draft scoped to release)
- `aps release notes <version>` — emit markdown release notes draft

## Decisions

- **D-001:** Where do release plans live? — _proposed: `plans/releases/`
  with one file per version (`v0.3.0-beta.md`). Matches anvil-001 trial._
- **D-002:** How do releases reference work items? — _proposed: free-form
  links + tables (anvil-001 trial style). Linter optionally validates that
  referenced IDs exist. Decision pending more usage._
- **D-003:** Should release files be in the index? — _open. Options:
  (a) separate "Releases" section in `index.aps.md`,
  (b) standalone `plans/releases/index.md`,
  (c) no index, files discovered by glob._
- **D-004:** CLI support depth — _proposed: defer `aps release` subcommand
  until trial usage stabilizes. Ship template + linter rules first._
- **D-005:** REL-005 scope — decided 2026-12-19 by the maintainer: all three
  CLIs carry `aps release` (D-039). The PowerShell port (`lib/Release.psm1`)
  is the first orchestration-style command in `lib/*.psm1` and carries its
  own plan-tree traversal instead of depending on bash.

## Ready Checklist

- [ ] Purpose and scope are clear
- [x] Dependencies identified
- [ ] D-001 (location) — confirmed via trial
- [ ] D-002 (work item references) — needs more anvil-001 mileage
- [ ] D-003 (indexing approach) resolved
- [ ] D-004 (CLI scope) resolved
- [ ] Work items defined with validation

## Work Items

### REL-001: Extract release.template.md from anvil-001 trial

- **Intent:** Codify the working release plan pattern as a reusable APS
  template
- **Expected Outcome:** `templates/release.template.md` modelled on
  `EddaCraft/anvil-001/plans/releases/v0.3.0-beta.md`. Sections: header
  table (version, branch, previous, date), Release Theme, What Ships, Risks,
  Rollout, References. Annotated with `<!-- guidance -->` comments.
- **Validation:** Template renders correctly when copied into a fresh
  project; matches anvil-001 trial structure
- **Confidence:** high
- **Dependencies:** —
- **Status:** Complete: 2026-05-22 — landed via COMPOUND-003 (commit
  `3bb2c76`). `templates/release.template.md` ships with Release Theme,
  What Ships, Success Criteria, Risks, Rollout, Related, and Retrospective
  sections; `plans/releases/v0.3.0.md` is the in-repo proof.

### REL-002: Add `plans/releases/` to scaffold

- **Intent:** New projects get a place for release plans without manual setup
- **Expected Outcome:** `scaffold/plans/releases/` directory with README
  pointing at the template; `aps init` creates `plans/releases/` (optional
  via wizard prompt for solo profile, default-on for team profile)
- **Validation:** Fresh `aps init` with default flags produces
  `plans/releases/` with README; install wizard prompt gates the creation
- **Confidence:** high
- **Dependencies:** REL-001
- **Status:** Complete: 2026-06-17 — merged in #70 (`ce2fa34`). Added `Component::ReleasesDir` to the
  native wizard/scaffold. Wizard default is profile-gated (solo: opt-in/off,
  team + agent-operator: on) and always toggleable; the non-interactive
  default (`ALL_COMPONENTS`) keeps it on so `aps init` with default flags
  produces the dir. Scaffold writes `plans/releases/README.md` plus the
  embedded `.release.template.md`, so the README points at a real local
  template.

### REL-003: Lint rules for release plan files

- **Intent:** Catch malformed release plans before they pollute the planning
  surface
- **Expected Outcome:** `lib/rules/release.sh` checking: file matches
  `plans/releases/v*.md`, has header table with required fields, has Release
  Theme + What Ships sections. Wired into `aps lint`. New error codes
  `R001`–`R004`.
- **Validation:** Linter flags missing sections in a malformed release file;
  passes the anvil-001 v0.3.0-beta.md
- **Confidence:** high
- **Dependencies:** REL-001
- **Status:** Complete: 2026-06-17 — merged in #72 (`14076d2`). Implemented in
  the canonical Rust linter (`cli/src/lint.rs`), not bash `lib/rules/release.sh`, because
  `aps lint` is now the Rust CLI. Added `FileType::Release` (parser
  discovers `plans/releases/v*.md`, excluding `README.md` and the dotfile
  template) and `lint_release` with R001 (naming), R002 (header table
  Target+Status), R003 (`## Release Theme`), R004 (`## What Ships`). Repo's
  own `plans/releases/v0.3.0.md` passes; malformed files exit 1.

### REL-004: Document the release planning workflow

- **Intent:** Users understand when and how to create release plans
- **Expected Outcome:** `docs/release-planning.md` covering: when to start a
  release plan (cut date target), how to enumerate work items, how to handle
  scope changes, status flow, hand-off to release tooling. Includes the
  anvil-001 trial as the worked example.
- **Validation:** Doc reviewed; example matches actual anvil-001 release
- **Confidence:** high
- **Dependencies:** REL-001
- **Notes:** Partially covered already — `docs/workflow.md` "Release
  Narrative" section (landed with COMPOUND-003) explains when/how to write a
  release narrative. Remaining scope: dedicated doc with status flow and
  tooling hand-off.
- **Status:** Complete: 2026-06-17 — merged in #74 (`b71c4ff`). Added
  `docs/release-planning.md`: the
  dedicated guide covering when to start a plan (cut-date target),
  enumerating work items, handling scope changes, the Planning → Cutting →
  Shipped → Archived status flow, and the hand-off to release tooling. Uses
  the in-repo `plans/releases/v0.3.0.md` as the worked example (local
  equivalent of the anvil-001 trial). Cross-linked from `docs/workflow.md`
  and the README docs list.

### REL-005: `aps release` CLI subcommand

- **Intent:** Reduce friction for creating, tracking, and — critically —
  closing out release plans, so post-release status advancement stops being
  a manual sweep
- **Expected Outcome:** `aps release new <version>` copies the template with
  date/version pre-filled; `aps release status [version]` summarises work
  item completion; `aps release notes <version>` enumerates Complete items
  since the last release tag as a markdown draft; `aps release close
  <version>` reads the **prose markdown** release record
  (`plans/releases/vX.Y.Z.md`) plus the plan tree and advances
  `Merged`/`Released`-state work items to `Complete` with a release-evidence
  line (version, date, tag commit), reporting every item advanced, skipped,
  or unresolved. Dry-run by default; `--apply` mutates.
- **Validation:** `aps release close 0.5.0 --apply` on this repo's plans
  reproduces the 2026-07-13 manual v0.5.0 sweep (MONO-007/008 → Complete
  with evidence, module + index rows advanced); a prose-only record with no
  structured metadata drives the closeout (no JSON sidecar); dry-run lists
  the same advancements without writing
- **Confidence:** medium
- **Dependencies:** REL-001, REL-003, ORCH-001 (parser reuse)
- **Status:** Complete: 2026-12-19
- **Notes:** Promoted from deferred 2026-07-13 after two field reports made
  the gap concrete. (1) This repo's v0.5.0 closeout was manual — the
  `aps-cleanup.sh` the vendored skills mention is anvil-001-specific and was
  deliberately not ported (2026-06-15 upstream brief carve-out). (2)
  anvil-001 reported (2026-07-13) that its own
  `scripts/aps/advance-released.mjs` could not be used directly because the
  release record is prose Markdown while the script expects JSON
  `aps.items[]` — their closeout was also manual. **Design constraint:** the
  closeout must consume prose markdown records directly (APS is
  markdown-first; "no runtime dependencies" is an index constraint — a JSON
  sidecar is not an acceptable fix). **Parity:** new CLI surface, so D-039
  applies — not Complete until Rust, bash, and PowerShell agree with
  shared-fixture coverage; phasing (Rust first) is fine, shipping
  one-CLI-only is not.
- **Results (Rust phase, 2026-09-12):** `cli/src/release.rs` implements all
  four subcommands. `new` copies the template with version and date filled and
  refuses to overwrite an existing record. `status` reports the record's
  lifecycle dates, previous release, tag, per-module completion counts, and how
  many items are Complete / awaiting closeout / open. `notes` drafts markdown
  from Complete items since the previous release. `close` reads the prose
  record plus the plan tree and advances `Merged`/`Released` items to
  `Complete` with a `**Released:**` evidence line, listing every item advanced
  and every item skipped with the reason. Dry-run is the default and was
  verified to write nothing (`diff -rq` against an untouched copy); `--apply`
  mutates. No JSON sidecar — the prose record drives it, per the design
  constraint above. Two safety behaviours worth keeping: `--apply` refuses a
  record whose Status is not Shipped/Released/Archived unless `--force`, so a
  release cannot be closed out mid-prep, and a record missing ship evidence
  warns that it would stamp today rather than silently doing so
  (`--date`/`--tag` override).
- **Review findings fixed during implementation:** `status` initially reported
  an unshipped release as shipped today (defaulting the ship date to the
  planning date) and did not understand the `(cut)` label that the v0.8.0 and
  v0.8.1 records use, taking the cut date as the ship date. Both were found by
  running the command against this repo's real records rather than fixtures,
  and both are fixed — an unshipped record now renders Cut and Shipped as
  absent. Module resolution also required markdown links to module plans inside
  `## What Ships`; the v0.9.0 record was updated to use them, which the
  template already specified.
- **Parity (D-039, retired 2026-12-19):** the Rust phase landed first; the
  bash and PowerShell phases below closed the parity debt, with the shared
  `test/fixtures/release-*/` corpus lifted out of `cli/src/release.rs` so all
  three CLIs assert against the same bytes.
- **Results (bash phase, 2026-12-19):** `lib/release.sh` ports all four
  subcommands to the bash CLI. Outputs, exit codes, and the files that
  `close --apply` and `new` write are byte-identical to Rust across 61 cases
  in `test/release-parity.sh` (run by `test/run.sh` and the CI
  `cli-parity` job), including CRLF and no-final-newline files, plan root
  `.`, pre-release ordering, `--force`/`--dry-run` interplay, idempotent
  re-runs, and every documented error path. The prerequisite is met: the
  pre-sweep v0.5.0 corpus and the other inline corpora now live under
  `test/fixtures/release-*/` and the Rust tests read them from disk with their
  assertions unchanged. The bash template copy is embedded (a vendored bash CLI
  has no `templates/`), and the parity script fails if it drifts. Porting
  surfaced one Rust bug, fixed here: with `--plans .` the index row was
  resolved against `/`, so `close` warned spuriously and skipped the index
  status. Verification also found that an explicit `--date 2026-02-30` was
  accepted and stamped as evidence; both CLIs now reject a day that does not
  exist. Known non-parity, accepted: `--help` text and the usage text clap
  prints after an argument error differ from bash and PowerShell; the error
  line itself, the exit code (0 or 2), and the untouched files agree. The
  PowerShell-phase verification found that a repeated flag (`--date` twice)
  made bash and PowerShell write files where Rust exits 2; all three now
  reject any repeated flag, pinned by six parity cases.
  Rust-phase defects found by verification and logged rather than fixed here:
  ISS-023.
- **Results (PowerShell phase, 2026-12-19):** the maintainer decided all
  three CLIs carry `aps release` (D-005). `lib/Release.psm1` ports the four
  subcommands to `bin/aps.ps1` — its first orchestration-style command — so it
  carries its own plan-root traversal (`## Child Plans`, as
  `next::plan_roots`), raw-status work-item parsing, and the Status rewrite
  (`rewrite_work_item` semantics) rather than depending on bash. stdout and
  stderr are written as raw UTF-8 bytes with LF endings and files as UTF-8
  without a BOM, split on LF only, so CRLF lines and a missing final newline
  survive `--apply` exactly as in Rust. All comparisons are ordinal. The file
  is pure ASCII (Windows PowerShell 5.1 reads BOM-less scripts as ANSI), so the
  embedded template is stored with `{U+XXXX}` tokens; the parity script checks
  that it expands to `templates/release.template.md` byte for byte.
  `test/release-parity.sh` now runs every case under Rust, bash and
  PowerShell, plus a new case that sorts the skipped list across two modules
  (65 checks, all identical under pwsh 7.4). In CI, `APS_REQUIRE_PWSH=1` makes a
  missing pwsh fail the run. `test/ps-parity.ps1` gained a release section
  covering exit codes, LF-only output, no BOM, idempotency, and CRLF and no-EOL
  preservation. All three CLIs also agree on this repo's own plans: `status`,
  plus `status`, `notes` and `close` dry runs for v0.3.0 through v0.9.0.
  `lib/Release.psm1` ships in every PowerShell manifest. Porting caught a
  PowerShell-only trap, now covered by the new sorting case:
  `[Array]::Sort(keys, items, comparer)` sorted the keys but not the items. Known gaps:
  the module shares the name `Release` with `lib/rules/Release.psm1`, so
  `aps.ps1` imports it only on the `release` path. Windows PowerShell 5.1 is
  supported by construction but not exercised in CI (no job runs
  `ps-parity.ps1` on Windows). Same `--help` / argument-error caveat as
  bash.
- **Beyond scope, found by running it:** the root `Cli` sets
  `propagate_version = true`, which auto-adds `--version` to every subcommand
  and collides with a positional argument named `version`. clap only detects
  that at parse time, so it was a runtime panic rather than a build error, and
  it surfaced only because the real binary was exercised. Fixed with
  `disable_version_flag` on the four variants and pinned by a new
  `clap_surface_builds` test calling `Cli::command().debug_assert()`, which
  now guards the entire CLI surface, not just `release`.
- **Deviations from the spec, recorded deliberately:** (1) the v0.5.0 sweep is
  reproduced semantically, not textually — the hand sweep wrote free-form
  status prose, inconsistently between its two items, with evidence inside the
  Status value, whereas the tool writes canonical `Complete: <date>` plus a
  separate `**Released:**` line that is lint-correct and idempotent. Same
  items, same rows, same facts, different text; worth a decision record if the
  original phrasing should be preserved instead. (2) `notes` windows by date
  rather than by git tag range, because shelling out to git would breach the
  no-runtime-dependencies constraint; undated Complete items are listed under
  an explicit "verify manually" subsection rather than silently dropped or
  included. (3) `release.rs` carries its own release-filename check rather
  than reusing the private one in `lint.rs`; deliberate small duplication to
  fold together next time that file is open.

### REL-006: Hold merged work back from a release

- **Status:** In Progress
- **Intent:** Let a work item say that merged work must not ship yet, and what
  has to happen first.
- **Expected Outcome:** Work items accept optional `Release intent:`
  (`candidate | hold | never`) and `Hold condition:` fields. `aps release`
  lists held items separately from what ships, and `aps release close` does not
  mark them released. Items without the fields behave as they do today. All
  three CLIs agree.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml release`;
  `bash test/release-parity.sh` over a fixture with a candidate, a held, and a
  never-ship item
- **Identified From:** CIB-021 and its decision D-014, 2026-12-24
- **Files:** `cli/src/release.rs`, `lib/release.sh`, `lib/Release.psm1`,
  `scaffold/plans/aps-rules.md`, `docs/release-planning.md`
- **Design:** [Release intent](../designs/2026-12-25-release-intent.design.md)
- **Approval Gate:** The owner approves a short design covering both fields. Met
  on 2026-12-25.
- **Confidence:** medium
- **Dependencies:** REL-005
- **Results:** Built to the design in all three CLIs, with lint W028 and the
  ISS-036 fix. `test/release-parity.sh` compares `status`, `notes`, `close`, and
  `close --apply` on the `release-intent` fixture. On 25 generated plans the three
  CLIs gave the same release output and files. Lint agreed too, except in bash on
  files with CRLF line endings, which it already misread (ISS-026).

## Execution Strategy

### Wave 1: Template + scaffold (parallel)

- REL-001: Extract template
- REL-002: Scaffold integration

### Wave 2: Validation + docs (depends on Wave 1)

- REL-003: Lint rules
- REL-004: Documentation

### Wave 3: CLI

- REL-005: `aps release` subcommand — promoted 2026-07-13 (closeout scope
  added from the v0.5.0 + anvil-001 field reports)

### Wave 4: Release intent

- REL-006: Hold merged work back from a release — design approved 2026-12-25

## Notes

- Trial source: `EddaCraft/anvil-001/plans/releases/v0.3.0-beta.md`. Any
  changes to the template should be validated against this file.
- The MVP is template + scaffold + lint. CLI support is gravy and should
  wait for the trial pattern to settle.
- This module is the first **Crosscutting / Conductor** trial instance
  (`Type: Conductor`, see `conductor.aps.md` COND-001). Releases naturally
  cut across multiple domain modules; the marker is lint-safe and the
  cross-module references (`ORCH-001`, `COMPOUND-003`) resolve cleanly.
