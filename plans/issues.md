# Issues & Questions Tracker

> Development-time discoveries. See `plans/aps-rules.md` → "Issues & Questions
> Tracker" for conventions.

---

## Issues

### ISS-001: Markdown parser is not fence-aware outside build_id_index

| Field      | Value                 |
| ---------- | --------------------- |
| Status     | Closed (2026-07-16)   |
| Severity   | Medium                |
| Discovered | DOGFOOD-002           |
| Module     | VAL                   |

**Context:** Council review (session council-b459ae20) showed `### FAKE-999:`
inside a fenced code block is treated as a real work item by
`get_work_items`, triggering false E005 errors and polluting `aps next` /
`aps graph` item lists. `build_id_index` (cross-file W003) was made
fence-aware during DOGFOOD-002; the shared parser helpers were not.

**Impact:** Code blocks containing example work-item headers produce
false lint errors and phantom orchestration items.

**Resolution (VAL-002):** All shared parser helpers are now fence-aware in
all three CLIs (D-039): `get_work_items` / `Get-ApsWorkItems` /
`PlanFile::work_items`, the E005/W018 content extraction, the W003
in-file ID set and Dependencies scan, and the orchestrate item-content /
status-rewrite scanners. Fenced headers are invisible as items and inert
as terminators. Pinned by `test/fixtures/valid/fenced-examples.aps.md`
(cross-CLI parity corpus), test/run.sh Test 18c, and a Rust parser test;
three-way parity verified bash = Rust = PowerShell.

---

### ISS-002: Link checks follow paths outside the plan root

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-19) |
| Severity   | Low                 |
| Discovered | DOGFOOD-002         |
| Module     | VAL                 |
| Work Item  | CIB-015             |

**Context:** W019 / A004 existence checks resolve `../`-style link targets
without confining them to the plan root, so an out-of-tree file that exists
passes as a valid module link, and lint output echoes attacker-chosen paths
(a filesystem existence oracle when logs are shared). Flagged by the council
security reviewer; deferred — requires `realpath` canonicalisation across
bash + PowerShell engines.

**Impact:** Semantically invalid index links pass; minor information
disclosure in shared CI logs.

**Resolution (CIB-015):** Module links are confined to the directory holding
the index in all three CLIs and in `aps audit` (Rust and bash). The check is
lexical rather than `realpath`-based: an absolute target, or one whose `..`
segments climb above the root (`/` or `\` separators), is reported as
"outside plan root" without touching the filesystem, so out-of-tree paths are
never probed and the result does not depend on symlinks or platform path
rules. W006 skips such targets. Pinned by `test/fixtures/link-root/` in the
cross-CLI parity corpus and a Rust unit test.

---

### ISS-003: Plan-status behaviour is split across deprecated and current surfaces

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-12-19) |
| Severity   | Medium     |
| Discovered | 2026-07-16 |
| Module     | CIB        |
| Work Item  | CIB-001    |

**Context:** APS decisions D-015 and D-023 say `/plan-status` behaviour belongs
inside the APS planning skill and active command files are no longer shipped.
The planner agent contains the standard report, but the installed planning
skill does not explicitly own the natural-language query, while the Rust setup
path still writes deprecated Claude command files.

**Impact:** Different installation and agent surfaces can answer the same status
request differently, and duplicated instructions can drift.

**Tracking:** [CIB-001](./modules/continuous-improvement-backlog.aps.md)

**Resolution:** The `aps-planning` skill owns the natural-language status
query and the standard report; the planner agent defers to it. The shipped
`scaffold/commands/` payload is deleted and no init, setup, or update path in
the Rust, bash, or PowerShell CLI installs `.claude/commands/`; migration still
backs up and removes legacy copies.

---

### ISS-004: Public curl installation does not enter the native TUI

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-07-17) |
| Severity   | Medium     |
| Discovered | 2026-07-16 |
| Module     | CIB        |
| Work Item  | CIB-002    |

**Context:** In the observed first-run journey, the no-argument public
`curl | bash` entrypoint presents the shell mode picker. The richer native TUI
appears only after installation when the user separately runs `aps init`, even
though installer decision D-029 calls for handing off to the same choice model.

**Impact:** First-time users see two different setup experiences and must infer
that a second command is required to reach the intended initializer.

**Implementation:** The default interactive installer now performs native
onboarding in one run; explicit `--onboard` and `--menu` modes keep automation
and advanced choices deterministic. Close after native Windows CI evidence.

**Tracking:** [CIB-002](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-005: Monorepo init can produce the single-project root index

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-07-17) |
| Severity   | Medium     |
| Discovered | 2026-07-16 |
| Module     | CIB        |
| Work Item  | CIB-003    |

**Context:** In the observed native init journey, selecting Monorepo installs
the monorepo template asset but the generated `plans/index.aps.md` uses the old
single-project index. Source-level scaffold tests already assert the intended
monorepo content, so the mismatch may be in the released binary, wizard state,
or the end-to-end selection path rather than the pure scaffold planner.

**Impact:** The generated plan contradicts the reviewed setup choice and starts
a monorepo with the wrong planning structure.

**Implementation:** Project shape now owns root-index generation, wizard shape
changes repair the root-template selection, contradictory flags are rejected,
and native user-journey tests assert monorepo index content plus config. Close
after the native Windows shape journey passes.

**Tracking:** [CIB-003](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-006: Windows user journeys lack native runtime validation

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-07-17) |
| Severity   | Medium     |
| Discovered | 2026-07-17 |
| Module     | CIB        |
| Work Item  | CIB-004    |

**Context:** CI cross-compiles the Rust CLI for Windows and runs PowerShell
parity under Ubuntu, but no native Windows job exercises `aps.exe` through a
representative user journey from PowerShell.

**Impact:** Windows-specific path, process, encoding, executable, or installer
regressions can ship while existing portability checks remain green.

**Tracking:** [CIB-004](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-007: Rust lint misclassifies Windows paths

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-07-17) |
| Severity   | Medium     |
| Discovered | 2026-07-17 |
| Module     | CIB        |
| Work Item  | CIB-004    |

**Context:** The first native Windows user journey reached `aps lint` with a
valid monorepo root, but Rust path classification treated
`plans\index.aps.md` as a simple module because its rules only recognised `/`
separators.

**Impact:** Native Windows lint applies the wrong validation rules to indexes,
modules, actions, and releases even though the same project passes on Unix.

**Implementation:** Normalise separators at the parser classification boundary
and cover Windows-style paths with parser and lint regression tests. Close
after the native Windows journey passes.

**Tracking:** [CIB-004](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-008: Windows PowerShell 5.1 misparses installer string

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-07-17) |
| Severity   | Medium     |
| Discovered | 2026-07-17 |
| Module     | CIB        |
| Work Item  | CIB-004    |

**Context:** After PowerShell 7 completed the full native journey, Windows
PowerShell 5.1 parsed the UTF-8 installer without a BOM. An em dash inside a
double-quoted error message was decoded with a smart-quote byte, prematurely
closing the string and producing a misleading missing-brace error.

**Impact:** The public installer cannot be parsed by Windows PowerShell 5.1
even though its PowerShell 7 journey passes.

**Implementation:** Keep executable installer strings ASCII-safe where
un-BOMed source decoding can create PowerShell quote characters. Close after
the Windows PowerShell 5.1 journey passes.

**Tracking:** [CIB-004](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-009: PowerShell 5.1 promotes expected native stderr

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-07-17) |
| Severity   | Low        |
| Discovered | 2026-07-17 |
| Module     | CIB        |
| Work Item  | CIB-004    |

**Context:** Windows PowerShell 5.1 completed installation, hooks, and lint in
the native journey, then promoted the expected stderr from an empty `aps next`
queue into a terminating `NativeCommandError` because the harness redirects
native stderr while using `ErrorActionPreference = Stop`.

**Impact:** The compatibility gate fails before it can assert the documented
exit code and status message even though the CLI behaves correctly.

**Implementation:** Capture commands with expected non-zero results under a
temporary non-terminating preference, preserve their output and exit code, and
restore strict error handling immediately afterwards. Close after the Windows
PowerShell 5.1 journey passes.

**Tracking:** [CIB-004](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-010: plan-doctor rules disagree with the documented status vocabulary

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-09-12) |
| Severity   | High       |
| Discovered | 2026-07-26 |
| Module     | CIB        |
| Work Item  | CIB-005    |

**Context:** The bundled `plan-doctor` skill hard-codes a status set and a
filename convention that `plans/aps-rules.md` does not require. W03 omits the
documented `Proposed` → `Draft` and `Done` → `Complete` aliases, W04 inherits
the same gap by treating only `Complete`/`Merged`/`Released`/`Shipped` as
terminal, and W02 flags every module whose filename lacks a numeric prefix —
a convention no consumer plan follows.

**Impact:** Roughly 385 warnings fire on a consumer plan with no real defects
(162 `Done` and 132 `Proposed` statuses, plus all 91 module filenames), which
makes the skill unusable and trains readers to ignore its output. The skill
bytes are managed and embedded in the binary, so a consumer cannot patch it
locally without desyncing `.aps-managed.json`.

**Tracking:** [CIB-005](./modules/continuous-improvement-backlog.aps.md),
[issue #132](https://github.com/eddacraft/anvil-plan-spec/issues/132)

---

### ISS-011: Release-plan lint rules exist only in the Rust CLI

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-09-12) |
| Severity   | Medium     |
| Discovered | 2026-09-12 |
| Module     | CIB        |
| Work Item  | CIB-006    |

**Context:** R001–R004 were implemented in `cli/src/lint.rs` only. The bash and
PowerShell linters never discover `plans/releases/v*.md`, so on this repo's own
plans bash reports 42 files checked where the Rust binary reports 49. The
cross-CLI parity suite carries no release fixtures, so CI cannot see the gap.

**Impact:** A malformed release plan passes both fallback CLIs silently,
breaking the D-039 lockstep guarantee that one command surface behaves
identically across the three implementations.

**Tracking:** [CIB-006](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-012: Completed-work archive was never rolled for v0.4.0–v0.8.1

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-19) |
| Severity   | Low                 |
| Discovered | 2026-09-12          |
| Module     | REL                 |
| Work Item  | REL-005             |

**Context:** `plans/completed.aps.md` jumps from theme-compacted pre-v0.7.0
tables to v0.7.0 and then to the v0.9.0 roll. The task tables for v0.4.0,
v0.5.0, v0.6.0, v0.8.0, and v0.8.1 were never archived — roughly sixty items
across `MONO`, `PKG`, `CIP`, `COND`, `INSTALL`, `REL`, `SPEC`, `TASKS`, and
`CLI` are Complete in their modules but absent from the archive. Until the
2026-09-12 release review, everything up to and including v0.7.0 also sat
under a `## Unreleased` heading, which is how the omission stayed invisible.

**Impact:** The archive cannot be used to answer "what shipped when" for five
releases, and the roll-up convention in `AGENTS.md` ("roll the task table into
`plans/completed.aps.md`") is not being met. Low severity because the module
files remain authoritative and the release narratives record the content.

**Implementation:** Backfill mechanically rather than by hand — this is the
closeout sweep REL-005's `aps release close` is specified to perform from the
prose release records, and the v0.5.0 record is already its acceptance target.
Reconstructing attribution by hand risks fabricating it, so the false
`Unreleased` label was corrected on review and the backfill left to the tool.

**Resolution (2026-12-19):** Backfilled without waiting for the bash port.
`aps release notes` could not drive it alone: it windows by date, two records
carry no ship date or an inconsistent previous-release date, and same-day
completions straddle cuts (the existing v0.7.0 section already claims items
dated on the v0.6.0 ship day). Each release now has a table (and v0.2.0,
v0.3.0 and v0.7.0 a `Backfilled (ISS-012)` subsection) whose rows come from
the item IDs and ranges the release record itself names; the few items no
record names are marked † and attributed by the first git tag containing the
commit that marked them Complete. Nothing was attributed from dates alone.

**Tracking:** [REL-005](./modules/release-planning.aps.md)

---

### ISS-013: Fallback CLIs cannot report their own version

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-09-29) |
| Severity   | Low        |
| Discovered | 2026-09-12 |
| Module     | CIB        |
| Work Item  | CIB-007    |

**Context:** The Rust binary answers `aps --version` with `aps 0.9.0`. The bash
CLI rejects both `--version` and `version` as unknown commands and lists no
version entry in `aps --help`; the PowerShell CLI has no version surface
either. Both fallbacks nonetheless know their version — each defaults
`APS_CLI_VERSION` and writes it as `cli_version` into `.aps/config.yml`.

**Impact:** A user on a fallback CLI who hits the `cli_version` pin-mismatch
warning has no way to ask the CLI which version it is, which is the one
question the warning raises. It also breaks the D-039 expectation that one
command surface behaves identically across the three implementations.

**Resolution (2026-09-29):** CIB-007 adds `--version` and `-V` to the fallback
CLIs, printing the same `aps <semver>` string as clap from `APS_CLI_VERSION` /
`Get-ApsCliVersion`. PowerShell parses `$args` so `pwsh -File --version` is
not swallowed. The bare `version` command stays rejected because the Rust
binary does not accept it. Three-way identity is pinned by
`test/cli-parity.sh`.

**Tracking:** [CIB-007](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-014: Three residual lint divergences across the CLI implementations

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-09-29) |
| Severity   | Low        |
| Discovered | 2026-09-12 |
| Module     | CIB        |
| Work Item  | CIB-008    |

**Context:** Surfaced while porting R001–R004 for CIB-006, on targets outside
that item's scope. (1) `cli/scaffold` is a symlink to `../scaffold`; Rust's
`is_dir()` follows it, so `aps lint .` lints two extra files and raises a W019
that bash `find` and PowerShell `Get-ChildItem -Recurse` never see. (2)
PowerShell's `Find-ApsFiles` uses `Sort-Object FullName`, which is
culture-aware, while Rust and bash sort byte-order — with mixed-case sibling
filenames in one directory this reorders findings. (3) bash and PowerShell run
the cross-tree W020/W021 collision checks before the per-file loop, so a
federation parent's group is emitted first, whereas Rust emits in path order.

**Impact:** `aps lint .` and mixed-case plan trees can produce different output
from different CLIs, which is the condition D-039 exists to prevent. Low
severity: none of the three affects `aps lint plans` on a conventional tree,
which is the documented invocation, and the parity suite is green.

**Implementation:** Fix in all three CLIs together or record as accepted
differences with a note in the parity suite. The PowerShell ordinal-sort fix
changes ordering for every file type, so it needs its own parity pass.

**Resolution (2026-09-29):** CIB-008 aligns recursive discovery by skipping discovered symlinks, uses
ordinal PowerShell file sorting, and groups collision warnings with their
parent file in text and JSON. Full-text parity covers mixed-case
release/module paths and a federation with symlinked files, directories, and a
cycle; parsed JSON matches across the three CLIs.

**Tracking:** [CIB-008](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-015: Release-plan rules are weaker than they read

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-09-29) |
| Severity   | Low        |
| Discovered | 2026-09-12 |
| Module     | CIB        |
| Work Item  | CIB-008    |

**Context:** R001 only requires a literal `v`, one ASCII digit, and a `.md`
extension, so `v0garbage.md` and `v9.aps.md` pass as well-formed release
filenames — it does not validate a version. R002 is satisfied by any two lines
in the first twenty that start `| Target |` and `| Status |`; they need not sit
in the same table, or in a table at all. Separately, Rust classifies
`plans/releases/foo.aps.md` as a release file, so a module placed under
`releases/` silently loses all module linting.

**Impact:** A malformed release record can pass the structural gate, and a
misfiled module is validated by the wrong rule set with no warning. Not a
regression — this is the behaviour CIB-006 deliberately mirrored into bash and
PowerShell rather than diverging from.

**Resolution (2026-09-29):** CIB-008 requires three numeric version components with optional
prerelease/build identifiers. Target and Status must be body rows of one
header table within the first 20 lines, outside fences. Files ending in
`.aps.md` retain module/simple linting under `releases/`. Regression fixtures
and tests pass across Rust, bash, and PowerShell on Linux.

**Tracking:** [CIB-008](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-016: Local clippy silently disagrees with CI's

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-19) |
| Severity   | Medium              |
| Discovered | 2026-09-12          |
| Module     | CIB                 |
| Work Item  | CIB-009             |

**Context:** CI installs `dtolnay/rust-toolchain@stable` and the repo pins no
toolchain, so CI ran clippy 0.1.98 while a contributor environment had 0.1.94.
`clippy::unnecessary_sort_by` does not exist in the older version, so
`cargo clippy --locked --all-targets -- -D warnings` reported zero errors
locally and failed the `Rust CLI` job on the identical commit.

**Impact:** Every pre-push gate can pass and still turn CI red, which is the
one outcome the gates exist to prevent. It costs a CI cycle and teaches
contributors to distrust local validation. The failure mode is silent: there is
no warning that the local lint set is a subset of CI's.

**Implementation:** Proposed fix is `rust-toolchain.toml` with
`channel = "stable"`, so rustup resolves the same current stable CI uses,
plus a `CONTRIBUTING.md` note. Pinning an exact version is the alternative and
needs CI pinned to match. Decision recorded in CIB-009.

**Resolution (CIB-009):** `rust-toolchain.toml` pins an exact version and
every CI/release workflow installs the same one; `test/run.sh` fails on any
disagreement (CIB D-009).

**Tracking:** [CIB-009](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-017: Windows setup picker handles key-release events as navigation

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-19) |
| Severity   | Medium              |
| Discovered | 2026-09-18          |
| Module     | CIB                 |
| Work Item  | CIB-010             |

**Context:** A Windows user running PowerShell in Warp reported that arrow-key
navigation in the interactive `aps setup` picker repeatedly skipped options.
The setup event loop passes every Crossterm `KeyEvent` to `KeyHandler::map`,
so terminals that emit both `Press` and `Release` events advance the selection
twice. The `aps init` wizard already filters for `KeyEventKind::Press` and
documents the Windows behaviour; the separate setup picker lacks that filter
in both its normal and running-state input branches.

**Impact:** Interactive setup is unreliable in affected Windows terminals:
navigation can skip the desired integration and selection keys can be handled
more than once. Direct commands such as `aps setup codex` remain a usable
workaround.

**Implementation:** Both setup input branches now share a press-only event
boundary, and regression coverage proves that one Press/Repeat/Release sequence
produces exactly one navigation action. The automated setup suite passes; the
native Windows PowerShell/Warp smoke check is still required before closing the
issue.

**Resolution (CIB-010):** The setup picker filters to key presses, pinned by a
Press/Repeat/Release regression test. Closed on that unit-test evidence by
maintainer decision; the native Warp smoke check was not run.

**Tracking:** [CIB-010](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-018: Windows installer reports native binary unavailable incorrectly

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-09-18) |
| Severity   | Medium     |
| Discovered | 2026-09-18 |
| Module     | CIB        |
| Work Item  | CIB-011    |

**Context:** A Windows user running the public installer was told the Windows
binary was not available. The latest published release (v0.8.1) includes
`aps-x86_64-pc-windows-gnu.zip`. Three installer defects produce that message
anyway:

1. `Get-ApsReleaseTarget` only matched `PROCESSOR_ARCHITECTURE=AMD64`. 32-bit
   PowerShell on 64-bit Windows reports `x86` (WOW64); ARM64 Windows reports
   `ARM64`. Both returned `$null` and warned "No release binary for ...".
2. `Install-ApsBinary` overwrote `aps.exe` in place. Windows will not replace
   a loaded executable, so a reinstall over an existing `aps.exe` failed and
   the catch reported it as a download failure.
3. Default onboard then hard-failed with "native onboarding requires the
   Windows release binary" even when `~\.aps\bin\aps.exe` was already present.

**Impact:** First-run Windows install looks broken when the asset exists, and
re-running the installer on a machine that already has APS looks like the
binary was never published.

**Resolution (CIB-011):** WOW64 and ARM64 mapping, rename-to-`.old` replace,
and reuse of an existing native binary instead of falling back.

**Tracking:** [CIB-011](./modules/continuous-improvement-backlog.aps.md)

---

### ISS-019: `anvil` workflow failed every PR because the scaffolded install URL does not exist

| Field      | Value      |
| ---------- | ---------- |
| Status     | Closed (2026-10-20) |
| Severity   | Medium     |
| Discovered | 2026-10-20 |
| Module     | CIB        |
| Work Item  | —          |

**Context:** `.github/workflows/anvil.yml` (added by `chore: anvil init` on
2026-09-24) installed anvil with
`curl -fsSL https://raw.githubusercontent.com/eddacraft/anvil/main/install.sh | sh`.
That URL returns 404, and the pipe into `sh` hid the failure, so both the
`anvil / validate` and `anvil / gate` checks ended with
`anvil: command not found` on every pull request, including the Dependabot
override PRs #159 and #160. The `gate` job also had no `ANVIL_LICENSE` secret,
so it would have exited 3 (authentication) even with a working install.

**Resolution:** the workflow now downloads the pinned release installer
(`https://github.com/eddacraft/anvil/releases/download/v${ANVIL_VERSION}/eddacraft-anvil-installer.sh`)
to a file, runs it, adds `~/.cargo/bin` and `~/.local/bin` to `PATH`, and
verifies `anvil --version`. The merge gate runs only when `ANVIL_LICENSE` is
present and otherwise emits a visible notice instead of failing. The dead URL
comes from anvil's own `anvil init` template; the upstream fix is tracked in
`eddacraft/anvil-001`.

### ISS-020: bash output rewrites backslashes in finding messages

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-19 |
| Module     | CIB        |

**Context:** `lib/output.sh` prints findings with `echo -e`, so escape
sequences inside a message are interpreted. A W019/A004 target such as
`\\server\x` prints as `\server\x` in bash but verbatim in Rust and
PowerShell, and `..\x41.aps.md` would print as `..A.aps.md`. Found by the
CIB-015 verifier; present on `main` before that change.

**Impact:** Byte-for-byte parity silently fails for messages that contain
backslashes; the current parity fixtures avoid escape sequences, so CI does
not catch it.

---

### ISS-021: bash `aps migrate` exits 1 after a successful v1 migration

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-19 |
| Module     | CIB        |

**Context:** Found while verifying CIB-001: on a v1 layout with
`.claude/commands/` present, bash `aps migrate <dir>` backs up and removes the
legacy files as intended but exits 1. Reproduces on `main` before CIB-001.

**Impact:** Scripts and CI that check the exit code treat a successful
migration as a failure.

---

### ISS-022: Only Rust writes a managed marker for the plan-doctor skill

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-19 |
| Module     | INSTALL    |

**Context:** Found during CIB-001: a Rust `init --tools claude-code` writes
`.aps-managed.json` for the `plan-doctor` skill, but the bash and PowerShell
installers do not, although D-042 makes managed markers a three-CLI parity
surface. Present on `main` before CIB-001.

**Impact:** `aps update` cannot tell an APS-owned `plan-doctor` from a
user-modified one on bash/PowerShell installs.

---

### ISS-023: `aps release close` edge cases found while porting REL-005

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-19 |
| Module     | REL        |
| Work Item  | REL-005    |

**Context:** The REL-005 bash-port verification found three behaviours shared
by Rust and bash (so not parity gaps):

1. With two federated child plans that each define a module with the same ID
   and both have items to close, `close --apply` rewrites some files and then
   exits 1 ("index Status cell for AUTH moved before the write"), because
   index rows are matched by module ID.
2. The `**Released:**` evidence line keeps trailing whitespace from the old
   status text, which markdownlint flags (MD009).
3. When a module's own table already says Complete but its index row does
   not, `close` advances the items but leaves the stale index row.

**Impact:** (1) leaves a partly applied closeout in a rare federated layout;
(2) and (3) are cosmetic drift.

---

### ISS-024: `aps release` follow-ups from the PowerShell-port verification

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-19 |
| Module     | REL        |
| Work Item  | REL-005    |

**Context:** Advisories from verifying the PowerShell phase of REL-005:

1. Inside an interactive PowerShell session, `.\bin\aps.ps1 release notes
   0.5.0 > notes.md` writes an empty file and `$x = & aps.ps1 release status`
   captures nothing, because output goes straight to the process stdout
   (`[Console]::OpenStandardOutput()`). Process-level redirection through
   `pwsh -File` works. `lint --json` uses the same pattern.
2. bash strips a lone trailing CR on a CRLF file with no final newline; Rust
   and PowerShell keep it inside the status and the evidence line.
3. The release parity corpus has no federated `## Child Plans` fixture and no
   `.aps/config.yml` `plans_dir` case run from a subdirectory; both agree
   today only by ad-hoc checks. Windows PowerShell 5.1 is not exercised in CI.

**Impact:** (1) hurts the PowerShell-heavy adopting team's most likely use of
`notes`; (2) is a pathological input; (3) is a coverage gap.

---

### ISS-025: `Dependencies: none` blocks an item forever

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-24) |
| Severity   | Medium              |
| Discovered | 2026-12-24          |
| Module     | ORCH                |
| Work Item  | PROMO-002           |

**Context:** Dependency checks accepted `None` but not `none`, which this repo's
own CIB items use. The value has no recognisable reference, so it counted as
unmet.

**Impact:** `aps next` never offered such an item, with no message saying why.

**Resolution (PROMO-002):** `none` in any letter case, with or without a final
full stop, means no dependencies in Rust and bash.

---

### ISS-037: Audit misses Draft items whose files are in backticks

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Open                |
| Severity   | Low                 |
| Discovered | 2026-12-25          |
| Module     | DOGFOOD             |

**Context:** `aps audit` A002 splits `Files:` on commas and looks for each piece
on disk as written. A path in backticks, or a brace list, never exists under that
name. Found while building A005 (CIB-018), which reads both.

**Impact:** A Draft item whose files already exist is not reported when its paths
are in backticks, which is how this repo and the examples write them. Reading
them the way A005 does would add findings to existing plans.

---

### ISS-036: Release closeout leaves a module open over a superseded item

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-25) |
| Severity   | Low                 |
| Discovered | 2026-12-25          |
| Module     | REL                 |

**Context:** `aps release close` marks a module Complete when every item in it is
Complete. It counts a `Superseded` item (CIB-017) as open work, as it did before
that state existed.

**Impact:** A module whose remaining items were all delivered stays In Progress
after closeout, and someone must mark it Complete by hand. `aps release status`
counts the item as open too. A fix has to land in Rust, bash, and PowerShell.

**Resolution (REL-006):** In all three CLIs, a superseded item no longer keeps its
module open, and `status` counts it as closed without delivery. A module that is
itself `Superseded` keeps that status.

---

### ISS-035: The promote test depends on downloads from GitHub

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-25) |
| Severity   | Low                 |
| Discovered | 2026-12-24          |
| Module     | DOGFOOD             |

**Context:** `test/promote.sh` ran the bash `aps init` without `APS_LOCAL`, so it
downloaded eight templates from GitHub. If one download failed, the half-made
`plans/` directory made the fallback `aps init` fail too, with its output hidden.

**Impact:** The CLI test suite failed now and then in CI with no explanation. It
also tested the templates on `main`, not the ones in the checkout.

**Resolution:** The test uses the templates in the checkout and reports a failed
`aps init`.

---

### ISS-034: The session-end hook can fail when many files changed

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Open                |
| Severity   | Low                 |
| Discovered | 2026-12-24          |
| Module     | AGENT               |

**Context:** `enforce-plan-update.sh` in the `aps-planning` skill lists changed
files with `echo … | head -10` under `pipefail`. `head` stops reading early, so
`echo` can be killed by SIGPIPE and end the script. It happened in 3 of 1,000
runs with 3,000 changed files, and in none of 3,000 runs with 40.

**Impact:** The hook exits without its own exit code 2 and without the rest of
its message. The skill is synced from `eddacraft-skills`, so the fix belongs
there first.

---

### ISS-033: Bash lint sometimes reports a field that is present as missing

| Field      | Value               |
| ---------- | ------------------- |
| Status     | Closed (2026-12-25) |
| Severity   | Medium              |
| Discovered | 2026-12-24          |
| Module     | VAL                 |

**Context:** The bash rules used `echo "$content" | grep -q …` under `pipefail`.
`grep -q` stops at the first match, so `echo` could be killed by SIGPIPE and the
match then counted as a failure. Found while looking into ISS-035, which has a
different cause.

**Impact:** Occasional false lint findings such as E005, and Draft items wrongly
held by `aps promote`. Under load, required-field checks on one valid item gave
465 false errors in 144,000 runs. Rust and PowerShell are not affected.

**Resolution:** The rules and test scripts pass text to `grep` with a here-string.
The same load test now gives no false errors, and `test/run.sh` rejects new pipes
into `grep -q` or `grep -m`. It also shows the output of a failed orchestrate or
promote script.

---

### ISS-032: Promotion skips folders it cannot read without saying so

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-24 |
| Module     | PROMO      |
| Work Item  | PROMO-002  |

**Context:** `aps promote` stops when a plan file cannot be read, but both CLIs skip
an unreadable folder, such as `plans/designs/` or a child plan, without a
message.

**Impact:** Items that do not depend on anything in that folder are still
promoted, and nobody is told that part of the plan was not checked.

---

### ISS-031: Rust will not promote when a plan path is not valid UTF-8

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-24 |
| Module     | PROMO      |
| Work Item  | PROMO-002  |

**Context:** The Rust CLI opens a converted copy of the path, so a readable file
whose name or folder is not valid UTF-8 is reported as unreadable. Rust
`aps lint` already did the same. Bash reads the file.

**Impact:** Rust `aps promote` exits 1 and promotes nothing; bash promotes. Rust
fails safe.

---

### ISS-030: Bash promotion misses files when `plans` is a symbolic link

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-24 |
| Module     | PROMO      |
| Work Item  | PROMO-002  |

**Context:** The bash CLI's `find` does not follow a `plans` symbolic link, so it
builds no plan-wide ID index and does not check that plan files are readable.
Rust follows the link. Bash `aps lint plans` already fails on such a tree.

**Impact:** Bash holds items that depend on a decision or item in another file,
which Rust promotes. If a file under the link is unreadable, bash still promotes
eligible items; Rust warns and promotes nothing.

---

### ISS-029: Promotion accepts some values that a person would call unfinished

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-24 |
| Module     | PROMO      |
| Work Item  | PROMO-002  |

**Context:** `aps promote` treats `(TBD)`, `TBC`, `N/A`, `<command>`, and
`- [ ] TBD` as filled-in fields, and `Dependencies: ?` as none. A field value
separated from its name by a blank line is not read. `Open question:`
(singular) is not a gate. Rust skips a module file that is not valid UTF-8,
without a message; bash reads it.

**Impact:** An unfinished item written this way can be promoted. The preview
shows it first, unless the automatic setting is on.

---

### ISS-028: The template's commented example is read as a real work item

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Medium     |
| Discovered | 2026-12-24 |
| Module     | ORCH       |
| Work Item  | PROMO-002  |

**Context:** `scaffold/plans/modules/.module.template.md` and
`.simple.template.md` show the work item format inside an HTML comment, with a
`### MOD-001:` heading at the start of a line. The CLIs do not recognise
comments, and an item with no Status counts as Ready.

**Impact:** In a Ready module that keeps the comment, `aps next` offers the
example. If a real item has the same ID, `aps start` may act on the example.
`aps promote` ignores the example, and holds a real item that shares its ID.

---

### ISS-027: Status lines inside code blocks are read and written inconsistently

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-24 |
| Module     | ORCH       |
| Work Item  | PROMO-002  |

**Context:** When an item contains an example `- **Status:**` line in a code
block, `aps next` reads the first Status line and `aps start`, `aps complete`,
and `aps release close` rewrite the last. Neither looks at code blocks. All
three CLIs agree, so a fix has to change them together.

**Impact:** The example can be read as the item's status, or edited in its place.
`aps promote` is not affected: it holds such items.

---

### ISS-026: The bash module-table reader does not accept CRLF

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Severity   | Low        |
| Discovered | 2026-12-24 |
| Module     | ORCH       |
| Work Item  | PROMO-002  |

**Context:** On a module file with CRLF line endings, the bash CLI reads the
metadata table's separator row as the module ID and status (`---`). Rust reads
the file correctly.

**Impact:** The bash CLI skips every item in the module. It fails safe: nothing
is started or promoted. Windows users run the Rust binary.

---

## Questions

### Q-001: Which shared claim transport should team mode use?

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Priority   | High       |
| Discovered | TEAM-000   |
| Assigned   | unassigned |

**Context:** Local exclusive files can coordinate processes sharing one
filesystem, but team projects also need an atomic single winner across
independent clones. The transport must preserve APS portability and auditability
without requiring a hosted APS database.

**Options considered:**

1. Git refs/objects — compare-and-set and outside the worktree, but remote
   namespace support, permissions, discovery, and cleanup need proof.
2. Tracked claim files — visible and portable, but create default-branch churn
   and reproduce the merge conflicts claims are meant to prevent.
3. Provider state — authenticated and visible, but provider-specific and not
   available offline.
4. Required hosted service — strong shared transactions, rejected by current
   APS constraints.

**Related:** TEAM-000, TEAM-001, TEAM-002

---

### Q-002: How do claims affect the effective and declared work-item status?

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Priority   | High       |
| Discovered | TEAM-000   |
| Assigned   | unassigned |

**Context:** Claims should immediately hide contested work from team-aware
`next`, but changing shared APS markdown during claim acquisition causes the
same cross-branch conflicts the coordination plane is intended to avoid. The
design separates declared status from effective coordination views, but must
decide when a successful claim becomes durably `In Progress`.

**Options considered:**

1. Claim only changes the effective view; the actor's implementation PR carries
   the durable `In Progress`/completion edits.
2. A coordinator writes `In Progress` directly to the integration branch.
3. Claim changes the actor's branch copy only, while shared claim state prevents
   another actor selecting the item.

**Related:** TEAM-000, ORCH-002

---

### Q-003: How are actor identity, lease expiry, and takeover trusted?

| Field      | Value      |
| ---------- | ---------- |
| Status     | Open       |
| Priority   | High       |
| Discovered | TEAM-000   |
| Assigned   | unassigned |

**Context:** A local actor name is self-asserted, while a provider can bind an
operation to an authenticated user. Expiry must recover crashed agents without
allowing clock skew, a short pause, or a malicious claimant to steal live work.
APS must define useful coordination semantics without becoming an identity or
authorisation provider.

**Options considered:**

1. Advisory identity with holder-only renew/release and explicit audited
   takeover after expiry.
2. Provider-authenticated identity when available, local advisory fallback.
3. Human approval for every takeover, safer but unsuitable for unattended
   recovery.

**Related:** TEAM-000, TEAM-001, TEAM-002, TEAM-003

---
