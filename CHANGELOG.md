# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

## [Unreleased]

### Changed

- **Pinned Rust toolchain (CIB-009, ISS-016)** — `rust-toolchain.toml` pins
  the exact Rust version CI and release builds install, so local
  `cargo clippy` reports CI's lint set. `test/run.sh` fails if the pin and
  the workflows disagree.

### Fixed

- **Finished items are recognised however they are written (CIB-016)** —
  `aps next`, `start`, `complete`, `graph`, `export`, and `audit` now read a
  `Released` or `Shipped` status, and a header suffix such as `— Done` or
  `— Merged 2026-12-01 via PR #9` on an item with no `Status:` field.
  Previously such an item could be offered as Ready, or block its dependants.
  `aps audit` now verifies these items, running any Validation command they
  carry. Rust and bash agree.

- **Release closeout no longer waits for superseded items (ISS-036)** — `aps release
  close` marks a module Complete when its only other items are `Superseded` or
  `Removed`, and leaves the status of a superseded module alone. `aps release
  status` counts such items as closed without delivery, not open. Same behaviour in
  all three CLIs.

- **Bash lint no longer reports a present field as missing (ISS-033)** — a
  timing bug in the bash CLI could occasionally cause a false finding such as
  E005, or make `aps promote` hold an eligible item. Rust and PowerShell were
  not affected.

- **`Dependencies: none` no longer blocks an item (ISS-025)** — any letter case
  now means no dependencies. Previously only `None` did, and `aps next` never
  offered the item.

- **Index module links stay inside the plan root (CIB-015, ISS-002)** — W019
  and `aps audit` A004 now report a `## Modules` link that is absolute or
  climbs above the index directory as outside the plan root, without probing
  the filesystem for it. Previously such a link passed if the out-of-tree file
  existed. Same behaviour in Rust, bash, and PowerShell.

### Added

- **Hold merged work back from a release (REL-006)** — work items accept optional
  `Release intent:` (`candidate`, `hold`, or `never`) and `Hold condition:` fields.
  `aps release status` lists held items and what each waits for, `notes` sets them
  apart, and `close` leaves them as they are. Merged items marked `never` become
  Complete without a `Released:` line. A new lint warning, **W028**, flags a hold
  with no condition and unknown values, which count as a hold. Plans without the
  fields are unaffected. Same behaviour in Rust, bash, and PowerShell.

- **Cross-module callouts (CIB-023)** — the rules describe `Coordinates with:`,
  `Supersedes:`, and `Superseded by:` as optional notes for readers that do not
  affect dependencies.

- **Triage fields for standing intake modules (CIB-022)** — the rules and the
  conductor-module guide describe optional `Priority:` and `Currency:` work-item
  fields with suggested values. Lint does not check them.

- **Lint checks hand-written progress counts (CIB-020)** — a new lint warning,
  **W027**, flags a module whose stated `N/M` count disagrees with its work items,
  in all three CLIs. Modules with no stated count get no warning, and neither do
  counts of coordinated items in other modules.

- **Blocked items must say why (CIB-019)** — the rules now ask a `Blocked` status
  for a reason, a lift condition anyone can check, and a date, and ask for a hold
  to be re-checked instead of repeated. A new lint warning, **W026**, flags a
  Blocked item with no reason in all three CLIs.

- **`aps audit` reports Ready items whose files are gone (CIB-018)** — a new
  advisory finding, **A005**, lists each path in `Files:` that matches nothing git
  tracks. Globs and brace lists are expanded, and `(new)` after a path marks one
  the item will create. A005 never makes the audit fail on its own. Rust and bash
  agree.

- **Optional `Superseded` work-item state (CIB-017)** — for work closed without
  being delivered, with `Removed` as an alias and room for a reason, such as
  `Superseded by ADR-12`. Such an item is never offered, cannot be started, does
  not satisfy dependencies, and needs no Intent, Expected Outcome, or Validation.
  A new lint warning, **W025**, flags each Ready or Draft item that depends on
  one. Previously the state read as unknown and its dependants waited silently.

- **`aps promote` and `proactive_promote` (PROMO, D-050)** — `aps promote`
  previews which Draft work items can become Ready and why the others cannot;
  `--apply` writes the changes. With `proactive_promote: true` in
  `.aps/config.yml`, `aps complete` refills the Ready queue itself. Off by
  default. Items with `Open questions:` or an `Approval Gate:`, and items in
  modules nobody has approved, are held. Rust and bash agree; PowerShell has no
  orchestration commands. A new lint warning, **W024**, flags a Ready item with
  unresolved `Open questions:` in all three CLIs.

- **Optional `Merged` work-item state (CIB-014, D-049)** — matching anvil-001's
  lifecycle, a work item can sit at `Merged` (merged, not yet released).
  `Merged` satisfies dependencies, cannot be restarted, and is verified by
  `aps audit` like `Complete`. `aps complete <ID> --merged` sets it; a plain
  `aps complete` or `aps release close` advances it to `Complete`. Rust and
  bash agree byte-for-byte; projects that never use it see no change.

- **`aps release` (REL-005, Rust phase)** — `new` scaffolds a release record
  from the template, `status` summarises a release's modules and work-item
  completion, `notes` drafts markdown from Complete items since the previous
  release, and `close` reads the prose release record plus the plan tree and
  advances `Merged`/`Released` items to `Complete` with a release-evidence
  line, reporting every item advanced or skipped. Dry-run is the default;
  `--apply` mutates, and refuses a record that has not shipped unless
  `--force`. The prose record drives the closeout — no JSON sidecar.
  The bash CLI now carries the same surface (`lib/release.sh`), byte-identical
  to Rust over the shared `test/fixtures/release-*/` corpus
  (`test/release-parity.sh`, run in CI), and so does the PowerShell CLI
  (`bin/aps.ps1 release`, `lib/Release.psm1`): the same harness now runs
  every case under all three CLIs, including the files `close --apply` and
  `new` write (D-005).

### Removed

- **Legacy `/plan` and `/plan-status` command payloads (CIB-001).** Plan
  status is owned by the `aps-planning` skill, which now answers "What is the
  plan status?" and "What's next?" with the standard status report. The bash
  and PowerShell v1 update paths and legacy `scaffold/init.sh` no longer
  install `.claude/commands/`; `aps migrate` and `aps upgrade` still back up
  and remove old copies.

## [0.9.0] - 2026-09-23

**Release narrative:** [plans/releases/v0.9.0.md](./plans/releases/v0.9.0.md).

### Added

- **`aps update --global`** upgrades the machine-wide CLI at `~/.aps` (or
  `$APS_HOME`) from GitHub releases. Project `aps update` is unchanged. Bash
  and PowerShell `--global` no longer overwrite a native binary with the
  script runtime. Fails closed rather than damaging a working install:
  `--global` is rejected alongside a project directory, symlink payloads in
  release archives are refused, and an unreadable native binary aborts the
  update (CLI-003).
- **Release-plan lint in the bash and PowerShell CLIs (CIB-006)** — both
  fallback linters now discover `plans/releases/v*.md` (excluding `README.md`
  and the dotfile template) and apply R001–R004 with the same codes,
  severities, and messages as the Rust binary. Release fixtures in the shared
  parity suite pin the three-way identity. Previously these rules existed in
  Rust only, so bash checked 42 of this repo's 50 plan files and a malformed
  release plan passed the fallback CLIs silently — closing the last known
  D-039 lockstep gap.
- **`Model:` / `Reasoning:` routing hints** (SPEC-002) — optional-but-preferred
  work-item fields (and module metadata-table columns work items inherit) that
  tell a harness which AI model should execute an item and at what reasoning
  level (`low | medium | high | max`). `aps next` prints the effective hints as
  a `Model: … | Reasoning: …` line, `aps export` carries them as `model` /
  `reasoning` on modules and work items, and a new **W023** lint warning flags
  a `Reasoning` value outside the vocabulary (`Model` is free-form). Landed in
  lockstep across the Rust, bash, and PowerShell CLIs.

### Fixed

- **`plan-doctor` no longer floods healthy plans with false warnings
  (CIB-005)** — status is normalised through the documented alias table
  (`Proposed` → `Draft`, `Done` → `Complete`) before any rule evaluates, W04
  counts `Done` as terminal, the "no `NN-` filename prefix" half of W02 is
  demoted to an Info code reported once per directory, and a consistently
  applied undocumented status (`Archived` on archived index rows) reports under
  its own Info code instead of W03. A consumer plan previously drew roughly 385
  warnings with no real defects, which made the bundled skill unusable.
  Resolves [#132](https://github.com/eddacraft/anvil-plan-spec/issues/132).
- **Installer manifests carry every bash rule module** — a rule module sourced
  by `bin/aps` but absent from the installer file lists broke a vendored or
  scaffolded bash CLI on startup with "No such file or directory". All fourteen
  manifest sites now list `lib/rules/release.sh` (and `Release.psm1`), and a
  new test derives the required list from `bin/aps` itself so the next rule
  module cannot repeat it.
- **Dependency patches** — markdownlint-cli 0.49.1 pulls patched js-yaml,
  linkify-it, and brace-expansion; the MCP SDK transitives are overridden to
  patched hono, `@hono/node-server`, fast-uri, ip-address, and body-parser.
  Together these resolve 17 Dependabot alerts.
- **Windows installer no longer claims the native binary is missing** (CIB-011)
  — 32-bit PowerShell on 64-bit Windows (WOW64) and ARM64 Windows now map to
  the published `x86_64-pc-windows-gnu` asset; an existing `aps.exe` is
  replaced via rename so a loaded binary can be updated, and a failed download
  keeps the existing native binary instead of falling back and failing
  onboarding.
- **Setup picker consumes one action per physical keypress** (CIB-010) — both
  event-loop branches ignore `Repeat` and `Release`, matching `aps init`, so
  Windows terminals that emit press+release no longer skip options.

### Changed

- **Plan accuracy sweep** — PROMPTS-001 and EXAMPLES-001 are marked Complete
  (both had landed but the status lagged), the `prompts` and `examples` modules
  close, `cli-redesign` moves Draft → In Progress, D-045 is recorded as decided
  rather than proposed, and the roadmap overview is rewritten to match what
  actually shipped through v0.8. The completed-work archive no longer files
  v0.3.0–v0.7.0 task tables under an `Unreleased` heading; the missing
  v0.4.0–v0.8.1 roll is tracked as ISS-012 against REL-005.
- **README leads with Install** (CIB-011) — curl, PowerShell, and Scoop sit
  under the short pitch, then the 5-minute tour; the intent-first comparison
  follows.
- **Accessible TUI** (CIB-012) — `eddacraft-tui` 0.5.3, so selected-row
  descriptions keep the highlight foreground.
- **Setup Left/Right step navigation** (CIB-013) — Right advances like Enter;
  Left returns from tool selection or confirmation to the menu.

## [0.8.1] - 2026-07-31

**Release narrative:** [plans/releases/v0.8.1.md](./plans/releases/v0.8.1.md).

### Fixed

- **Skill embeds require YAML frontmatter** — the bundled `SKILL.md` files now
  carry the `---`-delimited `name`/`description` block, and the scaffold
  enforces it. Agent Skills harnesses skip a `SKILL.md` without frontmatter, so
  without this the installed planning skill could be silently ignored.

### Changed

- **`aps update` gates on the `cli_version` pin** — update now refuses/flags a
  pin mismatch instead of refreshing a project against a different toolchain
  than it pins.

## [0.8.0] - 2026-07-28

**Release narrative:** [plans/releases/v0.8.0.md](./plans/releases/v0.8.0.md).

### Added

- **Seven new harnesses (CLI-006, CLI-007, D-045)** — `init`/`setup`/wizard and
  the installers now support **Antigravity, Amp, Gemini CLI, Windsurf, Roo Code,
  OpenClaw, and Cursor**, taking the supported set to twelve tools. Each clears
  the D-045 native-discovery gate (reads the `AGENTS.md` family and
  auto-discovers the shared skill), so all reuse the existing
  `.agents/skills/aps-planning` payload — Cursor reuses `.claude/skills/` — with
  no bespoke assets. Added in full Rust/bash/PowerShell parity, each with an
  `aps init --tools <t>` smoke test; `doctor`/`setup`/`skill_step` regression
  tests iterate the whole tool set so a missed enumeration fails CI. The retired
  `gemini` tool now hints "did you mean 'gemini-cli'?".
- **`plan-doctor` skill** — a structural plan-diagnostics skill now installs
  alongside `aps-planning` (embedded in the binary, written to the same skill
  roots, parity-tested).
- **CLI command-surface redesign map (CLI-001)** —
  [`plans/designs/2026-07-22-cli-redesign.design.md`](./plans/designs/2026-07-22-cli-redesign.design.md)
  inventories the whole `aps` surface, flags the `update`/`migrate`/`upgrade`
  overlaps, and proposes a profile-aware redesign with an alias/migration path.
  Map only — no behaviour change.

### Changed

- **Refreshed canonical APS assets (INSTALL-024)** — the bundled `aps-planning`
  skill and the `aps-planner`/`aps-librarian`/`aps-conductor` agents are
  re-vended from the canonical eddacraft source, so the binary ships the current
  planning stack.
- **Finished the Gemini→Grok cutover (CLI-004, D-040)** — no user-facing Gemini
  scaffolding references remain in prose; only the intentional `GEMINI.md`
  protected-list entries and the retirement error messages stay. Grok verified
  end-to-end across all three CLIs.

## [0.7.0] - 2026-07-21

**Release narrative:** [plans/releases/v0.7.0.md](./plans/releases/v0.7.0.md).

### Added

- **Managed skill freshness** — planning skill installs write
  `.aps-managed.json` (SHA-256 inventory + CLI version). `aps update`
  reconciles skill trees safely: fresh stays put, stale rewrites, dirty and
  unmanaged-differing trees are refused, and matching unmanaged installs are
  adopted with a marker only. `aps doctor` reports each skill root as
  Fresh/Stale/Dirty/Unmanaged/Broken/Absent. Agent inventory remains Phase 3.
- **Managed markers in all three CLIs** (INSTALL-020, D-042) — the bash
  (`lib/scaffold.sh`) and PowerShell (`lib/Scaffold.psm1`) CLIs now write and
  reconcile the same `.aps-managed.json` byte-for-byte with the Rust binary;
  a new `test/cli-parity.sh` leg pins the three-way byte identity. The
  PowerShell `aps update` gained a v2-layout path (managed skill trees, v2
  plan templates, `.aps/scripts/`, config timestamp) so v2 projects are no
  longer re-scaffolded as v1, and both fallback CLIs refuse dirty or
  unmanaged-differing skill trees instead of blind-overwriting.
- **Curl updaters deliver the current layout** (INSTALL-021, D-043) —
  `scaffold/update` and `scaffold/update.ps1` no longer maintain the v1
  layout in place. They delegate to a capable `aps` CLI (bootstrapping the
  pinned fallback CLI when none is installed) for the v2 refresh and marker
  reconciliation, and migrate v1 installs conservatively per D-033:
  APS-generated `aps-planning/`, `.claude/commands/`, and old rules are
  backed up to `.aps/backup/<ts>/` before removal, hook paths are rewritten
  to `.aps/scripts`, and a `.aps/config.yml` contract is written. Static
  guard tests pin that the legacy paths never come back.
- **PowerShell `aps.ps1 init` scaffolds v2** (INSTALL-023) — the last v1
  scaffolder is gone: pwsh init now writes the minimal v2 layout (plans
  templates + seed index + `.aps/config.yml`, byte-shape-identical to the
  bash config), with `--tools`/`--hooks` opting into managed skill trees,
  agents, and hook scripts. The retired `gemini` tool errors with a D-040
  pointer, matching the other CLIs.
- **`plans/.aps-version` retired** (INSTALL-022, D-044) — `cli_version` in
  `.aps/config.yml` is now the only on-disk version stamp. Nothing writes
  `.aps-version` any more, `aps update` in all three CLIs removes a legacy
  one, and the planning skill's staleness check compares the config pin
  against `aps --version` instead of a hardcoded spec version that could
  never fire.
- **`aps export --json`** (INTEGRATIONS-001/002) — a compact, deterministic
  JSON snapshot of the plan tree (schema `aps-export/v1`): modules in file
  order, work items in document order, with statuses, dependency tokens,
  children, and effective `Packages:` tags. Implemented in the Rust binary
  and bash CLI with byte-identical output, pinned by a new export leg in
  `test/cli-parity.sh`. Shape documented in `docs/integrations.md`.
- **Composite GitHub Action for `aps lint`** (INTEGRATIONS-003, completing
  D-007) — `uses: eddacraft/anvil-plan-spec@<tag>` lints a repo's plans with
  the action ref pinning the CLI version; opt-in `rollup-comment` maintains
  a sticky PR comment with the federated rollup or the `next --by-package`
  ready queue. Dogfooded by this repo's own CI.
- **Prompt entry points for every harness** (PROMPTS-002/003) —
  `docs/ai/prompting/README.md` states the variant-vs-stub policy and
  coverage; one-screen stubs for Copilot, Codex, and Grok close the D-006
  gap.
- **Team rollout guide + multi-owner example** (EXAMPLES-002) —
  `docs/team-rollout.md` (ownership, plan-change review, merge-conflict
  conventions, version pinning, Windows/PowerShell story) and
  `examples/team-payments/`, a lint-clean three-owner plan mid-execution
  with a conductor module.

### Changed

- **Harness set revision** (D-040, AGENT-007) — Gemini is retired from
  init/setup/wizard and the installers in all three CLIs (`gemini` as a
  tool value now errors with a D-040 pointer; existing installs untouched,
  `GEMINI.md` stays on the migrate protected list). Grok Build joins the
  set, riding the Codex-shared `.agents/skills/` payload and the
  `AGENTS.md` family with no bespoke assets. Supported harnesses: Claude
  Code, Copilot, Codex, OpenCode, Grok.

### Fixed

- **Fence-aware shared parser helpers** (ISS-001, VAL-002) — work-item
  headers, `Dependencies:` fields, and heading terminators inside fenced
  code blocks are treated as documentation examples in all three CLIs: no
  more false E005s, phantom `next`/`graph` entries, or early item-content
  truncation. Pinned by a shared parity fixture; the new fixture caught a
  real bash/PowerShell divergence during development.

## [0.6.0] - 2026-07-16

**Release narrative:** [plans/releases/v0.6.0.md](./plans/releases/v0.6.0.md)
for theme, success criteria, and risks.

### Added

- **`aps rollup --by-package`** (PKG-003) — the generated form of the tagged
  tier's "Modules by Package" view: modules grouped under their `Packages:`
  tags as markdown tables, untagged modules in a final `(untagged)` section.
  Print-only (copy into the index); byte-identical in the Rust binary and
  bash CLI. Completes the package-views module.
- **`aps next --package <name>` and `--by-package`** (PKG-001) — resolve the
  next ready item within one package's scope, or list the whole ready queue
  grouped by package. An item's effective tags are its own `**Packages:**`
  field, else its module's metadata column; matching is case-insensitive and
  path-qualified tags (`packages/core`) normalise to their basename. Untagged
  items appear in an explicit `(untagged)` bucket (never silently filtered)
  and match no `--package` filter. Implemented in the Rust binary and bash CLI
  with byte-identical output (the PowerShell CLI does not carry `next`).
- **W022 — `Packages:` tag validation** (PKG-002) — the tagged monorepo tier's
  first lint support: a `Packages:` scope tag (metadata-table column or
  work-item field) that resolves to no workspace directory warns as a likely
  typo. Resolution tries the entry as given plus `packages/<entry>` and
  `apps/<entry>`; the check is silent unless the workspace has a `packages/`
  or `apps/` directory, so single-package projects never pay for it.
  Implemented in all three CLIs (D-039) with shared fixtures wired into the
  cross-CLI parity harness.

### Changed

- **Version bumped to 0.6.0** across the Rust crate, project contract, private
  package metadata, installers, scaffold stamps, and current-version examples.

## [0.5.0] - 2026-07-13

**Release narrative:** [plans/releases/v0.5.0.md](./plans/releases/v0.5.0.md)
for theme, success criteria, and risks.

### Added

- **Federated nested plans** (MONO-001…008) — large monorepos can keep
  standalone plans beside independently owned packages and link them from a
  parent `index.aps.md`. Child plans use bare local IDs and path-qualified
  cross-tree references such as `core:AUTH-001`; lint traverses the federation,
  resolves cross-tree dependencies, and reports work-item (**W020**) and module
  (**W021**) ID collisions deterministically.
- **Cross-tree orchestration and roll-up** — `aps next`, `start`, `complete`,
  `graph`, and `audit` operate across a federated tree with `--child` scoping,
  mutation isolation, and ambiguity checks. New `aps rollup` renders each
  child's module completion, next ready item, and overall status.
- **Nested-plan scaffolding and guide** — `aps init --scope nested` (bash) and
  `aps init --templates index-nested` (Rust/TUI) create a lint-clean parent plus
  starter child plans. New parent/child index templates, a complete
  `examples/monorepo-nested/` project, and tags-vs-nested migration guidance
  make the federated tier usable without inventing a layout.
- **Full orchestration in the native binary** — `aps start`, `complete`,
  `graph`, and `audit` are now implemented in the Rust CLI, byte-for-byte
  identical to the maintained bash CLI. Binary-first installs (the default)
  can drive the whole `Draft → Ready → In Progress → Complete` lifecycle, write
  context packages, and run completion audits without the vendored bash CLI.
- **`aps update`** — reconciles a project's generated footprint: adds missing
  core templates, refreshes existing ones, reconciles the skill when installed,
  and reports every file as added / updated / unchanged / skipped. Fixes the
  prior `aps setup upgrade` behaviour that silently skipped files a project did
  not already have.
- **`aps migrate`** — moves a project off the vendored bash CLI onto the global
  binary: runs the `aps doctor` diagnosis, then (with `--apply`) backs up and
  removes vendored CLI bloat, rewrites stale hook paths, pins `cli_version`, and
  drops a stale direnv `PATH_add bin`. Dry-runs by default.
- **Canonical APS development loop skills** — Claude and Codex installations
  now include the planning and development routers plus the APS loop's probe,
  gate policy, task router, safety rails, landing, escalation queue, resume, and
  product-vs-technical triage skills.
- **Behavioral cross-CLI parity in CI** (CIP-001/002) — PowerShell now runs the
  conductor and status-gating fixtures behaviorally, and `test/cli-parity.sh`
  compares ordered findings from Rust, bash, and PowerShell over the shared
  fixture corpus byte-for-byte.

### Changed

- **Version bumped to 0.5.0** across the Rust crate, project contract, private
  package metadata, installers, scaffold stamps, and current-version examples.
- **Three-way CLI lockstep is policy** (D-039) — a lint or orchestration change
  is not complete until Rust, bash, and PowerShell agree wherever that command
  exists; bash remains a maintained reference/fallback rather than a frozen
  implementation.
- `aps setup upgrade` now reports how many generated templates were refreshed
  and how many were absent (pointing to `aps update`) instead of silently
  refreshing only what already existed.
- `aps doctor` now points at `aps migrate` (not the non-existent `aps upgrade`
  binary subcommand) for vendored-CLI cleanup.

### Fixed

- **Windows build of the native binary** — `aps audit` used the Unix-only
  permissions API (`std::os::unix::fs::PermissionsExt`) unconditionally and
  split `PATH` on `:`, so the `x86_64-pc-windows-gnu` release build failed at
  tag time. The executable check is now cfg-gated (any regular file counts on
  Windows, mirroring `mark_executable`) and `PATH` uses `env::split_paths`.
  CI now compile-checks the Windows target on every PR so this class of break
  can't reach a release tag again.
- **Child-scoped module status resolution** (MONO-008) — same-ID modules in
  different child plans no longer overwrite one another and incorrectly hide
  or expose ready work. Bash and Rust key statuses by child while preserving
  single-plan behavior; all three linters emit deterministic W021 warnings.
- **Three-way linter parity for conductor rules (COND-007)** — lint codes
  **W002** (a conductor module's `## Coordinated Modules` / `## Cross-Module
  Work Items` referencing a work-item ID that resolves nowhere in the tree) and
  **W006** (a module listed under a `### Conductor / Crosscutting` index
  subsection whose file is not `Type: Conductor`) shipped in the Rust linter
  only, so a conductor typo or a mis-tagged index entry passed `./bin/aps lint`
  (bash) and the PowerShell fallback while failing the primary Rust binary. Both
  rules are now mirrored in bash (`lib/rules/{module,index}.sh`) and PowerShell
  (`lib/rules/{Module,Index}.psm1`) with byte-identical codes, messages, line
  numbers, and check ordering (W017 before W002, per Rust `lint_module`),
  restoring the CLI lockstep contract (index D-038/D-039). Verified with a
  fetched pwsh 7.4.6 producing output identical to bash and Rust across every
  fixture.
- **PowerShell `Get-ApsStatus` misread spaced separator rows (parity)** — the
  separator-skip guard (`^\|[^-]`) treated a standard `| --- |` row (a space
  after the leading pipe) as the status data row and returned `------`, so the
  W005 / W017 / W018 status gates silently never matched in PowerShell. It now
  skips any `^[|: -]+$` row, matching bash and Rust. Latent because CI runs no
  pwsh; surfaced by the COND-007 fetched-pwsh parity sweep.
- **PowerShell W017 rounded the review age (parity)** — `[int](…).TotalDays`
  rounds to nearest, reporting one day more than bash (which truncates) and Rust
  (whole civil days) at some times of day. Now floors via `[math]::Floor`.
- Stale `E012` lint-code references in `cli/src/audit.rs` and `lib/audit.sh`
  corrected to `W019`, the code that actually implements the broken-index-link
  contract (no linter emits E012).
- Documentation and the README version badge corrected to 0.4.0; usage and
  installation guides reconciled with the binary's actual command surface
  (`update`, `migrate`, orchestration), removing references to commands the
  binary did not implement.

## [0.4.0] - 2026-06-22

**Release narrative:** [plans/releases/v0.4.0.md](./plans/releases/v0.4.0.md)
for theme, success criteria, and risks.

### Added

- **Conductor / crosscutting module type** (COND module — Complete) — a new
  `Type: Conductor` module type for concerns that coordinate work across
  vertical modules (releases, audits, budgets, migrations).
  `templates/conductor.template.md`, parser `is_conductor()`, lint **W002**
  (unresolved cross-module references in a conductor) and **W006** (index
  Conductor-section entries must be `Type: Conductor`), an optional index
  subsection, and `docs/conductor-modules.md`. `release-planning` is the
  canonical instance.
- **Binary-first distribution** (INSTALL-011…018) — `aps` installs as a global
  binary via crates.io (`cargo install aps-cli`), GitHub release binaries,
  Scoop, and `cargo binstall`. `aps init` scaffolds project content only;
  `.aps/config.yml` pins `cli_version` and carries runtime path defaults;
  runtime discovery respects project `plans_dir` / `docs_dir` without `--plans`
  or direnv. `aps doctor` diagnoses toolchain drift; `aps setup` is an
  interactive picker for optional integrations; the public `curl | bash`
  installer gains a TTY mode picker with explicit non-interactive flags
  (`--cli`, `--init`, `--agent`, `--upgrade`); `aps upgrade` cleans up
  legacy v1 and bulky v2 footprints. A migration path moves projects from the
  vendored CLI to the global binary.
- **Release planning addon** (release-planning module — Complete) —
  `plans/releases/` layout, `release.template.md`, R001–R004 lint rules,
  scaffolding on `aps init`, and `docs/release-planning.md`.
- **`aps audit` command** (DOGFOOD-002) — formalizes the anvil-001 completion
  audit: executes Complete items' Validation commands (PASS/FAIL/PARTIAL),
  flags understated Drafts whose Files already exist (A002), stale Ready
  items (A003), and broken index links (A004). `--json`, `--no-run`, and
  `--stale-days` supported; non-zero exit on findings for CI gating.
- **Plan hygiene lint checks** (DOGFOOD-002) — W017 (active module missing
  or stale `**Last reviewed:**`, threshold `APS_STALE_DAYS`), W018 (Complete
  item without Validation in a still-active module), W019 (index `## Modules`
  link to a non-existent file). Bash and PowerShell rule engines.
- **MCP server** (ORCH-006 — orchestrate module now Complete) — optional
  `mcp/` package exposing the `aps` CLI command surface to MCP-capable agents
  as a single codemode tool. Direct commands and natural-language requests
  ("what's the next ready work item in auth?") route to allowlisted CLI
  invocations; malformed input returns help instead of failing the transport.
  TypeScript on the MCP SDK (D-004), runs directly on Node >= 22.18 — no
  build step. See `mcp/README.md` and the "MCP Server" section in
  `docs/usage.md`.

- **Compound-engineering archive patterns** (COMPOUND module — Complete) —
  `templates/solution.template.md`, `templates/completed-index.template.md`,
  and `templates/release.template.md` ship the doc-only halves of the Learn
  phase. `plans/completed.aps.md` seeded from this repo's shipped work, and
  `plans/releases/v0.3.0.md` authored as the proof-of-concept release
  narrative.
- **Workflow guide additions** — `docs/workflow.md` "Completion and Archival"
  section rewritten to reference the completed roll-up and `plans/completed/`
  long-form notes; new "Release Narrative" section explains when and how to
  write a release doc.
- **Rust CLI and TUI wizard** (TUI module — Complete) — Ratatui-based `aps
  init` wizard covering profile, project shape, AI tooling, template/path
  customization, scaffold execution, and non-interactive config replay.
  Native Rust `aps lint` and `aps next` reach byte-for-byte parity with bash
  (TUI-009); bash implementations are feature-frozen per orchestrate D-006.
  `aps setup` mode picker (TUI-007) and agent bootstrap flow (TUI-008).
  Wizard hardening: bracketed paste support (TUI-010) and key-release filter
  plus Index/MonorepoIndex exclusivity (TUI-011).
- **Conductor agent** (ORCH-005) — a coordinator agent role for cross-module
  work across Claude Code, Codex, Copilot, OpenCode, and Gemini harnesses,
  complementing the MCP server.
- **Claude Code Tasks integration** (TASKS-001) — documented APS-to-Tasks
  mapping with prompts for wave planning, agent assignment, task dispatch,
  and status sync under `docs/ai/prompting/claudecode/`.
- **Status vocabulary reconciliation** (SPEC-001) — canonical
  `Draft / Ready / In Progress / Complete / Blocked` with `Proposed → Draft`
  and `Done → Complete` aliases normalised by the tooling.
- **APS plan-update contribution guidance** (DOGFOOD-003) — AGENTS.md
  documents when and how to update plans alongside template, prompt, and
  validation changes.

### Changed

- **Version bumped to 0.4.0** — one semver across all distribution channels
  (D-036); `.aps/config.yml` pins `cli_version: 0.4.0`.
- **W003 resolves across the plan tree** (DOGFOOD-002) — dependency
  references to work items and decisions in _other_ module files (and the
  index) no longer warn; only IDs missing from the entire plan are flagged.
  Message changed from "not found in this file" to "not found in plan".
- **E005 exempts terminal work items** — `aps lint` no longer requires the
  `Intent` / `Expected Outcome` / `Validation` fields on work items whose
  `Status` is a completed state (`Done`, `Complete`, `Merged`, `Released`,
  `Shipped`). Completed items are commonly compacted to `Status` + a short
  summary at closeout, with full detail preserved in version history; requiring
  the fields reopened E005 on every shipped item. Active states
  (`Proposed` / `Ready` / `In Progress` / `Blocked` / `Draft` / `Deferred`) are
  still checked. Applies to both the bash (`lib/rules/workitem.sh`) and
  PowerShell (`lib/rules/WorkItem.psm1`) rule engines.

### Fixed

- **Installer** — hardened per council review; mode picker respects TTY vs
  non-interactive flags and avoids surprise bulky installs.
- **TUI wizard** — multi-line paste no longer replays newlines as Enter and
  drives scaffold execution without review; Windows terminals that report
  key releases no longer double every keystroke; selecting `Index` or
  `MonorepoIndex` deselects the other so scaffold output is not overwritten.
- **Scaffold** — init output includes all referenced paths.
- **Prepare script** — `husky || true` so installs that omit dev dependencies
  do not fail when the husky binary is unavailable.

## [0.3.0] - 2026-05-20

**Release narrative:** [plans/releases/v0.3.0.md](./plans/releases/v0.3.0.md)
for theme, success criteria, and risks.

### Added

- **Orchestration CLI** — `aps next` resolves the next ready work item across
  modules, honouring work-item and module-level dependencies (ORCH-001).
- **State-machine commands** — `aps start <ID>` and `aps complete <ID>` enforce
  the Ready → In Progress → Complete lifecycle. `start` validates that every
  dependency is Complete; `complete` requires the item to be In Progress and
  stamps Status with the UTC date (ORCH-002).
- **Context packaging** — `aps start` writes `.aps/context/<ID>.md` with the
  work item, module scope, decisions, dependency learnings, and related files
  (ORCH-003). Gitignored, regenerated on each `start`.
- **Dependency graph** — `aps graph [module]` renders work items with their
  upstream dependencies and per-item status (ORCH-004).
- **Learning capture** — `aps complete --learning "..."` inserts a
  `- **Learning:**` line after `- **Validation:**` (per ORCH D-002). Learnings
  travel with the work item and surface as "Dependency Learnings" in downstream
  context packages.
- **v2 layout migration** — `aps migrate` converts existing projects to the
  `.aps/` consolidated tooling root, with shell-prompt wizard.
- **TUI init wizard** — first Ratatui-based onboarding flow for `aps init`
  (TUI-001).
- **Multi-agent ports** — APS agents ported to Codex, GitHub Copilot, OpenCode,
  and Gemini in addition to Claude Code; added APS planner, librarian, and
  conductor agents.
- **Global install** — `--global` flag for system-wide CLI installation.
- **Designs folder** — `designs/` added as a standard APS artifact for design
  documents alongside specs and plans.
- **Wave-based execution** — action plans support wave-based parallel execution
  guidance for concurrent agents.

### Changed

- Scaffold renamed `steps.template.md` → `actions.template.md` end-to-end to
  match the "Actions" terminology used in Work Items and prompts.
- Skill install decoupled from `aps init` — install once globally, opt in per
  project.
- `/plan` skill auto-bootstraps `aps init` and performs a version check.
- Canonical primary branch promoted from `dev` to `main`; CI updated.
- TUI framework decision: Rust + Ratatui (replacing earlier OpenTUI/Bun
  exploration).

### Fixed

- Installer: only matching runtime files installed; legacy init runtime files
  included; piped installs prompt correctly; APS orchestration library
  installed; PowerShell variant includes orchestrate library.
- PowerShell scripts write BOM-free session baseline files.
- Module status row parsing skips the markdown separator row.
- Scaffold backs up `aps-rules.md` and hook scripts during migration.

## [0.2.0] - 2026-02-20

First release of Anvil Plan Spec (APS).

### Added

- **Templates** — Index, Module, Simple, Actions, and Quickstart templates in `templates/`
- **Scaffold** — One-command setup via `curl | bash` with `--update` support
- **Validation CLI** — `aps lint` command to validate APS documents with CI integration
- **Hooks system** — SessionStart, PreToolUse, PostToolUse, Stop hooks with install
  script and hook configuration
- **PowerShell port** — Full PS CLI (`aps.ps1`), scaffold module, all hook scripts
  ported to PS, one-liner PS install/update
- **CLI improvements** — `init` and `update` subcommands, improved validation rules
  (field checks, ID regex), issues tracker rule
- **Docs restructure** — Extracted installation guide, CLI usage guide, AI agent guide
  from README; README refocused as landing page
- **Prompts** — Tool-agnostic and OpenCode/Claude variants in `docs/ai/prompting/`
- **Examples** — User Authentication and OpenCode Companion worked examples
- **Planning specs** — v0.3 install and agents module specs (meta: APS plans its own
  development)
- **Documentation** — Getting started guide, workflow guide, ADR template, project structure
- **Roadmap** — Planned features and direction
- **Claude Code Tasks** — Integration guidance in aps-rules.md

### Changed

- Renamed "Leaf" template to "Module" for clarity
- Renamed "Steps" template to "Actions" for clarity
- Changed `SCOPE` placeholder to `ID` in templates to avoid confusion with In/Out Scope sections

### Documentation

- README with hierarchy diagram, quick start, and principles
- AGENTS.md with collaboration rules for AI contributors
- CONTRIBUTING.md with scope guardrails and PR process
- Getting started guide with decision tree
- Workflow guide with day-in-the-life scenarios
- Monorepo support guide

[Unreleased]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.9.0...HEAD
[0.9.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.8.1...v0.9.0
[0.8.1]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.8.0...v0.8.1
[0.8.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/eddacraft/anvil-plan-spec/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/eddacraft/anvil-plan-spec/releases/tag/v0.2.0
