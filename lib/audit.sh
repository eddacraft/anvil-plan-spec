#!/usr/bin/env bash
#
# APS completion audit (DOGFOOD-002)
#
# Formalizes the anvil-001 audit pattern: verify that recorded plan state
# matches reality. Finding codes:
#
#   A001  overstated   Complete item whose Validation command fails
#   A002  understated  Draft item whose Files already exist with content
#   A003  stale        Ready item in a module with no recent Last reviewed
#   A004  broken-link  Index module link pointing to a non-existent file, or
#         outside-root an absolute/`..` target outside the plan root (ISS-002)
#   A005  missing-files  Ready item whose Files match nothing git tracks.
#         Advisory: it never fails the audit on its own (CIB-018)
#
# Complete items without a runnable Validation command report PARTIAL —
# they are not failures, but their completion cannot be machine-verified.

# Findings (parallel arrays)
AUDIT_CODES=()
AUDIT_ITEMS=()
AUDIT_MODULES=()
AUDIT_DETAILS=()
# Verification results for Complete items: "ID|PASS/FAIL/PARTIAL|detail"
AUDIT_VERIFICATIONS=()

audit_reset_state() {
  AUDIT_CODES=()
  AUDIT_ITEMS=()
  AUDIT_MODULES=()
  AUDIT_DETAILS=()
  AUDIT_VERIFICATIONS=()
  AUDIT_TRACKED=()
  AUDIT_PREFIX=()
}

audit_add_finding() {
  AUDIT_CODES+=("$1")
  AUDIT_ITEMS+=("$2")
  AUDIT_MODULES+=("$3")
  AUDIT_DETAILS+=("$4")
}

audit_json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\r'/\\r}"
  # Remaining C0 control characters are illegal in JSON strings — drop them
  printf '%s' "$s" | tr -d '\000-\010\013\014\016-\037'
}

# Extract the first backtick-quoted command from a Validation field value.
# Prose validations ("Manual verification") yield nothing.
audit_extract_command() {
  printf '%s' "$1" | grep -oE '`[^`]+`' | head -1 | tr -d '`' || true
}

# Last reviewed date from a module file (empty when absent)
audit_last_reviewed() {
  grep -m1 -oE '^\*\*Last reviewed:\*\* *[0-9]{4}-[0-9]{2}-[0-9]{2}' "$1" 2>/dev/null \
    | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}' || true
}

audit_date_age_days() {
  local d="$1"
  local then_epoch now_epoch
  then_epoch=$(date -d "$d" +%s 2>/dev/null \
    || date -j -f "%Y-%m-%d" "$d" +%s 2>/dev/null) || { echo ""; return 0; }
  now_epoch=$(date +%s)
  echo $(( (now_epoch - then_epoch) / 86400 ))
}

# Audit one Complete item: run its Validation command (unless --no-run).
# A missing Validation field is PARTIAL (unverifiable), not a finding —
# lint rule W018 owns that warning.
audit_complete_item() {
  local i="$1" run_validation="$2" timeout_secs="$3"
  local id="${ORCH_ITEM_IDS[$i]}"
  local module="${ORCH_ITEM_MODULES[$i]}"
  local content
  content=$(orch_item_content "${ORCH_ITEM_FILES[$i]}" "${ORCH_ITEM_LINES[$i]}")

  local validation
  validation=$(orch_field_value "$content" "Validation")
  if [[ -z "$validation" ]]; then
    AUDIT_VERIFICATIONS+=("$id|PARTIAL|no Validation field")
    return 0
  fi

  local cmd
  cmd=$(audit_extract_command "$validation")
  cmd="${cmd//$'\r'/}"
  if [[ -z "$cmd" ]]; then
    AUDIT_VERIFICATIONS+=("$id|PARTIAL|Validation is not a runnable command")
    return 0
  fi

  # Backticks in Validation prose are often paths or examples, not commands.
  # Only execute when the first word resolves to something runnable. This is
  # a prose-vs-command heuristic, NOT a security control: the command string
  # executes with full shell semantics (pipes, &&, subshells are legitimate
  # in validation commands). The trust boundary is the plan file itself —
  # see --help and docs. type -P does a PATH-only lookup so functions and
  # builtins inherited from this script cannot vouch for plan content.
  local first_word rest
  read -r first_word rest <<< "$cmd"
  if ! type -P "$first_word" > /dev/null 2>&1 \
    && ! [[ -f "$first_word" && -x "$first_word" ]]; then
    AUDIT_VERIFICATIONS+=("$id|PARTIAL|command not found: $first_word")
    return 0
  fi

  if [[ "$run_validation" != "true" ]]; then
    AUDIT_VERIFICATIONS+=("$id|PARTIAL|not run (--no-run)")
    return 0
  fi

  local rc=0
  if command -v timeout > /dev/null 2>&1; then
    timeout -k 5 "$timeout_secs" bash -c "$cmd" > /dev/null 2>&1 || rc=$?
  else
    bash -c "$cmd" > /dev/null 2>&1 || rc=$?
  fi

  if [[ $rc -eq 0 ]]; then
    AUDIT_VERIFICATIONS+=("$id|PASS|$cmd")
  elif [[ $rc -eq 124 ]]; then
    AUDIT_VERIFICATIONS+=("$id|FAIL|timed out after ${timeout_secs}s: $cmd")
    audit_add_finding "A001" "$id" "$module" "overstated: Validation timed out: $cmd"
  else
    AUDIT_VERIFICATIONS+=("$id|FAIL|$cmd")
    audit_add_finding "A001" "$id" "$module" "overstated: Validation failed: $cmd"
  fi
}

# Audit one Draft item: flag when its Files already exist with content.
# Relative paths resolve against the plan root's parent (the repo root in
# the conventional plans/ layout), so the audit works from any CWD.
audit_draft_item() {
  local i="$1" repo_root="$2"
  local id="${ORCH_ITEM_IDS[$i]}"
  local module="${ORCH_ITEM_MODULES[$i]}"
  local content
  content=$(orch_item_content "${ORCH_ITEM_FILES[$i]}" "${ORCH_ITEM_LINES[$i]}")

  local files_field
  files_field=$(orch_field_value "$content" "Files")
  [[ -n "$files_field" ]] || return 0

  local existing=""
  local path resolved candidate
  while IFS= read -r path; do
    path=$(orch_trim "$path")
    path="${path#- }"   # tolerate bullet-list notation in Files fields
    [[ -n "$path" ]] || continue
    [[ "$path" == /* ]] && resolved="$path" || resolved="$repo_root/$path"
    # Expand globs; literal paths pass through compgen unchanged
    while IFS= read -r candidate; do
      [[ -n "$candidate" ]] || continue
      # Only regular files with content count as "substantive"
      if [[ -s "$candidate" ]]; then
        existing+="${existing:+, }$path"
        break
      fi
    done < <(compgen -G "$resolved" 2>/dev/null || true)
  done < <(printf '%s\n' "$files_field" | tr ',' '\n')

  if [[ -n "$existing" ]]; then
    audit_add_finding "A002" "$id" "$module" "understated: Draft but files exist: $existing"
  fi
}

# Audit one Ready item: flag when its module review date is missing/stale
audit_ready_item() {
  local i="$1" stale_days="$2"
  local id="${ORCH_ITEM_IDS[$i]}"
  local module="${ORCH_ITEM_MODULES[$i]}"
  local file="${ORCH_ITEM_FILES[$i]}"

  # Items default to Ready when unmarked; inside a Draft/Blocked module they
  # are not actionable yet, so staleness is the module's concern, not theirs.
  local module_status
  module_status=$(orch_module_status "$module" "${ORCH_ITEM_CHILDREN[$i]}")
  case "$module_status" in
    Ready|"In Progress") ;;
    *) return 0 ;;
  esac

  local reviewed
  reviewed=$(audit_last_reviewed "$file")
  if [[ -z "$reviewed" ]]; then
    audit_add_finding "A003" "$id" "$module" "stale: Ready item in module with no Last reviewed field"
    return 0
  fi

  local age
  age=$(audit_date_age_days "$reviewed")
  if [[ -n "$age" ]] && (( age > stale_days )); then
    audit_add_finding "A003" "$id" "$module" "stale: module last reviewed $reviewed (${age} days ago, threshold ${stale_days})"
  fi
}

# Most paths one brace list may expand to before its entry is ignored.
AUDIT_MAX_EXPANSION=256
AUDIT_EXPANDED=()

# Expand every {a,b} list in a path into AUDIT_EXPANDED, as a shell would.
# Returns 1 when there are too many results. Mirrors audit::expand_braces.
audit_expand_braces() {
  local path="$1" open at depth c start end
  local -a commas

  for ((open = 0; open < ${#path}; open++)); do
    [[ "${path:open:1}" == "{" ]] || continue
    depth=0
    commas=()
    for ((at = open; at < ${#path}; at++)); do
      c="${path:at:1}"
      case "$c" in
        "{") depth=$((depth + 1)) ;;
        "}") depth=$((depth - 1)) ;;
        ",") [[ $depth -ne 1 ]] || commas+=("$at") ;;
      esac
      [[ $depth -eq 0 ]] || continue
      [[ ${#commas[@]} -gt 0 ]] || break
      start=$((open + 1))
      for end in "${commas[@]}" "$at"; do
        audit_expand_braces "${path:0:open}${path:start:end-start}${path:at+1}" || return 1
        start=$((end + 1))
      done
      return 0
    done
  done
  AUDIT_EXPANDED+=("$path")
  [[ ${#AUDIT_EXPANDED[@]} -le $AUDIT_MAX_EXPANSION ]]
}

# Print the text as a path inside the repository, or nothing when it does not
# look like one. Mirrors audit::plain_path.
audit_plain_path() {
  local path
  path=$(orch_trim "$1")
  while [[ "$path" == *. ]]; do path="${path%.}"; done
  path="${path#./}"
  # `file.rs:12` names a line in the file.
  [[ "$path" =~ ^(.*):[0-9]+$ ]] && path="${BASH_REMATCH[1]}"

  [[ "$path" == */* || "$path" == *.* ]] || return 0
  case "$path" in
    /*|"~"*|"$"*|*[[:space:]]*|*"<"*|*">"*|*"…"*) return 0 ;;
    *..*|*://*|*"]("*|*"()"*|[nN]/[aA]) return 0 ;;
  esac
  while [[ "$path" == */ ]]; do path="${path%/}"; done
  printf '%s' "$path"
}

# Print the paths named by a Files value, one per line, with brace lists
# expanded. Entries marked (new), prose, placeholders, and paths outside the
# repository are left out. Mirrors audit::file_paths.
audit_file_paths() {
  local field="$1" text="" note="" c i tick=false braces=0 parens=0 is_new=false
  local -a entries=() marks=()

  # The newline at the end closes the last entry.
  field+=$'\n'
  for ((i = 0; i < ${#field}; i++)); do
    c="${field:i:1}"
    if ((parens > 0)); then
      case "$c" in
        "(") parens=$((parens + 1)) ;;
        ")") parens=$((parens - 1)) ;;
      esac
      if ((parens == 0)); then
        [[ "$note" != "new" ]] || is_new=true
      else
        note+="$c"
      fi
      # An unclosed note runs to the end, which still closes the entry.
      ((i == ${#field} - 1)) || continue
      c=$'\n'
      tick=false
      braces=0
    fi
    if [[ "$c" == "(" && "$tick" == false && "$text" =~ (^|[[:blank:]])$ ]]; then
      parens=1
      note=""
    elif [[ "$c" == $'\n' && $i -eq $((${#field} - 1)) ]] ||
      [[ ( "$c" == "," || "$c" == $'\n' ) && "$tick" == false && $braces -eq 0 ]]; then
      text=$(orch_trim "$text")
      if [[ -n "$text" ]]; then
        entries+=("$text")
        marks+=("$is_new")
      elif [[ "$is_new" == true && ${#marks[@]} -gt 0 ]]; then
        # A marker that wrapped onto its own line belongs to the entry before it.
        marks[${#marks[@]}-1]=true
      fi
      text=""
      is_new=false
    elif [[ "$c" != $'\n' ]]; then
      case "$c" in
        '`')
          [[ "$tick" == true ]] && tick=false || tick=true
          braces=0
          ;;
        "{") braces=$((braces + 1)) ;;
        "}") ((braces == 0)) || braces=$((braces - 1)) ;;
      esac
      text+="$c"
    fi
  done

  local entry candidate path rest seen=$'\n' mark='`'
  local -a candidates
  for i in "${!entries[@]}"; do
    [[ "${marks[$i]}" == false ]] || continue
    entry="${entries[$i]}"
    candidates=()
    if [[ "$entry" == *"$mark"* ]]; then
      # Code spans only; a span that never closes does not count.
      rest="${entry#*"$mark"}"
      while [[ "$rest" == *"$mark"* ]]; do
        candidates+=("${rest%%"$mark"*}")
        rest="${rest#*"$mark"}"
        [[ "$rest" == *"$mark"* ]] || break
        rest="${rest#*"$mark"}"
      done
    else
      candidates=("$entry")
    fi
    for candidate in "${candidates[@]}"; do
      path=$(audit_plain_path "$candidate")
      [[ -n "$path" ]] || continue
      AUDIT_EXPANDED=()
      audit_expand_braces "$path" || continue
      for path in "${AUDIT_EXPANDED[@]}"; do
        # A brace that is not a list is a placeholder, such as {name}.
        [[ "$path" != *[{}]* && "$seen" != *$'\n'"$path"$'\n'* ]] || continue
        seen+="$path"$'\n'
        printf '%s\n' "$path"
      done
    done
  done
}

# Print a path pattern as an extended regular expression. * and ? stay within one
# path component and ** crosses them; [ is literal, because it is common in route
# file names. Mirrors audit::names_file.
audit_path_regex() {
  local path="$1" out="" i c
  for ((i = 0; i < ${#path}; i++)); do
    c="${path:i:1}"
    case "$c" in
      "*")
        if [[ "${path:i:3}" == "**/" ]]; then
          out+="(.*/)?"
          i=$((i + 2))
        elif [[ "${path:i:2}" == "**" ]]; then
          out+=".*"
          i=$((i + 1))
        else
          out+="[^/]*"
        fi
        ;;
      "?") out+="[^/]" ;;
      "."|"["|"]"|"("|")"|"+"|"^"|"$"|"|"|"{"|"}"|"\\") out+="\\$c" ;;
      *) out+="$c" ;;
    esac
  done
  printf '%s' "$out"
}

# What git tracks in the repository around each plan root, and the path from the
# repository root to the directory holding that plan root. The list is empty when
# there is no repository, or nothing is tracked yet.
declare -A AUDIT_TRACKED=() AUDIT_PREFIX=()

# Usage: audit_load_tracked plan_root
audit_load_tracked() {
  local base top
  [[ -z "${AUDIT_TRACKED["$1"]+x}" ]] || return 0
  AUDIT_TRACKED["$1"]=""
  base=$(dirname "$1")
  top=$(git -C "$base" rev-parse --show-toplevel 2>/dev/null) || return 0
  AUDIT_PREFIX["$1"]=$(git -C "$base" rev-parse --show-prefix 2>/dev/null) || return 0
  AUDIT_TRACKED["$1"]=$(git -C "$top" -c core.quotePath=false ls-files --recurse-submodules 2>/dev/null) || true
}

# Audit one Ready item: report paths in Files that match nothing git tracks.
# Mirrors audit::audit_ready_files.
audit_ready_files() {
  local i="$1"
  local module="${ORCH_ITEM_MODULES[$i]}" file="${ORCH_ITEM_FILES[$i]}"

  case "$(orch_module_status "$module" "${ORCH_ITEM_CHILDREN[$i]}")" in
    Ready|"In Progress") ;;
    *) return 0 ;;
  esac

  local content field paths
  content=$(orch_item_content "$file" "${ORCH_ITEM_LINES[$i]}")
  field=$(orch_field_value "$content" "Files")
  [[ -n "$field" ]] || return 0
  paths=$(audit_file_paths "$field")
  [[ -n "$paths" ]] || return 0

  local root="${file%/modules/*}" prefix path missing=""
  audit_load_tracked "$root"
  [[ -n "${AUDIT_TRACKED["$root"]}" ]] || return 0
  prefix=$(audit_path_regex "${AUDIT_PREFIX["$root"]}")

  while IFS= read -r path; do
    # Paths may be relative to the plan root's parent or to the repository root.
    grep -qE -e "^($prefix)?$(audit_path_regex "$path")(/|$)" <<<"${AUDIT_TRACKED["$root"]}" \
      || missing+="${missing:+, }$path"
  done <<<"$paths"

  if [[ -n "$missing" ]]; then
    audit_add_finding "A005" "${ORCH_ITEM_IDS[$i]}" "$module" "missing-files: not tracked by git: $missing"
  fi
}

# Audit index links (same contract as lint W019)
audit_index_links() {
  local plan_root="$1"
  local index_file="$plan_root/index.aps.md"
  [[ -f "$index_file" ]] || return 0

  local dir
  dir=$(dirname "$index_file")

  local line_num target
  while IFS=: read -r line_num target; do
    [[ -n "$target" ]] || continue
    # Skip pure anchors and any URI scheme (http, mailto, file, vscode, ...)
    [[ "$target" == \#* ]] && continue
    [[ "$target" =~ ^[A-Za-z][A-Za-z0-9+.-]*: ]] && continue
    target="${target%%#*}"
    [[ -n "$target" ]] || continue
    if aps_link_escapes_root "$target"; then
      audit_add_finding "A004" "index" "-" "outside-root: $target (line $line_num)"
    elif [[ ! -e "$dir/$target" ]]; then
      audit_add_finding "A004" "index" "-" "broken-link: $target (line $line_num)"
    fi
  done < <(awk '
    /^## Modules/ { in_mod=1; next }
    in_mod && /^## /  { in_mod=0 }
    in_mod {
      line = $0
      while (match(line, /\]\([^)]+\)/)) {
        target = substr(line, RSTART+2, RLENGTH-3)
        sub(/[ \t]+["'\''].*$/, "", target)   # strip markdown link titles
        print NR ":" target
        line = substr(line, RSTART+RLENGTH)
      }
    }
  ' "$index_file")
}

audit_print_text() {
  local audited="$1"

  echo "APS Audit"
  echo ""

  if [[ ${#AUDIT_VERIFICATIONS[@]} -gt 0 ]]; then
    echo "Complete-item verification:"
    local entry
    for entry in "${AUDIT_VERIFICATIONS[@]}"; do
      IFS='|' read -r id result detail <<< "$entry"
      printf '  %-12s %-8s %s\n' "$id" "$result" "$detail"
    done
    echo ""
  fi

  if [[ ${#AUDIT_CODES[@]} -eq 0 ]]; then
    echo "Findings: none ($audited items audited)"
    return 0
  fi

  echo "Findings:"
  local i
  for i in "${!AUDIT_CODES[@]}"; do
    printf '  %s  %-12s %s\n' "${AUDIT_CODES[$i]}" "${AUDIT_ITEMS[$i]}" "${AUDIT_DETAILS[$i]}"
  done
  echo ""
  echo "Findings: ${#AUDIT_CODES[@]} ($audited items audited)"
}

audit_print_json() {
  local audited="$1"

  echo "{"
  echo "  \"summary\": {"
  echo "    \"items_audited\": $audited,"
  echo "    \"findings\": ${#AUDIT_CODES[@]}"
  echo "  },"

  echo "  \"verifications\": ["
  local first=true entry
  for entry in "${AUDIT_VERIFICATIONS[@]}"; do
    IFS='|' read -r id result detail <<< "$entry"
    [[ "$first" == true ]] && first=false || echo ","
    printf '    {"item": "%s", "result": "%s", "detail": "%s"}' \
      "$(audit_json_escape "$id")" "$(audit_json_escape "$result")" "$(audit_json_escape "$detail")"
  done
  [[ "$first" == true ]] || echo ""
  echo "  ],"

  echo "  \"findings\": ["
  first=true
  local i
  for i in "${!AUDIT_CODES[@]}"; do
    [[ "$first" == true ]] && first=false || echo ","
    printf '    {"code": "%s", "item": "%s", "module": "%s", "detail": "%s"}' \
      "${AUDIT_CODES[$i]}" \
      "$(audit_json_escape "${AUDIT_ITEMS[$i]}")" \
      "$(audit_json_escape "${AUDIT_MODULES[$i]}")" \
      "$(audit_json_escape "${AUDIT_DETAILS[$i]}")"
  done
  [[ "$first" == true ]] || echo ""
  echo "  ]"
  echo "}"
}

cmd_audit() {
  local plan_root=""
  local strict=false
  local module_filter=""
  local child_scope=""
  local json_output=false
  local run_validation=true
  local stale_days="${APS_STALE_DAYS:-60}"
  local timeout_secs="${APS_AUDIT_TIMEOUT:-60}"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --plans)
        plan_root="${2:-}"
        [[ -n "$plan_root" ]] || { error "--plans requires a directory"; return 1; }
        shift 2
        ;;
      --child)
        child_scope="${2:-}"
        [[ -n "$child_scope" ]] || { error "--child requires a child plan name"; return 1; }
        shift 2
        ;;
      --strict)
        strict=true
        shift
        ;;
      --json)
        json_output=true
        shift
        ;;
      --no-run)
        run_validation=false
        shift
        ;;
      --stale-days)
        stale_days="${2:-}"
        [[ "$stale_days" =~ ^[0-9]+$ ]] || { error "--stale-days requires a number"; return 1; }
        shift 2
        ;;
      --help|-h)
        cat <<EOF
Usage: aps audit [module] [options]

Audit plan state against reality (the anvil-001 completion audit pattern).

Checks:
  A001  Complete items whose Validation command fails (overstated)
  A002  Draft items whose Files already exist with content (understated)
  A003  Ready items in modules with no recent Last reviewed (stale)
  A004  Index module links pointing to non-existent files (broken-link) or
        outside the plan root (outside-root)
  A005  Ready items whose Files match nothing git tracks (missing-files);
        advisory. Write (new) after a path the item will create

Arguments:
  module    Optional module ID or file name to scope the audit

From a federated root (a plan with a ## Child Plans section) the audit spans
the whole nested tree; --child scopes it to one child plan.

Options:
  --plans DIR      Plan root directory (default: plans)
  --child NAME     Scope to one child plan (path-derived name, e.g. core)
  --json           Output results in JSON format
  --no-run         Do not execute Validation commands (verification reports
                   PARTIAL; no A001 findings are produced)
  --stale-days N   Staleness threshold in days (default: 60)
  --help           Show this help

Note: by default the audit EXECUTES backtick Validation commands found in
Complete work items. Only run it on plans you trust.

Exit codes:
  0    No findings, or only advisory ones (A005)
  1    One or more other findings
EOF
        return 0
        ;;
      -*)
        error "Unknown option: $1"
        return 1
        ;;
      *)
        module_filter="$1"
        shift
        ;;
    esac
  done

  if [[ -z "$plan_root" ]]; then
    plan_root="$(aps_default_plans)"
    aps_check_cli_version "$strict"
  fi

  if [[ ! -d "$plan_root" ]]; then
    error "Path not found: $plan_root"
    return 1
  fi

  # Env-supplied values bypass flag validation — guard them here so a bad
  # value degrades to the default instead of corrupting every verdict
  # (a non-numeric timeout makes `timeout` exit 125, which reads as FAIL)
  if ! [[ "$stale_days" =~ ^[0-9]+$ ]]; then
    warn "APS_STALE_DAYS must be a number; using 60"
    stale_days=60
  fi
  if ! [[ "$timeout_secs" =~ ^[0-9]+$ ]]; then
    warn "APS_AUDIT_TIMEOUT must be a number; using 60"
    timeout_secs=60
  fi

  if [[ "$run_validation" == "true" ]]; then
    warn "executing Validation commands from plan files (use --no-run to skip)"
  fi

  audit_reset_state
  orch_reset_state
  orch_load_work_items "$plan_root" true || {
    error "No modules directory under: $plan_root"
    return 1
  }

  local repo_root
  repo_root=$(dirname "$plan_root")

  local audited=0
  local i
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    orch_item_matches_child "$i" "$child_scope" || continue
    orch_item_matches_module "$i" "$module_filter" || continue

    case "${ORCH_ITEM_STATUSES[$i]}" in
      Complete|Merged)
        audit_complete_item "$i" "$run_validation" "$timeout_secs"
        ((audited++)) || true
        ;;
      Draft)
        audit_draft_item "$i" "$repo_root"
        ((audited++)) || true
        ;;
      Ready)
        audit_ready_item "$i" "$stale_days"
        audit_ready_files "$i"
        ((audited++)) || true
        ;;
    esac
  done

  # Index link integrity (skip when scoped to a single module or child).
  # Across a federation, check every plan root's index (MONO-003).
  if [[ -z "$module_filter" && -z "$child_scope" ]]; then
    local root
    while IFS= read -r root; do
      [[ -n "$root" ]] || continue
      audit_index_links "$root"
    done < <(orch_plan_roots "$plan_root")
  fi

  if [[ "$json_output" == true ]]; then
    audit_print_json "$audited"
  else
    audit_print_text "$audited"
  fi

  # A005 is advisory: it never fails the audit on its own.
  local code
  for code in "${AUDIT_CODES[@]}"; do
    [[ "$code" == "A005" ]] || return 1
  done
  return 0
}
