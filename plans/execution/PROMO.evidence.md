# PROMO evidence

Results for PROMO-001 to PROMO-004 against
[the approved mapping](../verification/PROMO.mapping.json), revision PROMO@3.
Commands and tools are in [the project profile](../verification/profile.json).
Run on Linux, 2026-12-24, with PowerShell 7.6.9.

## Checks

| Check | Result |
| ----- | ------ |
| `cargo test --locked` | 314 passed |
| `cargo test --locked promote_exhaustive_` | 61 passed: 60 domain entries and the list check |
| `cargo fmt --check`, `cargo clippy -D warnings` | Clean |
| `bash test/run.sh` (includes `promote.sh`, `orchestrate.sh`) | Passed; the `aps doctor` test skipped because no release binary was built |
| `APS_PWSH=... bash test/promote.sh` | Passed for bash and Rust, with PowerShell `aps update` |
| `APS_PWSH=... bash test/cli-parity.sh` | Bash, Rust, and PowerShell identical |
| `pwsh ./test/ps-parity.ps1` | Passed |
| `./bin/aps lint plans`, `npx markdownlint-cli "**/*.md"` | Clean |

## Obligations

| Obligation | Evidence |
| ---------- | -------- |
| PROMO-ELIG@2, PROMO-EXPLAIN@1, PROMO-MATCH@1 | `promote_exhaustive_*`, `promote_lists_every_failed_condition`, parity |
| PROMO-CHAIN@1 | `promote_chain_in_one_pass_and_cycles_never`, parity |
| PROMO-PREVIEW@1 | `promote_preview_and_next_never_write`, `promote.sh` |
| PROMO-WRITE@1 | `promote_write_changes_only_the_promoted_item`, `promote.sh` (file mode), parity (CRLF) |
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
| PROMO-RULES@1 | Text review by the verifier; `git diff templates/` is empty |
| PROMO-ADOPT@1 | Not started: PROMO-005 waits for the owner |

## Behaviour with the setting off

The bash CLI from the base revision was run beside the new bash and Rust CLIs on
copies of the `merged`, `orchestrate`, and `promote` fixtures. Commands were
`next`, `graph`, `start`, and `complete`, with the setting absent, `false`, and
invalid. 88 comparisons of stdout, exit code, and files found no difference.

## Do the tests notice a broken rule?

Thirteen rules in the Rust code were disabled one at a time: module status,
status note, open questions, approval gate, earlier promotion, duplicate ID,
lint, unknown decision, dependency prose, the repeat loop, the plan-tree filter,
the module filter, and the setting's scope. Tests failed each time.

## Planner runs

The generated planner instructions were given to Claude Sonnet 5.6 on copies of
`test/fixtures/promote-agent`, with the request to get the plan ready.

| Setting | GREET-001 (preparable) | GREET-002 (gated) | GREET-003 (undecided) | REPORT-001 (Draft module) |
| ------- | ---------------------- | ----------------- | --------------------- | ------------------------- |
| On | Validation written, then Ready | Draft | Draft; question moved to `Open questions:` | Draft |
| Off | Validation written, still Draft | Draft | Draft; question moved to `Open questions:` | Draft |

Both runs ended with the open questions and a proposed default for each.
