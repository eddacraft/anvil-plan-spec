#!/usr/bin/env bash
#
# aps audit A005: Ready items whose Files no longer exist (CIB-018).
#
# Runs in a temporary git repository, because the check reads what git tracks.
# Tests the bash CLI, and the Rust one too when APS_RUST_BIN is set. Both must
# match the same expected text.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CLIS=("$ROOT/bin/aps")
if [[ -n "${APS_RUST_BIN:-}" ]]; then
  CLIS+=("$(cd "$(dirname "$APS_RUST_BIN")" && pwd)/$(basename "$APS_RUST_BIN")")
fi

WORK_DIR=$(mktemp -d)
trap 'rm -rf "$WORK_DIR"' EXIT
# Ignore any repository the caller is in, such as when a git hook runs this.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX

# expect label expected actual
expect() {
  [[ "$2" == "$3" ]] && return 0
  printf '%s\nExpected:\n%s\nActual:\n%s\n' "$1" "$2" "$3" >&2
  exit 1
}

# The plan sits in a package, so its paths are not relative to the repository.
APP="$WORK_DIR/repo/packages/app"
mkdir -p "$APP/src/(auth)" "$APP/src/deep/er" "$APP/docs"
cp -R "$ROOT/test/fixtures/audit-files/plans" "$APP/plans"
touch "$APP/src/live.rs" "$APP/src/(auth)/[id].ts" "$APP/src/deep/er/notes.md" "$APP/docs/guide.md"

EXPECTED='Findings:
  A005  FIL-002      missing-files: not tracked by git: src/gone.rs
  A005  FIL-005      missing-files: not tracked by git: src/gone.rs
  A005  FIL-007      missing-files: not tracked by git: src/*.py
  A005  FIL-008      missing-files: not tracked by git: src/untracked.rs

Findings: 4 (13 items audited)'

for cli in "${CLIS[@]}"; do
  audit() { (cd "$1" && APS_STALE_DAYS=100000 "$cli" audit --no-run --plans "$2" 2>&1); }

  rm -rf "$WORK_DIR/repo/.git" "$APP/src/untracked.rs"

  # Outside a repository there is nothing to compare with
  output=$(GIT_CEILING_DIRECTORIES="$WORK_DIR" audit "$APP" plans)
  expect "$cli: no repository" "Findings: none (13 items audited)" "$(tail -n 1 <<<"$output")"

  git -C "$WORK_DIR/repo" init -q
  git -C "$WORK_DIR/repo" add .
  touch "$APP/src/untracked.rs"

  # Advisory: findings are listed but the audit passes
  output=$(audit "$APP" plans) || { echo "$cli: A005 failed the audit" >&2; exit 1; }
  expect "$cli: from the package" "$EXPECTED" "$(sed -n '/^Findings:$/,$p' <<<"$output")"

  output=$(audit "$WORK_DIR" repo/packages/app/plans)
  expect "$cli: from outside the repository" "$EXPECTED" "$(sed -n '/^Findings:$/,$p' <<<"$output")"
done

printf 'audit files tests passed\n'
