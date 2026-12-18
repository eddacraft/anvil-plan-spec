#!/usr/bin/env bash
#
# Validation rules for index template
#

# E004: Missing ## Modules section
check_e004_modules() {
  local file="$1"
  if ! has_section "$file" "## Modules"; then
    add_result "$file" "error" "E004" "Missing ## Modules section"
    return 1
  fi
  return 0
}

# W019: Link in ## Modules points to a non-existent file, or leaves the plan
# root (ISS-002 — decided lexically, so the out-of-tree path is never probed)
#
# Warning (not error) because the scaffold seed index intentionally links a
# placeholder module that the user creates later. `aps audit` reports the
# same condition as finding A004 with a non-zero exit for hard gating.
check_w019_module_links() {
  local file="$1"
  local dir
  dir=$(dirname "$file")

  while IFS=: read -r line_num target; do
    [[ -z "$target" ]] && continue
    # Skip pure anchors and any URI scheme (http, mailto, file, vscode, ...)
    [[ "$target" == \#* ]] && continue
    [[ "$target" =~ ^[A-Za-z][A-Za-z0-9+.-]*: ]] && continue
    # Strip anchor fragment
    target="${target%%#*}"
    [[ -z "$target" ]] && continue
    if aps_link_escapes_root "$target"; then
      add_result "$file" "warning" "W019" "Module link target outside plan root: $target" "$line_num"
    elif [[ ! -e "$dir/$target" ]]; then
      add_result "$file" "warning" "W019" "Module link target not found: $target" "$line_num"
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
  ' "$file")

  return 0
}

# W006: a module listed under a `### Conductor / Crosscutting` index subsection
# whose file exists but is not marked `Type: Conductor`. Keeps the index's
# conductor grouping honest — the inverse of COND-003's module check. Missing
# link targets are W019's job, so they are skipped here. Mirrors the Rust
# check_w006_conductor_index.
check_w006_conductor_index() {
  local file="$1"
  local dir
  dir=$(dirname "$file")

  local line_num target path t
  while IFS=: read -r line_num target; do
    [[ -z "$target" ]] && continue
    target="${target%%#*}"                 # strip anchor fragment
    [[ "$target" == *.aps.md ]] || continue
    aps_link_escapes_root "$target" && continue   # outside root → W019 covers it
    path="$dir/$target"
    [[ -f "$path" ]] || continue           # missing file → W019 covers it
    t=$(get_module_type "$path")
    if [[ "${t,,}" != "conductor" ]]; then
      add_result "$file" "warning" "W006" \
        "Module '$target' is listed under Conductor / Crosscutting but its file is not marked \`Type: Conductor\`" "$line_num"
    fi
  done < <(awk '
    /^### / {
      h = tolower($0)
      in_c = (index(h, "conductor") > 0 || index(h, "crosscutting") > 0) ? 1 : 0
      next
    }
    /^## / { in_c = 0 }
    in_c {
      line = $0
      while (match(line, /\]\([^)]+\)/)) {
        target = substr(line, RSTART + 2, RLENGTH - 3)
        sub(/[ \t]+["'\''].*$/, "", target)   # strip markdown link titles
        print NR ":" target
        line = substr(line, RSTART + RLENGTH)
      }
    }
  ' "$file")

  return 0
}

# W004: Empty section check (for index-specific sections)
check_w004_empty_sections_index() {
  local file="$1"
  local sections=("## Overview" "## Problem & Success Criteria" "## Modules")

  for section in "${sections[@]}"; do
    if has_section "$file" "$section" && ! section_has_content "$file" "$section"; then
      local line
      line=$(get_line_number "$file" "^${section}$")
      add_result "$file" "warning" "W004" "Empty section: $section" "$line"
    fi
  done
}

# Run all index rules
lint_index() {
  local file="$1"
  local has_errors=false

  check_e004_modules "$file" || has_errors=true
  check_w019_module_links "$file"
  check_w006_conductor_index "$file"
  check_w004_empty_sections_index "$file"

  $has_errors && return 1
  return 0
}
