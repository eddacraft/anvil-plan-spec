#!/usr/bin/env bash
#
# Validation rules for work items
#

# E005: Missing required work item fields (Intent, Expected Outcome, Validation)
check_e005_required_fields() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"
  local has_errors=false

  # Extract work item content until next ### or ## or EOF. Fence-aware
  # (ISS-001): a heading-lookalike inside a ``` / ~~~ block is content,
  # not a terminator.
  local content
  content=$(awk -v start="$item_line" '
    NR == start { found=1; next }
    !found { next }
    /^(```|~~~)/ { fence = !fence; print; next }
    fence { print; next }
    /^###? / { exit }
    { print }
  ' "$file")

  # Terminal (completed) work items are commonly compacted to Status + a short
  # summary once shipped, with their full Intent/Expected Outcome/Validation
  # detail preserved in version history. Exempt them from the required-field
  # checks so closeout compaction does not reopen E005. Items closed without
  # delivery (Superseded, Removed) are exempt too. Active states
  # (Proposed/Ready/In Progress/Blocked/Draft/Deferred) are still checked.
  local status
  status=$(grep -m1 -E '^\- \*\*Status:\*\*' <<<"$content" | sed -E 's/^- \*\*Status:\*\*[[:space:]]*//')
  if grep -qiE '^(done|complete|merged|released|shipped|superseded|removed)\b' <<<"$status"; then
    return 0
  fi

  # Check for required fields
  if ! grep -qE '^\- \*\*Intent:\*\*' <<<"$content"; then
    add_result "$file" "error" "E005" "$item_header: Missing **Intent:** field" "$item_line"
    has_errors=true
  fi

  if ! grep -qE '^\- \*\*Expected Outcome:\*\*' <<<"$content"; then
    add_result "$file" "error" "E005" "$item_header: Missing **Expected Outcome:** field" "$item_line"
    has_errors=true
  fi

  if ! grep -qE '^\- \*\*Validation:\*\*' <<<"$content"; then
    add_result "$file" "error" "E005" "$item_header: Missing **Validation:** field" "$item_line"
    has_errors=true
  fi

  $has_errors && return 1
  return 0
}

# W001: Work item ID format check
check_w001_id_format() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"

  # Extract the ID from "### AUTH-001: title"
  local item_id
  item_id=$(echo "$item_header" | sed 's/^### \([A-Za-z0-9-]*\):.*/\1/')

  # Check if it matches the expected pattern [A-Z]+-[0-9]{3}
  if ! grep -qE '^[A-Z]+-[0-9]{3}$' <<<"$item_id"; then
    add_result "$file" "warning" "W001" "Work item ID '$item_id' should match pattern PREFIX-NNN (e.g., AUTH-001)" "$item_line"
  fi
}

# W003: Dependency references unknown task ID
check_w003_dependencies() {
  local file="$1"
  local item_line="$2"
  local all_ids="$3"

  # Extract Dependencies field content. Fence-aware (ISS-001): a fenced
  # Dependencies lookalike is an example, and a fenced heading is not a
  # terminator.
  local deps_line
  deps_line=$(awk -v start="$item_line" '
    NR <= start { next }
    /^(```|~~~)/ { fence = !fence; next }
    fence { next }
    /^\- \*\*Dependencies:\*\*/ { print; exit }
    /^###? / { exit }
  ' "$file")

  if [[ -n "$deps_line" ]]; then
    # Extract dependency tokens, keeping any cross-tree `<name>:` prefix
    # (e.g. "core:AUTH-001") alongside bare IDs ("AUTH-001"). (MONO-002)
    local dep_tokens
    dep_tokens=$(echo "$deps_line" | grep -oE '([a-z0-9][a-z0-9-]*:)?[A-Z]+-[0-9]{3}' || true)

    local tok line_num
    for tok in $dep_tokens; do
      if [[ "$tok" == *:* ]]; then
        # Cross-tree reference: <name>:<ID>. Resolve only when the named child
        # is in scope; otherwise it is an intentional external reference and a
        # standalone child must still lint clean (MONO-002 / D-003).
        local cname="${tok%%:*}" cid="${tok#*:}"
        if [[ -n "${APS_CHILD_IDS[$cname]:-}" ]]; then
          if ! grep -qw "$cid" <<<"${APS_CHILD_IDS[$cname]}"; then
            line_num=$(grep -n -m1 "Dependencies:.*$tok" "$file" | cut -d: -f1)
            add_result "$file" "warning" "W003" \
              "Cross-tree dependency '$tok' not found in child '$cname'" "$line_num"
          fi
        fi
      else
        # Bare ID: resolve in-file first, then against the plan-tree index
        # (cross-module dependencies and decision references are legitimate)
        if ! grep -qw "$tok" <<<"$all_ids" \
          && ! grep -qw "$tok" <<<"${APS_TREE_IDS:-}"; then
          line_num=$(grep -n -m1 "Dependencies:.*$tok" "$file" | cut -d: -f1)
          add_result "$file" "warning" "W003" "Dependency '$tok' not found in plan" "$line_num"
        fi
      fi
    done
  fi
}

# W018: Terminal work item missing Validation in an active module
#
# E005 deliberately exempts terminal items from required fields (closeout
# compaction). But a Complete item with no Validation in a module that is
# still active is exactly the "overstated completion" risk DOGFOOD-002
# targets — the audit cannot verify it. Warning only; fully Complete modules
# are archives and stay exempt.
check_w018_terminal_validation() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"
  local module_status="$4"

  # Skip when the whole module is terminal (archive compaction is sanctioned)
  if grep -qiE '^(done|complete|merged|released|shipped|archived)' <<<"$module_status"; then
    return 0
  fi

  # Extract work item content until next ### or ## or EOF. Fence-aware
  # (ISS-001): a heading-lookalike inside a ``` / ~~~ block is content,
  # not a terminator.
  local content
  content=$(awk -v start="$item_line" '
    NR == start { found=1; next }
    !found { next }
    /^(```|~~~)/ { fence = !fence; print; next }
    fence { print; next }
    /^###? / { exit }
    { print }
  ' "$file")

  # Terminal status: an explicit Status field is authoritative; the
  # "— Complete <date>" header suffix only counts when no field is present
  # (otherwise a stale header would contradict E005's field-based check)
  local terminal=false
  local status
  status=$(grep -m1 -E '^\- \*\*Status:\*\*' <<<"$content" | sed -E 's/^- \*\*Status:\*\*[[:space:]]*//')
  if [[ -n "$status" ]]; then
    grep -qiE '^(done|complete|merged|released|shipped)\b' <<<"$status" && terminal=true
  elif grep -qiE '(—|--) *(done|complete|merged|released|shipped)\b' <<<"$item_header"; then
    terminal=true
  fi
  [[ "$terminal" == true ]] || return 0

  if ! grep -qE '^\- \*\*Validation' <<<"$content"; then
    add_result "$file" "warning" "W018" "$item_header: Complete item has no Validation — completion cannot be audited" "$item_line"
  fi
}

# W024: Ready work item that still has Open questions (PROMO-001). Ready
# authorises execution, so the decision is owed first.
check_w024_ready_questions() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"

  local content
  content=$(orch_plain_content "$file" "$item_line")
  [[ "$(orch_field_value "$content" "Status")" == Ready* ]] || return 0
  if orch_gate_is_set "$content" "open questions"; then
    add_result "$file" "warning" "W024" "$item_header: Ready with unresolved Open questions" "$item_line"
  fi
}

# W025: Ready or Draft work item that depends on one closed without delivery
# (CIB-017). Nothing will ever satisfy that dependency, so a person must re-point
# or close the item.
check_w025_closed_dependency() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"

  [[ "${APS_CLOSED_IDS:- }" != " " ]] || return 0

  local content
  content=$(orch_plain_content "$file" "$item_line")
  case "$(orch_item_status "$(orch_field_value "$content" "Status")" "$item_header")" in
    Ready|Draft) ;;
    *) return 0 ;;
  esac

  local token id seen=" "
  while IFS= read -r token; do
    [[ -n "$token" ]] || continue
    id="${token#*:}"
    # A cross-tree reference counts only when that child is in scope (D-003).
    if [[ "$token" == *:* && " ${APS_CHILD_IDS["${token%%:*}"]:-} " != *" $id "* ]]; then
      continue
    fi
    [[ "$APS_CLOSED_IDS" == *" $id "* && "$seen" != *" $token "* ]] || continue
    seen+="$token "
    add_result "$file" "warning" "W025" "$item_header: depends on '$token', which was closed without delivery" "$item_line"
  done < <(LC_ALL=C orch_dep_refs "$(orch_field_value "$content" "Dependencies")")
}

# W026: Blocked work item that does not say why (CIB-019). A date on its own is
# not a reason; #42 is, because it names an issue.
check_w026_blocked_reason() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"

  local content status
  content=$(orch_plain_content "$file" "$item_line")
  status=$(orch_field_value "$content" "Status")
  [[ "$status" =~ ^[^A-Za-z]*Blocked(.*)$ ]] || return 0
  status="${BASH_REMATCH[1]}"
  status="${status//—/}"
  status="${status//–/}"
  status="${status//…/}"
  local LC_ALL=C
  if [[ "$status" != *"#"* && -z "${status//[[:space:][:digit:][:punct:]]/}" ]]; then
    add_result "$file" "warning" "W026" "$item_header: Blocked with no reason" "$item_line"
  fi
}

# W028: a release hold with nothing to lift it, or an intent the tools do not know
# and so treat as a hold (REL-006).
check_w028_release_intent() {
  local file="$1"
  local item_header="$2"
  local item_line="$3"

  local problem
  # shellcheck disable=SC2016 # an awk program
  problem=$(orch_plain_content "$file" "$item_line" | LC_ALL=C awk "$ORCH_AWK_INTENT"'
    { C[++n] = $0 }
    END {
      read_intent(C, n)
      if (!INTENT_KNOWN) printf "Release intent \047%s\047 is not candidate, hold, or never, so it counts as hold", INTENT_WORD
      else if (INTENT == "hold" && HOLD_CONDITION == "") printf "Release intent is hold with no Hold condition"
    }')
  if [[ -n "$problem" ]]; then
    add_result "$file" "warning" "W028" "$item_header: $problem" "$item_line"
  fi
}

# Lint all work items in a file
lint_work_items() {
  local file="$1"
  local has_errors=false

  # Collect all work item IDs in the file first (for dependency checking).
  # Fence-aware (ISS-001), matching get_work_items.
  local all_ids
  all_ids=$(awk '
    /^(```|~~~)/ { fence = !fence; next }
    fence { next }
    match($0, /^### [A-Z]+-[0-9]+:/) { print substr($0, 5, RLENGTH - 5) }
  ' "$file" 2>/dev/null | tr '\n' ' ')

  # Module status gates W018 (terminal modules are exempt archives)
  local module_status
  module_status=$(get_status "$file")

  # Few plans use release intents, so skip that check when none can be there
  local has_intent=false
  grep -qiE 'release[[:blank:]]*intent' "$file" 2>/dev/null && has_intent=true

  # Process each work item
  while IFS=: read -r line_num header; do
    [[ -z "$header" ]] && continue

    # Clean up the header
    header=$(echo "$header" | sed 's/^[[:space:]]*//')

    check_w001_id_format "$file" "$header" "$line_num"
    check_e005_required_fields "$file" "$header" "$line_num" || has_errors=true
    check_w003_dependencies "$file" "$line_num" "$all_ids"
    check_w018_terminal_validation "$file" "$header" "$line_num" "$module_status"
    check_w024_ready_questions "$file" "$header" "$line_num"
    check_w025_closed_dependency "$file" "$header" "$line_num"
    check_w026_blocked_reason "$file" "$header" "$line_num"
    if $has_intent; then check_w028_release_intent "$file" "$header" "$line_num"; fi
  done <<< "$(get_work_items "$file")"

  $has_errors && return 1
  return 0
}
