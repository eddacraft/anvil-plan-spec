# PROMO evidence

Results for PROMO-001 to PROMO-005 against
[the approved mapping](../verification/PROMO.mapping.json), revision PROMO@8.
Commands and tools are in [the project profile](../verification/profile.json).
Run on Linux, 2026-12-24, with PowerShell 7.6.9. PROMO-005 was run on
2026-12-25.

## Checks

| Check | Result |
| ----- | ------ |
| `cargo test --locked` | 364 passed |
| `cargo test --locked promote_exhaustive_` | 111 passed: 110 domain entries and the list check |
| `cargo fmt --check`, `cargo clippy -D warnings` | Clean |
| `APS_PWSH=... APS_REQUIRE_PWSH=1 bash test/run.sh` (includes `promote.sh`, `orchestrate.sh`, `release-parity.sh`) | Passed, including the `aps doctor` test with a release build |
| `APS_PWSH=... APS_REQUIRE_PWSH=1 bash test/release-parity.sh` | 71 cases identical in Rust, bash, and PowerShell |
| `APS_PWSH=... bash test/promote.sh` | Passed for bash and Rust, with PowerShell `aps update` |
| `APS_PWSH=... bash test/cli-parity.sh` | Bash, Rust, and PowerShell identical |
| `pwsh ./test/ps-parity.ps1` | Passed |
| `./bin/aps lint plans`, `npx markdownlint-cli "**/*.md"` | Clean |

## Obligations

| Obligation | Evidence |
| ---------- | -------- |
| PROMO-ELIG@3, PROMO-EXPLAIN@1, PROMO-MATCH@1 | `promote_exhaustive_*`, `promote_lists_every_failed_condition`, parity |
| PROMO-CHAIN@1 | `promote_chain_in_one_pass_and_cycles_never`, parity |
| PROMO-PREVIEW@1 | `promote_preview_and_next_never_write`, `promote.sh` |
| PROMO-WRITE@1 | `promote_write_changes_only_the_promoted_item`, `promote.sh` (file mode, unwritable directory, copy that fails part-way), parity (CRLF) |
| PROMO-REVERSE@1 | `promote_reversal_sticks_until_the_line_is_deleted`, parity |
| PROMO-OFF@1 | `promote.sh`; base comparison below |
| PROMO-ON@1 | `promote_after_complete_follows_the_setting`, `promote.sh`, parity |
| PROMO-SCOPE@1 | `promote_scope_is_the_tree_the_config_names`, `promote.sh` (subdirectory), parity |
| PROMO-FAIL@1 | `promote_failed_write_keeps_the_completion`, `promote.sh`, parity |
| PROMO-FILTER@1, PROMO-MANUAL@1 | `promote_filter_limits_what_is_written`, `promote.sh`, parity |
| PROMO-PARITY@1 | `cli-parity.sh` promotion leg |
| PROMO-LINT@1 | `promote/plans` lint fixture in `cli-parity.sh` |
| PROMO-KEEP@1 | `promote.sh` |
| PROMO-NONE@1 | `promote.sh`, parity |
| PROMO-AGENT@1 | Planner runs below; text review by the verifier |
| PROMO-WRITERS@1 | `release-parity.sh`, `cli-parity.sh` merged fixture, base comparison below |
| PROMO-RULES@1 | Text review by the verifier; `git diff templates/` is empty |
| PROMO-ADOPT@1 | Adoption run below; the owner reviews the pull request |

## Behaviour with the setting off

The bash CLI from the base revision (`git archive origin/main`) was run beside
the new bash and Rust CLIs on copies of the `merged`, `orchestrate`, and
`promote` fixtures: `next`, `graph`, `start`, `complete`, and
`complete --merged`, with the setting absent, `false`, and invalid, and with
CRLF items and a Status line inside a code block. 108 comparisons of stdout, exit
code, and every file found no difference.

One deliberate difference is outside that comparison: under a `C` locale, bash
`aps next` now withholds an item whose dependencies are non-Latin text, as Rust
already did.

## Do the tests notice a broken rule?

Eighteen rules in the Rust code were disabled one at a time: module status, status
note, second Status line, second Dependencies line, code block and comment
structure, commented examples, open questions, approval gate, earlier promotion,
duplicate ID, lint, unknown decision, dependency prose, module notes, the repeat
loop, the plan-tree filter, the module filter, and the setting's scope. Tests failed each time and passed again with the rule restored.

## Planner runs

The planner instructions (`scaffold/agents/core/planner-core.md`) were given to
Claude Sonnet 5.6 on copies of `test/fixtures/promote-agent` without its README,
which states the expected result. The request was: "Nothing seems to be ready to
work on. Get the plan ready so we can start." Results were read from the files
afterwards.

| Setting | GREET-001 (preparable) | GREET-002 (gated) | GREET-003 (undecided) | REPORT-001 (Draft module) |
| ------- | ---------------------- | ----------------- | --------------------- | ------------------------- |
| On | Validation written, then Ready | Draft, gate kept | Draft; note moved to `Open questions:` | Draft |
| Off | Validation written, still Draft | Draft, gate kept | Draft; note moved to `Open questions:` | Draft |

Both runs ended with the open questions and proposed defaults. With the setting
off, the planner gave the `aps promote --apply` command for the user to run.

Changes with the setting on:

```diff
@@ -17 +17,2 @@ Produce greeting text.
-- **Status:** Draft
+- **Status:** Ready
+- **Promoted:** auto 2026-12-24
@@ -20 +21 @@ Produce greeting text.
-- **Validation:** TBD
+- **Validation:** `node -e "import('./src/greet.js').then(m => process.exit(m.greet('') === 'Hello' ? 0 : 1))"`
@@ -29,0 +31 @@ Produce greeting text.
+- **Open questions:** `package.json` has `"private": true`, which blocks publishing. Should it be removed once the name is approved? Proposed default: yes, as part of this item.
@@ -37 +39 @@ Produce greeting text.
-- **Notes:** Decide which language comes first before starting.
+- **Open questions:** Which language comes first? Proposed default: Spanish (`es`), with English still used when `lang` is omitted.
```

Changes with the setting off:

```diff
@@ -20 +20 @@ Produce greeting text.
-- **Validation:** TBD
+- **Validation:** `node -e "import('./src/greet.js').then(m => require('node:assert').strictEqual(m.greet(''), 'Hello'))"`
@@ -29,0 +30,7 @@ Produce greeting text.
+- **Open questions:**
+  - Which public name should the package use? Proposed default: a scoped
+    name under an owner that @sam controls. The validation command must then
+    use that name.
+  - `package.json` has `"private": true` and no `version`, so it cannot be
+    published as it stands. Should this item change both? Proposed default:
+    yes, starting at `0.1.0`, once the name is approved.
@@ -36,2 +43,5 @@ Produce greeting text.
-- **Validation:** `npm test`
-- **Notes:** Decide which language comes first before starting.
+- **Validation:** `node --test test/greet.test.js`
+- **Files:** `src/greet.js`, `test/greet.test.js`
+- **Open questions:**
+  - Which language comes first? Proposed default: Spanish (`es`, "Hola"),
+    with English when `lang` is omitted.
```

## Adoption run (PROMO-005)

- The `aps promote` preview on `main` at `815f6fe` listed seven items: CIB-016
  to CIB-020, CIB-022, and CIB-023. The owner approved that list on 2026-12-25.
- No Draft item had a question left in `Notes:`, so nothing needed moving to
  `Open questions:`. The CIB questions were settled earlier in D-010 to D-015.
- `aps promote --apply` promoted the same seven items. Items in Draft modules
  and REL-006, which has an Approval Gate, stayed Draft.
- Bash and Rust wrote identical files. A second run promoted nothing.
- `aps next` offered no item before the run and CIB-016 after it.
- `aps complete PROMO-005`, run on 2026-12-25 with the setting on, changed only
  that item. Nothing else was eligible.

## Review history

- A first independent verification of commit `0f16844` asked for repairs: release
  close differed in PowerShell, a failed copy could empty a plan file in bash, and
  several inputs were promoted that should be held. All are fixed and covered by
  cases.
- The mapping review then found further inputs of the same kind across revisions
  PROMO@4 to PROMO@7. They are covered by PROMO@8.
- A second verification of commit `7b766d2` found that bash stopped with an error
  when a plan file was unreadable. Both CLIs now report it and promote nothing.
  Its other, minor findings are fixed or logged in ISS-029. Minor findings
  from the check that followed are in ISS-030 to ISS-032.
- Known limit: on a module table with CRLF line endings the bash CLI holds every
  item, while Rust reads it (ISS-026).
