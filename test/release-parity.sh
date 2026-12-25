#!/usr/bin/env bash
#
# Cross-CLI parity for "aps release" (REL-005, D-039).
#
# Runs the Rust binary, the bash CLI and the PowerShell CLI over the shared
# release fixtures (test/fixtures/release-*/) for every subcommand and error
# path, and asserts byte-identical stdout, stderr and exit code, plus
# identical resulting file trees for the commands that write (close --apply,
# new). Each CLI works on its own fresh copy of the fixture, so a write by one
# can never leak into another's input. Nothing is normalised: lib/Release.psm1
# writes raw UTF-8 bytes with LF line endings, so even CRLF output would fail.
#
# Rust binary: APS_RUST_BIN, else a prebuilt cli/target/{release,debug}/aps
# whose --version matches cli/Cargo.toml, else built on the fly (same rules as
# test/cli-parity.sh). A relative APS_RUST_BIN is resolved against the repo
# root.
#
# PowerShell: APS_PWSH, else `pwsh` on PATH (same rule as test/cli-parity.sh).
# Without either, the PowerShell leg is skipped with a loud warning, unless
# APS_REQUIRE_PWSH=1 (set by the cli-parity CI job, whose ubuntu runner ships
# pwsh), which turns a missing pwsh into a failure.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT" || { echo "cannot cd to repo root: $ROOT"; exit 1; }

BASH_APS="$ROOT/bin/aps"
PS_APS="$ROOT/bin/aps.ps1"
FIXTURES="$ROOT/test/fixtures"

# --- Locate the Rust binary (mirrors test/cli-parity.sh) ----------------------
crate_ver=$(awk -F'"' '/^version = / {print $2; exit}' "$ROOT/cli/Cargo.toml")
RUST_APS="${APS_RUST_BIN:-}"
if [[ -n "$RUST_APS" && "$RUST_APS" != /* ]]; then
  RUST_APS="$ROOT/$RUST_APS"
fi
if [[ -z "$RUST_APS" ]]; then
  for cand in "$ROOT/cli/target/release/aps" "$ROOT/cli/target/debug/aps"; do
    [[ -x "$cand" ]] || continue
    if [[ -n "$crate_ver" && "$("$cand" --version 2>/dev/null | tr -d '\r')" == "aps $crate_ver" ]]; then
      RUST_APS="$cand"
      break
    fi
  done
fi
if [[ -z "$RUST_APS" ]]; then
  echo "No crate-matching Rust binary found — building (cli/)..."
  (cd "$ROOT/cli" && cargo build --quiet) || { echo "cargo build failed"; exit 1; }
  RUST_APS="$ROOT/cli/target/debug/aps"
fi

# --- Locate pwsh (required in CI, optional locally) ----------------------------
PWSH="${APS_PWSH:-}"
[[ -z "$PWSH" ]] && command -v pwsh >/dev/null 2>&1 && PWSH="pwsh"
HAVE_PWSH=false
if [[ -n "$PWSH" ]]; then
  HAVE_PWSH=true
elif [[ "${APS_REQUIRE_PWSH:-}" == 1 ]]; then
  echo "ERROR: APS_REQUIRE_PWSH=1 but pwsh was not found (set APS_PWSH or install PowerShell)."
  exit 1
else
  echo "WARNING: pwsh not found — skipping the PowerShell leg (bash vs Rust only)."
  echo "         Install PowerShell or set APS_PWSH for full three-way parity."
fi
SIDES=(rust bash)
[[ $HAVE_PWSH == true ]] && SIDES+=(ps)

RED='\033[0;31m'; GREEN='\033[0;32m'; NC='\033[0m'
fail=0
cases=0
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# Fixture mutations. The Rust tests derive these variants from the same corpus
# by string replacement; they are applied here to both copies identically.
mutate() {
  local plans="$1" how="$2"
  case "$how" in
    none) ;;
    cutting)
      sed 's/^| Status           | Shipped/| Status           | Cutting/' "$plans/releases/v0.5.0.md" > "$plans/tmp" \
        && mv "$plans/tmp" "$plans/releases/v0.5.0.md" ;;
    unresolved)
      sed 's|MONO-007/008 merged|MONO-007/008/099 merged|' "$plans/releases/v0.5.0.md" > "$plans/tmp" \
        && mv "$plans/tmp" "$plans/releases/v0.5.0.md" ;;
    partial)
      awk '!done && $0 == "- **Status:** Complete" { print "- **Status:** Ready"; done = 1; next } { print }' \
        "$plans/modules/monorepo.aps.md" > "$plans/tmp" && mv "$plans/tmp" "$plans/modules/monorepo.aps.md" ;;
    twoopen)
      # An open item in each module: close's skipped list must come out sorted
      # by ID (CIP before MONO) even though the record scopes monorepo first.
      mutate "$plans" partial
      awk '!done && $0 == "- **Status:** Complete" { print "- **Status:** Ready"; done = 1; next } { print }' \
        "$plans/modules/ci-parity.aps.md" > "$plans/tmp" && mv "$plans/tmp" "$plans/modules/ci-parity.aps.md" ;;
    fallback)
      awk '
        index($0, "**APS module:** [monorepo](../modules/monorepo.aps.md) (MONO-001") == 1 {
          print "(" substr($0, length("**APS module:** [monorepo](../modules/monorepo.aps.md) (") + 1); next
        }
        $0 == "**APS modules:** [ci-parity](../modules/ci-parity.aps.md) (CIP-001/002 Complete)" { print "(CIP-001/002 Complete)"; next }
        $0 == "- **Previous release:** [plans/releases/v0.4.0.md](./v0.4.0.md)" {
          print "- **Module specs:** [monorepo](../modules/monorepo.aps.md),"
          print "  [ci-parity](../modules/ci-parity.aps.md)"
          next
        }
        { print }' "$plans/releases/v0.5.0.md" > "$plans/tmp" && mv "$plans/tmp" "$plans/releases/v0.5.0.md" ;;
    older)
      sed 's/0\.5\.0/0.4.0/g' "$plans/releases/v0.5.0.md" > "$plans/releases/v0.4.0.md" ;;
    localtpl)
      cp "$FIXTURES/release-localtpl/plans/releases/.release.template.md" "$plans/releases/" ;;
    noeol)
      # Files without a trailing newline must stay that way after --apply.
      printf '%s' "$(cat "$plans/modules/monorepo.aps.md")" > "$plans/tmp" && mv "$plans/tmp" "$plans/modules/monorepo.aps.md"
      printf '%s' "$(cat "$plans/index.aps.md")" > "$plans/tmp" && mv "$plans/tmp" "$plans/index.aps.md" ;;
    crlf)
      # CRLF line endings: parsing strips the CR, writes keep it.
      for f in "$plans/releases/v0.5.0.md" "$plans/modules/monorepo.aps.md" "$plans/index.aps.md"; do
        awk '{ printf "%s\r\n", $0 }' "$f" > "$plans/tmp" && mv "$plans/tmp" "$f"
      done ;;
    applied)
      (cd "$(dirname "$plans")" && "$RUST_APS" release close 0.5.0 --apply --plans plans > /dev/null 2>&1) ;;
    *) echo "unknown mutation: $how"; exit 1 ;;
  esac
  rm -f "$plans/tmp"
}

# check <name> <fixture|-> <mutation> <aps args...>
# Runs the command in a directory holding a copy of the fixture's plans/ as
# ./plans ("-": an empty directory), once per CLI.
check() {
  local name="$1" fixture="$2" how="$3"
  shift 3
  cases=$((cases + 1))
  local d="$WORK/$cases" side what ok=true
  for side in "${SIDES[@]}"; do
    mkdir -p "$d/$side"
    if [[ "$fixture" != "-" ]]; then
      cp -R "$FIXTURES/$fixture/plans" "$d/$side/plans"
      mutate "$d/$side/plans" "$how"
    fi
  done
  # CHECK_CWD runs the command from a subdirectory (e.g. inside plans/).
  (cd "$d/rust/${CHECK_CWD:-.}" && "$RUST_APS" "$@" > "$d/rust.out" 2> "$d/rust.err"; echo "$?" > "$d/rust.code")
  (cd "$d/bash/${CHECK_CWD:-.}" && bash "$BASH_APS" "$@" > "$d/bash.out" 2> "$d/bash.err"; echo "$?" > "$d/bash.code")
  if [[ $HAVE_PWSH == true ]]; then
    (cd "$d/ps/${CHECK_CWD:-.}" && "$PWSH" -NoProfile -File "$PS_APS" "$@" > "$d/ps.out" 2> "$d/ps.err"; echo "$?" > "$d/ps.code")
  fi
  # CHECK_ERR_FIRST=1: compare only the first stderr line. clap follows its
  # error with usage text the fallback CLIs do not reproduce (a recorded gap);
  # the error line, exit code and untouched files must still agree.
  if [[ "${CHECK_ERR_FIRST:-}" == 1 ]]; then
    for side in "${SIDES[@]}"; do
      head -n 1 "$d/$side.err" > "$d/$side.err1" && mv "$d/$side.err1" "$d/$side.err"
    done
  fi
  for side in "${SIDES[@]:1}"; do
    for what in out err code; do
      if ! cmp -s "$d/rust.$what" "$d/$side.$what"; then
        ok=false
        echo -e "${RED}FAIL${NC} $name: std$what differs, Rust vs $side (aps $*)"
        diff "$d/rust.$what" "$d/$side.$what" | head -20 | sed 's/^/    /'
      fi
    done
    if ! diff -r "$d/rust" "$d/$side" > /dev/null 2>&1; then
      ok=false
      echo -e "${RED}FAIL${NC} $name: resulting file trees differ, Rust vs $side (aps $*)"
      diff -r "$d/rust" "$d/$side" 2>&1 | head -20 | sed 's/^/    /'
    fi
  done
  if [[ "$ok" == true ]]; then
    echo -e "${GREEN}ok${NC}   $name (exit $(cat "$d/rust.code"))"
  else
    fail=1
  fi
}

echo "Rust: $RUST_APS"
echo "bash: $BASH_APS"
if [[ $HAVE_PWSH == true ]]; then echo "pwsh: $PWSH ($PS_APS)"; fi
echo ""

P=(--plans plans)

# --- status -------------------------------------------------------------------
check "status (newest record)"            release-close none       release status "${P[@]}"
check "status 0.5.0"                      release-close none       release status 0.5.0 "${P[@]}"
check "status v0.5.0"                     release-close none       release status v0.5.0 "${P[@]}"
check "status default plans root"         release-close none       release status
check "status picks newest of two"        release-close older      release status "${P[@]}"
check "status after apply"                release-close applied    release status 0.5.0 "${P[@]}"
check "status unresolved mention"         release-close unresolved release status 0.5.0 "${P[@]}"
check "status Related fallback"           release-close fallback   release status 0.5.0 "${P[@]}"
for v in 0.2.0 0.3.0 0.4.0 0.8.0 0.9.0; do
  check "status date labels v$v"          release-dates none       release status "$v" "${P[@]}"
done
check "status newest of pre-sweep dates"  release-dates none       release status "${P[@]}"
check "status version ordering (hardening)" release-hardening none release status "${P[@]}"
check "status no What Ships"              release-nowhatships none release status 0.5.0 "${P[@]}"

check "status release intents"            release-intent none      release status 1.0.0 "${P[@]}"
check "status only held work"             release-intent none      release status 1.1.0 "${P[@]}"

# --- notes --------------------------------------------------------------------
check "notes 0.5.0 (undated)"             release-close none       release notes 0.5.0 "${P[@]}"
check "notes 0.5.0 after apply"           release-close applied    release notes 0.5.0 "${P[@]}"
check "notes previous-record fallback"    release-close older      release notes 0.5.0 "${P[@]}"
check "notes unscoped record"             release-dates none       release notes 0.8.0 "${P[@]}"
check "notes no What Ships"               release-nowhatships none release notes 0.5.0 "${P[@]}"
check "notes release intents"             release-intent none      release notes 1.0.0 "${P[@]}"
check "notes only held work"              release-intent none      release notes 1.1.0 "${P[@]}"

# --- close (dry run) ----------------------------------------------------------
check "close dry run"                     release-close none       release close 0.5.0 "${P[@]}"
check "close release intents"             release-intent none      release close 1.0.0 "${P[@]}"
check "close --apply release intents"     release-intent none      release close 1.0.0 --apply "${P[@]}"
check "close --apply only held work"      release-intent none      release close 1.1.0 --apply "${P[@]}"
check "close --dry-run wins over --apply" release-close none       release close 0.5.0 --apply --dry-run "${P[@]}"
check "close tag/date overrides"          release-close none       release close 0.5.0 --tag abcdef1 --date 2026-08-01 "${P[@]}"
check "close --flag=value forms"          release-close none       release close 0.5.0 --tag=abcdef1 --date=2026-08-01 --plans=plans
check "close unresolved mention"          release-close unresolved release close 0.5.0 "${P[@]}"
check "close partial module"              release-close partial    release close 0.5.0 "${P[@]}"
check "close skipped items sorted by ID"  release-close twoopen    release close 0.5.0 "${P[@]}"
check "close Related fallback"            release-close fallback   release close 0.5.0 "${P[@]}"
check "close unshipped dry run warns"     release-close cutting    release close 0.5.0 "${P[@]}"
check "close no shipped date"             release-dates none       release close 0.4.0 "${P[@]}"
check "close no What Ships"               release-nowhatships none release close 0.5.0 "${P[@]}"

# --- close --apply (file trees compared) -------------------------------------
check "close --apply"                     release-close none       release close 0.5.0 --apply "${P[@]}"
check "close --apply idempotent rerun"    release-close applied    release close 0.5.0 --apply "${P[@]}"
check "close --apply overrides"           release-close none       release close 0.5.0 --apply --tag abcdef1 --date 2026-08-01 "${P[@]}"
check "close --apply partial module"      release-close partial    release close 0.5.0 --apply "${P[@]}"
check "close --apply unresolved"          release-close unresolved release close 0.5.0 --apply "${P[@]}"
check "close --apply refuses unshipped"   release-close cutting    release close 0.5.0 --apply "${P[@]}"
check "close --apply --force unshipped"   release-close cutting    release close 0.5.0 --apply --force "${P[@]}"
check "close --apply keeps no-EOL files"  release-close noeol      release close 0.5.0 --apply "${P[@]}"
check "close --apply CRLF files"         release-close crlf       release close 0.5.0 --apply "${P[@]}"
CHECK_CWD=plans check "close --apply from plan root ." release-close none release close 0.5.0 --apply --plans .
check "close --apply nothing to do"       release-dates none       release close 0.3.0 --apply "${P[@]}"

# --- new (file trees compared) -------------------------------------------------
check "new 0.6.0 (embedded template)"     release-close none       release new 0.6.0 "${P[@]}"
check "new v0.4.5 (previous ordering)"    release-close older      release new v0.4.5 "${P[@]}"
check "new 1.0.0-beta (pre-release)"      release-dates none       release new 1.0.0-beta "${P[@]}"
check "new project-local template"        release-close localtpl   release new 0.7.0 "${P[@]}"
check "new pre-release ordering (hardening)" release-hardening none release new 1.0.0-beta.2 "${P[@]}"
check "new build-metadata ordering (hardening)" release-hardening none release new 1.2.3 "${P[@]}"
check "new with no releases/ dir yet"     release-nowhatships none release new 0.1.0 --plans plans/modules

# --- error paths ---------------------------------------------------------------
check "error: unknown version (status)"   release-close none       release status 9.9.9 "${P[@]}"
check "error: unknown version (notes)"    release-close none       release notes 9.9.9 "${P[@]}"
check "error: unknown version (close)"    release-close none       release close 9.9.9 "${P[@]}"
check "error: no release records"         release-nowhatships none release status --plans plans/modules
check "error: plans root missing"         -             none       release status --plans nowhere
check "error: existing record on new"     release-close none       release new 0.5.0 "${P[@]}"
check "error: not a version on new"       release-close none       release new nope "${P[@]}"
check "error: bad --date"                 release-close none       release close 0.5.0 --date not-a-date "${P[@]}"
check "error: impossible --date"          release-close none       release close 0.5.0 --date 2026-13-01 --apply "${P[@]}"
check "error: nonexistent --date"         release-close none       release close 0.5.0 --date 2026-02-30 --apply "${P[@]}"
# A repeated flag is a usage error (exit 2) and must write nothing.
for rep in "--date 2026-01-01 --date=2026-01-02" "--tag a --tag b" "--apply --apply" "--force --force" "--dry-run --dry-run"; do
  read -r -a rep_args <<<"$rep"
  CHECK_ERR_FIRST=1 check "error: repeated ${rep_args[0]}" release-close none release close 0.5.0 --apply "${rep_args[@]}" "${P[@]}"
done
CHECK_ERR_FIRST=1 check "error: repeated --plans"        release-close none release close 0.5.0 --apply --plans plans "${P[@]}"
check "leap-day --date"                   release-close none       release close 0.5.0 --date 2028-02-29 "${P[@]}"
check "error: malformed record (close)"   release-malformed none   release close 9.9.9 "${P[@]}"
check "error: malformed record (status)"  release-malformed none   release status "${P[@]}"

# --- The bash and PowerShell fallback templates must stay byte-identical to the
# one Rust embeds.
cases=$((cases + 1))
if bash -c 'source "$1/lib/release.sh"; rel_embedded_template' _ "$ROOT" | cmp -s - "$ROOT/templates/release.template.md"; then
  echo -e "${GREEN}ok${NC}   embedded template matches templates/release.template.md"
else
  echo -e "${RED}FAIL${NC} lib/release.sh embedded template drifted from templates/release.template.md"
  fail=1
fi
if [[ $HAVE_PWSH == true ]]; then
  cases=$((cases + 1))
  # shellcheck disable=SC2016 # a PowerShell program, expanded by pwsh
  REL_ROOT="$ROOT" REL_OUT="$WORK/ps-template.md" "$PWSH" -NoProfile -Command '
    Import-Module (Join-Path $env:REL_ROOT "lib/Release.psm1")
    [System.IO.File]::WriteAllBytes($env:REL_OUT, [System.Text.UTF8Encoding]::new($false).GetBytes((Get-RelEmbeddedTemplate)))
  '
  if cmp -s "$WORK/ps-template.md" "$ROOT/templates/release.template.md"; then
    echo -e "${GREEN}ok${NC}   PowerShell embedded template matches templates/release.template.md"
  else
    echo -e "${RED}FAIL${NC} lib/Release.psm1 embedded template drifted from templates/release.template.md"
    fail=1
  fi
fi

echo ""
if [[ "$fail" -ne 0 ]]; then
  echo -e "${RED}release parity: FAILED${NC} ($cases cases)"
  exit 1
fi
if [[ $HAVE_PWSH == true ]]; then
  echo -e "${GREEN}release parity: all $cases cases identical across Rust, bash and PowerShell${NC}"
else
  echo -e "${GREEN}release parity: all $cases cases identical (Rust vs bash; PowerShell leg SKIPPED)${NC}"
fi
