# Continuous Improvement Backlog

| ID  | Type      | Owner  | Priority | Status      |
| --- | --------- | ------ | -------- | ----------- |
| CIB | Conductor | @aneki | medium   | In Progress |

**Last reviewed:** 2026-12-25

## Purpose

Provide a standing intake for small, concrete APS improvements discovered
across completed feature modules, user journeys, reviews, and routine
maintenance. Items stay here when they are too narrow to justify reopening or
creating a dedicated feature module.

## Standing Module Policy

This module remains active while APS is active. Completing every currently
listed item does not complete the module; new findings may be appended as
`CIB-NNN` items. Promote a cluster into a dedicated module when it grows into a
coherent feature or needs its own design decisions.

## In Scope

- Small correctness, consistency, usability, documentation, and maintenance
  improvements with observable outcomes
- Follow-up work spanning completed modules or distribution surfaces
- User-journey regressions that need triage before implementation
- Compatibility cleanup that should not be lost after a larger feature ships
- Native Windows PowerShell parity for every user-facing APS workflow; Git Bash
  or WSL may support agent automation but is not a user prerequisite

## Out of Scope

- Vague ideas without an observable acceptance condition
- Features large enough to need a dedicated module or design document
- Work already owned by an active specialist module
- Replacing `plans/issues.md` as the record of discovered bugs and questions

## Intake Rules

Each item must include an intent, expected outcome, validation, source context,
and confidence. Keep items independently executable. When an item becomes
domain-specific or expands beyond a small maintenance slice, move it to the
owning module and leave a `Superseded by:` reference here.

## Coordinated Modules

| Module                                    | Role in this concern                          | Status      |
| ----------------------------------------- | --------------------------------------------- | ----------- |
| [install](./install.aps.md)               | Public installer and skill distribution       | Complete    |
| [agents](./agents.aps.md)                 | APS planning and status-response surfaces      | Complete    |
| [tui](./tui.aps.md)                       | Interactive initialization journey             | Complete    |
| [monorepo](./monorepo.aps.md)             | Monorepo and nested-plan scaffold expectations | Complete    |
| [ci-parity](./ci-parity.aps.md)           | Native Windows behavioural validation          | Complete    |

## Cross-Module Work Items

None currently. CIB items own only the small coordinating repair; broader work
is promoted back to the relevant module.

## Work Items

### CIB-001: Consolidate plan-status behaviour into APS planning

- **Status:** Complete: 2026-12-19
- **Intent:** Preserve a simple, consistent plan-status query without shipping
  a separate duplicated `plan-status` skill or active command.
- **Expected Outcome:** Asking “What is the plan status?” or “What’s next?”
  activates the APS planning surface and returns the standard report covering
  module counts, active and blocked items, recent completions, validation, and
  the suggested next item. Current init/setup paths do not install deprecated
  `.claude/commands/plan-status.md`; legacy migration may back up or remove old
  copies without treating them as the source of behaviour.
- **Validation:** Fresh tool-integration scaffolds contain the supported
  `aps-planning` skill/agent surface and no active `.claude/commands/`; prompt
  fixtures for the two natural-language queries produce the documented report;
  `cargo test --manifest-path cli/Cargo.toml` and `./test/run.sh` pass.
- **Identified From:** Review of the standalone `plan-status` copy in
  `anvil-001` against APS decisions D-015 and D-023.
- **Files:** `scaffold/aps-planning/SKILL.md`,
  `scaffold/agents/core/planner-core.md`, `cli/src/scaffold.rs`, scaffold tests
- **Confidence:** high
- **Dependencies:** none
- **Results:** The `aps-planning` skill now owns plan status: its description
  and Plan Status Query name "What is the plan status?" and "What's next?",
  and the standard report (module counts, active, blocked, recently completed,
  validation, suggested next) moved there from the retired `/plan-status`
  command. The planner agent (core plus generated copies) defers to that
  section instead of duplicating it. Both `scaffold/commands/plan.md` and
  `plan-status.md` (and the unreferenced root `commands/` copy) are deleted:
  D-015 folds `/plan` into the skill's Plan Creation mode too, and D-023
  ships no commands. The Rust CLI already wrote none; the bash and PowerShell
  v1 update paths and legacy `scaffold/init.sh` stop installing them (v1
  update warns and points at `aps migrate`), while migrate, upgrade, and the
  curl updaters keep backing up and removing old copies by filename. A
  `test/run.sh` guard and a Rust test cover fresh init, update, v1 update,
  and the skill's report contract; `cargo test`, `./test/run.sh`, the
  cross-CLI parity suite, and `test/ps-parity.ps1` pass.

### CIB-002: Hand the public installers to the native TUI

- **Status:** Complete: 2026-07-17
- **Intent:** Make each default interactive installation feel like one APS
  setup journey instead of a shell picker followed by a separate `aps init`.
- **Expected Outcome:** On a supported interactive terminal, the no-argument
  Unix `curl | bash` and Windows PowerShell entrypoints install or locate the
  native APS binary and hand control to its TUI in the same run. Explicit
  installer modes and non-interactive automation remain deterministic, and
  unsupported platforms retain a clear fallback.
- **Validation:** A PTY-backed Unix test drives the no-argument public installer
  into the real native TUI without a second command. The native Windows
  PowerShell job installs the release-shaped GNU archive through the public
  installer and proves the same onboarding handoff with redirected-input
  defaults; Rust wizard tests cover the interactive state machine. Explicit
  CLI, init, and non-interactive paths retain their documented behaviour. The
  Windows user journey must not require Git Bash or WSL.
- **Learning:** "Default installer entrypoints should share one native onboarding handoff; advanced shell modes remain explicit."
- **Identified From:** User-observed first-run journey on 2026-07-16: the curl
  command presents the shell CLI and the TUI appears only after `aps init`.
- **Files:** `scaffold/install`, `scaffold/install.ps1`, installer tests,
  `docs/installation.md`
- **Confidence:** medium
- **Results:** The default interactive Unix and PowerShell entrypoints now
  install the native binary and launch `aps init` in the same run. `--onboard`
  exposes that route explicitly for automation, `--menu` preserves the advanced
  picker, and a Unix PTY regression proves the installed binary renders the
  native TUI. The Windows job is configured to install the shipped GNU archive
  and exercise the PowerShell handoff under both PowerShell 7 and Windows
  PowerShell 5.1. Both native Windows variants passed in CI.

### CIB-003: Keep init project-shape and root-template choices coherent

- **Status:** Complete: 2026-07-17
- **Intent:** Ensure the init choices shown to users produce the root plan shape
  they selected.
- **Expected Outcome:** Selecting Monorepo produces a monorepo root
  `plans/index.aps.md` rather than the standard single-project index, while a
  nested/federated selection produces the federation root and child plans.
  Template choices cannot silently contradict the selected project shape, and
  the review screen states which root index will be written.
- **Validation:** Native Unix and Windows PowerShell journeys use the installed
  binary to scaffold single-project, monorepo, and nested roots, then assert the
  resulting root index content and `.aps/config.yml`; the monorepo journey
  fails if it writes the single-project index. Wizard state-machine tests drive
  interactive shape selection, template toggles, and back-navigation. Config
  replay and non-interactive template selection remain covered, and the
  Windows journey must not require Git Bash or WSL.
- **Learning:** "Project shape must own the generated root index at the scaffold boundary; template choices cannot override it silently."
- **Identified From:** User-observed init journey on 2026-07-16: choosing
  Monorepo installs the monorepo template asset but the generated root plan uses
  the old index. The source already has a plan-level unit assertion for the
  monorepo index, so validation must cover the public binary journey and expose
  any release, state, or selection mismatch.
- **Files:** `cli/src/wizard.rs`, `cli/src/scaffold.rs`, `cli/src/config.rs`,
  init journey tests
- **Confidence:** medium
- **Results:** Project shape is authoritative at the scaffold boundary,
  returning to change shape updates the selected root template, contradictory
  or multiply selected root-template flags fail clearly, and an explicit shape
  replaces a stale root inherited from config. Review names the root index that
  will be written. The monorepo root template also uses the canonical
  `## Modules` heading so the generated plan passes structural lint. Native
  Windows CI confirmed single-project, monorepo, and nested root generation.

### CIB-004: Enforce native Windows PowerShell user journeys

- **Status:** Complete: 2026-07-17
- **Intent:** Turn Windows PowerShell support from a portability claim into a
  behavioural compatibility gate for user-facing APS workflows.
- **Expected Outcome:** Every documented user workflow has a native PowerShell
  route using `aps.exe`, including installation, initialization, setup, update,
  validation, status, and recovery. Windows users do not need Git Bash or WSL;
  those shells may remain documented as optional agent or contributor tools.
- **Validation:** A `windows-latest` CI job starts in PowerShell, stages the
  Windows binary, and exercises a representative user journey through version
  reporting, non-interactive init, setup, lint, next/status, update, and
  doctor/recovery. Existing Ubuntu PowerShell parity and Windows
  cross-compilation remain supporting checks, not substitutes for the native
  runtime journey.
- **Identified From:** User compatibility requirement on 2026-07-17 and audit
  of CI coverage showing Windows cross-compilation plus Ubuntu-hosted PowerShell
  parity, but no native Windows end-to-end job.
- **Files:** `.github/workflows/ci.yml`, `scaffold/install.ps1`,
  `scaffold/update.ps1`, Windows smoke-test harness, user installation and usage
  documentation
- **Confidence:** medium
- **Results:** The first native Windows run successfully installed and
  executed the shipped GNU archive, then exposed Windows path separators being
  misclassified by Rust lint. Path classification is now normalised and backed
  by Windows-style index, module, action, release, and template regressions;
  PowerShell 7 subsequently completed the full native journey. Windows
  PowerShell 5.1 then exposed an un-BOMed UTF-8 em dash inside an executable
  installer string; that message is now ASCII-safe. Its next run completed
  installation, hooks, and lint before the harness promoted the expected
  non-zero `aps next` stderr into a terminating error. Expected native failures
  are now captured without relaxing strict handling for the rest of the
  journey. The final CI run passed the full native journey under both
  PowerShell 7 and Windows PowerShell 5.1.

### CIB-005: Realign plan-doctor rules with the documented status vocabulary

- **Status:** Complete: 2026-09-12
- **Intent:** Make the bundled `plan-doctor` skill usable on a healthy consumer
  plan by judging it against `plans/aps-rules.md` rather than a stricter
  private convention.
- **Expected Outcome:** W03 accepts the documented aliases (`Proposed` → `Draft`,
  `Done` → `Complete`) after normalising through the alias table, W04 counts
  `Done` as terminal, the undocumented `Archived` case reports under its own
  quieter code, and the "no numeric filename prefix" half of W02 is advisory
  rather than a warning. A structurally healthy plan produces no warnings.
- **Validation:** `npx markdownlint-cli "scaffold/plan-doctor/SKILL.md"` and
  `cargo test --manifest-path cli/Cargo.toml` pass; the rule table and every
  worked example in the skill agree with `plans/aps-rules.md` § Status
  Vocabulary; a consumer plan using `Done`/`Proposed` statuses reports clean.
- **Identified From:** [Issue #132](https://github.com/eddacraft/anvil-plan-spec/issues/132),
  filed 2026-07-26 from the `anvil-001` vendoring review — roughly 385 warnings
  fired on a plan with no real defects (162 `Done` + 132 `Proposed` statuses
  false-flagged by W03, every one of 91 modules flagged by W02).
- **Files:** `scaffold/plan-doctor/SKILL.md`
- **Confidence:** high
- **Dependencies:** none
- **Notes:** The skill bytes are managed and embedded in the binary
  (`include_str!` in `cli/src/scaffold.rs`), so hand-editing them in a consumer
  repo desyncs `.aps-managed.json` and is overwritten on the next vend — the
  fix has to ship from here and reaches users only on a release.
- **Results:** `scaffold/plan-doctor/SKILL.md` now opens `## What to check`
  with a "Normalise status before judging it" section quoting
  `plans/aps-rules.md` § Status Vocabulary, and instructs that the alias table
  be applied before W03, W04, W05, and W07 evaluate. W03 narrows to values
  still unrecognised after normalisation (`WIP`, `Almost done`); W04 counts
  `Done` as terminal alongside `Merged`/`Released`/`Shipped`; W02 keeps only
  the prefix-versus-dependency-order conflict. Two Info codes were added: I04
  for a missing `NN-` filename prefix (reported once per directory with a
  count) and I05 for a consistently-applied undocumented status such as
  `Archived`. A collapsing rule was added to the report section — a finding
  that hits 100% of files is house style, not signal — which addresses the
  root cause rather than just the three symptoms. The skill now agrees with
  its sibling `aps-planning` skill, which already recognised the aliases.
  Frontmatter untouched; `cli/src/scaffold.rs` needed no change (its
  assertions check file count and frontmatter shape, not bytes).
  markdownlint and `cargo test` (201 tests) pass.

### CIB-006: Port release-plan lint rules to bash and PowerShell

- **Status:** Complete: 2026-09-12
- **Intent:** Retire the last known three-way lockstep gap so a malformed
  release plan cannot pass the fallback CLIs.
- **Expected Outcome:** The bash and PowerShell linters discover
  `plans/releases/v*.md` (excluding `README.md` and the dotfile template) and
  implement R001–R004 with the same codes, severities, and messages as the Rust
  linter. All three CLIs report identical findings and identical file counts on
  this repo's `plans/`, and release fixtures in the shared parity suite keep
  them that way.
- **Validation:** `./bin/aps lint plans` and the Rust binary agree on file count
  and findings; `./test/cli-parity.sh` covers a valid release plan plus a
  malformed one exercising each of R001–R004; `./test/run.sh` and
  `./test/ps-parity.ps1` pass.
- **Identified From:** Release review 2026-09-12 — bash reported 42 files
  checked against the Rust binary's 49, the difference being exactly the seven
  `plans/releases/v*.md` records. REL-003 implemented the rules Rust-only, which
  D-039 later superseded.
- **Files:** `lib/rules/release.sh`, `lib/rules/Release.psm1`, `lib/lint.sh`,
  `bin/aps`, `bin/aps.ps1`, `test/cli-parity.sh`, `test/fixtures/**`
- **Confidence:** high
- **Dependencies:** none
- **Notes:** D-039 makes bash and PowerShell maintained peers, not frozen
  fallbacks — REL-003's "aps lint is now the Rust CLI" rationale predates it.
- **Results:** Added `lib/rules/release.sh` and `lib/rules/Release.psm1` as
  hand-ports of `lint_release`, wired into `lib/lint.sh`, `lib/Lint.psm1`,
  `bin/aps`, and `bin/aps.ps1`. Discovery was the larger half of the defect:
  `get_file_type` needed a `release` branch at the Rust classifier's
  precedence (between `actions` and `module`) and `find_aps_files` needed a
  `releases/` clause, pinned to `LC_ALL=C sort` to match Rust's byte-order
  sort. File counts went 42 → 50 in bash and PowerShell, matching Rust, and
  `diff` of the full output (plus `--json`) is byte-identical across all
  three on `plans`, `plans/releases`, a single record, a relative target, and
  the no-arg default. Two further causes of CI blindness were fixed: the
  parity harness carried no release fixtures, and its `findings()` regex
  matched only `(E|W)[0-9]{3}`, so R-codes were invisible even when present.
  Fixtures `release/plans` (clean, plus the `README.md` and dotfile-template
  exclusions) and `release-invalid/plans` (one record per failure mode, ten
  findings) now pin the behaviour. The PowerShell port needed `-cmatch`/`-cne`
  for the Target/Status rows, the `.md` extension, and `README.md` — the same
  case-insensitivity class of bug recorded at `lib/rules/Common.psm1:115`;
  without it `| target |` would have satisfied R002. Verified against Rust on
  a scratch fixture of `V0.3.0.md`, `v.md`, `readme.md`, `README.MD`,
  `v1.2.0-beta.md`, `v9.aps.md`, and `sub/v2.0.0.md`.
- **Follow-ups:** Sourcing a new rule module from `bin/aps` without adding it
  to the installer manifests broke a vendored bash CLI on startup; fixed
  across all fourteen manifest sites (`lib/scaffold.sh` ×4, `lib/Scaffold.psm1`,
  `scaffold/{init.sh,install,install.ps1,update,update.ps1,upgrade}`,
  `cli/src/migrate.rs`, `cli/src/doctor.rs`) and pinned by a new `test/run.sh`
  guard that derives the rule list from `bin/aps` itself, so the next rule
  module cannot repeat it. Rule weaknesses and residual cross-CLI divergences
  were reported rather than unilaterally fixed in one CLI — see CIB-008.

### CIB-007: Give the fallback CLIs a version surface

- **Status:** Complete: 2026-09-29
- **Intent:** Let the bash and PowerShell CLIs report which version they are,
  so the toolchain a project is actually running is always observable.
- **Expected Outcome:** `aps --version` (and the bare `version` command if the
  Rust binary accepts one) reports the CLI's own version from all three
  implementations, with identical formatting. The value is the same
  `APS_CLI_VERSION` the fallbacks already stamp into `.aps/config.yml`.
- **Validation:** `aps --version` emits the same string from the Rust binary,
  `bin/aps`, and `bin/aps.ps1`; a parity fixture or test leg pins the three-way
  identity; `./test/run.sh` and `./test/ps-parity.ps1` pass.
- **Identified From:** Release review 2026-09-12 — the Rust binary answers
  `aps --version` with `aps 0.9.0`, while `bin/aps --version` and
  `bin/aps --help` have no version surface at all (`--version` errors with
  "Unknown command"). The fallbacks already know their version: both default
  `APS_CLI_VERSION` and write it as `cli_version`.
- **Files:** `bin/aps`, `bin/aps.ps1`, `lib/scaffold.sh`, `lib/Scaffold.psm1`,
  `test/cli-parity.sh`, `test/run.sh`, `test/ps-parity.ps1`
- **Confidence:** high
- **Dependencies:** none
- **Notes:** Small but load-bearing for D-044's "single on-disk version
  surface" and for CLI-003's honest-version-surface intent: a user debugging a
  `cli_version` pin mismatch on a fallback CLI currently has no way to ask the
  CLI what it is.
- **Learning:** "Fallback CLIs must print the same clap-shaped `aps <semver>`
  string as the native binary. A PowerShell `param()` block steals `-V` as
  `-Verbose` and `pwsh -File` dashed flags; parse `$args` instead."
- **Results:** `bin/aps` and `bin/aps.ps1` now accept `--version` and `-V` and
  print `aps ${APS_CLI_VERSION}` / `Get-ApsCliVersion`, matching the Rust clap
  output `aps 0.9.0`. PowerShell parses `$args` so `pwsh -File --version` and
  `-V` work. The bare `version` command stays rejected — the Rust binary does
  not accept it. Help lists `-V, --version`. `test/cli-parity.sh` pins
  three-way identity against `cli/Cargo.toml` and prefers a crate-matching
  binary over a stale `cli/target/release/aps`. `test/run.sh` Test 62 and
  `test/ps-parity.ps1` cover `--version`, `-V`, and `pwsh -File`.
  Verification (2026-09-29): `./test/run.sh` passed; `./test/cli-parity.sh`
  matched bash = Rust = PowerShell 7.4.6 on `--version`/`-V`/`-File`
  (`aps 0.9.0`) across 16 lint fixtures; `test/ps-parity.ps1` passed. Native
  Windows execution was not performed in this run.

### CIB-008: Harden the release-plan rules and close residual lint divergences

- **Status:** Complete: 2026-09-29
- **Intent:** Tighten release-plan validation beyond the structural minimum and
  retire the three-CLI lint divergences surfaced while porting R001–R004.
- **Expected Outcome:** R001 validates a plausible version rather than
  `v` + one digit; a `*.aps.md` file under `releases/` is not silently denied
  module linting; R002 requires the Target and Status rows to belong to the
  same header table. Separately, the three known cross-CLI divergences are
  either fixed in all three implementations or documented as accepted
  differences with a parity-suite note: symlinked directory traversal on
  `aps lint .`, PowerShell's culture-aware file sort versus byte-order sorting
  in Rust and bash, and the W020/W021 grouping order.
- **Validation:** Fixtures covering `v0garbage.md`, `v9.aps.md`, and a record
  whose Target and Status rows sit in different tables; `./test/cli-parity.sh`
  green with mixed-case sibling filenames and a symlinked directory in scope;
  `./test/run.sh` and `./test/ps-parity.ps1` pass.
- **Identified From:** CIB-006 (2026-09-12). The porter mirrored the Rust
  reference exactly, as D-039 requires, and reported the weaknesses rather than
  silently "improving" one implementation — which would itself have created a
  divergence.
- **Files:** `cli/src/lint.rs`, `cli/src/parser.rs`, `lib/rules/release.sh`,
  `lib/rules/Release.psm1`, `lib/lint.sh`, `lib/Lint.psm1`,
  `lib/Output.psm1`, `test/cli-parity.sh`, `test/ps-parity.ps1`,
  `test/fixtures/**`, `docs/release-planning.md`, `docs/usage.md`
- **Confidence:** medium
- **Dependencies:** CIB-006
- **Notes:** Any change here lands in all three CLIs in the same work item —
  fixing the Rust rule alone would re-open the gap CIB-006 just closed.
  The PowerShell sort fix (`[StringComparer]::Ordinal`) changes ordering for
  every file type, not just release plans, so it needs its own parity pass.
- **Results:** All three CLIs now enforce the version shape and single-table
  header defined in D-006; `.aps.md` files under `releases/` receive normal
  module/simple validation. Rust skips discovered symlinks, PowerShell sorts
  file paths ordinally, and bash/PowerShell group W020/W021 with their parent
  file in text and JSON. No accepted divergence was needed for ISS-014 or
  ISS-015. New release and module fixtures pin malformed versions, split and
  fenced headers, missing separators, APS classification, and mixed-case
  ordering. A temporary federation fixture covers directory/file symlinks,
  a symlink cycle, and collision groups after child files.
- **Verification (2026-09-29):** 237 Rust tests passed; `./test/run.sh` and
  `test/ps-parity.ps1` passed. Full-text and exit-code parity passed across
  16 fixtures with a fresh Rust build and PowerShell 7.4.6 on Linux. Parsed
  JSON also matched across all three CLIs for the collision, release-hardening,
  and module-order fixtures. `./bin/aps lint plans` checked 50 files without
  warnings or errors; markdownlint, Rust formatting, and clippy passed.
  Native Windows execution was not performed in this run.

### CIB-009: Align the local Rust toolchain with CI

- **Status:** Complete: 2026-12-19
- **Intent:** Make `cargo clippy` locally mean the same thing it means in CI, so
  a contributor cannot pass every gate and still turn the pipeline red.
- **Expected Outcome:** A contributor running the documented pre-push checks
  gets the same clippy lint set as CI. Adding `rust-toolchain.toml` with
  `channel = "stable"` is the proposed fix: rustup then resolves the current
  stable locally, matching `dtolnay/rust-toolchain@stable` in CI without
  freezing a version. `CONTRIBUTING.md` names the checks to run and notes that
  an out-of-date stable will miss lints.
- **Validation:** On a machine whose default stable is older than CI's, a fresh
  clone reproduces CI's clippy result; `cargo clippy --locked --all-targets --
  -D warnings` agrees between local and CI on a commit known to fail the lint.
- **Identified From:** Release review 2026-09-12. The `Rust CLI` job failed on
  `40a0517` with `clippy::unnecessary_sort_by`, a lint that does not exist in
  clippy 0.1.94; the local toolchain was 1.94.1 against CI's 1.98.1, so local
  clippy reported zero errors on the identical code. Fixed forward in
  `5e66e9c` after installing 1.98.1 to verify rather than guess, but nothing
  stops the next contributor hitting the same gap.
- **Files:** `rust-toolchain.toml` (new), `CONTRIBUTING.md`,
  possibly `.github/workflows/ci.yml`
- **Confidence:** medium
- **Dependencies:** none
- **Identified in:** ISS-016
- **Notes:** Decision needed on whether to track stable (`channel = "stable"`,
  local follows CI, but a new stable can introduce lints that break CI
  unannounced) or pin an exact version (reproducible, but CI must pin the same
  and someone must bump both). Tracking stable matches current CI behaviour and
  is the smaller change; pinning trades that for reproducibility. Either beats
  the status quo, where local and CI silently disagree.
- **Results:** Decided for an exact pin (CIB D-009). `rust-toolchain.toml` pins
  `1.100.1` (the stable CI was already resolving) with clippy and rustfmt;
  every `dtolnay/rust-toolchain` step in `ci.yml` and `release.yml` now
  installs that same version instead of floating `@stable`. rustup installs
  the pin on first use in a checkout, so a contributor with a stale default
  stable gets CI's lint set without remembering `rustup update`. A
  `test/run.sh` guard fails if the toml and any workflow disagree or a
  workflow reverts to `@stable`, and `CONTRIBUTING.md` documents the bump.

### CIB-010: Filter Windows key-release events in the setup picker

- **Status:** Complete: 2026-12-19
- **Intent:** Make interactive `aps setup` navigation consume one action per
  physical keypress on Windows terminals.
- **Expected Outcome:** The setup picker handles `KeyEventKind::Press` and
  ignores `Repeat` and `Release` events in both its normal navigation loop and
  running-state loop, matching the existing `aps init` policy. A single
  arrow-key press moves exactly one option in Warp on Windows PowerShell.
- **Validation:** Unit coverage feeds Press/Repeat/Release events through the
  setup input boundary and asserts one navigation step; `cargo test
  --manifest-path cli/Cargo.toml setup` passes; a native Windows smoke check in
  Warp confirms arrow keys no longer skip options.
- **Identified From:** ISS-017, reported 2026-09-18 from a Windows PowerShell
  user running `aps setup` in Warp; source comparison found the press-only
  filter in `cli/src/wizard.rs` but not `cli/src/setup.rs`.
- **Files:** `cli/src/setup.rs`
- **Confidence:** high
- **Dependencies:** none
- **Notes:** The direct `aps setup <tool>` path is unaffected and remains the
  workaround. This is a native TUI input fix, not a bash/PowerShell fallback
  CLI parity change.
- **Results (implementation, 2026-09-18):** Both setup event-loop branches now
  route key events through one press-only boundary. A regression sends Down as
  Press, Repeat, and Release and proves the selection advances once; all 15
  setup tests pass with the locked dependency graph. The required native
  Windows PowerShell/Warp smoke check remains outstanding, so this item stays
  In Progress.
- **Results (closure, 2026-12-19):** Closed on the unit-test evidence above by
  maintainer decision; the native Windows PowerShell/Warp smoke check was
  **not** run. `cargo test --manifest-path cli/Cargo.toml setup` re-run on
  2026-12-19 (pinned toolchain). Reopen via ISS-017 if a Windows user still
  sees skipped options.

### CIB-011: Put install first and stop false "no Windows binary" failures

- **Status:** Complete: 2026-09-18
- **Intent:** Make first-run install discoverable on the README, and stop the
  Windows installer telling a user the native binary is unavailable when the
  asset exists or is already installed.
- **Expected Outcome:** The README's first section is Install (curl, PowerShell,
  Scoop) followed by the 5-minute tour; conceptual comparison sits after that.
  The PowerShell installer maps WOW64 (`PROCESSOR_ARCHITEW6432`) and ARM64
  Windows to the published `x86_64-pc-windows-gnu` asset, replaces an existing
  `aps.exe` via rename so a loaded binary can be updated, and reuses an
  existing native binary instead of falling back and then failing onboarding
  with "Windows release binary" unavailable.
- **Validation:** `npx markdownlint-cli "README.md"`; first README `##` heading
  is `## Install`; `./test/run.sh` Test 32b and Test 39 pass.
- **Identified From:** User report 2026-09-18 — install methods sat below the
  intent-first README pitch (DOCS-002), and a Windows user was told the native
  binary was unavailable (unclear whether missing or already installed).
- **Files:** `README.md`, `scaffold/install.ps1`, `test/run.sh`,
  `test/windows-user-journey.ps1`
- **Confidence:** high
- **Dependencies:** none
- **Identified in:** ISS-018
- **Results:** README now leads with Install then the 5-minute tour; the
  intent-first comparison remains, but after a reader can actually get the
  CLI. The PowerShell installer no longer treats 32-bit PowerShell on 64-bit
  Windows or ARM64 Windows as "no binary", replaces `aps.exe` via
  `aps.exe.old` like `aps update --global`, and keeps an existing native
  binary when download or replace fails instead of claiming none exists.

### CIB-012: Consume the accessible eddacraft-tui release

- **Status:** Complete: 2026-09-18
- **Intent:** Bring APS onto the shared TUI release that contains the accessible
  option styling already proven in anvil.
- **Expected Outcome:** APS depends on published `eddacraft-tui` 0.5.3, so its
  setup and init pickers inherit the WCAG-AA palette and selected-row
  descriptions remain readable on the accent background. No local colour fork
  is introduced in APS.
- **Validation:** `cli/Cargo.lock` resolves `eddacraft-tui` 0.5.3; a render test
  asserts the selected description keeps the highlight foreground; `cargo test
  --manifest-path cli/Cargo.toml`; `cargo clippy --manifest-path
  cli/Cargo.toml --locked --all-targets -- -D warnings`; `cargo fmt
  --manifest-path cli/Cargo.toml --check`.
- **Identified From:** Comparison on 2026-09-18 of APS's locked 0.4.0 against
  anvil's integrated shared crate and the published 0.5.3 release.
- **Files:** `cli/Cargo.toml`, `cli/Cargo.lock`, `cli/src/setup.rs`
- **Confidence:** high
- **Dependencies:** none
- **Notes:** `eddacraft-tui` 0.5.3 contains both upstream fixes: selected-row
  descriptions no longer use muted grey on the accent, and the default accent
  and error colours clear the WCAG AA contrast floor.
- **Results:** APS now resolves published `eddacraft-tui` 0.5.3. A render-level
  regression proves the selected description shares the selected label's
  foreground and background, which fails under the old muted-on-accent style.
  All 233 Rust tests pass; clippy with locked all-targets and rustfmt check are
  clean.

### CIB-013: Use horizontal step navigation in the setup TUI

- **Status:** Complete: 2026-09-18
- **Intent:** Match anvil's wizard convention by making Left and Right navigate
  between setup steps while Up and Down continue to navigate options.
- **Expected Outcome:** Right advances exactly like Enter; Left returns from
  tool selection or confirmation to the setup menu. Left at the root is a safe
  no-op, and neither directional key suggests that completed setup side effects
  can be rolled back from Run or Summary.
- **Validation:** A production-key-path unit test maps real Left and Right arrow
  events through `KeyHandler`, proves Right enters tool selection, Left returns
  to the menu, and Left at the root does not quit; setup and full Rust suites
  pass; the footer advertises the arrow bindings.
- **Identified From:** User-requested parity with anvil on 2026-09-18.
- **Files:** `cli/src/setup.rs`
- **Confidence:** high
- **Dependencies:** CIB-012
- **Results:** The setup picker now treats Right as Enter and Left as a safe
  previous-step action from Tools and Confirm. The root, Run, and Summary states
  do not claim reversible navigation. A production-key-path regression covers
  both arrows and the footer advertises them. All 235 Rust tests and the full
  repository suite pass; clippy and rustfmt are clean.

### CIB-014: Support an optional Merged work-item state

- **Status:** Complete: 2026-12-19
- **Intent:** Let teams record work that has merged but not yet shipped, the
  way anvil-001 does, without the CLI treating it as unknown.
- **Expected Outcome:** A `Merged` item satisfies dependencies, cannot be
  restarted, is verified by `aps audit` like `Complete`, and is shown as
  `[Merged]` by `aps graph`. `aps complete <ID> --merged` moves an In
  Progress item to `Merged: <date>`; a plain `aps complete` (or `aps release
  close`) advances it to `Complete`. Rust and bash behave identically.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml`;
  `bash test/orchestrate.sh`; `bash test/cli-parity.sh` (merged lifecycle leg)
- **Identified From:** User request 2026-12-19 to match anvil-001's lifecycle,
  where items sit at `Merged YYYY-MM-DD via PR #N` until a release advances
  them, and APS orchestration reported them as `Unknown` — blocking every
  dependant.
- **Files:** `cli/src/{parser,next,orchestrate,audit,main}.rs`,
  `lib/orchestrate.sh`, `lib/audit.sh`, `test/fixtures/merged/`,
  `plans/aps-rules.md`, `docs/usage.md`
- **Confidence:** high
- **Dependencies:** none
- **Results:** `normalize_status` now maps `Merged…` to `Merged` in both
  CLIs, and one shared predicate (`satisfies_dependency` /
  `orch_status_satisfies_dependency`) accepts `Complete` or `Merged`. A new
  `test/fixtures/merged/` tree drives Rust unit tests, bash assertions, and a
  ten-step bash-vs-Rust lifecycle leg in `cli-parity.sh` that compares output,
  exit code, and the rewritten module file after every step. `--merged`
  never demotes: on a `Complete` item it is a no-op warning. Lint was already
  three-way and needed no change; recorded as index D-049.

### CIB-015: Confine index module links to the plan root

- **Status:** Complete: 2026-12-19
- **Intent:** Stop `## Modules` links that leave the plan tree from passing as
  valid modules, and stop lint from probing arbitrary paths.
- **Expected Outcome:** W019 reports `Module link target outside plan root`
  for absolute targets and `..` climbs above the index directory, without
  checking whether they exist; A004 reports `outside-root:` likewise. Rust,
  bash, and PowerShell agree.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml link_escapes_root`;
  `bash test/cli-parity.sh` (`link-root/plans` fixture)
- **Identified in:** ISS-002
- **Files:** `cli/src/lint.rs`, `cli/src/audit.rs`, `lib/rules/common.sh`,
  `lib/rules/index.sh`, `lib/rules/Index.psm1`, `lib/audit.sh`,
  `test/fixtures/link-root/`
- **Confidence:** high
- **Dependencies:** none
- **Results:** One lexical helper per CLI (`link_escapes_root`,
  `aps_link_escapes_root`, `Test-ApsLinkEscapesRoot`) accepts `/` and `\`
  separators and treats a leading separator as absolute. ISS-002 proposed
  `realpath`; lexical confinement was chosen instead because it never touches
  the filesystem for an out-of-tree path (the disclosure concern) and behaves
  identically on every platform. The bash helper splits with `read`, not word
  splitting, so segments are never globbed.

### CIB-016: Read terminal header suffixes in orchestration

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Make `aps next` / `start` / `graph` read a compacted item's
  header suffix the way lint and `aps release` already do.
- **Expected Outcome:** An item with no `- **Status:**` field whose header ends
  `— Done`, `— Merged …`, `— Released`, or `— Shipped` is treated as that
  state by orchestration (Done → Complete, Merged → Merged), so it is never
  offered by `aps next`, cannot be restarted, and unblocks its dependants. The
  same holds for a `- **Status:**` field that reads `Released`, `Shipped`, or
  `Released/Shipped via vX.Y.Z`. Rust and bash agree.
- **Validation:** Rust unit test plus a `cli-parity.sh` leg over a fixture
  with suffix-only compacted items.
- **Identified From:** CIB-014 verification 2026-12-19: `next.rs` and
  `orchestrate.sh` infer a status from the header only when it contains
  `Complete`, so `### X-001: Title — Merged 2026-12-01 via PR #9` reads as
  Ready. Pre-existing for `— Done` too; lint's `header_terminal_suffix`
  already recognises all five words.
- **Results:** Rust and bash read all four suffixes and `Released` / `Shipped`
  through one shared rule, matching lint's suffix pattern. `aps complete` advances
  an item with only a `— Merged` suffix by adding a `Status:` line, and
  `aps audit` now verifies these items. Covered by the `terminal-suffix` fixture.
- **Files:** `cli/src/{parser,next}.rs`, `lib/orchestrate.sh`
- **Confidence:** medium
- **Dependencies:** CIB-014
- **Notes:** `Released` / `Shipped` count as `Complete` for dependencies
  (D-010). Scope widened on 2026-12-21 from
  header suffixes to the Status field: a fixture with
  `Status: Released/Shipped via v1.0` reads as `[Unknown]` in `aps graph`, and
  `aps next` reports no ready item for its Ready dependant. anvil-001 has 159
  items in that form.

### CIB-017: Add an optional closed-without-delivery state

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Let a plan record work that was closed without being delivered,
  without orchestration reading it as unknown and silently stranding its
  dependants.
- **Expected Outcome:** One optional work-item state, `Superseded` (alias
  `Removed`), with trailing prose such as `by ADR-12` accepted, is recognised
  by all three lints and by orchestration. It is never offered by `aps next`,
  cannot be started, does not satisfy dependencies, and is exempt from
  required-field checks like other terminal states. Lint warns on any `Ready` or `Draft` item that depends on one.
  `aps-rules.md` and `docs/usage.md` describe it as optional.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml`;
  `bash test/orchestrate.sh`; `bash test/cli-parity.sh` over a fixture with a
  superseded item, a `Removed` item, and a dependant of each
- **Identified From:** anvil-001 survey 2026-12-21: 42 items use
  `Superseded …` and 19 use `Removed …`. A fixture with either reads as
  `[Unknown]`; its Ready dependant is never offered and lint reports nothing.
- **Results:** Orchestration reads `Superseded` and `Removed`, in the Status field
  or as a header suffix, as one state. All three lints exempt it from required
  fields, and a new warning, W025, flags each Ready or Draft item that depends on
  one, including across modules and child plans. An ID that another item also
  defines in a different state is not flagged. `aps release` still counts the
  state as open (ISS-036).
- **Files:** `cli/src/{parser,next,lint}.rs`, `lib/orchestrate.sh`,
  `lib/rules/workitem.sh`, `lib/rules/WorkItem.psm1`,
  `scaffold/plans/aps-rules.md`, `docs/usage.md`
- **Confidence:** medium
- **Dependencies:** CIB-016
- **Notes:** Alias and dependency behaviour decided in D-011. The lint warning
  is what tells a person to re-point or close the dependant.

### CIB-018: Audit Ready items whose Files no longer exist

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Catch Ready work items that have gone stale because the files
  they name were moved or deleted.
- **Expected Outcome:** `aps audit` reports a new advisory finding for each
  `Ready` item whose `Files:` entry names a path that matches no tracked
  file. Globs and brace lists are expanded; a path followed by `(new)` is one
  the item will create and is not flagged. Every CLI that ships `aps audit`
  agrees.
- **Validation:** `cargo test --manifest-path cli/Cargo.toml audit`;
  `bash test/cli-parity.sh` over a fixture with one live, one dead, and one
  `(new)` path
- **Identified From:** anvil-001 survey 2026-12-21:
  `scripts/aps/currency-check.mjs` runs this check over its Ready CIB and
  PRODUCT items as an advisory gate with a baseline file.
- **Results:** New advisory finding A005 in Rust and bash. It never fails the audit
  on its own (D-012). `[` is literal in a path, because route file names use it.
  The check is skipped outside a git repository. Covered by
  `test/audit-files.sh`. Found ISS-037 on the way.
- **Files:** `cli/src/audit.rs`, `lib/audit.sh`, `docs/usage.md`
- **Confidence:** medium
- **Dependencies:** none
- **Notes:** The `(new)` marker and the absence of a baseline file are decided
  in D-012.

### CIB-019: Require a lift condition on holds and blocks

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Stop `Blocked` and deferred items from staying parked on a
  reason nobody can re-check.
- **Expected Outcome:** `aps-rules.md` states that a `Blocked` status carries a
  reason, an observable lift condition, and a date, and that a recorded hold
  is re-evaluated against current evidence instead of being restated. Lint
  warns on a `Blocked` item with no reason text in all three CLIs.
- **Validation:** `bash test/cli-parity.sh` over a fixture with a bare
  `Blocked` item and one with a reason; `./bin/aps lint plans`
- **Identified From:** anvil-001 survey 2026-12-21: its
  `plans/project-context.md` section on re-evaluating held, blocked and
  deferred items.
- **Results:** New lint warning W026 in Rust, bash, and PowerShell. A date alone
  does not count as a reason; an issue number such as `#42` does. Lint does not
  check for the lift condition, only the rules ask for it.
- **Files:** `scaffold/plans/aps-rules.md`, `cli/src/lint.rs`,
  `lib/rules/workitem.sh`, `lib/rules/WorkItem.psm1`, `docs/usage.md`
- **Confidence:** medium
- **Dependencies:** none
- **Notes:** Keep the rule text short; the five-question procedure in
  anvil-001 is project guidance, not portable rules.

### CIB-020: Check stated progress counts against item statuses

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Stop hand-written `N/M` progress counts from drifting away from
  the work-item statuses they summarise.
- **Expected Outcome:** Lint warns when a module's stated count (a
  `- **Progress:** N/M` line or a progress cell in its metadata table)
  disagrees with the count derived from its work items, using the same
  terminal-status set as dependency resolution. All three CLIs agree. A module
  with no stated count, or in journal mode, gets no warning.
- **Validation:** `bash test/cli-parity.sh` over a fixture with one matching
  and one stale count; `./bin/aps lint plans`
- **Identified From:** anvil-001 survey 2026-12-21: stored counts there are
  refreshed by `scripts/aps/index-counts.mjs` and never edited in feature
  PRs. This module's own roll-up count is hand-written.
- **Results:** New lint warning W027 in Rust, bash, and PowerShell. Items closed
  without delivery may be left out of the total or kept in it. A count of
  "coordinated" items, as in the conductor template, is about other modules and is
  not checked. This module's own count now is.
- **Files:** `cli/src/lint.rs`, `lib/rules/module.sh`,
  `lib/rules/Module.psm1`, `docs/usage.md`
- **Confidence:** medium
- **Dependencies:** CIB-016
- **Notes:** Does not overlap with PROG-003, which discourages index `N/M`
  cells for journal modules; this item checks counts inside other modules
  (D-013). A write mode that refreshes the count is out of scope here.

### CIB-021: Scope release-intent metadata on work items

- **Status:** Complete: 2026-12-25
- **Intent:** Decide whether APS should let a work item say that merged work
  must not ship yet, and under what condition it may.
- **Expected Outcome:** A recorded decision on optional `Release intent:`
  (`candidate | hold | never`) and `Hold condition:` fields: either a scoped
  follow-up item in which `aps release` lists held items separately from what
  ships, or a decision that these stay project-local, with the reason.
- **Validation:** Decision recorded in this module's `## Decisions`; any
  follow-up item passes `./bin/aps lint plans`
- **Identified From:** anvil-001 survey 2026-12-21: about 200 items carry
  `changeType` and `releaseIntent`, 29 carry `holdCondition`.
- **Confidence:** low
- **Dependencies:** none
- **Results:** Decided on 2026-12-24 to support both as optional fields (D-014).
  The build is scoped as REL-006, which needs a design first. `changeType`,
  `releaseScope`, and `releaseNote` stay project-local.

### CIB-022: Document triage fields for standing intake modules

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Give standing intake modules a shared way to say how bad an item
  is and whether it should be picked up now.
- **Expected Outcome:** `aps-rules.md` and the module documentation describe
  optional `Priority:` and `Currency:` work-item fields with a small suggested
  vocabulary, as guidance for standing modules only. `Priority:` suggests
  `high | medium | low`. No template gains a
  required field and lint does not check the values.
- **Validation:** `npx markdownlint-cli "**/*.md"`; `./bin/aps lint plans`
- **Identified From:** anvil-001 survey 2026-12-21: 427 items carry
  `Priority:` (P0–P3) and 123 carry `Currency:`
  (`current | next-cut | backlog | stale`).
- **Results:** Described in `aps-rules.md` and `docs/conductor-modules.md`, which
  also gains a section on standing intake modules.
- **Files:** `scaffold/plans/aps-rules.md`, `docs/`
- **Confidence:** low
- **Dependencies:** none
- **Notes:** The `Priority:` vocabulary is decided in D-015. Ordering
  `aps next` by these fields is out of scope.

### CIB-023: Document cross-module callout conventions

- **Status:** Complete: 2026-12-25
- **Promoted:** auto 2026-12-25
- **Intent:** Give authors one documented way to point from an item or module
  to related work in another module.
- **Expected Outcome:** `aps-rules.md` lists `Coordinates with:`,
  `Supersedes:`, and `Superseded by:` as optional prose callouts, says they do
  not affect dependency resolution, and says to sweep them when the work
  closes.
- **Validation:** `npx markdownlint-cli "**/*.md"`; `./bin/aps lint plans`
- **Identified From:** anvil-001 survey 2026-12-21: 137 uses of
  `Coordinates with:`. This module's intake rules already rely on
  `Superseded by:` without it being defined anywhere.
- **Results:** Described in `aps-rules.md`, which also separates the
  `Superseded by:` callout from the `Superseded` status (CIB-017).
- **Files:** `scaffold/plans/aps-rules.md`
- **Confidence:** medium
- **Dependencies:** none

## Status Roll-up

- **Concern:** Standing APS maintenance intake
- **Progress:** 23/23 work items Complete
- **Readout:** CIB-002, CIB-003, and CIB-004 are complete with native Windows
  CI evidence. CIB-001 (plan status consolidated into `aps-planning`) completed on 2026-12-19. CIB-005
  (plan-doctor false positives, issue #132) and CIB-006 (release-lint three-CLI
  parity) completed on 2026-09-12. CIB-007 (version surface on the fallback
  CLIs) completed on 2026-09-29. CIB-008 (release-rule hardening plus residual
  lint divergences) completed on 2026-09-29. CIB-009 (local Rust toolchain
  drifting from CI's) completed on 2026-12-19 with an exact toolchain pin. CIB-010 (Windows setup picker
  consuming key-release events) completed on 2026-12-19 on unit-test evidence.
  CIB-011 (README install placement plus false "no Windows binary" installer
  failures) completed on 2026-09-18. CIB-012 (accessible eddacraft-tui 0.5.3
  adoption) completed on 2026-09-18. CIB-013 (anvil-style Left/Right setup step
  navigation) completed on 2026-09-18. CIB-014 (optional `Merged` work-item
  state, D-049) completed on 2026-12-19; its verification found CIB-016
  (orchestration ignores terminal header suffixes). CIB-015 (index
  module links confined to the plan root, ISS-002) completed on 2026-12-19.
  CIB-017 through CIB-023 were added as Draft on 2026-12-21 from a survey of
  anvil-001's deviations from canonical APS, and CIB-016 was widened to cover
  `Released` / `Shipped` in the Status field. CIB-021 (release-intent
  metadata) completed on 2026-12-25: D-014 records the decision and REL-006 the
  build. CIB-016 to CIB-020, CIB-022, and CIB-023 were promoted to Ready on
  2026-12-25 (PROMO-005). CIB-016 (finished items recognised by header suffix,
  `Released`, or `Shipped`) completed on 2026-12-25.
  CIB-017 (optional `Superseded` state and W025) completed on 2026-12-25.
  CIB-018 (`aps audit` reports Ready items whose files are gone) completed on
  2026-12-25.
  CIB-019 (lift conditions on blocked items, and W026) completed on 2026-12-25.
  CIB-020 (lint checks stated progress counts, W027) completed on 2026-12-25.
  CIB-022 (triage fields for standing intake modules) completed on 2026-12-25.
  CIB-023 (cross-module callouts) completed on 2026-12-25.

## Decisions

- **D-001:** Lifecycle — _decided 2026-07-16: standing conductor module._ CIB
  remains active while APS is active and does not close when temporarily empty.
- **D-002:** Plan-status ownership — _decided 2026-07-16: APS planning owns the
  behaviour._ A standalone skill is unnecessary; compatibility aliases may
  forward to the canonical planning surface during migration.
- **D-003:** Installer interaction — _decided 2026-07-16: one interactive
  journey._ The no-argument curl entrypoint should hand off to the native TUI
  on supported terminals rather than require a second `aps init` command.
- **D-004:** Init selection authority — _decided 2026-07-16: the generated root
  index must match the reviewed project-shape/template selection._ Internal
  template installation must not diverge from the user-visible choice.
- **D-005:** Windows user contract — _decided 2026-07-17: native PowerShell is
  first-class for user-facing APS workflows._ Git Bash and WSL may be used by
  agents or contributors, but users must be able to install and operate APS
  without them. Windows compatibility requires native behavioural evidence;
  cross-compilation and PowerShell-on-Ubuntu checks are supporting evidence.

- **D-006:** Release validation — _decided 2026-09-29: require three numeric
  version components, with optional dot-separated ASCII prerelease/build
  identifiers._ R001 checks shape without enforcing SemVer precedence or
  leading-zero restrictions. R002 requires Target and Status in one table
  body within the first 20 lines, after a header and separator, outside fences.
  `.aps.md` files keep their normal APS classification under `releases/`.
- **D-007:** Lint discovery and output — _decided 2026-09-29: directory scans
  skip symbolic links and keep findings grouped in discovery order._ Explicit
  file targets remain supported. PowerShell uses ordinal file sorting to
  match Rust/bash for mixed-case paths; collision warnings stay with their
  parent file in text and JSON. Full-text parity includes valid files and
  counts so discovery differences cannot hide behind identical warnings.
- **D-008:** Plan-root link confinement — _decided 2026-12-19: lexical, not
  `realpath`._ ISS-002 proposed canonicalising module links; CIB-015 instead
  rejects absolute targets and `..` climbs above the index directory without
  touching the filesystem, so an out-of-tree path is never probed and the
  result is identical on every platform. A symlink inside the plan root that
  points elsewhere is the repository owner's deliberate choice and still passes.
- **D-009:** Rust toolchain — _decided 2026-12-19: pin an exact version._
  Tracking `stable` lets a new release add lints that turn CI red unannounced,
  and a `stable` toolchain file does not update an already-installed stale
  stable. An exact pin in `rust-toolchain.toml`, mirrored in the workflows and
  enforced by `test/run.sh`, makes local and CI clippy identical; the cost is a
  deliberate bump of both together.
- **D-010:** `Released` / `Shipped` — _decided 2026-12-24: they count as
  `Complete` for dependencies._ `aps-rules.md` already allows them as terminal
  compaction. Applies to CIB-016.
- **D-011:** Closed without delivery — _decided 2026-12-24: one state,
  `Superseded`, with `Removed` as an alias; it does not satisfy
  dependencies._ The dependant's premise is gone, so a person should re-point or
  close it. The alias lets existing anvil-001 items work without edits.
  Applies to CIB-017.
- **D-012:** Stale `Files:` audit — _decided 2026-12-24: `(new)` after a path
  marks one the item will create, and there is no baseline file._ This repo's
  plans already use `(new)`, and the finding is advisory. Applies to CIB-018.
- **D-013:** Stated counts — _decided 2026-12-24: CIB-020 skips journal-mode
  modules._ PROG-003 owns those.
- **D-014:** Release intent — _decided 2026-12-24: support optional
  `Release intent:` and `Hold condition:` fields._ About 200 anvil-001 items
  already carry an intent. REL-006 owns the design and build. Resolves CIB-021.
- **D-015:** Work-item `Priority:` — _decided 2026-12-24: suggest
  `high | medium | low`._ The templates already use it. Lint does not check
  the values, so projects using P0–P3 can keep them. Applies to CIB-022.

## Notes

- Seeded from the standing-CIB pattern already proven in `anvil-001` and
  proposed for APS in `plans/brainstorms/2026-06-15-aps-upstream-brief.md`.
