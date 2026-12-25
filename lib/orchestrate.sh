#!/usr/bin/env bash
#
# APS orchestration commands
#

declare -a ORCH_ITEM_IDS=()
declare -a ORCH_ITEM_TITLES=()
declare -a ORCH_ITEM_STATUSES=()
declare -a ORCH_ITEM_DEPS=()
declare -a ORCH_ITEM_LINES=()
declare -a ORCH_ITEM_MODULES=()
declare -a ORCH_ITEM_FILES=()
# Path-derived child-plan name each item belongs to (MONO-003). Empty in the
# common single-root case; used to scope and disambiguate across federated trees.
declare -a ORCH_ITEM_CHILDREN=()
# Item-level Packages: scope tags (PKG-001); empty = inherit from the module.
declare -a ORCH_ITEM_PACKAGES=()
# Item-level Model: / Reasoning: routing hints (SPEC-002); empty = inherit
# from the module metadata columns.
declare -a ORCH_ITEM_MODEL=()
declare -a ORCH_ITEM_REASONING=()
declare -A ORCH_MODULE_STATUSES=()
declare -A ORCH_MODULE_CLAIMS=()
declare -A ORCH_MODULE_FILES=()
declare -A ORCH_UNCLEAR_STATUS=()
declare -A ORCH_PLAIN_FILES=()
# Module-level Packages: metadata column, keyed like ORCH_MODULE_STATUSES.
declare -A ORCH_MODULE_PACKAGES=()
# Module-level Model / Reasoning metadata columns, keyed like ORCH_MODULE_STATUSES.
declare -A ORCH_MODULE_MODEL=()
declare -A ORCH_MODULE_REASONING=()

orch_reset_state() {
  ORCH_ITEM_IDS=()
  ORCH_ITEM_TITLES=()
  ORCH_ITEM_STATUSES=()
  ORCH_ITEM_DEPS=()
  ORCH_ITEM_LINES=()
  ORCH_ITEM_MODULES=()
  ORCH_ITEM_FILES=()
  ORCH_ITEM_CHILDREN=()
  ORCH_ITEM_PACKAGES=()
  ORCH_ITEM_MODEL=()
  ORCH_ITEM_REASONING=()
  ORCH_MODULE_STATUSES=()
  ORCH_MODULE_CLAIMS=()
  ORCH_MODULE_FILES=()
  ORCH_MODULE_PACKAGES=()
  ORCH_MODULE_MODEL=()
  ORCH_MODULE_REASONING=()
}

# --- Packages: scope tags (PKG-001, tagged monorepo tier) --------------------

# Normalise one Packages: entry for matching: trim whitespace/backticks, strip
# a leading packages/ or apps/ root, lowercase. `packages/Core` matches `core`.
orch_pkg_normalize() {
  local entry="$1"
  # shellcheck disable=SC2016 # the backtick is a literal in the sed class
  entry=$(printf '%s' "$entry" | sed -E 's/^[[:space:]`]+//; s/[[:space:]`]+$//')
  entry="${entry#packages/}"
  entry="${entry#apps/}"
  printf '%s' "${entry,,}"
}

# Effective Packages: value for item $1 — the item's own field, else its
# module's metadata-table column (docs/monorepo.md: items inherit from the
# module when the field is omitted).
orch_item_packages() {
  local i="$1"
  local pkgs="${ORCH_ITEM_PACKAGES[$i]}"
  if [[ -z "$pkgs" ]]; then
    local key
    key=$(orch_module_status_key "${ORCH_ITEM_MODULES[$i]}" "${ORCH_ITEM_CHILDREN[$i]}")
    pkgs="${ORCH_MODULE_PACKAGES[$key]:-}"
  fi
  printf '%s' "$pkgs"
}

# --- Model: / Reasoning: routing hints (SPEC-002) ----------------------------

# Effective Model: for item $1 — the item's own field, else its module.s
# metadata-table column (items inherit when the field is omitted).
orch_item_model() {
  local i="$1"
  local value="${ORCH_ITEM_MODEL[$i]}"
  if [[ -z "$value" ]]; then
    local key
    key=$(orch_module_status_key "${ORCH_ITEM_MODULES[$i]}" "${ORCH_ITEM_CHILDREN[$i]}")
    value="${ORCH_MODULE_MODEL[$key]:-}"
  fi
  printf '%s' "$value"
}

# Effective Reasoning: for item $1 — same inheritance as orch_item_model.
orch_item_reasoning() {
  local i="$1"
  local value="${ORCH_ITEM_REASONING[$i]}"
  if [[ -z "$value" ]]; then
    local key
    key=$(orch_module_status_key "${ORCH_ITEM_MODULES[$i]}" "${ORCH_ITEM_CHILDREN[$i]}")
    value="${ORCH_MODULE_REASONING[$key]:-}"
  fi
  printf '%s' "$value"
}

# Display form of an optional routing hint: the value, or None when unset.
orch_or_none() {
  printf '%s' "${1:-None}"
}

# True when item $1's effective Packages: include $2 (normalised comparison).
# An untagged item matches no package filter.
orch_item_matches_package() {
  local i="$1" filter="$2"
  [[ -z "$filter" ]] && return 0
  local want pkgs entry
  want=$(orch_pkg_normalize "$filter")
  pkgs=$(orch_item_packages "$i")
  [[ -n "$pkgs" ]] || return 1
  local entries
  IFS=',' read -ra entries <<< "$pkgs"
  for entry in "${entries[@]}"; do
    [[ "$(orch_pkg_normalize "$entry")" == "$want" ]] && return 0
  done
  return 1
}

# Module IDs are bare within a child plan (D-002), so federated status lookups
# must retain the owning child as well. Single-root plans keep their historical
# bare key for compatibility.
orch_module_status_key() {
  local module="$1" child="${2:-}"
  if [[ -n "$child" ]]; then
    printf '%s:%s' "${child,,}" "${module^^}"
  else
    printf '%s' "${module^^}"
  fi
}

orch_set_module_status() {
  local module="$1" status="$2" child="${3:-}" key
  key=$(orch_module_status_key "$module" "$child")
  ORCH_MODULE_STATUSES["$key"]="$status"
}

orch_module_status() {
  local module="$1" child="${2:-}" key
  if [[ "$module" == *:* ]]; then
    child="${module%%:*}"
    module="${module#*:}"
  fi
  if [[ -n "$child" ]]; then
    key=$(orch_module_status_key "$module" "$child")
    if [[ -n "${ORCH_MODULE_STATUSES[$key]+x}" ]]; then
      printf '%s' "${ORCH_MODULE_STATUSES[$key]}"
      return 0
    fi
  fi
  key=$(orch_module_status_key "$module")
  printf '%s' "${ORCH_MODULE_STATUSES[$key]:-Unknown}"
}

# Like orch_module_status, but with any note kept, so that only a plain status
# compares equal. ORCH_MODULE_CLAIMS holds each module file's status text, or
# "defined more than once" when two files share an ID. The claim is unclear when
# an example in the file could pass for its module table.
orch_module_claim() {
  local module="$1" child="${2:-}" key claim
  for key in "$(orch_module_status_key "$module" "$child")" "$(orch_module_status_key "$module")"; do
    if [[ -n "${ORCH_MODULE_CLAIMS["$key"]+x}" ]]; then
      claim=$(orch_trim "${ORCH_MODULE_CLAIMS["$key"]}")
      if [[ "$claim" != "defined more than once" ]] \
        && ! orch_check_structure "${ORCH_MODULE_FILES["$key"]}" >/dev/null; then
        claim="unclear"
      fi
      printf '%s' "${claim:-Draft}"
      return 0
    fi
  done
  orch_module_status "$module" "$child"
}

orch_trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

orch_field_value() {
  local content="$1"
  local field="$2"

  awk -v field="$field" '
    $0 ~ "^- \\*\\*" field ":\\*\\*" {
      sub("^- \\*\\*" field ":\\*\\*[[:space:]]*", "")
      if ($0 != "") print
      found = 1
      next
    }
    found && /^[[:space:]]+[^[:space:]]/ {
      gsub(/^[[:space:]]+/, "")
      sub(/^- /, "")
      print
      next
    }
    found { exit }
  ' <<<"$content"
}

orch_item_content() {
  local file="$1"
  local start_line="$2"

  # Fence-aware (ISS-001): a heading-lookalike inside a ``` / ~~~ block is
  # content, not a terminator.
  awk -v start="$start_line" '
    NR == start { found=1; next }
    !found { next }
    /^(```|~~~)/ { fence = !fence; print; next }
    fence { print; next }
    /^## / { exit }
    /^### / { exit }
    { print }
  ' "$file"
}

orch_normalize_status() {
  local raw="$1"
  local fallback="${2:-Ready}"

  [[ -z "$raw" ]] && echo "$fallback" && return
  raw=$(printf '%s' "$raw" | sed -E 's/^[^A-Za-z]+//')

  case "$raw" in
    Complete*) echo "Complete" ;;
    Done*) echo "Complete" ;;
    Merged*) echo "Merged" ;;
    "In Progress"*) echo "In Progress" ;;
    Ready*) echo "Ready" ;;
    Proposed*) echo "Draft" ;;
    Draft*) echo "Draft" ;;
    Blocked*) echo "Blocked" ;;
    *) echo "Unknown" ;;
  esac
}

# State named by the last "— Done" / "-- Merged …" style suffix of a header, or
# nothing. Recognises the same suffixes as lint. Mirrors parser::header_state.
orch_header_state() {
  local LC_ALL=C
  local rest="${1,,}" state="" em hyphens suffix

  while [[ "$rest" == *"—"* || "$rest" == *"--"* ]]; do
    em="${rest#*"—"}"
    hyphens="${rest#*--}"
    # The dash that comes first leaves the longer remainder.
    if [[ "$rest" != *"—"* ]] || [[ "$rest" == *"--"* && ${#hyphens} -gt ${#em} ]]; then
      rest="$hyphens"
    else
      rest="$em"
    fi
    suffix="${rest#"${rest%%[! ]*}"}"
    if [[ "$suffix" =~ ^(complete|done|released|shipped|merged|superseded|removed)([^a-z0-9_]|$) ]]; then
      case "${BASH_REMATCH[1]}" in
        merged) state="Merged" ;;
        superseded|removed) state="Superseded" ;;
        *) state="Complete" ;;
      esac
    fi
  done

  [[ -z "$state" ]] || echo "$state"
}

# Status of a work item from its Status field and header. The field wins;
# without one, the header suffix of a compacted item counts, then Ready.
# Released and Shipped read as Complete. Superseded and its alias Removed mean
# closed without delivery (CIB-017): never offered or started, and not enough to
# satisfy a dependency. Mirrors parser::item_status.
# Usage: orch_item_status "field" "header"
orch_item_status() {
  local field="$1" header="$2" state

  if [[ -z "$field" ]]; then
    state=$(orch_header_state "$header")
    [[ -z "$state" && "$header" == *"Complete"* ]] && state="Complete"
    echo "${state:-Ready}"
    return
  fi

  if [[ "$field" =~ ^[^A-Za-z]*(Released|Shipped) ]]; then
    echo "Complete"
    return
  fi
  if [[ "$field" =~ ^[^A-Za-z]*(Superseded|Removed) ]]; then
    echo "Superseded"
    return
  fi
  orch_normalize_status "$field" "Ready"
}

orch_item_matches_module() {
  local item_index="$1"
  local filter="$2"

  [[ -z "$filter" ]] && return 0

  local file="${ORCH_ITEM_FILES[$item_index]}"
  local module_id="${ORCH_ITEM_MODULES[$item_index]}"
  local base
  base=$(basename "$file" .aps.md)

  [[ "${module_id,,}" == "${filter,,}" || "${base,,}" == "${filter,,}" ]]
}

# --- Federated nested-plan traversal (MONO-003) ---
#
# Orchestration reuses the child-plan link grammar MONO-001/002 established for
# lint (## Child Plans links, path-derived child names, <name>:<ID> cross-tree
# refs). normalize_path / resolve_child_plan_links come from lib/lint.sh, which
# bin/aps sources before this file.

# Emit every plan root in a federation, one per line: the given root plus every
# child root reachable transitively via `## Child Plans` links. Deduped on
# normalised paths. A plain single-root plan yields just itself.
# Usage: orch_plan_roots "path/to/plans"
orch_plan_roots() {
  local start="$1"
  local -A seen=()
  local queue=("$start")
  local roots=()

  while [[ ${#queue[@]} -gt 0 ]]; do
    local root="${queue[0]}"
    queue=("${queue[@]:1}")
    local key
    key=$(normalize_path "$root")
    [[ -n "${seen[$key]:-}" ]] && continue
    seen["$key"]=1
    roots+=("$root")

    local index_file="$root/index.aps.md"
    [[ -f "$index_file" ]] || continue
    local child_index
    while IFS= read -r child_index; do
      [[ -n "$child_index" ]] || continue
      queue+=("$(dirname "$child_index")")
    done < <(resolve_child_plan_links "$index_file")
  done

  printf '%s\n' "${roots[@]}"
}

# Path-derived child name for a plan root (the directory segment above plans/).
# Matches lint's build_child_registry naming so cross-tree refs line up. A root
# with no directory component (the common single-root "plans" case) has no
# child segment and yields "" — matching the Rust `child_name` and the
# ORCH_ITEM_CHILDREN "empty in single-root" invariant.
# Usage: orch_child_name "path/to/plans"
orch_child_name() {
  local root parent
  root=$(normalize_path "$1")
  parent=$(dirname "$root")
  [[ "$parent" == "." || "$parent" == "/" ]] && { printf ''; return; }
  basename "$parent"
}

orch_item_matches_child() {
  local item_index="$1"
  local child="$2"

  [[ -z "$child" ]] && return 0
  [[ "${ORCH_ITEM_CHILDREN[$item_index],,}" == "${child,,}" ]]
}

# Split a possibly-prefixed reference into its child name / bare ID.
orch_ref_child() { local r="$1"; [[ "$r" == *:* ]] && printf '%s' "${r%%:*}" || printf ''; }
orch_ref_id() { local r="$1"; printf '%s' "${r##*:}"; }

# Resolve a work-item reference to a loaded item index. Accepts a bare ID
# ("AUTH-001") or a cross-tree ref ("core:AUTH-001"); an optional scope child
# constrains a bare ID to one tree. Echoes the index and returns 0 on a unique
# match; returns 1 when nothing matches; returns 2 (echoing the space-joined
# candidate indices) when a bare ID is ambiguous across child trees.
# Usage: rc=0; idx=$(orch_resolve_ref "$ref" "$scope") || rc=$?
#   (guard the substitution with `|| rc=$?` so `set -e` does not abort on the
#   not-found (1) / ambiguous (2) return codes)
orch_resolve_ref() {
  local ref="$1"
  local scope="${2:-}"
  local rchild rid
  rchild=$(orch_ref_child "$ref")
  rid=$(orch_ref_id "$ref")
  [[ -n "$scope" && -z "$rchild" ]] && rchild="$scope"

  local i
  local matches=()
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    [[ "${ORCH_ITEM_IDS[$i]}" == "$rid" ]] || continue
    if [[ -n "$rchild" ]]; then
      [[ "${ORCH_ITEM_CHILDREN[$i],,}" == "${rchild,,}" ]] || continue
    fi
    matches+=("$i")
  done

  case ${#matches[@]} in
    0) return 1 ;;
    1) printf '%s' "${matches[0]}"; return 0 ;;
    *) printf '%s' "${matches[*]}"; return 2 ;;
  esac
}

orch_load_index_modules() {
  local plan_root="$1"
  local child_name="${2:-}"
  local index_file="$plan_root/index.aps.md"

  [[ -f "$index_file" ]] || return 0

  while IFS='|' read -r module status; do
    orch_set_module_status "$module" "$status" "$child_name"
  done < <(awk -F '|' '
    /^\| *\[/ {
      module = $2
      status = $4
      gsub(/.*\[/, "", module)
      gsub(/\].*/, "", module)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", status)
      if (module != "" && status != "") print toupper(module) "|" status
    }
  ' "$index_file")
}

# Load work items from a single plan root's modules/ directory, tagging each
# with the given child name. Returns 1 when the root has no modules/ dir.
orch_load_root_work_items() {
  local plan_root="$1"
  local load_all="${2:-false}"
  local child_name="${3:-}"
  local module_dir="$plan_root/modules"

  [[ -d "$module_dir" ]] || return 1

  local file
  while IFS= read -r file; do
    local module_id module_status module_claim module_key module_packages module_model module_reasoning
    module_id=$(get_module_id "$file")
    module_status=$(get_status "$file")
    module_claim="$module_status"
    module_status=$(orch_normalize_status "$module_status" "Draft")
    module_packages=$(get_module_packages "$file")
    module_model=$(get_module_model "$file")
    module_reasoning=$(get_module_reasoning "$file")

    [[ -n "$module_id" ]] || module_id=$(basename "$file" .aps.md | tr '[:lower:]' '[:upper:]')
    orch_set_module_status "$module_id" "$module_status" "$child_name"
    module_key=$(orch_module_status_key "$module_id" "$child_name")
    [[ -z "${ORCH_MODULE_CLAIMS["$module_key"]+x}" ]] || module_claim="defined more than once"
    ORCH_MODULE_CLAIMS["$module_key"]="$module_claim"
    ORCH_MODULE_FILES["$module_key"]="$file"
    ORCH_MODULE_PACKAGES["$(orch_module_status_key "$module_id" "$child_name")"]="$module_packages"
    ORCH_MODULE_MODEL["$(orch_module_status_key "$module_id" "$child_name")"]="$module_model"
    ORCH_MODULE_REASONING["$(orch_module_status_key "$module_id" "$child_name")"]="$module_reasoning"

    if [[ "$load_all" != "true" ]]; then
      [[ "$module_status" == "Complete" || "$module_status" == "Draft" || "$module_status" == "Blocked" ]] && continue
    fi

    while IFS=: read -r line_num header; do
      [[ -n "$header" ]] || continue

      local id title content status deps
      header=$(orch_trim "$header")
      id=$(printf '%s\n' "$header" | sed -E 's/^### ([A-Za-z]+-[0-9]+):.*/\1/')
      title=$(printf '%s\n' "$header" | sed -E 's/^### [A-Za-z]+-[0-9]+:[[:space:]]*//; s/[[:space:]]+[^[:alnum:][:space:]]+[[:space:]]+Complete.*$//')
      content=$(orch_item_content "$file" "$line_num")
      status=$(orch_field_value "$content" "Status")

      status=$(orch_item_status "$status" "$header")
      deps=$(orch_field_value "$content" "Dependencies")

      ORCH_ITEM_IDS+=("$id")
      ORCH_ITEM_TITLES+=("$title")
      ORCH_ITEM_STATUSES+=("$status")
      ORCH_ITEM_DEPS+=("$deps")
      ORCH_ITEM_LINES+=("$line_num")
      ORCH_ITEM_MODULES+=("$module_id")
      ORCH_ITEM_FILES+=("$file")
      ORCH_ITEM_CHILDREN+=("$child_name")
      ORCH_ITEM_PACKAGES+=("$(orch_field_value "$content" "Packages")")
      ORCH_ITEM_MODEL+=("$(orch_field_value "$content" "Model")")
      ORCH_ITEM_REASONING+=("$(orch_field_value "$content" "Reasoning")")
    done <<< "$(get_work_items "$file")"
  done < <(find "$module_dir" -type f -name "*.aps.md" ! -name ".*" 2>/dev/null | sort)
}

# Load work items across a whole federation: the given root plus every child
# plan reachable via `## Child Plans` (MONO-003). Each root's index-module
# statuses are loaded too. Returns 1 only when no root in the tree owns a
# modules/ directory (a federation parent owns none of its own — its children
# supply the work). In a plain single-root plan this loads exactly that root.
orch_load_work_items() {
  local plan_root="$1"
  local load_all="${2:-false}"
  local loaded_any=false
  local root child

  while IFS= read -r root; do
    [[ -n "$root" ]] || continue
    child=$(orch_child_name "$root")
    orch_load_index_modules "$root" "$child"
    if orch_load_root_work_items "$root" "$load_all" "$child"; then
      loaded_any=true
    fi
  done < <(orch_plan_roots "$plan_root")

  [[ "$loaded_any" == true ]] && return 0 || return 1
}

orch_item_index() {
  local id="$1"
  local i

  for i in "${!ORCH_ITEM_IDS[@]}"; do
    [[ "${ORCH_ITEM_IDS[$i]}" == "$id" ]] && echo "$i" && return 0
  done

  return 1
}

# True when a work item in this (normalized) status satisfies a dependency on
# it. Merged is the optional post-merge, pre-release state (D-049): the work is
# integrated, so dependants may start before release closeout advances it to
# Complete. Mirrors next::satisfies_dependency in the Rust CLI.
orch_status_satisfies_dependency() {
  [[ "$1" == "Complete" || "$1" == "Merged" ]]
}

orch_dependency_complete() {
  local dep="$1"
  local self_child="${2:-}"

  # Cross-tree work-item ref (child:ID) — resolve within the named child tree.
  if [[ "$dep" == *:* ]]; then
    local idx rc=0
    idx=$(orch_resolve_ref "$dep") || rc=$?
    [[ $rc -eq 0 ]] && orch_status_satisfies_dependency "${ORCH_ITEM_STATUSES[$idx]}"
    return
  fi

  if [[ "$dep" =~ ^[A-Z]+-[0-9]+$ ]]; then
    # Decision dependencies (D-NNN) are resolved in the plan text, not as work items.
    [[ "$dep" == D-* ]] && return 0

    # A bare ID means "an item in my own tree" (D-002: the same bare ID may
    # exist in sibling trees). Resolve within the depending item's child first
    # so declaration order can't misattribute it; only fall back to a
    # federation-wide first match when the ID isn't defined in-tree.
    local idx rc=0
    idx=$(orch_resolve_ref "$dep" "$self_child") || rc=$?
    [[ $rc -eq 0 ]] || idx=$(orch_item_index "$dep" || true)
    [[ -n "$idx" ]] && orch_status_satisfies_dependency "${ORCH_ITEM_STATUSES[$idx]}"
    return
  fi

  local module_status
  module_status=$(orch_module_status "$dep" "$self_child")
  [[ "$module_status" == "Complete" ]]
}

# True when text holds a letter or digit in any script. Works on bytes, because
# [[:alnum:]] misses non-Latin letters when the locale is C.
orch_has_letters() {
  local LC_ALL=C text="$1" mark
  [[ "$text" =~ [A-Za-z0-9] ]] && return 0
  # Non-ASCII punctuation, symbols, spaces and emoji are not letters.
  for mark in $'\xe2'?? $'\xe3\x80'? $'\xef\xbc'[$'\x80'-$'\x8f'] $'\xef\xb8'? $'\xc2'? $'\xf0\x9f'??; do
    # shellcheck disable=SC2295 # mark is a pattern
    text="${text//$mark/}"
  done
  text="${text//[$'\x01'-$'\x7f']/}"
  [[ -n "$text" ]]
}

# True when a Dependencies: value means "no dependencies": empty, only
# punctuation, or none in any letter case (ISS-025).
orch_deps_none() {
  local deps
  deps=$(orch_trim "$1")
  orch_has_letters "$deps" || return 0
  while [[ "$deps" == *. ]]; do deps="${deps%.}"; done
  [[ "${deps,,}" == "none" ]]
}

orch_deps_complete() {
  local deps="$1"
  local self_child="${2:-}"
  local dep_ids=()
  local dep

  orch_deps_none "$deps" && return 0

  while IFS= read -r dep; do
    [[ -n "$dep" ]] && dep_ids+=("$dep")
  done < <(orch_dep_refs "$deps")

  [[ ${#dep_ids[@]} -eq 0 ]] && return 1

  for dep in "${dep_ids[@]}"; do
    orch_dependency_complete "$dep" "$self_child" || return 1
  done

  return 0
}

orch_deps_display() {
  local deps="$1"

  deps=${deps//$'\n'/, }
  echo "${deps:-None}"
}

# Extract dependency tokens, preserving an optional <name>: cross-tree prefix
# (MONO-003), so "core:AUTH-001" survives as one token for federated resolution
# and graph edges. The prefix is matched case-insensitively (child names are
# path-derived and compared case-insensitively) so an all-caps ref like
# "CORE:AUTH-001" isn't silently split into a bogus module dep + bare ID. Bare
# IDs and module deps pass through unchanged.
orch_dep_refs() {
  local deps="$1"

  printf '%s\n' "$deps" | grep -oE '([A-Za-z0-9][A-Za-z0-9-]*:)?[A-Z]+-[0-9]+|[A-Z]{2,}' || true
}

orch_context_root() {
  local plan_root="$1"
  local parent

  parent=$(dirname "$plan_root")
  printf '%s/.aps/context' "$parent"
}

orch_emit_section() {
  local file="$1"
  local section="$2"

  awk -v section="$section" '
    $0 == "## " section { found=1; print; next }
    found && /^## / { exit }
    found { print }
  ' "$file"
}

orch_context_package() {
  local plan_root="$1"
  local idx="$2"
  local id="${ORCH_ITEM_IDS[$idx]}"
  local title="${ORCH_ITEM_TITLES[$idx]}"
  local file="${ORCH_ITEM_FILES[$idx]}"
  local line="${ORCH_ITEM_LINES[$idx]}"
  local deps="${ORCH_ITEM_DEPS[$idx]}"
  local context_dir context_file dep dep_idx related_files

  context_dir=$(orch_context_root "$plan_root")
  mkdir -p "$context_dir" || { error "Cannot create context directory: $context_dir"; return 1; }
  context_file="$context_dir/$id.md"
  related_files=$(orch_field_value "$(orch_item_content "$file" "$line")" "Files")

  {
    echo "# Context: $id - $title"
    echo
    echo "## Work Item"
    orch_item_content "$file" "$line"
    echo
    echo "## Module Scope"
    orch_emit_section "$file" "Purpose"
    echo
    orch_emit_section "$file" "In Scope"
    echo
    orch_emit_section "$file" "Out of Scope"
    echo
    orch_emit_section "$file" "Interfaces"
    echo
    echo "## Decisions"
    orch_emit_section "$file" "Decisions" || true
    echo
    echo "## Dependency Learnings"
    local self_child="${ORCH_ITEM_CHILDREN[$idx]}"
    local found_learning="false" dep_rc
    while IFS= read -r dep; do
      [[ -n "$dep" ]] || continue
      # Resolve cross-tree (child:ID) refs within the named tree and bare IDs
      # within the depending item's own tree, matching orch_dependency_complete
      # — so a learning is pulled from the right sibling, not a same-ID first
      # match in another tree.
      if [[ "$dep" == *:* ]]; then
        dep_rc=0; dep_idx=$(orch_resolve_ref "$dep") || dep_rc=$?
      else
        dep_rc=0; dep_idx=$(orch_resolve_ref "$dep" "$self_child") || dep_rc=$?
        [[ $dep_rc -eq 0 ]] || dep_idx=$(orch_item_index "$dep" || true)
      fi
      [[ -n "$dep_idx" ]] || continue
      local dep_content dep_learning
      dep_content=$(orch_item_content "${ORCH_ITEM_FILES[$dep_idx]}" "${ORCH_ITEM_LINES[$dep_idx]}")
      dep_learning=$(orch_field_value "$dep_content" "Learning")
      if [[ -n "$dep_learning" ]]; then
        echo "- $dep: $dep_learning"
        found_learning="true"
      fi
    done < <(orch_dep_refs "$deps")
    [[ "$found_learning" == "true" ]] || echo "- None"
    echo
    echo "## Related Files"
    if [[ -n "$related_files" ]]; then
      printf '%s\n' "$related_files" | sed 's/^/- /'
    else
      echo "- None specified"
    fi
  } > "$context_file"

  printf '%s' "$context_file"
}

cmd_next() {
  local plan_root="" strict=false
  local module_filter=""
  local child_scope=""
  local package_filter=""
  local by_package=false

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
      --package)
        package_filter="${2:-}"
        [[ -n "$package_filter" ]] || { error "--package requires a package name"; return 1; }
        shift 2
        ;;
      --by-package)
        by_package=true
        shift
        ;;
      --strict)
        strict=true
        shift
        ;;
      --help|-h)
        cat <<EOF
Usage: aps next [module] [options]

Show the next Ready work item whose dependencies are Complete. From a
federated root (a plan with a ## Child Plans section) this searches the whole
nested tree; --child scopes it to one child plan.

Arguments:
  module    Optional module ID or module file name, e.g. AUTH or auth

Options:
  --plans DIR      Plan root directory (default: plans)
  --child NAME     Scope to one child plan (path-derived name, e.g. core)
  --package NAME   Only items whose Packages: tags include NAME (item field,
                   else module metadata; tagged monorepo tier)
  --by-package     List every ready item, grouped by package; untagged items
                   appear under (untagged)
  --help           Show this help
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

  orch_reset_state
  orch_load_work_items "$plan_root" "true" || {
    error "No modules directory found: $plan_root/modules"
    return 1
  }

  # Collect the candidate indexes (same gating for both output modes).
  local i candidates=()
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    orch_item_matches_child "$i" "$child_scope" || continue
    orch_item_matches_module "$i" "$module_filter" || continue
    orch_item_matches_package "$i" "$package_filter" || continue
    case "$(orch_module_status "${ORCH_ITEM_MODULES[$i]}" "${ORCH_ITEM_CHILDREN[$i]}")" in
      Ready|"In Progress") ;;
      *) continue ;;
    esac
    [[ "${ORCH_ITEM_STATUSES[$i]}" == "Ready" ]] || continue
    orch_deps_complete "${ORCH_ITEM_DEPS[$i]}" "${ORCH_ITEM_CHILDREN[$i]}" || continue
    candidates+=("$i")
    # The default mode only needs the first candidate.
    [[ "$by_package" == true ]] || break
  done

  if [[ ${#candidates[@]} -gt 0 ]]; then
    if [[ "$by_package" == true ]]; then
      # Group by normalised package name; a multi-tagged item appears under
      # each of its packages. Headings sort lexically; (untagged) comes last.
      local -A groups=()
      local pkgs entry name line
      for i in "${candidates[@]}"; do
        line="  ${ORCH_ITEM_IDS[$i]}: ${ORCH_ITEM_TITLES[$i]} (${ORCH_ITEM_MODULES[$i]})"
        pkgs=$(orch_item_packages "$i")
        if [[ -z "$pkgs" ]]; then
          groups["(untagged)"]+="$line"$'\n'
          continue
        fi
        local entries
        IFS=',' read -ra entries <<< "$pkgs"
        for entry in "${entries[@]}"; do
          name=$(orch_pkg_normalize "$entry")
          [[ -n "$name" ]] || continue
          groups["$name"]+="$line"$'\n'
        done
      done
      local first=true
      while IFS= read -r name; do
        [[ -n "$name" && "$name" != "(untagged)" ]] || continue
        [[ "$first" == true ]] || echo ""
        first=false
        echo "$name:"
        printf '%s' "${groups[$name]}"
      done < <(printf '%s\n' "${!groups[@]}" | sort)
      if [[ -n "${groups[(untagged)]:-}" ]]; then
        [[ "$first" == true ]] || echo ""
        echo "(untagged):"
        printf '%s' "${groups[(untagged)]}"
      fi
    else
      i="${candidates[0]}"
      echo "${ORCH_ITEM_IDS[$i]}: ${ORCH_ITEM_TITLES[$i]}"
      echo "Module: ${ORCH_ITEM_MODULES[$i]} | Dependencies: $(orch_deps_display "${ORCH_ITEM_DEPS[$i]}") | Status: ${ORCH_ITEM_STATUSES[$i]}"
      local model reasoning
      model=$(orch_item_model "$i")
      reasoning=$(orch_item_reasoning "$i")
      if [[ -n "$model" || -n "$reasoning" ]]; then
        echo "Model: $(orch_or_none "$model") | Reasoning: $(orch_or_none "$reasoning")"
      fi
      echo "File: ${ORCH_ITEM_FILES[$i]}"
    fi
    return 0
  fi

  local note=""
  [[ -n "$module_filter" ]] && note+=" for module: $module_filter"
  [[ -n "$package_filter" ]] && note+=" for package: $package_filter"
  [[ -n "$child_scope" ]] && note+=" in child: $child_scope"
  warn "No ready work item found$note"
  return 1
}

orch_today() {
  date -u +%Y-%m-%d
}

orch_rewrite_work_item() {
  local file="$1"
  local id="$2"
  local mode="$3"   # "status", "learning", or "promote"
  local value="$4"

  [[ -f "$file" ]] || { error "Cannot rewrite: file not found: $file"; return 1; }

  local tmp
  tmp=$(mktemp) || { error "Cannot create temp file"; return 1; }

  awk -v target="$id" -v mode="$mode" -v value="$value" '
    function emit_buffer(   i) {
      for (i = 0; i < bcount; i++) print buffer[i]
      bcount = 0
    }

    function meta_line(idx) {
      return buffer[idx] ~ /^- \*\*[A-Za-z][^*]*:\*\*/
    }

    function continuation_line(idx) {
      return buffer[idx] ~ /^[[:space:]]+[^[:space:]]/
    }

    function flush_target(   i, status_line, learning_line, status_idx, last_meta, validation_idx, insert_idx, eol) {
      status_idx = -1
      validation_idx = -1
      last_meta = -1
      for (i = 0; i < bcount; i++) {
        if (buffer[i] ~ /^- \*\*Status:\*\*/) status_idx = i
        if (buffer[i] ~ /^- \*\*Validation:\*\*/) validation_idx = i
        if (meta_line(i)) last_meta = i
        else if (continuation_line(i) && last_meta >= 0) last_meta = i
      }

      # Eligibility requires exactly one Status line, outside code blocks.
      if (mode == "promote" && status_idx >= 0) {
        eol = (buffer[status_idx] ~ /\r$/) ? "\r" : ""
        for (i = 0; i < bcount; i++) {
          if (i != status_idx) { print buffer[i]; continue }
          print "- **Status:** Ready" eol
          print "- **Promoted:** auto " value eol
        }
        bcount = 0
        return
      }

      if (mode == "status") {
        status_line = "- **Status:** " value
        if (status_idx >= 0) {
          buffer[status_idx] = status_line
          emit_buffer()
          return
        }
        if (last_meta < 0) last_meta = bcount - 1
        for (i = 0; i <= last_meta; i++) print buffer[i]
        print status_line
        for (i = last_meta + 1; i < bcount; i++) print buffer[i]
        bcount = 0
        return
      }

      if (mode == "learning") {
        learning_line = "- **Learning:** \"" value "\""
        if (validation_idx >= 0) {
          insert_idx = validation_idx
          # advance past any multi-line continuation under Validation
          while (insert_idx + 1 < bcount && continuation_line(insert_idx + 1)) insert_idx++
        } else if (last_meta >= 0) {
          insert_idx = last_meta
        } else {
          insert_idx = bcount - 1
        }
        for (i = 0; i <= insert_idx; i++) print buffer[i]
        print learning_line
        for (i = insert_idx + 1; i < bcount; i++) print buffer[i]
        bcount = 0
        return
      }

      emit_buffer()
    }

    # Fence-aware (ISS-001): heading-lookalikes inside ``` / ~~~ blocks are
    # ordinary content — they neither start nor terminate a target item.
    /^(```|~~~)/ {
      fence = !fence
      if (state == "in") buffer[bcount++] = $0
      else print
      next
    }
    fence {
      if (state == "in") buffer[bcount++] = $0
      else print
      next
    }

    /^### / {
      if (state == "in") flush_target()
      if ($0 ~ "^### " target ":") {
        state = "in"
        bcount = 0
        buffer[bcount++] = $0
        next
      }
      state = "out"
      print
      next
    }

    /^## / && state == "in" {
      flush_target()
      state = "out"
      print
      next
    }

    state == "in" {
      buffer[bcount++] = $0
      next
    }

    { print }

    END {
      if (state == "in") flush_target()
    }
  ' "$file" > "$tmp" || { rm -f "$tmp"; error "Rewrite failed for $id in $file"; return 1; }

  if [[ "$mode" == "promote" ]]; then
    # awk always ends the file with a newline; keep a missing one missing.
    if [[ -n "$(tail -c 1 "$file")" ]]; then
      if ! printf '%s' "$(cat "$tmp")" > "$tmp.eof" || ! mv "$tmp.eof" "$tmp"; then
        rm -f "$tmp" "$tmp.eof"
        error "Rewrite failed for $id in $file"
        return 1
      fi
    fi
    orch_replace_file "$tmp" "$file" || { error "Rewrite failed for $id in $file"; return 1; }
    return 0
  fi

  mv "$tmp" "$file"
}

# Replace file $2 with the contents of $1 in one step, keeping its permissions,
# so that a failed write leaves the original intact. Always removes $1.
orch_replace_file() {
  local from="$1" file="$2" sibling ok=true
  sibling="$(dirname "$file")/.$(basename "$file").aps-tmp.$$"
  # A rename would replace a read-only file; honour its permissions instead.
  if [[ ! -w "$file" ]] || ! cp -p "$file" "$sibling" 2>/dev/null; then
    ok=false
  elif ! cat "$from" > "$sibling" || ! mv -f "$sibling" "$file"; then
    ok=false
  fi
  rm -f "$from" "$sibling"
  [[ "$ok" == true ]]
}

orch_rewrite_status() {
  orch_rewrite_work_item "$1" "$2" "status" "$3"
}

orch_append_learning() {
  orch_rewrite_work_item "$1" "$2" "learning" "$3"
}

cmd_start() {
  local plan_root="" strict=false
  local id=""
  local child_scope=""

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
      --help|-h)
        cat <<EOF
Usage: aps start <ID> [options]

Mark a Ready work item as In Progress in its .aps.md file.

Arguments:
  ID    Work item ID (e.g. AUTH-003), or a cross-tree ref (e.g. core:AUTH-003)
        in a federated plan

Options:
  --plans DIR    Plan root directory (default: plans)
  --child NAME   Scope resolution to one child plan (disambiguates a bare ID
                 that collides across child trees)
  --help         Show this help

Validates that the item is Ready and its dependencies are Complete before
mutating the markdown. Suggests a branch name (work/<id>) - branch creation
is left to the user per ORCH D-003. In a federated tree the item is updated in
its owning child module file, never a parent or same-ID sibling.
EOF
        return 0
        ;;
      -*)
        error "Unknown option: $1"
        return 1
        ;;
      *)
        [[ -z "$id" ]] || { error "Unexpected argument: $1"; return 1; }
        id="$1"
        shift
        ;;
    esac
  done

  [[ -n "$id" ]] || { error "Usage: aps start <ID>"; return 1; }

  if [[ -z "$plan_root" ]]; then
    plan_root="$(aps_default_plans)"
    aps_check_cli_version "$strict"
  fi

  if [[ ! -d "$plan_root" ]]; then
    error "Path not found: $plan_root"
    return 1
  fi

  orch_reset_state
  orch_load_work_items "$plan_root" "true" || {
    error "No modules directory found: $plan_root/modules"
    return 1
  }

  local idx rc
  local rc=0
  idx=$(orch_resolve_ref "$id" "$child_scope") || rc=$?
  case $rc in
    1) error "Work item not found: $id"; return 1 ;;
    2) error "Ambiguous work item '$id' defined in multiple child trees; disambiguate with <child>:$id or --child <name>"; return 1 ;;
  esac

  # Use the resolved bare ID for markdown rewrites and messaging; the user's
  # input may carry a <child>: prefix that does not appear in the file.
  local resolved_id="${ORCH_ITEM_IDS[$idx]}"
  local current="${ORCH_ITEM_STATUSES[$idx]}"
  local file="${ORCH_ITEM_FILES[$idx]}"
  local module_id="${ORCH_ITEM_MODULES[$idx]}"
  local module_status
  module_status=$(orch_module_status "$module_id" "${ORCH_ITEM_CHILDREN[$idx]}")
  local deps="${ORCH_ITEM_DEPS[$idx]}"
  local already_started="false"

  case "$module_status" in
    Ready|"In Progress") ;;
    *)
      error "$resolved_id belongs to module $module_id (status: $module_status) - module must be Ready or In Progress to start work items"
      return 1
      ;;
  esac

  case "$current" in
    Ready) ;;
    "In Progress")
      already_started="true"
      ;;
    Complete|Merged)
      error "$resolved_id is already $current - cannot restart"
      return 1
      ;;
    *)
      error "$resolved_id has status '$current' - cannot start (must be Ready)"
      return 1
      ;;
  esac

  if ! orch_deps_complete "$deps" "${ORCH_ITEM_CHILDREN[$idx]}"; then
    error "$resolved_id has unmet dependencies: $(orch_deps_display "$deps")"
    return 1
  fi

  if [[ "$already_started" != "true" ]]; then
    orch_rewrite_status "$file" "$resolved_id" "In Progress" || return 1
    ORCH_ITEM_STATUSES[$idx]="In Progress"
  fi

  local context_file
  context_file=$(orch_context_package "$plan_root" "$idx") || return 1

  local lower_id="${resolved_id,,}"
  if [[ "$already_started" == "true" ]]; then
    warn "$resolved_id is already In Progress (no status change)"
  else
    echo "Marked $resolved_id as In Progress"
  fi
  echo "Suggested branch: work/$lower_id"
  echo "File: $file"
  echo "Context package: $context_file"
}

cmd_complete() {
  local plan_root="" strict=false
  local id=""
  local learning=""
  local child_scope=""
  local merged=false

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
      --merged)
        merged=true
        shift
        ;;
      --learning)
        learning="${2:-}"
        [[ -n "$learning" ]] || { error "--learning requires a value"; return 1; }
        shift 2
        ;;
      --help|-h)
        cat <<EOF
Usage: aps complete <ID> [options]

Mark an In Progress (or Merged) work item as Complete in its .aps.md file.

Arguments:
  ID    Work item ID (e.g. AUTH-003), or a cross-tree ref (e.g. core:AUTH-003)
        in a federated plan

Options:
  --plans DIR        Plan root directory (default: plans)
  --child NAME       Scope resolution to one child plan (disambiguates a bare
                     ID that collides across child trees)
  --learning "..."   Append a learning line after Validation (ORCH D-002)
  --merged           Stop at the optional Merged state (merged, not yet
                     released); a later plain complete advances it
  --help             Show this help

Validates that the item is In Progress (or Merged, without --merged) before
mutating the markdown. Stamps Status as "Complete: YYYY-MM-DD" (or
"Merged: YYYY-MM-DD") using today's UTC date. In a federated tree the item is
updated in its owning child module file.
EOF
        return 0
        ;;
      -*)
        error "Unknown option: $1"
        return 1
        ;;
      *)
        [[ -z "$id" ]] || { error "Unexpected argument: $1"; return 1; }
        id="$1"
        shift
        ;;
    esac
  done

  [[ -n "$id" ]] || { error "Usage: aps complete <ID>"; return 1; }

  if [[ -z "$plan_root" ]]; then
    plan_root="$(aps_default_plans)"
    aps_check_cli_version "$strict"
  fi

  if [[ ! -d "$plan_root" ]]; then
    error "Path not found: $plan_root"
    return 1
  fi

  orch_reset_state
  orch_load_work_items "$plan_root" "true" || {
    error "No modules directory found: $plan_root/modules"
    return 1
  }

  local idx rc
  local rc=0
  idx=$(orch_resolve_ref "$id" "$child_scope") || rc=$?
  case $rc in
    1) error "Work item not found: $id"; return 1 ;;
    2) error "Ambiguous work item '$id' defined in multiple child trees; disambiguate with <child>:$id or --child <name>"; return 1 ;;
  esac

  local resolved_id="${ORCH_ITEM_IDS[$idx]}"
  local current="${ORCH_ITEM_STATUSES[$idx]}"
  local file="${ORCH_ITEM_FILES[$idx]}"

  local target="Complete"
  [[ "$merged" == "true" ]] && target="Merged"

  case "$current" in
    "In Progress") ;;
    Merged)
      if [[ "$merged" == "true" ]]; then
        warn "$resolved_id is already Merged (no change)"
        return 0
      fi
      ;;
    Complete)
      warn "$resolved_id is already Complete (no change)"
      return 0
      ;;
    *)
      if [[ "$merged" == "true" ]]; then
        error "$resolved_id has status '$current' - cannot mark Merged (must be In Progress)"
      else
        error "$resolved_id has status '$current' - cannot complete (must be In Progress or Merged)"
      fi
      return 1
      ;;
  esac

  if [[ -z "$learning" && -t 0 ]]; then
    read -r -p "Learning (optional): " learning
  fi

  local today
  today=$(orch_today)
  orch_rewrite_status "$file" "$resolved_id" "$target: $today" || return 1

  if [[ -n "$learning" ]]; then
    orch_append_learning "$file" "$resolved_id" "$learning" || return 1
  fi

  echo "Marked $resolved_id as $target: $today"
  [[ -n "$learning" ]] && echo "Learning recorded for $resolved_id"
  echo "File: $file"
  orch_promote_after_complete "$plan_root" "$file"
}

# --- Promotion (PROMO) -------------------------------------------------------
#
# Bash port of cli/src/promote.rs. The rules are in
# plans/designs/2026-12-24-proactive-promotion.design.md. Output, exit codes,
# and file edits must stay identical (D-039). Unclear input always holds an item
# back (design D-007).

# Item content with ``` / ~~~ blocks and carriage returns removed.
orch_plain_content() {
  orch_item_content "$1" "$2" | awk '
    { sub(/\r$/, "") }
    /^(```|~~~)/ { fence = !fence; next }
    !fence { print }
  '
}

# parser::release_intent (REL-006): the Release intent and Hold condition fields of
# the item lines C[1..n], code blocks removed. Sets INTENT (candidate, hold, or
# never), INTENT_WORD (as written), INTENT_KNOWN, and HOLD_CONDITION. An unknown
# value counts as a hold. Run under LC_ALL=C.
# shellcheck disable=SC2034 # used by lib/release.sh and lib/rules/workitem.sh
ORCH_AWK_INTENT='
function labelled_value(C, n, want,   i, body, at, label, v, out) {
  LABEL_FOUND = 0; out = ""
  for (i = 1; i <= n; i++) {
    if (LABEL_FOUND) {
      if (C[i] !~ /^[ \t]/) break
      v = C[i]; gsub(/^[ \t]+|[ \t]+$/, "", v)
      if (v == "") break
      sub(/^- /, "", v)
      out = out (out == "" ? "" : " ") v
      continue
    }
    if (substr(C[i], 1, 4) != "- **") continue
    body = substr(C[i], 5); at = index(body, "**")
    if (!at) continue
    label = substr(body, 1, at - 1); v = substr(body, at + 2)
    if (label ~ /:$/) sub(/:$/, "", label)
    else if (substr(v, 1, 1) == ":") v = substr(v, 2)
    else continue
    gsub(/[ \t]+/, "", label)
    if (tolower(label) != want) continue
    gsub(/^[ \t]+|[ \t]+$/, "", v)
    LABEL_FOUND = 1; out = v
  }
  return out
}
function read_intent(C, n,   v, w) {
  HOLD_CONDITION = labelled_value(C, n, "holdcondition")
  v = labelled_value(C, n, "releaseintent")
  INTENT = "candidate"; INTENT_WORD = ""; INTENT_KNOWN = 1
  if (!LABEL_FOUND) return
  sub(/^[ \t`*"]+/, "", v)
  if (match(v, /^[A-Za-z0-9_-]+/)) INTENT_WORD = substr(v, 1, RLENGTH)
  w = tolower(INTENT_WORD)
  INTENT_KNOWN = (w == "candidate" || w == "hold" || w == "never")
  INTENT = INTENT_KNOWN ? w : "hold"
}
'

# Inspect a gate field in plain item content, matching its name in any letter
# case. Prints "present" when the field exists and, on a second line, "set" when
# it holds the item back: anything except None, N/A, or - on its own.
# Usage: orch_gate_state "content" "open questions"
orch_gate_state() {
  awk -v want="$2" '
    pending {
      if ($0 ~ /^[ \t]+[^[:space:]]/) { print "set"; exit }
      pending = 0
    }
    /^- \*\*/ {
      body = substr($0, 5)
      at = index(body, "**")
      if (!at) next
      label = substr(body, 1, at - 1)
      value = substr(body, at + 2)
      if (label ~ /:$/) sub(/:$/, "", label)
      else if (value ~ /^:/) value = substr(value, 2)
      else next
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", label)
      if (tolower(label) != want) next
      if (!seen) print "present"
      seen = 1
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
      sub(/\.+$/, "", value)
      value = tolower(value)
      if (value == "none" || value == "n/a" || value == "-") { pending = 1; next }
      print "set"
      exit
    }
  ' <<< "$1"
}

orch_gate_is_set() {
  [[ "$(orch_gate_state "$1" "$2")" == *set ]]
}

# Split text on ASCII spaces and punctuation and on dashes, printing the words
# separated by spaces. Other bytes, including every non-Latin letter, count as
# part of a word, whatever the locale.
orch_words() {
  printf '%s' "$1" | LC_ALL=C sed -E 's/—|–/ /g; s/[[:punct:][:space:]]+/ /g' | LC_ALL=C tr '\n' ' ' \
    | LC_ALL=C sed -E 's/^ +//; s/ +$//; s/ +/ /g'
}

# False for a missing value, one with no words, TBD or TODO with or without a
# note, an HTML comment, and a value that opens with a bracketed template
# placeholder such as [command].
orch_is_filled_in() {
  local LC_ALL=C value lower after
  value=$(orch_trim "$1")
  [[ -n "$(orch_words "$value")" ]] || return 1
  [[ "$value" == "<!--"*"-->" ]] && return 1
  while [[ "$value" == [\`*_\ $'\t']* ]]; do value="${value#?}"; done
  lower="${value,,}"
  [[ "$lower" =~ ^tbd([^a-z0-9]|$) ]] && return 1
  # "Todo items sync" is a sentence; "todo: decide" and "TODO decide" are not.
  if [[ "$lower" =~ ^todo([^a-z0-9]|$) ]]; then
    after=$(orch_trim "${lower#todo}")
    [[ "$value" == TODO* || ! "$after" =~ ^[a-z0-9] ]] && return 1
  fi
  # [ -f x ] is a shell test and [text](url) a link, not placeholders.
  if [[ "$value" =~ ^\[[A-Za-z0-9] && "$value" == *"]"* ]]; then
    after="${value#*]}"
    [[ "$after" == "("* || "$after" == "["* ]] || return 1
  fi
  return 0
}

# Compare what a Markdown renderer shows with what the simple line-based readers
# here take as plan text. The readers know only code blocks that start at the
# beginning of a line, toggle on every fence, look for the module table
# everywhere, and do not know HTML comments.
#
# Prints the line numbers of work item headings inside comments, such as the
# format example in the module templates: those are not real items. Returns 1 when
# the two could disagree about a real item or the module table: an unclosed block
# or comment; a block holding another fence or a module table; an indented block
# holding a heading or field; or a comment that holds a fence, a module table, or
# text that changes the item around it.
orch_check_structure() {
  LC_ALL=C awk '
    # True when text starts an HTML comment that does not end in it. Text in
    # inline code does not count.
    function opens_comment(text,   n, i, parts, kept, at) {
      n = split(text, parts, "`")
      kept = ""
      for (i = 1; i <= n; i++) if (i % 2 == 1 || i == n) kept = kept parts[i]
      if (!index(kept, "<!--")) return 0
      while ((at = index(kept, "<!--"))) kept = substr(kept, at + 4)
      return !index(kept, "-->")
    }
    {
      sub(/\r$/, "")
      text = $0
      sub(/^[ \t]+/, "", text)
      indented = (text != $0)
      size = 0
      mark = substr(text, 1, 1)
      if (mark == "`" || mark == "~") while (substr(text, size + 1, 1) == mark) size++
      rest = substr(text, size + 1)
      fence = (size >= 3)
      table = /^\| *ID *\|/
      field = /^- \*\*/
      read_as_plan = table || field || (!indented && (fence || /^#/))
      item = /^### [A-Za-z]+-[0-9]+:/
      section = /^## /
    }
    inside == "" {
      if (fence) {
        if (mark == "~" || !index(rest, "`")) {
          inside = "fence"; opener = mark; opened = size; opened_indented = indented
          next
        }
        if (!indented) { bad = 1; exit }
      }
      if (item || section) { in_item = item; cut = 0 }
      else if (field && in_item && cut) { bad = 1; exit }
      if (opens_comment($0)) inside = "comment"
      next
    }
    inside == "fence" {
      if (fence && mark == opener && size >= opened && rest ~ /^[[:space:]]*$/) {
        if (indented != opened_indented) { bad = 1; exit }
        inside = ""
      } else if ((fence && !indented) || table || (opened_indented && read_as_plan)) {
        bad = 1; exit
      }
      next
    }
    {
      if (table || (fence && !indented)) { bad = 1; exit }
      if (in_item && !cut) {
        if (field || (/^### / && !item)) { bad = 1; exit }
        cut = (item || section)
      }
      if (item) commented = commented NR "\n"
      at = index($0, "-->")
      if (at && !opens_comment(substr($0, at + 3))) inside = ""
    }
    END {
      if (bad || inside != "") exit 1
      printf "%s", commented
    }
  ' "$1"
}

# The first value of a field, as Rust reads it. orch_field_value joins repeats.
orch_first_value() {
  local head
  head=$(awk -v prefix="- **$2:**" 'index($0, prefix) == 1 && seen++ { exit } { print }' <<<"$1")
  orch_field_value "$head" "$2"
}

# Everything from an item heading to the next item or section, without code
# blocks. Other readers stop at any ### heading, which could cut off a field that
# holds the item.
orch_whole_item() {
  awk -v start="$2" '
    { sub(/\r$/, "") }
    NR <= start { next }
    /^(```|~~~)/ { fence = !fence; next }
    fence { next }
    /^## / || /^### [A-Za-z]+-[0-9]+:/ { exit }
    { print }
  ' "$1"
}

# For each item in a file whose Status lines do not give one answer (more than
# one, or any that is indented, inside a code block, or below a ### subheading,
# where other readers stop), print its line number and the status to assume: Draft if any of them says so, otherwise unclear.
orch_unclear_statuses() {
  awk '
    function flush() {
      if (start && (all != plain || plain > 1)) print start "\t" (draft ? "Draft" : "unclear")
      start = all = plain = draft = 0
    }
    /^(```|~~~)/ { fence = !fence; next }
    !fence && /^### [A-Za-z]+-[0-9]+:/ { flush(); start = NR; below = 0; next }
    !fence && /^## / { flush(); next }
    !fence && /^### / { below = 1; next }
    start {
      line = $0
      sub(/^[ \t]+/, "", line)
      if (index(line, "- **Status:**") != 1) next
      all++
      if (!fence && !below && line == $0) plain++
      line = substr(line, 14)
      sub(/^[^A-Za-z]+/, "", line)
      if (line ~ /^(Draft|Proposed)/) draft = 1
    }
    END { flush() }
  ' "$1"
}

# Fail with a message in ORCH_PROMOTE_ERROR when any plan file in the federation at
# $1 cannot be read. Judging a plan with a part missing could promote too much.
orch_check_readable() {
  local root file
  while IFS= read -r root; do
    while IFS= read -r file; do
      if [[ ! -r "$file" ]]; then
        ORCH_PROMOTE_ERROR="Cannot read $file"
        return 1
      fi
    done < <(
      find_aps_files "$root"
      if [[ "${root%/}" == "plans" && -d "designs" ]]; then find_aps_files "designs"; fi
    )
  done < <(orch_plan_roots "$1" 2>/dev/null)
}

# Lint the given files against the plan tree at $1, leaving findings in
# FILE_RESULTS and the tree's known IDs in APS_TREE_IDS. Collects the same files
# as cmd_lint so both report the same findings.
orch_promote_lint() {
  local tree="$1" file
  shift
  local files=()
  while IFS= read -r file; do
    files+=("$file")
  done < <(find_aps_files "$tree")
  if [[ "${tree%/}" == "plans" && -d "designs" ]]; then
    while IFS= read -r file; do
      files+=("$file")
    done < <(find_aps_files "designs")
  fi
  expand_child_plans
  build_id_index "${files[@]}"
  build_child_registry
  FILE_RESULTS=()
  for file in "$@"; do
    lint_file "$file" || true
  done
}

# Print, one per line, the reasons item $1 can never pass in this pass.
# $2 is "true" when its ID is defined more than once in the tree.
orch_promote_fixed_reasons() {
  local i="$1" duplicate="$2" content="$3" status="$4"
  local file="${ORCH_ITEM_FILES[$i]}" line="${ORCH_ITEM_LINES[$i]}"
  local module="${ORCH_ITEM_MODULES[$i]}" module_status field result rest at last code gates

  gates=$(orch_whole_item "$file" "$line")

  if [[ -n "${ORCH_UNCLEAR_STATUS["$file:$line"]:-}" ]]; then
    echo "has a second Status line, or one in a code block or under a subheading"
  elif [[ "$status" != "Draft" && "$status" != "Proposed" ]]; then
    echo "Status carries a note"
  fi
  if [[ "${ORCH_PLAIN_FILES["$file"]}" != yes ]]; then
    echo "module file has an unclosed or ambiguous code block or comment"
  fi
  # Read from the item's own file and matched exactly: another module may share
  # the ID, and a note can take the approval back.
  module_status=$(orch_trim "$(get_status "$file")")
  module_status="${module_status:-Draft}"
  case "$module_status" in
    Ready|"In Progress") ;;
    *) echo "module $module is $module_status" ;;
  esac
  for field in "Intent" "Expected Outcome" "Validation"; do
    orch_is_filled_in "$(orch_first_value "$content" "$field")" \
      || echo "$field is not filled in"
  done
  last=$((line + $(orch_item_content "$file" "$line" | wc -l)))
  for result in "${FILE_RESULTS[@]}"; do
    # path|type|code|message|line; the message may itself contain a pipe.
    [[ "$result" == "$file|"* ]] || continue
    rest="${result#"$file|"}"
    rest="${rest#*|}"
    code="${rest%%|*}"
    rest="${rest#*|}"
    at="${rest##*|}"
    # E005 repeats the filled-in check above, and W025 the dependency check.
    [[ "$code" != "E005" && "$code" != "W025" && "$at" =~ ^[0-9]+$ ]] || continue
    if (( at >= line && at <= last )); then
      echo "lint $code: ${rest%|*}"
    fi
  done
  if orch_gate_is_set "$gates" "open questions"; then echo "has Open questions"; fi
  if orch_gate_is_set "$gates" "approval gate"; then echo "has an Approval Gate"; fi
  if [[ -n "$(orch_gate_state "$gates" "promoted")" ]]; then
    echo "was promoted automatically before"
  fi
  if (( $(grep -c '^- \*\*Dependencies:\*\*' <<<"$gates") > 1 )) \
    || [[ $(grep -c '^- \*\*Dependencies:\*\*' <<<"$gates") != $(grep -c '^- \*\*Dependencies:\*\*' <<<"$content") ]]; then
    echo "has a second Dependencies line, or one under a subheading"
  fi
  if [[ "$duplicate" == true ]]; then echo "ID is defined more than once"; fi
}

# Print the index of the one item with ID $2 in child tree $1, or in any tree when
# $1 is *. Returns 1 when there is none and 2 when there are several.
orch_find_unique() {
  local child="$1" id="$2" i found=""
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    [[ "${ORCH_ITEM_IDS[$i]}" == "$id" ]] || continue
    [[ "$child" == "*" || "${ORCH_ITEM_CHILDREN[$i],,}" == "${child,,}" ]] || continue
    [[ -z "$found" ]] || return 2
    found="$i"
  done
  [[ -n "$found" ]] || return 1
  printf '%s' "$found"
}

# Print, one per line, the reasons the dependencies of item $1 keep it in Draft.
# A dependency only has to be Ready or later: aps next withholds the item until
# it is done.
orch_promote_dependency_reasons() {
  local i="$1" deps="$2"
  local child="${ORCH_ITEM_CHILDREN[$i]}" words token status idx rc

  words=$(orch_words "$deps")
  [[ -z "$words" || "${words,,}" == "none" ]] && return 0

  words=$(orch_words "$(printf '%s\n' "$deps" \
    | LC_ALL=C sed -E 's/([A-Za-z0-9][A-Za-z0-9-]*:)?[A-Z]+-[0-9]+|[A-Z]{2,}/ /g')")
  words=" ${words// /  } "
  words="${words// and /}"
  if [[ -n "${words// /}" ]]; then
    # shellcheck disable=SC2086 # word splitting collapses the whitespace
    words=$(set -f; set -- $deps; printf '%s' "$*")
    echo "Dependencies cannot be checked: $words"
  fi

  while IFS= read -r token; do
    [[ -n "$token" ]] || continue
    if [[ "$token" != *:* && ! "$token" =~ ^[A-Z]+-[0-9]+$ ]]; then
      status=$(orch_module_claim "$token" "$child")
      case "$status" in
        Ready|"In Progress"|Complete) ;;
        Unknown) echo "depends on module $token (not found)" ;;
        *) echo "depends on module $token ($status)" ;;
      esac
      continue
    fi
    if [[ "$token" == D-* ]]; then
      [[ " ${APS_TREE_IDS:-} " == *" $token "* ]] || echo "depends on $token (not found)"
      continue
    fi
    # Prefer the item's own tree; another tree counts only when the ID is not
    # defined there. An ID defined twice has no single status.
    rc=0
    if [[ "$token" == *:* ]]; then
      idx=$(orch_find_unique "${token%%:*}" "${token#*:}") || rc=$?
    else
      idx=$(orch_find_unique "$child" "$token") || rc=$?
      if [[ $rc -eq 1 ]]; then
        rc=0
        idx=$(orch_find_unique "*" "$token") || rc=$?
      fi
    fi
    case $rc in
      1) echo "depends on $token (not found)"; continue ;;
      2) echo "depends on $token (defined more than once)"; continue ;;
    esac
    status="${ORCH_ITEM_STATUSES[$idx]}"
    case "$status" in
      Ready|"In Progress"|Merged|Complete) ;;
      *) echo "depends on $token ($status)" ;;
    esac
  done < <(LC_ALL=C orch_dep_refs "$deps")
}

# Results of the last orch_promote_plan: item indexes in plan order, the reasons
# for each skipped index, and how many items the module filter matched.
declare -a ORCH_PROMOTED=()
declare -a ORCH_SKIPPED=()
declare -A ORCH_SKIP_REASONS=()
ORCH_PROMOTE_MATCHED=0

# Decide what one pass over the plan tree $1 would promote, without writing.
# Expects the graph to be loaded; only items under $1/modules are considered.
orch_promote_plan() {
  local tree="$1" module_filter="$2"
  local i file content status changed reasons
  local -A id_counts=() contents=() statuses=() fixed=() wanted=()
  local drafts=()

  ORCH_PROMOTED=()
  ORCH_SKIPPED=()
  ORCH_SKIP_REASONS=()
  ORCH_PROMOTE_MATCHED=0

  # Other commands read the first Status in an item, whatever surrounds it
  # (ISS-027). Here only a single plain Status line counts, so that an example or
  # a stale line never satisfies a dependency.
  local line examples
  local -A commented=()
  ORCH_UNCLEAR_STATUS=()
  ORCH_PLAIN_FILES=()
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    file="${ORCH_ITEM_FILES[$i]}"
    if [[ -z "${ORCH_PLAIN_FILES["$file"]:-}" ]]; then
      ORCH_PLAIN_FILES["$file"]=no
      if examples=$(orch_check_structure "$file"); then
        ORCH_PLAIN_FILES["$file"]=yes
        while IFS= read -r line; do
          [[ -z "$line" ]] || commented["$file:$line"]=1
        done <<<"$examples"
      fi
      while IFS=$'\t' read -r line status; do
        ORCH_UNCLEAR_STATUS["$file:$line"]="$status"
      done < <(orch_unclear_statuses "$file")
    fi
    status="${ORCH_UNCLEAR_STATUS["$file:${ORCH_ITEM_LINES[$i]}"]:-}"
    if [[ -n "${commented["$file:${ORCH_ITEM_LINES[$i]}"]:-}" ]]; then
      # An example inside a comment: never promoted, never satisfied.
      ORCH_ITEM_STATUSES[$i]="unclear"
    elif [[ -n "$status" ]]; then
      ORCH_ITEM_STATUSES[$i]="$status"
    elif [[ "${ORCH_ITEM_STATUSES[$i]}" != "Draft" && "${ORCH_PLAIN_FILES["$file"]}" == no ]]; then
      ORCH_ITEM_STATUSES[$i]="unclear"
    fi
  done

  # Plan order is file order by byte value, as in Rust, whatever the locale.
  local order=()
  while IFS=$'\t' read -r _ i; do
    order+=("$i")
  done < <(
    for i in "${!ORCH_ITEM_IDS[@]}"; do
      printf '%s\t%s\n' "${ORCH_ITEM_FILES[$i]}" "$i"
    done | LC_ALL=C sort -t $'\t' -k1,1 -k2,2n
  )

  for i in "${order[@]}"; do
    [[ "${ORCH_ITEM_FILES[$i]}" == "$tree/modules/"* ]] || continue
    id_counts["${ORCH_ITEM_IDS[$i]}"]=$(( ${id_counts["${ORCH_ITEM_IDS[$i]}"]:-0} + 1 ))
    orch_item_matches_module "$i" "$module_filter" || continue
    ORCH_PROMOTE_MATCHED=$((ORCH_PROMOTE_MATCHED + 1))
    [[ "${ORCH_ITEM_STATUSES[$i]}" == "Draft" ]] || continue
    content=$(orch_plain_content "${ORCH_ITEM_FILES[$i]}" "${ORCH_ITEM_LINES[$i]}")
    status=$(orch_trim "$(orch_first_value "$content" "Status")")
    drafts+=("$i")
    contents[$i]="$content"
    statuses[$i]="$status"
    wanted["${ORCH_ITEM_FILES[$i]}"]=1
  done
  [[ ${#drafts[@]} -gt 0 ]] || return 0

  orch_promote_lint "$tree" "${!wanted[@]}"
  local duplicate
  for i in "${drafts[@]}"; do
    duplicate=false
    [[ "${id_counts["${ORCH_ITEM_IDS[$i]}"]}" -gt 1 ]] && duplicate=true
    fixed[$i]=$(orch_promote_fixed_reasons "$i" "$duplicate" "${contents[$i]}" "${statuses[$i]}")
  done

  # A promotion can satisfy another item's dependency, so repeat until nothing
  # changes. Dependency cycles never become eligible.
  local -A promoted=()
  changed=true
  while [[ "$changed" == true ]]; do
    changed=false
    for i in "${drafts[@]}"; do
      [[ -z "${promoted[$i]:-}" && -z "${fixed[$i]}" ]] || continue
      reasons=$(orch_promote_dependency_reasons "$i" "$(orch_first_value "${contents[$i]}" "Dependencies")")
      [[ -z "$reasons" ]] || continue
      ORCH_ITEM_STATUSES[$i]="Ready"
      promoted[$i]=1
      changed=true
    done
  done

  for i in "${drafts[@]}"; do
    if [[ -n "${promoted[$i]:-}" ]]; then
      ORCH_PROMOTED+=("$i")
      continue
    fi
    ORCH_SKIPPED+=("$i")
    reasons=$(orch_promote_dependency_reasons "$i" "$(orch_first_value "${contents[$i]}" "Dependencies")")
    ORCH_SKIP_REASONS[$i]=$(printf '%s\n%s\n' "${fixed[$i]}" "$reasons" | sed '/^$/d')
  done
}

# Write each planned promotion. Leaves the written indexes in ORCH_PROMOTED and
# returns 1 with a message in ORCH_PROMOTE_ERROR at the first failure.
ORCH_PROMOTE_ERROR=""
orch_promote_apply() {
  local i today written=()
  today=$(orch_today)
  ORCH_PROMOTE_ERROR=""
  for i in "${ORCH_PROMOTED[@]}"; do
    if ! orch_rewrite_work_item "${ORCH_ITEM_FILES[$i]}" "${ORCH_ITEM_IDS[$i]}" "promote" "$today" 2>/dev/null; then
      ORCH_PROMOTE_ERROR="Cannot promote ${ORCH_ITEM_IDS[$i]}: ${ORCH_ITEM_FILES[$i]}"
      break
    fi
    written+=("$i")
  done
  ORCH_PROMOTED=("${written[@]}")
  [[ -z "$ORCH_PROMOTE_ERROR" ]]
}

orch_promote_item_line() {
  local line="  ${ORCH_ITEM_IDS[$1]}: ${ORCH_ITEM_TITLES[$1]}"
  printf '%s\n' "${line%$'\r'}"
}

orch_promote_print() {
  local verb="$1" i n=${#ORCH_PROMOTED[@]} plural="s"
  [[ $n -eq 1 ]] && plural=""
  echo "$verb $n item$plural to Ready:"
  for i in "${ORCH_PROMOTED[@]}"; do
    orch_promote_item_line "$i"
  done
}

cmd_promote() {
  local plan_root="" strict=false module_filter="" apply=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --plans)
        plan_root="${2:-}"
        [[ -n "$plan_root" ]] || { error "--plans requires a directory"; return 1; }
        shift 2
        ;;
      --apply)
        apply=true
        shift
        ;;
      --strict)
        strict=true
        shift
        ;;
      --help|-h)
        cat <<EOF
Usage: aps promote [module] [options]

Move eligible Draft work items to Ready. Previews unless --apply is given, and
lists every condition each skipped Draft item fails.

Arguments:
  module         Optional module ID or module file name, e.g. AUTH or auth

Options:
  --apply        Write the changes (default: preview)
  --plans DIR    Plan root directory (default: plans)
  --help         Show this help

An item is eligible when its module is Ready or In Progress, its required
fields are filled in, lint is clean, its dependencies are Ready or later, and
it has no Open questions or Approval Gate. Child plans are not included; point
--plans at one to promote its items.
EOF
        return 0
        ;;
      -*)
        error "Unknown option: $1"
        return 1
        ;;
      *)
        [[ -z "$module_filter" ]] || { error "Unexpected argument: $1"; return 1; }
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
  while [[ "$plan_root" == ?*/ ]]; do plan_root="${plan_root%/}"; done

  if ! orch_check_readable "$plan_root"; then
    error "$ORCH_PROMOTE_ERROR"
    return 1
  fi
  orch_reset_state
  orch_load_work_items "$plan_root" "true" || {
    error "No modules directory found: $plan_root/modules"
    return 1
  }
  orch_promote_plan "$plan_root" "$module_filter"
  if [[ $ORCH_PROMOTE_MATCHED -eq 0 && -n "$module_filter" ]]; then
    warn "No work items found for module: $module_filter"
    return 1
  fi

  local failed=false verb="Would promote"
  if [[ "$apply" == true ]]; then
    verb="Promoted"
    orch_promote_apply || failed=true
  fi
  if [[ ${#ORCH_PROMOTED[@]} -gt 0 ]]; then
    orch_promote_print "$verb"
  elif [[ "$failed" == false ]]; then
    echo "Nothing to promote"
  fi
  if [[ "$failed" == true ]]; then
    error "$ORCH_PROMOTE_ERROR"
    return 1
  fi

  local i reason n=${#ORCH_SKIPPED[@]} plural="s"
  if [[ $n -gt 0 ]]; then
    [[ $n -eq 1 ]] && plural=""
    echo ""
    echo "Skipped $n Draft item$plural:"
    for i in "${ORCH_SKIPPED[@]}"; do
      orch_promote_item_line "$i"
      while IFS= read -r reason; do
        printf '    - %s\n' "$reason"
      done <<< "${ORCH_SKIP_REASONS[$i]}"
    done
  fi
  if [[ "$apply" == false && ${#ORCH_PROMOTED[@]} -gt 0 ]]; then
    echo ""
    echo "Preview only. Run again with --apply to write."
  fi
  return 0
}

# Print true, false, or invalid:<value> for proactive_promote in the config that
# governs the plan tree $1. The setting covers only the tree the same file names
# in plans_dir, so a child plan or an unrelated --plans tree is off unless a
# config of its own enables it.
orch_proactive_promote() {
  local tree cfgdir config plans_dir governed value
  tree=$(cd "$1" 2>/dev/null && pwd -P) || { echo false; return 0; }
  cfgdir=$(aps_find_config "$(dirname "$tree")") || { echo false; return 0; }
  config="$cfgdir/.aps/config.yml"
  plans_dir=$(aps_config_get "$config" plans_dir)
  plans_dir="${plans_dir:-plans}"
  [[ "$plans_dir" == /* ]] || plans_dir="$cfgdir/$plans_dir"
  governed=$(cd "$plans_dir" 2>/dev/null && pwd -P) || governed=""
  [[ "$governed" == "$tree" ]] || { echo false; return 0; }

  value=$(sed -n '/^proactive_promote:/{s/^proactive_promote://p;q;}' "$config" | tr -d '\r')
  value=$(orch_trim "$value")
  case "$value" in
    \"*) value="${value#\"}"; value="${value%%\"*}" ;;
    \'*) value="${value#\'}"; value="${value%%\'*}" ;;
    # A YAML comment starts at a # that follows whitespace.
    *) value=$(printf '%s' "$value" | sed -E 's/(^|[[:space:]]+)#.*$//') ;;
  esac
  value=$(orch_trim "$value")
  case "${value,,}" in
    true) echo true ;;
    ""|false) echo false ;;
    *) echo "invalid:$value" ;;
  esac
}

# The automatic pass after a successful aps complete. Never fails the
# completion: problems are reported as one warning.
orch_promote_after_complete() {
  local plan_root="$1" completed_file="$2" root tree="" setting

  while IFS= read -r root; do
    if [[ "$completed_file" == "$root/modules/"* ]]; then
      tree="$root"
      break
    fi
  done < <(orch_plan_roots "$plan_root")
  [[ -n "$tree" ]] || return 0

  setting=$(orch_proactive_promote "$tree")
  case "$setting" in
    true) ;;
    invalid:*)
      warn "proactive_promote must be true or false (got '${setting#invalid:}'); treating it as false"
      return 0
      ;;
    *) return 0 ;;
  esac

  if ! orch_check_readable "$plan_root"; then
    warn "$ORCH_PROMOTE_ERROR"
    return 0
  fi

  # Reload: the completion just changed a status.
  orch_reset_state
  orch_load_work_items "$plan_root" "true" || return 0
  orch_promote_plan "$tree" ""
  local failed=false
  orch_promote_apply || failed=true
  if [[ ${#ORCH_PROMOTED[@]} -gt 0 ]]; then
    orch_promote_print "Promoted"
  fi
  if [[ "$failed" == true ]]; then
    warn "$ORCH_PROMOTE_ERROR"
  fi
  return 0
}

cmd_graph() {
  local plan_root="" strict=false
  local module_filter=""
  local child_scope=""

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
      --help|-h)
        cat <<EOF
Usage: aps graph [module] [options]

Show work items and dependency arrows. From a federated root the graph spans
the whole nested tree and renders cross-tree (<name>:<ID>) dependency edges;
--child scopes it to one child plan.

Arguments:
  module    Optional module ID or module file name, e.g. AUTH or auth

Options:
  --plans DIR    Plan root directory (default: plans)
  --child NAME   Scope to one child plan (path-derived name, e.g. core)
  --help         Show this help
EOF
        return 0
        ;;
      -*)
        error "Unknown option: $1"
        return 1
        ;;
      *)
        [[ -z "$module_filter" ]] || { error "Unexpected argument: $1"; return 1; }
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

  orch_reset_state
  orch_load_work_items "$plan_root" "true" || {
    error "No modules directory found: $plan_root/modules"
    return 1
  }

  local i dep dep_idx rc shown="false" deps_display
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    orch_item_matches_child "$i" "$child_scope" || continue
    orch_item_matches_module "$i" "$module_filter" || continue
    shown="true"
    echo "${ORCH_ITEM_IDS[$i]} [${ORCH_ITEM_STATUSES[$i]}] ${ORCH_ITEM_TITLES[$i]}"

    deps_display=""
    while IFS= read -r dep; do
      [[ -n "$dep" ]] || continue
      if [[ "$dep" == *:* ]]; then
        # Cross-tree ref: keep the <name>: prefix and resolve within that child.
        rc=0
        dep_idx=$(orch_resolve_ref "$dep") || rc=$?
        if [[ $rc -eq 0 ]]; then
          deps_display+=" ${dep}[${ORCH_ITEM_STATUSES[$dep_idx]}]"
        else
          deps_display+=" ${dep}[Unknown]"
        fi
        continue
      fi
      dep_idx=$(orch_item_index "$dep" || true)
      if [[ -n "$dep_idx" ]]; then
        deps_display+=" ${ORCH_ITEM_IDS[$dep_idx]}[${ORCH_ITEM_STATUSES[$dep_idx]}]"
      else
        deps_display+=" ${dep}[$(orch_module_status "$dep" "${ORCH_ITEM_CHILDREN[$i]}")]"
      fi
    done < <(orch_dep_refs "${ORCH_ITEM_DEPS[$i]}")

    if [[ -n "$deps_display" ]]; then
      echo "  <-${deps_display}"
    else
      echo "  <- none"
    fi
  done

  if [[ "$shown" != "true" ]]; then
    local scope_note=""
    [[ -n "$child_scope" ]] && scope_note=" in child: $child_scope"
    if [[ -n "$module_filter" ]]; then
      warn "No work items found for module: $module_filter$scope_note"
    else
      warn "No work items found$scope_note"
    fi
    return 1
  fi
}

# First actionable item's ID within a child scope, or "—" when none — the same
# selection cmd_next makes, reused for the roll-up "Next ready item" column.
orch_child_next_ready() {
  local child="$1"
  local i
  for i in "${!ORCH_ITEM_IDS[@]}"; do
    orch_item_matches_child "$i" "$child" || continue
    case "$(orch_module_status "${ORCH_ITEM_MODULES[$i]}" "${ORCH_ITEM_CHILDREN[$i]}")" in
      Ready|"In Progress") ;;
      *) continue ;;
    esac
    [[ "${ORCH_ITEM_STATUSES[$i]}" == "Ready" ]] || continue
    orch_deps_complete "${ORCH_ITEM_DEPS[$i]}" "${ORCH_ITEM_CHILDREN[$i]}" || continue
    printf '%s' "${ORCH_ITEM_IDS[$i]}"
    return 0
  done
  printf '%s' "—"
}

cmd_rollup() {
  local plan_root="" strict=false
  local by_package=false

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --plans)
        plan_root="${2:-}"
        [[ -n "$plan_root" ]] || { error "--plans requires a directory"; return 1; }
        shift 2
        ;;
      --strict)
        strict=true
        shift
        ;;
      --help|-h)
        cat <<EOF
Usage: aps rollup [options]

Print a Markdown roll-up table for a federated (nested-plans) parent: one row
per child plan with modules complete/total, the next ready item, and an overall
status. The root index stays hand-authored — copy this table into the parent's
## Roll-up section at session end to keep it current.

Options:
  --plans DIR   Plan root directory (default: plans)
  --by-package  Print modules grouped by Packages: tag instead (tagged
                monorepo tier; untagged modules appear under (untagged))
  --help        Show this help
EOF
        return 0
        ;;
      --by-package)
        by_package=true
        shift
        ;;
      -*)
        error "Unknown option: $1"
        return 1
        ;;
      *)
        error "Unexpected argument: $1"
        return 1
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

  orch_reset_state
  orch_load_work_items "$plan_root" "true" || {
    error "No modules directory found: $plan_root/modules"
    return 1
  }

  # PKG-003: grouped module view for the tagged tier — the generated form of
  # docs/monorepo.md's "Modules by Package" section. Headings sort lexically;
  # (untagged) comes last. Works on plain single roots and federations alike.
  if [[ "$by_package" == true ]]; then
    local -A pgroups=()
    local proot pfile pid pst ppkgs pentry pname prow pchild
    while IFS= read -r proot; do
      [[ -d "$proot/modules" ]] || continue
      pchild=$(orch_child_name "$proot")
      while IFS= read -r pfile; do
        pid=$(get_module_id "$pfile")
        [[ -n "$pid" ]] || pid=$(basename "$pfile" .aps.md | tr '[:lower:]' '[:upper:]')
        [[ -n "$pchild" ]] && pid="$pchild:$pid"
        pst=$(orch_normalize_status "$(get_status "$pfile")" "Draft")
        prow="| $pid | $pst |"$'\n'
        ppkgs=$(get_module_packages "$pfile")
        if [[ -z "$ppkgs" ]]; then
          pgroups["(untagged)"]+="$prow"
          continue
        fi
        local pentries
        IFS=',' read -ra pentries <<< "$ppkgs"
        for pentry in "${pentries[@]}"; do
          pname=$(orch_pkg_normalize "$pentry")
          [[ -n "$pname" ]] || continue
          pgroups["$pname"]+="$prow"
        done
      done < <(find "$proot/modules" -type f -name "*.aps.md" ! -name ".*" 2>/dev/null | sort)
    done < <(orch_plan_roots "$plan_root")

    local pfirst=true
    while IFS= read -r pname; do
      [[ -n "$pname" && "$pname" != "(untagged)" ]] || continue
      [[ "$pfirst" == true ]] || echo ""
      pfirst=false
      echo "### $pname"
      echo ""
      echo "| Module | Status |"
      echo "| ------ | ------ |"
      printf '%s' "${pgroups[$pname]}"
    done < <(printf '%s\n' "${!pgroups[@]}" | sort)
    if [[ -n "${pgroups[(untagged)]:-}" ]]; then
      [[ "$pfirst" == true ]] || echo ""
      echo "### (untagged)"
      echo ""
      echo "| Module | Status |"
      echo "| ------ | ------ |"
      printf '%s' "${pgroups[(untagged)]}"
    fi
    return 0
  fi

  echo "| Child | Modules (complete/total) | Next ready item | Status |"
  echo "| ----- | ------------------------ | --------------- | ------ |"

  local root child first="true" shown="false"
  while IFS= read -r root; do
    # The first root is the federation parent itself; roll-up covers children.
    if [[ "$first" == "true" ]]; then
      first="false"
      continue
    fi
    local module_dir="$root/modules"
    [[ -d "$module_dir" ]] || continue
    shown="true"
    child=$(orch_child_name "$root")

    local total=0 complete=0 inprogress=0 mf st
    while IFS= read -r mf; do
      [[ -n "$mf" ]] || continue
      st=$(orch_normalize_status "$(get_status "$mf")" "Draft")
      total=$((total + 1))
      [[ "$st" == "Complete" ]] && complete=$((complete + 1))
      [[ "$st" == "In Progress" ]] && inprogress=$((inprogress + 1))
    done < <(find "$module_dir" -type f -name "*.aps.md" ! -name ".*" 2>/dev/null | sort)

    local next_ready overall
    next_ready=$(orch_child_next_ready "$child")
    if [[ "$total" -gt 0 && "$complete" -eq "$total" ]]; then
      overall="Complete"
    elif [[ "$inprogress" -gt 0 ]]; then
      overall="In Progress"
    else
      overall="Ready"
    fi

    printf '| %s | %s/%s | %s | %s |\n' "$child" "$complete" "$total" "$next_ready" "$overall"
  done < <(orch_plan_roots "$plan_root")

  if [[ "$shown" != "true" ]]; then
    warn "No child plans found under $plan_root (rollup is for federated parents)"
    return 1
  fi
}
