#!/usr/bin/env bash
#
# aps promote and the proactive_promote setting, through the command line.
#
# Checks messages, exit codes and files against expected values for the bash CLI
# and, when one is built, the Rust CLI. test/cli-parity.sh compares the two over
# every eligibility case. Set APS_PWSH to include PowerShell's aps update.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FIXTURE="$ROOT/test/fixtures/promote"
WORK_DIR=$(mktemp -d)
trap 'chmod -R u+w "$WORK_DIR"; rm -rf "$WORK_DIR"' EXIT

fail() { printf 'FAIL (%s): %s\n' "$CLI" "$1" >&2; exit 1; }

# Run aps in $DIR, capturing OUT, ERR and RC.
run() {
  RC=0
  OUT=$(cd "$DIR" && "$APS" "$@" 2>"$WORK_DIR/err" </dev/null) || RC=$?
  ERR=$(cat "$WORK_DIR/err")
}

expect() {
  local what="$1" want="$2" got="$3"
  [[ "$got" == "$want" ]] || fail "$what
--- expected
$want
--- got
$got"
}

fresh() {
  DIR="$WORK_DIR/project"
  rm -rf "$DIR"
  cp -R "$FIXTURE" "$DIR"
}

setting() { printf 'plans_dir: plans/\n%s\n' "$1" > "$DIR/.aps/config.yml"; }

status_of() {
  awk -v id="$1" '$0 ~ "^### " id ":" { found = 1 } found && /^- \*\*Status:/ { print $3; exit }' \
    "$DIR/${2:-plans/modules/alpha.aps.md}"
}

test_cli() {
  local today
  today=$(date -u +%Y-%m-%d)

  # Preview: exit 0, nothing written, works with the setting absent.
  fresh
  rm "$DIR/.aps/config.yml"
  run promote alpha
  expect "preview exit code" 0 "$RC"
  expect "preview output" "Would promote 3 items to Ready:
  ALPHA-002: Item ALPHA-002
  ALPHA-003: Item ALPHA-003
  ALPHA-007: Item ALPHA-007

Skipped 4 Draft items:
  ALPHA-004: Item ALPHA-004
    - depends on ALPHA-005 (Draft)
  ALPHA-005: Item ALPHA-005
    - depends on ALPHA-004 (Draft)
  ALPHA-006: Item ALPHA-006
    - has Open questions
    - has an Approval Gate
  ALPHA-008: Item ALPHA-008
    - depends on BETA-001 (Draft)

Preview only. Run again with --apply to write." "$OUT"
  diff -r "$FIXTURE/plans" "$DIR/plans" || fail "preview wrote to the plan"

  # Apply writes exactly those items, once.
  run promote alpha --apply
  expect "apply exit code" 0 "$RC"
  [[ "$OUT" == "Promoted 3 items to Ready:"* ]] || fail "apply output: $OUT"
  expect "lines changed" "$(for _ in 1 2 3; do printf '%s\n' '-- **Status:** Draft' '+- **Status:** Ready' "+- **Promoted:** auto $today"; done)" \
    "$(diff -u "$FIXTURE/plans/modules/alpha.aps.md" "$DIR/plans/modules/alpha.aps.md" | grep -E '^[-+][^-+]|^[-+]- ' )"
  cp "$DIR/plans/modules/alpha.aps.md" "$WORK_DIR/once"
  run promote alpha --apply
  expect "second apply exit code" 0 "$RC"
  [[ "$OUT" == "Nothing to promote"* ]] || fail "second apply output: $OUT"
  cmp "$WORK_DIR/once" "$DIR/plans/modules/alpha.aps.md" || fail "second apply wrote"

  # File mode survives the rewrite.
  fresh
  chmod 640 "$DIR/plans/modules/alpha.aps.md"
  run promote --apply
  expect "file mode" "-rw-r-----" "$(ls -l "$DIR/plans/modules/alpha.aps.md" | cut -c1-10)"

  # Errors.
  run promote nope
  expect "unknown module exit code" 1 "$RC"
  expect "unknown module message" "warning: No work items found for module: nope" "$ERR"
  run promote --plans missing
  expect "missing plan exit code" 1 "$RC"

  # The setting: complete refills the queue, from any directory in the project.
  fresh
  DIR="$DIR/plans/modules" run complete ALPHA-001 --learning x
  expect "complete exit code" 0 "$RC"
  expect "complete warnings" "" "$ERR"
  [[ "$OUT" == *"
Promoted 5 items to Ready:
  ALPHA-002: Item ALPHA-002
  ALPHA-003: Item ALPHA-003
  ALPHA-007: Item ALPHA-007
  ALPHA-008: Item ALPHA-008
  BETA-001: Item BETA-001" ]] || fail "complete output: $OUT"
  expect "child plan untouched" Draft "$(status_of STORE-002 packages/core/plans/modules/store.aps.md)"

  # Off, absent and invalid: identical stdout and files; invalid also warns.
  local value reference="" snapshot
  for value in "" "proactive_promote: false" "proactive_promote: yes"; do
    fresh
    setting "$value"
    run complete ALPHA-001 --learning x
    expect "'$value' exit code" 0 "$RC"
    snapshot="$OUT$(cat "$DIR"/plans/modules/*.md)"
    [[ -n "$reference" ]] || reference="$snapshot"
    expect "'$value' result" "$reference" "$snapshot"
    if [[ "$value" == *yes ]]; then
      expect "invalid warning" "warning: proactive_promote must be true or false (got 'yes'); treating it as false" "$ERR"
    else
      expect "'$value' stderr" "" "$ERR"
    fi
  done
  expect "off leaves Draft" Draft "$(status_of ALPHA-002)"

  # A failed pass keeps the completion and warns once.
  fresh
  chmod a-w "$DIR/plans/modules/beta.aps.md"
  if [[ -w "$DIR/plans/modules/beta.aps.md" ]]; then
    echo "SKIPPED: read-only file checks (this user ignores file permissions)"
  else
    run complete ALPHA-001 --learning x
    expect "failed pass exit code" 0 "$RC"
    expect "failed pass warning" "warning: Cannot promote BETA-001: plans/modules/beta.aps.md" "$ERR"
    expect "completion kept" "Complete:" "$(status_of ALPHA-001)"
    run promote --apply
    expect "failed apply exit code" 1 "$RC"
    expect "failed apply message" "error: Cannot promote BETA-001: plans/modules/beta.aps.md" "$ERR"
  fi
  chmod u+w "$DIR/plans/modules/beta.aps.md"

  # A plan file that cannot be read stops the pass, not the completion.
  local hidden
  for hidden in plans/designs/x.design.md plans/modules/beta.aps.md designs/y.design.md; do
    fresh
    mkdir -p "$DIR/plans/designs" "$DIR/designs"
    printf '# X\n' | tee "$DIR/plans/designs/x.design.md" > "$DIR/designs/y.design.md"
    chmod a-r "$DIR/$hidden"
    [[ ! -r "$DIR/$hidden" ]] || continue
    run complete ALPHA-001 --learning x
    expect "unreadable $hidden: complete exit code" 0 "$RC"
    expect "unreadable $hidden: last line of stderr" "warning: Cannot read $hidden" "$(tail -n 1 <<<"$ERR")"
    expect "unreadable $hidden: completion kept" "Complete:" "$(status_of ALPHA-001)"
    expect "unreadable $hidden: nothing promoted" Draft "$(status_of ALPHA-002)"
    run promote --apply
    expect "unreadable $hidden: apply exit code" 1 "$RC"
    expect "unreadable $hidden: apply message" "error: Cannot read $hidden" "$ERR"
    expect "unreadable $hidden: apply wrote nothing" Draft "$(status_of ALPHA-002)"
    chmod u+r "$DIR/$hidden"
  done

  # A decision in a sibling designs/ directory counts, with or without a slash.
  for value in plans plans/; do
    fresh
    mkdir -p "$DIR/designs"
    printf '# Y\n\n- **D-777:** Agreed\n' > "$DIR/designs/y.design.md"
    sed -i.bak "s/^- \*\*Dependencies:\*\* none/- **Dependencies:** D-777/" "$DIR/plans/modules/alpha.aps.md"
    rm "$DIR/plans/modules/alpha.aps.md.bak"
    run complete ALPHA-001 --learning x --plans "$value"
    expect "sibling designs with --plans $value" Ready "$(status_of ALPHA-007)"
  done

  # A write that cannot finish leaves the plan file as it was.
  fresh
  chmod a-w "$DIR/plans/modules"
  if [[ ! -w "$DIR/plans/modules" ]]; then
    run promote alpha --apply
    expect "unwritable directory exit code" 1 "$RC"
    diff -r "$FIXTURE/plans" "$DIR/plans" || fail "a failed write changed the plan"
  fi
  chmod u+w "$DIR/plans/modules"
  if [[ "$CLI" == bash ]]; then
    mkdir -p "$WORK_DIR/shim"
    # Copies part of a file, then fails, as on a full disk.
    printf '#!/bin/sh\n[ -f "$1" ] && head -c 100 "$1"\nexit 1\n' > "$WORK_DIR/shim/cat"
    chmod +x "$WORK_DIR/shim/cat"
    RC=0
    (cd "$DIR" && PATH="$WORK_DIR/shim:$PATH" "$APS" promote alpha --apply) >/dev/null 2>"$WORK_DIR/err" || RC=$?
    expect "failed copy exit code" 1 "$RC"
    grep -q "Cannot promote ALPHA-002" "$WORK_DIR/err" || fail "failed copy message: $(cat "$WORK_DIR/err")"
    diff -r "$FIXTURE/plans" "$DIR/plans" || fail "a failed copy changed the plan"
  fi

  # none, None and None. mean no dependencies in next, start and promote.
  for value in none None None. NONE; do
    fresh
    sed -i.bak "s/^- \*\*Dependencies:\*\* none/- **Dependencies:** $value/" "$DIR/plans/modules/alpha.aps.md"
    rm "$DIR/plans/modules/alpha.aps.md.bak"
    run promote alpha --apply
    expect "Dependencies: $value promotes" Ready "$(status_of ALPHA-007)"
    run next alpha
    [[ "$OUT" == "ALPHA-007:"* ]] || fail "Dependencies: $value not offered by next: $OUT"
    run start ALPHA-007
    expect "Dependencies: $value start" 0 "$RC"
  done
  sed -i.bak "s/^- \*\*Dependencies:\*\* NONE/- **Dependencies:** the vendor/; s/In Progress/Ready/" "$DIR/plans/modules/alpha.aps.md"
  run start ALPHA-007
  expect "prose dependency is not satisfied" 1 "$RC"

  # aps update keeps the setting.
  rm -rf "$DIR"; mkdir -p "$DIR"
  # APS_LOCAL: without it the bash CLI downloads its templates from GitHub.
  APS_LOCAL="$ROOT" run init --non-interactive
  if [[ $RC -ne 0 ]]; then
    APS_LOCAL="$ROOT" run init . --profile solo --scope small --tools claude-code
  fi
  expect "init exit code" 0 "$RC"
  printf 'proactive_promote: true  # keep\n' >> "$DIR/.aps/config.yml"
  (cd "$DIR" && APS_LOCAL="$ROOT" "$APS" update) >/dev/null 2>&1 || fail "aps update failed"
  expect "update keeps the setting" "proactive_promote: true  # keep" "$(grep '^proactive_promote' "$DIR/.aps/config.yml")"
  if [[ -n "${APS_PWSH:-}" ]]; then
    (cd "$DIR" && APS_LOCAL="$ROOT" "$APS_PWSH" -NoProfile -File "$ROOT/bin/aps.ps1" update) >/dev/null 2>&1 || fail "PowerShell aps update failed"
    expect "PowerShell update keeps the setting" "proactive_promote: true  # keep" "$(grep '^proactive_promote' "$DIR/.aps/config.yml")"
  fi
  (cd "$DIR" && bash "$ROOT/scaffold/upgrade" . --apply --yes) >/dev/null 2>&1 || fail "upgrade failed"
  expect "upgrade keeps the setting" "proactive_promote: true  # keep" "$(grep '^proactive_promote' "$DIR/.aps/config.yml")"
}

CLI=bash APS="$ROOT/bin/aps"
test_cli
for candidate in "${APS_RUST_BIN:-}" "$ROOT/cli/target/debug/aps"; do
  if [[ -n "$candidate" && -x "$candidate" ]]; then
    CLI=rust APS="$(cd "$(dirname "$candidate")" && pwd)/$(basename "$candidate")"
    test_cli
    break
  fi
done
[[ "$CLI" == rust ]] || echo "SKIPPED: Rust CLI (not built)"
[[ -n "${APS_PWSH:-}" ]] || echo "SKIPPED: PowerShell update (set APS_PWSH)"

echo "promote tests passed"
