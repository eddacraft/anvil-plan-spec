#!/usr/bin/env bash
# shellcheck disable=SC2016 # awk programs and literal backticks live in single quotes
#
# APS release records: aps release new | status | notes | close (REL-005)
#
# Bash port of cli/src/release.rs. The Rust module is the contract: every
# subcommand prints the same stdout/stderr bytes and exits with the same code
# (D-039), asserted by test/release-parity.sh over test/fixtures/release-*/.
#
# Release records are prose Markdown (plans/releases/v<version>.md). awk reads
# the record (header table, ## What Ships links / module names / work-item
# mentions, ship-evidence prose); the plan tree is loaded with *raw* status
# text, because orch_normalize_status folds the release lifecycle states
# (Merged / Released / Shipped) into Unknown, which is exactly the information
# the closeout needs. Status rewrites reuse orch_rewrite_status, and plan-root
# traversal reuses orch_plan_roots, as release.rs reuses orchestrate/next.
#
# Everything runs under LC_ALL=C so string operations and sorting are bytewise,
# matching Rust's byte-ordered String comparisons; the awk helpers count UTF-8
# characters explicitly where Rust does (table cell widths).

REL_NO_SCOPE_HINT='add a markdown link to ../modules/<name>.aps.md (or an `**APS modules:** <name>` line) under ## What Ships'

# Plan-tree lookups (rel_load_tree) and close-plan bookkeeping (rel_plan_close).
declare -A REL_M_BY_FILE=() REL_FILE_ITEMS=() REL_ITEM_BY_ID=() REL_PREFIXES=()
declare -A PLAN_SKIP_REASON=() PLAN_ADVANCED=()

# --- awk programs --------------------------------------------------------------

# Shared helpers, prepended to every program below.
REL_AWK_LIB='
BEGIN {
  for (i = 1; i < 256; i++) {
    ch = sprintf("%c", i)
    ORD[ch] = i
    if (i >= 128 && i < 192) CONT[ch] = 1
  }
  RSTATE[1] = "merged"; RSTATE[2] = "released"; RSTATE[3] = "shipped"
  RMARK[1] = "…"; RMARK[2] = "..."; RMARK[3] = "--"; RMARK[4] = "–"; RMARK[5] = "—"
  UPPER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"; DIGITS = "0123456789"
}
function ltrim(s) { sub(/^[[:space:]]+/, "", s); return s }
function rtrim(s) { sub(/[[:space:]]+$/, "", s); return s }
function trim(s) { return rtrim(ltrim(s)) }
function starts(s, p) { return substr(s, 1, length(p)) == p }
function ends(s, p) { return length(s) >= length(p) && substr(s, length(s) - length(p) + 1) == p }
function is_up(c) { return c != "" && index(UPPER, c) > 0 }
function is_digit(c) { return c != "" && index(DIGITS, c) > 0 }
# Characters, not bytes: UTF-8 continuation bytes do not count.
function clen(s,   i, n, L) {
  L = length(s); n = 0
  for (i = 1; i <= L; i++) if (!(substr(s, i, 1) in CONT)) n++
  return n
}
function is_sep(line,   t) {
  if (substr(line, 1, 1) != "|") return 0
  t = line; gsub(/[-|: ]/, "", t)
  return t == ""
}
function is_id_header(line) { return line ~ /^\| *ID *\|/ }
# split("|") index of the cell whose trimmed text is name; -1 when absent.
function header_column(line, name,   p, n, k) {
  if (substr(line, 1, 1) != "|" || is_sep(line)) return -1
  n = split(line, p, "|")
  for (k = 1; k <= n; k++) if (trim(p[k]) == name) return k - 1
  return -1
}
function cell(line, col,   p, n) {
  n = split(line, p, "|")
  if (n == 0) n = 1
  return (col + 1 <= n) ? trim(p[col + 1]) : ""
}
function replace_cell(line, col, value,   p, n, width, c, len, out, k) {
  n = split(line, p, "|")
  if (col == 0 || col >= n) return line
  width = clen(p[col + 1])
  c = " " value " "
  len = clen(c)
  while (len < width) { c = c " "; len++ }
  out = ""
  for (k = 1; k <= n; k++) {
    if (k > 1) out = out "|"
    out = out ((k == col + 1) ? c : p[k])
  }
  return out
}
function normalize_path(path,   abs, n, parts, i, out, m, part, res, j) {
  abs = (substr(path, 1, 1) == "/")
  n = split(path, parts, "/"); m = 0
  for (i = 1; i <= n; i++) {
    part = parts[i]
    if (part == "" || part == ".") continue
    if (part == "..") {
      if (m > 0) {
        if (out[m] != "..") m--
        else if (!abs) out[++m] = ".."
      } else if (!abs) out[++m] = ".."
      continue
    }
    out[++m] = part
  }
  res = ""
  for (j = 1; j <= m; j++) res = res ((j > 1) ? "/" : "") out[j]
  if (abs) return "/" res
  return (res == "") ? "." : res
}
function dirname_of(path,   k, i, L) {
  L = length(path); k = 0
  for (i = 1; i <= L; i++) if (substr(path, i, 1) == "/") k = i
  if (k == 0) return ""
  if (k == 1) return "/"
  return substr(path, 1, k - 1)
}
function basename_of(path,   k, i, L) {
  L = length(path); k = 0
  for (i = 1; i <= L; i++) if (substr(path, i, 1) == "/") k = i
  return substr(path, k + 1)
}
function normalize_version(raw,   t) {
  t = trim(raw)
  if (substr(t, 1, 1) == "v" || substr(t, 1, 1) == "V") t = substr(t, 2)
  return t
}
# parser::parse_civil_date: YYYY-MM-DD → days since the epoch, "" otherwise.
function civil_days(d,   y, m, dd, era, yoe, mp, doy, doe) {
  if (length(d) != 10 || substr(d, 5, 1) != "-" || substr(d, 8, 1) != "-") return ""
  y = substr(d, 1, 4); m = substr(d, 6, 2); dd = substr(d, 9, 2)
  if (y !~ /^[-+]?[0-9]+$/ || m !~ /^[-+]?[0-9]+$/ || dd !~ /^[-+]?[0-9]+$/) return ""
  y += 0; m += 0; dd += 0
  if (m < 1 || m > 12 || dd < 1 || dd > 31) return ""
  if (m <= 2) y = y - 1
  era = int(((y >= 0) ? y : y - 399) / 400)
  yoe = y - era * 400
  mp = (m + 9) % 12
  doy = int((153 * mp + 2) / 5) + dd - 1
  doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
  return era * 146097 + doe - 719468
}
function dates_in(text, out,   n, i, L, w) {
  n = 0; i = 1; L = length(text)
  while (i + 9 <= L) {
    if (substr(text, i + 4, 1) == "-") {
      w = substr(text, i, 10)
      if (civil_days(w) != "") { out[++n] = w; i += 10; continue }
    }
    i++
  }
  return n
}
function backticked(text, out,   n, i, j, rest) {
  n = 0; rest = text
  while ((i = index(rest, "`")) > 0) {
    rest = substr(rest, i + 1)
    j = index(rest, "`")
    if (j == 0) break
    out[++n] = substr(rest, 1, j - 1)
    rest = substr(rest, j + 1)
  }
  return n
}
function looks_like_sha(t) { return length(t) >= 7 && length(t) <= 40 && t ~ /^[0-9A-Fa-f]+$/ }
# Release lifecycle bucket of a raw status: R(eleasable), C(omplete), X (closed
# without delivery), O(pen).
function lifecycle(raw,   s, lower, k, st, c) {
  s = raw; sub(/^[^A-Za-z]+/, "", s)
  lower = tolower(s)
  for (k = 1; k <= 3; k++) {
    st = RSTATE[k]
    if (starts(lower, st)) {
      c = substr(lower, length(st) + 1, 1)
      if (c == "" || c !~ /^[A-Za-z0-9_]$/) return "R"
    }
  }
  if (starts(s, "Complete") || starts(s, "Done")) return "C"
  if (starts(s, "Superseded") || starts(s, "Removed")) return "X"
  return "O"
}
# Markdown link targets ending in .aps.md, resolved against base.
function link_targets(line, base, out,   n, rest, op, after, cl, target, h) {
  n = 0; rest = line
  while ((op = index(rest, "](")) > 0) {
    after = substr(rest, op + 2)
    cl = index(after, ")")
    if (cl == 0) break
    target = substr(after, 1, cl - 1)
    h = index(target, "#")
    if (h > 0) target = substr(target, 1, h - 1)
    rest = substr(after, cl + 1)
    if (!ends(target, ".aps.md")) continue
    out[++n] = normalize_path(base "/" target)
  }
  return n
}
function prose_blocks(lines, nl, blocks,   n, i, cur, has, t) {
  n = 0; cur = ""; has = 0
  for (i = 1; i <= nl; i++) {
    t = trim(lines[i])
    if (t == "") {
      if (has) { blocks[++n] = cur; cur = ""; has = 0 }
      continue
    }
    cur = has ? cur " " t : t
    has = 1
  }
  if (has) blocks[++n] = cur
  return n
}
'

# Parse one release record (REL_PATH). Emits KEY<US>VALUE lines: V S P PD PL C
# SH T (scalars), W (warning), L (What Ships link), F (## Related fallback
# link), R (bare module name), I (named work-item ID), or a lone ERR when the
# file has no release header table.
REL_AWK_RECORD='
function header_field(name,   i, line, p, n) {
  for (i = 1; i <= N; i++) {
    line = L[i]
    if (substr(line, 1, 1) != "|" || is_sep(line)) continue
    n = split(line, p, "|")
    if (n < 2 || trim(p[2]) != name) continue
    if (n >= 3) return trim(p[3])
  }
  return ""
}
# Lines of a "## Section" up to the next "## " heading; count in the return.
function section(name, out,   i, j, n) {
  n = 0
  for (i = 1; i <= N; i++) if (L[i] == name) break
  if (i > N) return 0
  for (j = i + 1; j <= N; j++) {
    if (starts(L[j], "## ")) break
    out[++n] = L[j]
  }
  return n
}
function file_stem(path,   name, k, i, L2) {
  name = basename_of(path)
  L2 = length(name); k = 0
  for (i = 1; i <= L2; i++) if (substr(name, i, 1) == ".") k = i
  if (k > 1) return substr(name, 1, k - 1)
  return name
}
function dbg(s,   out, i, c, L2) {
  out = "\""; L2 = length(s)
  for (i = 1; i <= L2; i++) {
    c = substr(s, i, 1)
    if (c == "\"") out = out "\\\""
    else if (c == "\\") out = out "\\\\"
    else if (c == "\t") out = out "\\t"
    else if (c == "\r") out = out "\\r"
    else if (c == "\n") out = out "\\n"
    else if (ORD[c] < 32 || ORD[c] == 127) out = out sprintf("\\u{%x}", ORD[c])
    else out = out c
  }
  return out "\""
}
function labelled_dates(row,   nd, D, k, cursor, off, at, after, end, lo, hi, window, o, c) {
  ND = 0
  nd = dates_in(row, D)
  cursor = 0
  for (k = 1; k <= nd; k++) {
    off = index(substr(row, cursor + 1), D[k])
    if (off > 0) {
      at = cursor + off - 1
      cursor = at + 10
      ND++; DD[ND] = D[k]; AFTER[ND] = at + 10
    }
  }
  for (k = 1; k <= ND; k++) {
    after = AFTER[k]
    if (k < ND) { end = index(row, DD[k + 1]) - 1; if (end < 0) end = length(row) }
    else end = length(row)
    lo = (after < end) ? after : end
    hi = (end > after) ? end : after
    window = substr(row, lo + 1, hi - lo)
    o = index(window, "("); c = index(window, ")")
    DL[k] = (o > 0 && c > 0 && c > o) ? tolower(trim(substr(window, o + 1, c - o - 1))) : ""
  }
}
function date_labelled(kw,   k) {
  for (k = 1; k <= ND; k++) if (index(DL[k], kw) > 0) return DD[k]
  return ""
}
function find_tag(nb, version,   anchor, k, at, n, T, j, lower) {
  anchor = "tag `v" version "`"
  for (k = 1; k <= nb; k++) {
    at = index(B[k], anchor)
    if (at == 0) continue
    n = backticked(substr(B[k], at + length(anchor)), T)
    for (j = 1; j <= n; j++) if (looks_like_sha(T[j])) return T[j]
  }
  for (k = 1; k <= nb; k++) {
    lower = tolower(B[k])
    at = index(lower, "tag")
    if (at == 0) continue
    n = backticked(substr(B[k], at), T)
    for (j = 1; j <= n; j++) if (looks_like_sha(T[j])) return T[j]
  }
  return ""
}
function emit(key, value) { printf "%s\037%s\n", key, value }
function emit_links(key, lines, n, base,   seen, i, m, T, j) {
  for (i = 1; i <= n; i++) {
    m = link_targets(lines[i], base, T)
    for (j = 1; j <= m; j++) if (!(T[j] in seen)) { seen[T[j]] = 1; emit(key, T[j]) }
  }
}
function module_refs(lines, n,   nb, PB, k, block, lower, at, rest, colon, text, flat, depth, i, L2, c, toks, nt, t, j, seen) {
  nb = prose_blocks(lines, n, PB)
  for (k = 1; k <= nb; k++) {
    block = PB[k]
    lower = tolower(block)
    at = index(lower, "**aps module")
    if (at == 0) continue
    rest = substr(block, at)
    colon = index(rest, ":**")
    if (colon == 0) continue
    text = substr(rest, colon + 3)
    flat = ""; depth = 0; L2 = length(text); i = 1
    while (i <= L2) {
      c = substr(text, i, 1); i++
      if (c == "(") depth++
      else if (c == ")") { if (depth > 0) depth-- }
      else if (c == "]") {
        if (substr(text, i, 1) == "(") {
          while (i <= L2) { c = substr(text, i, 1); i++; if (c == ")") break }
        }
      }
      else if (c == "[") { }
      else if (depth == 0) flat = flat c
    }
    gsub(/[^A-Za-z0-9_-]/, " ", flat)
    nt = split(flat, toks, " ")
    for (j = 1; j <= nt; j++) {
      t = toks[j]
      sub(/^-+/, "", t); sub(/-+$/, "", t)
      if (length(t) < 3 || t ~ /[A-Z]/ || t !~ /^[a-z]/) continue
      if (!(t in seen)) { seen[t] = 1; emit("R", t) }
    }
  }
}
function u32ok(s) {
  sub(/^0+/, "", s)
  return length(s) < 10 || (length(s) == 10 && s <= "4294967295")
}
function pad(num, w) { return sprintf("%0" w "d", num) }
function push_id(id) { if (!(id in IDSEEN)) { IDSEEN[id] = 1; emit("I", id) } }
function named_ids(text,   L2, i, ls, letters, ds, cur, w, first, peek, num, mark, k, after, last, from, to) {
  L2 = length(text); i = 1
  while (i <= L2) {
    if (!is_up(substr(text, i, 1))) { i++; continue }
    ls = i
    while (i <= L2 && is_up(substr(text, i, 1))) i++
    letters = substr(text, ls, i - ls)
    if (length(letters) < 2 || i > L2 || substr(text, i, 1) != "-") continue
    ds = i + 1; cur = ds
    while (cur <= L2 && is_digit(substr(text, cur, 1))) cur++
    w = cur - ds
    if (w < 2 || w > 4) { i = (cur > i + 1) ? cur : i + 1; continue }
    first = substr(text, ds, w)
    push_id(letters "-" first)
    i = cur
    while (i <= L2 && substr(text, i, 1) == "/") {
      peek = i + 1
      while (peek <= L2 && is_digit(substr(text, peek, 1))) peek++
      if (peek == i + 1) break
      num = substr(text, i + 1, peek - i - 1)
      i = peek
      if (!u32ok(num)) break
      push_id(letters "-" pad(num + 0, w))
    }
    mark = ""
    for (k = 1; k <= 5; k++) if (substr(text, i, length(RMARK[k])) == RMARK[k]) { mark = RMARK[k]; break }
    if (mark == "") continue
    after = i + length(mark); peek = after
    while (peek <= L2 && is_digit(substr(text, peek, 1))) peek++
    if (peek == after) continue
    last = substr(text, after, peek - after)
    i = peek
    if (!u32ok(last)) continue
    from = first + 0; to = last + 0
    if (to <= from || to - from > 200) continue
    for (k = from + 1; k <= to; k++) push_id(letters "-" pad(k, w))
  }
}
{ sub(/\r$/, ""); L[++N] = $0 }
END {
  path = ENVIRON["REL_PATH"]
  target = header_field("Target")
  status = header_field("Status")
  if (target == "" && status == "") { emit("ERR", ""); exit 0 }
  if (target == "") emit("W", "header table has no Target row (lint R002); using the filename for the version")
  if (status == "") emit("W", "header table has no Status row (lint R002)")
  fv = normalize_version(file_stem(path))
  version = (target == "") ? fv : normalize_version(target)
  if (target != "" && fv != "" && version != fv) emit("W", "header table Target is v" version " but the filename says v" fv)

  prev = header_field("Previous release")
  tok = prev; sub(/^[[:space:]]+/, "", tok); sub(/[[:space:]].*$/, "", tok)
  previous = normalize_version(tok)
  np = dates_in(prev, PD)
  previous_date = (np > 0) ? PD[1] : ""

  date_row = header_field("Date")
  labelled_dates(date_row)
  unlabelled = (ND > 0)
  for (k = 1; k <= ND; k++) if (DL[k] != "") unlabelled = 0
  ls = tolower(status)
  terminal = starts(ls, "shipped") || starts(ls, "released") || starts(ls, "archived")

  planning = date_labelled("planning")
  if (planning == "" && unlabelled) planning = DD[1]
  cut = date_labelled("cut")
  ship = date_labelled("ship")
  if (ship == "") ship = date_labelled("released")
  if (ship == "" && unlabelled && terminal) ship = DD[ND]

  nb = prose_blocks(L, N, B)
  for (k = 1; k <= nb; k++) {
    if (starts(tolower(B[k]), "ship evidence")) {
      if (dates_in(B[k], ED) > 0) ship = ED[1]
      break
    }
  }
  if (ship == "" && terminal && ND > 0)
    emit("W", "Status is \047" status "\047 but the Date row labels no date as shipped (" dbg(date_row) ") — `close` needs --date")
  tag = find_tag(nb, version)

  ns = section("## What Ships", S)
  if (ns == 0) {
    emit("W", "no ## What Ships section (lint R004); scoping from the whole record instead")
    for (k = 1; k <= N; k++) S[k] = L[k]
    ns = N
  }
  base = dirname_of(path)
  emit_links("L", S, ns, base)
  module_refs(S, ns)
  joined = ""
  for (k = 1; k <= ns; k++) joined = joined ((k > 1) ? "\n" : "") S[k]
  named_ids(joined)

  nr = section("## Related", REL)
  nspec = 0; start = 0
  for (k = 1; k <= nr; k++) if (index(REL[k], "**Module specs:**") > 0) { SPEC[++nspec] = REL[k]; if (!start) start = k }
  if (start) {
    for (k = start + 1; k <= nr; k++) {
      t = ltrim(REL[k])
      if (t == "" || length(t) == length(REL[k]) || starts(t, "- **")) break
      SPEC[++nspec] = REL[k]
    }
  }
  emit_links("F", SPEC, nspec, base)

  emit("V", version); emit("S", status); emit("P", previous); emit("PD", previous_date)
  emit("PL", planning); emit("C", cut); emit("SH", ship); emit("T", tag)
}
'

# One module plan (REL_F): "N<US>normalised path", "M<US>id<US>status", then
# "I<US>id<US>title<US>intent<US>until<US>raw status" per work item (continuation lines of a
# multi-line status joined with RS).
REL_AWK_TREE="$ORCH_AWK_INTENT"'
# What a held item is waiting for, for display.
function hold_until() {
  if (INTENT != "hold") return ""
  if (HOLD_CONDITION != "") return HOLD_CONDITION
  if (INTENT_KNOWN || INTENT_WORD == "") return "no condition given"
  return "no condition given (\047" INTENT_WORD "\047 is not a known intent, so it counts as hold)"
}
function wi_id(line,   rest, colon, id, dash, prefix, digits) {
  if (!starts(line, "### ")) return ""
  rest = substr(line, 5)
  colon = index(rest, ":")
  if (colon == 0) return ""
  id = substr(rest, 1, colon - 1)
  dash = index(id, "-")
  if (dash == 0) return ""
  prefix = substr(id, 1, dash - 1); digits = substr(id, dash + 1)
  if (prefix ~ /^[A-Za-z]+$/ && digits ~ /^[0-9]+$/) return id
  return ""
}
function is_ws(c) { return c != "" && c ~ /^[[:space:]]$/ }
function is_alnum(c) { return c != "" && c ~ /^[A-Za-z0-9]$/ }
# parser::work_item_title: the header text after the ID, with a trailing
# "<punct> Complete" marker cut off.
function wi_title(header,   rest, colon, title, L2, i, ws, ps, j, c) {
  if (!starts(header, "### ")) return header
  rest = substr(header, 5)
  colon = index(rest, ":")
  if (colon > 0) title = ltrim(substr(rest, colon + 1))
  else title = rest
  L2 = length(title); i = 1
  while (i <= L2) {
    if (is_ws(substr(title, i, 1))) {
      ws = i
      while (i <= L2 && is_ws(substr(title, i, 1))) i++
      ps = i
      while (i <= L2) { c = substr(title, i, 1); if (is_alnum(c) || is_ws(c)) break; i++ }
      if (i > ps && i <= L2 && is_ws(substr(title, i, 1))) {
        j = i
        while (j <= L2 && is_ws(substr(title, j, 1))) j++
        if (substr(title, j, 8) == "Complete") return substr(title, 1, ws - 1)
      }
      continue
    }
    i++
  }
  return title
}
# A terminal suffix on a header ("### X-001: Title — Merged").
function header_suffix(header,   search, best, em, dd, at, dl, rest) {
  search = header; best = ""
  while (1) {
    em = index(search, "—"); dd = index(search, "--")
    if (em > 0 && (dd == 0 || em <= dd)) { at = em; dl = length("—") }
    else if (dd > 0) { at = dd; dl = 2 }
    else return best
    rest = substr(search, at + dl)
    sub(/^ +/, "", rest)
    if (lifecycle(rest) != "O") best = rest
    search = substr(search, at + dl)
  }
}
{ sub(/\r$/, ""); L[++N] = $0 }
END {
  printf "N\037%s\n", normalize_path(ENVIRON["REL_F"])
  # Module ID: first data row under an "| ID |" header row.
  mid = ""; found = 0
  for (i = 1; i <= N; i++) {
    if (!found) { if (is_id_header(L[i])) found = 1; continue }
    if (is_sep(L[i])) continue
    if (substr(L[i], 1, 1) == "|") { mid = cell(L[i], 1); break }
  }
  # Module status: the Status column of that same table.
  st = ""; scol = -1
  for (i = 1; i <= N; i++) {
    if (scol < 0) {
      if (is_id_header(L[i])) {
        scol = header_column_any(L[i], "Status")
        if (scol < 0) break
      }
      continue
    }
    if (substr(L[i], 1, 1) != "|" || is_id_header(L[i])) continue
    t = L[i]; gsub(/[-|: ]/, "", t)
    if (t == "") continue
    st = cell(L[i], scol)
    break
  }
  printf "M\037%s\037%s\n", mid, st

  fence = 0
  for (i = 1; i <= N; i++) {
    if (starts(L[i], "```") || starts(L[i], "~~~")) { fence = !fence; MASK[i] = 1 }
    else MASK[i] = fence
  }
  for (i = 1; i <= N; i++) {
    if (MASK[i]) continue
    id = wi_id(L[i])
    if (id == "") continue
    raw = ""; got = 0; have = 0
    for (j = i + 1; j <= N; j++) {
      if (!MASK[j] && (starts(L[j], "## ") || starts(L[j], "### "))) break
      line = L[j]
      if (!got) {
        if (starts(line, "- **Status:**")) {
          v = ltrim(substr(line, 14))
          if (v != "") { raw = v; have = 1 }
          got = 1
        }
        continue
      }
      if (line ~ /^[ \t]/) {
        v = ltrim(line)
        if (v != "") {
          if (starts(v, "- ")) v = substr(v, 3)
          raw = have ? raw "\036" v : v
          have = 1
          continue
        }
      }
      break
    }
    if (raw == "") raw = header_suffix(L[i])
    cn = 0
    for (j = i + 1; j <= N; j++) {
      if (MASK[j]) continue
      if (starts(L[j], "## ") || starts(L[j], "### ")) break
      IC[++cn] = L[j]
    }
    read_intent(IC, cn)
    printf "I\037%s\037%s\037%s\037%s\037%s\n", id, wi_title(L[i]), INTENT, hold_until(), raw
  }
}

function header_column_any(line, name,   p, n, k) {
  n = split(line, p, "|")
  for (k = 1; k <= n; k++) if (trim(p[k]) == name) return k - 1
  return -1
}
'

# "line<US>col<US>value" of a module plan's metadata-table Status cell.
REL_AWK_MODCELL='
{ sub(/\r$/, ""); L[++N] = $0 }
END {
  col = -1
  for (i = 1; i <= N; i++) {
    if (col < 0) {
      if (header_column(L[i], "ID") >= 0 && (c = header_column(L[i], "Status")) >= 0) col = c
      continue
    }
    if (substr(L[i], 1, 1) != "|" || is_sep(L[i])) continue
    printf "%d\037%d\037%s\n", i - 1, col, cell(L[i], col)
    exit 0
  }
}
'

# "line<US>col<US>value" of the index (REL_INDEX) row linking REL_MODULE.
REL_AWK_IDXCELL='
{ sub(/\r$/, ""); L[++N] = $0 }
END {
  path = ENVIRON["REL_INDEX"]; want = ENVIRON["REL_MODULE"]
  base = dirname_of(path)
  if (base == "") base = "."
  col = -1
  for (i = 1; i <= N; i++) {
    c = header_column(L[i], "Status")
    if (c >= 0) { col = c; continue }
    if (substr(L[i], 1, 1) != "|" || is_sep(L[i])) continue
    n = link_targets(L[i], base, T)
    hit = 0
    for (k = 1; k <= n; k++) if (T[k] == want) hit = 1
    if (!hit) continue
    if (col < 0) exit 0
    printf "%d\037%d\037%s\n", i - 1, col, cell(L[i], col)
    exit 0
  }
}
'

# Insert or replace "- **REL_FIELD:** REL_VALUE" after REL_ID's Status line.
REL_AWK_SETFIELD='
function out(s) { O[++NO] = s }
{
  line = $0
  if (pending) {
    t = ltrim(line)
    if (t != "" && length(t) != length(line)) { out(line); next }
    out(newline); pending = 0; done = 1
  }
  if (starts(line, "### ")) { in_target = starts(line, header); out(line); next }
  if (in_target && starts(line, "## ")) { in_target = 0; out(line); next }
  if (in_target && !done) {
    if (starts(line, prefix)) { out(newline); done = 1; next }
    if (starts(line, "- **Status:**")) { out(line); pending = 1; next }
  }
  out(line)
}
BEGIN {
  id = ENVIRON["REL_ID"]; field = ENVIRON["REL_FIELD"]
  header = "### " id ":"; prefix = "- **" field ":**"; newline = "- **" field ":** " ENVIRON["REL_VALUE"]
}
END {
  if (pending) { out(newline); done = 1 }
  if (!done) exit 3
  for (k = 1; k <= NO; k++) printf "%s%s", O[k], (k < NO || ENVIRON["REL_TRAIL"] == "1") ? "\n" : ""
}
'

# Replace table cell REL_COL on 0-based line REL_LINE with REL_VALUE.
REL_AWK_SETCELL='
{ O[++NO] = $0 }
END {
  target = ENVIRON["REL_LINE"] + 1
  if (target > NO) exit 3
  O[target] = replace_cell(O[target], ENVIRON["REL_COL"] + 0, ENVIRON["REL_VALUE"])
  for (k = 1; k <= NO; k++) printf "%s%s", O[k], (k < NO || ENVIRON["REL_TRAIL"] == "1") ? "\n" : ""
}
'

# Render the release template (stdin) for REL_VERSION / REL_PREVIOUS / REL_TODAY.
REL_AWK_RENDER='
function replace_all(s, from, to,   out, i) {
  out = ""
  while ((i = index(s, from)) > 0) { out = out substr(s, 1, i - 1) to; s = substr(s, i + length(from)) }
  return out s
}
{
  line = $0; sub(/\r$/, "", line)
  t = trim(line)
  if (t == "<!--") { skipping = 1; next }
  if (skipping) { if (t == "-->") skipping = 0; next }
  if (!started && line == "") next
  started = 1
  LN[++N] = line
}
END {
  version = ENVIRON["REL_VERSION"]; prev = ENVIRON["REL_PREVIOUS"]; today = ENVIRON["REL_TODAY"]
  plabel = (prev == "") ? "[previous-version]" : prev
  CV["Target"] = "v" version
  CV["Previous release"] = "v" plabel
  CV["Date"] = today " (planning), YYYY-MM-DD (shipped)"
  for (k = 1; k <= N; k++) {
    line = LN[k]; label = ""
    if (substr(line, 1, 1) == "|" && !is_sep(line)) label = cell(line, 1)
    if (label in CV) out = replace_cell(line, 2, CV[label])
    else {
      out = replace_all(line, "v[previous-version]", "v" plabel)
      out = replace_all(out, "v[version]", "v" version)
      out = replace_all(out, "[version]", version)
    }
    print out
  }
}
'

rel_awk() {
  local prog="$1"
  shift
  awk "$REL_AWK_LIB$prog" "$@"
}

# --- Small helpers ---------------------------------------------------------------

# Plain prefixes, never coloured: the Rust CLI writes these bytes verbatim.
rel_error() { printf 'error: %s\n' "$1" >&2; }
rel_warning() { printf 'warning: %s\n' "$1" >&2; }
rel_dash() { if [[ -z "$1" ]]; then printf '%s' "-"; else printf '%s' "$1"; fi; }

# Path::join for the plans root: no doubled separator after a trailing slash.
rel_join() {
  if [[ "$1" == */ ]]; then printf '%s%s' "$1" "$2"; else printf '%s/%s' "$1" "$2"; fi
}

rel_normalize_version() {
  local v="$1"
  v="${v#"${v%%[![:space:]]*}"}"
  v="${v%"${v##*[![:space:]]}"}"
  case "$v" in
    v*) v="${v#v}" ;;
    V*) v="${v#V}" ;;
  esac
  printf '%s' "$v"
}

# 1 when the file ends with a newline (Rust's split/join preserves that).
rel_trail() {
  if [[ -s "$1" ]] && [[ "$(tail -c 1 "$1" | od -An -c | tr -d ' ')" == '\n' ]]; then
    printf '1'
  else
    printf '0'
  fi
}

# release::day_exists: 0 when a YYYY-MM-DD string (already shape-checked by
# rel_civil_days) names a real calendar day — an explicit --date is written
# into plans as evidence, so 2026-02-30 is rejected.
rel_day_exists() {
  local y=$((10#${1:0:4})) m=$((10#${1:5:2})) d=$((10#${1:8:2})) days=31
  case $m in
    2) if (( (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 )); then days=29; else days=28; fi ;;
    4|6|9|11) days=30 ;;
  esac
  (( d <= days ))
}

# parser::parse_civil_date → REPLY = days since the epoch, or "" when invalid.
rel_civil_days() {
  local d="$1" ys ms ds y m dd sign era yoe mp doy doe re='^[-+]?[0-9]+$'
  REPLY=""
  [[ ${#d} -eq 10 && "${d:4:1}" == "-" && "${d:7:1}" == "-" ]] || return 0
  ys="${d:0:4}"; ms="${d:5:2}"; ds="${d:8:2}"
  [[ "$ys" =~ $re && "$ms" =~ $re && "$ds" =~ $re ]] || return 0
  sign=1; [[ "$ys" == -* ]] && sign=-1; ys="${ys#[-+]}"; y=$((sign * 10#$ys))
  sign=1; [[ "$ms" == -* ]] && sign=-1; ms="${ms#[-+]}"; m=$((sign * 10#$ms))
  sign=1; [[ "$ds" == -* ]] && sign=-1; ds="${ds#[-+]}"; dd=$((sign * 10#$ds))
  ((m >= 1 && m <= 12 && dd >= 1 && dd <= 31)) || return 0
  if ((m <= 2)); then y=$((y - 1)); fi
  if ((y >= 0)); then era=$((y / 400)); else era=$(((y - 399) / 400)); fi
  yoe=$((y - era * 400))
  mp=$(((m + 9) % 12))
  doy=$(((153 * mp + 2) / 5 + dd - 1))
  doe=$((yoe * 365 + yoe / 4 - yoe / 100 + doy))
  REPLY=$((era * 146097 + doe - 719468))
  return 0
}

# First YYYY-MM-DD civil date in $1 → REPLY ("" when none).
rel_first_date() {
  local s="$1" i n=${#1}
  for ((i = 0; i + 10 <= n; i++)); do
    [[ "${s:i+4:1}" == "-" ]] || continue
    rel_civil_days "${s:i:10}"
    if [[ -n "$REPLY" ]]; then
      REPLY="${s:i:10}"
      return 0
    fi
  done
  REPLY=""
}

# Lifecycle bucket of a raw status → REL_LIFE: R (Merged / Released /
# Shipped: awaiting closeout), C (Complete / Done), X (Superseded / Removed:
# closed without delivery) or O (anything else).
rel_lifecycle() {
  local s="$1" lower st c
  s="${s#"${s%%[A-Za-z]*}"}"
  lower="${s,,}"
  for st in merged released shipped; do
    if [[ "$lower" == "$st"* ]]; then
      c="${lower:${#st}:1}"
      if [[ -z "$c" || ! "$c" =~ ^[A-Za-z0-9_]$ ]]; then
        REL_LIFE=R
        return 0
      fi
    fi
  done
  if [[ "$s" == Complete* || "$s" == Done* ]]; then
    REL_LIFE=C
  elif [[ "$s" == Superseded* || "$s" == Removed* ]]; then
    REL_LIFE=X
  else
    REL_LIFE=O
  fi
}

# Lifecycle bucket of work item $1 → REL_LIFE, with its release intent applied to
# merged work: H (held back) or N (closes out, but nothing ships) instead of R.
rel_item_life() {
  rel_lifecycle "${REL_I_STATUS[$1]}"
  if [[ "$REL_LIFE" == R ]]; then
    case "${REL_I_INTENT[$1]}" in
      hold) REL_LIFE=H ;;
      never) REL_LIFE=N ;;
    esac
  fi
}

# Print held items (item indexes as arguments), sorted by ID.
rel_print_held() {
  local i width=0
  for i in "$@"; do
    if ((${#REL_I_ID[i]} > width)); then width=${#REL_I_ID[i]}; fi
  done
  while IFS=$'\037' read -r _ i; do
    printf '  '
    rel_pad "${REL_I_ID[i]}" "$width"
    printf '  %s\n    until: %s\n' "${REL_I_TITLE[i]}" "${REL_I_UNTIL[i]}"
  done < <(for i in "$@"; do printf '%s\037%s\n' "${REL_I_ID[i]}" "$i"; done | sort -s -t $'\037' -k1,1)
}

# Counts that appear only when there is something to count. REPLY = suffix.
# Usage: rel_extra_counts held nothing-to-ship closed
rel_extra_counts() {
  REPLY=""
  if (($1 > 0)); then REPLY+=", $1 held"; fi
  if (($2 > 0)); then REPLY+=", $2 with nothing to ship"; fi
  if (($3 > 0)); then REPLY+=", $3 closed without delivery"; fi
}

# A record Status that means the cut is out the door.
rel_is_shipped() {
  local s="${1,,}"
  [[ "$s" == shipped* || "$s" == released* || "$s" == archived* ]]
}

# printf "{:<width$}": pad to width *characters* (UTF-8 continuation bytes
# do not count), as Rust's formatter does.
rel_pad() {
  local s="$1" width="$2" stripped len lo=$'\200' hi=$'\277'
  stripped="${s//[$lo-$hi]/}"
  len=${#stripped}
  printf '%s' "$s"
  while ((len < width)); do
    printf ' '
    len=$((len + 1))
  done
}

# --- Versions ----------------------------------------------------------------------

# A version component as Rust's parse::<u64>().unwrap_or(0) sees it, in
# canonical decimal (compared by length, then bytewise).
rel_u64() {
  local p="$1" u64_max="18446744073709551615"
  if [[ "$p" =~ ^\+?[0-9]+$ ]]; then
    p="${p#+}"
    p="${p#"${p%%[!0]*}"}"
    # shellcheck disable=SC2071 # bytewise: equal-length digit strings
    if ((${#p} > 20)) || [[ ${#p} -eq 20 && "$p" > "$u64_max" ]]; then
      p=""
    fi
  else
    p=""
  fi
  REPLY="${p:-0}"
}

# version_key ordering: numeric components, then release > pre-release, then
# the lower-cased pre-release text. REPLY = -1 / 0 / 1.
rel_version_cmp() {
  local a="$1" b="$2" acore apre bcore bpre i x y
  local -a an=() bn=()
  if [[ "$a" == *[-+]* ]]; then acore="${a%%[-+]*}"; apre="${a#*[-+]}"; else acore="$a"; apre=""; fi
  if [[ "$b" == *[-+]* ]]; then bcore="${b%%[-+]*}"; bpre="${b#*[-+]}"; else bcore="$b"; bpre=""; fi
  rel_split_dots "$acore"; an=("${REL_PARTS[@]}")
  rel_split_dots "$bcore"; bn=("${REL_PARTS[@]}")
  for ((i = 0; i < ${#an[@]} && i < ${#bn[@]}; i++)); do
    rel_u64 "${an[i]}"; x="$REPLY"
    rel_u64 "${bn[i]}"; y="$REPLY"
    if ((${#x} != ${#y})); then
      if ((${#x} < ${#y})); then REPLY=-1; else REPLY=1; fi
      return 0
    fi
    if [[ "$x" < "$y" ]]; then REPLY=-1; return 0; fi
    if [[ "$x" > "$y" ]]; then REPLY=1; return 0; fi
  done
  if ((${#an[@]} != ${#bn[@]})); then
    if ((${#an[@]} < ${#bn[@]})); then REPLY=-1; else REPLY=1; fi
    return 0
  fi
  if [[ -z "$apre" && -n "$bpre" ]]; then REPLY=1; return 0; fi
  if [[ -n "$apre" && -z "$bpre" ]]; then REPLY=-1; return 0; fi
  apre="${apre,,}"; bpre="${bpre,,}"
  if [[ "$apre" < "$bpre" ]]; then
    REPLY=-1
  elif [[ "$apre" > "$bpre" ]]; then
    REPLY=1
  else
    REPLY=0
  fi
}

# str::split('.') into REL_PARTS, keeping empty components.
rel_split_dots() {
  local s="$1"
  REL_PARTS=()
  while [[ "$s" == *.* ]]; do
    REL_PARTS+=("${s%%.*}")
    s="${s#*.}"
  done
  REL_PARTS+=("$s")
}

# Every release record under <plans>/releases/, ascending by version, into
# REL_RECORD_VERSIONS / REL_RECORD_PATHS. Mirrors lint's release filename
# test: v<digit>….md.
rel_list_records() {
  local plans="$1" dir f name stem rest i j tv tp
  REL_RECORD_VERSIONS=()
  REL_RECORD_PATHS=()
  dir=$(rel_join "$plans" "releases")
  [[ -d "$dir" ]] || return 0
  for f in "$dir"/*; do
    [[ -e "$f" || -L "$f" ]] || continue
    name="${f##*/}"
    [[ "$name" == *.md ]] || continue
    stem="${name%.md}"
    [[ "$stem" == v* ]] || continue
    rest="${stem#v}"
    [[ "$rest" == [0-9]* ]] || continue
    REL_RECORD_VERSIONS+=("$rest")
    REL_RECORD_PATHS+=("$(rel_join "$dir" "$name")")
  done
  # Stable insertion sort by version_key (glob order breaks ties).
  for ((i = 1; i < ${#REL_RECORD_VERSIONS[@]}; i++)); do
    tv="${REL_RECORD_VERSIONS[i]}"
    tp="${REL_RECORD_PATHS[i]}"
    j=$((i - 1))
    while ((j >= 0)); do
      rel_version_cmp "${REL_RECORD_VERSIONS[j]}" "$tv"
      [[ "$REPLY" == 1 ]] || break
      REL_RECORD_VERSIONS[j + 1]="${REL_RECORD_VERSIONS[j]}"
      REL_RECORD_PATHS[j + 1]="${REL_RECORD_PATHS[j]}"
      j=$((j - 1))
    done
    REL_RECORD_VERSIONS[j + 1]="$tv"
    REL_RECORD_PATHS[j + 1]="$tp"
  done
}

# --- The prose release record --------------------------------------------------------

# Parse a record into REC_* globals. Returns 1 with REC_ERR set when the file
# cannot be read or has no release header table (lint R002).
rel_parse_record() {
  local path="$1" key val out link
  local -a raw_links=() fallback=()
  REC_PATH="$path"; REC_VERSION=""; REC_STATUS=""; REC_PREVIOUS=""; REC_PREVIOUS_DATE=""
  REC_PLANNING=""; REC_CUT=""; REC_SHIP=""; REC_TAG=""; REC_ERR=""
  REC_WARNINGS=(); REC_LINKS=(); REC_REFS=(); REC_ITEMS=()
  if [[ ! -r "$path" ]]; then
    REC_ERR="cannot read release record $path: Permission denied (os error 13)"
    return 1
  fi
  out=$(REL_PATH="$path" rel_awk "$REL_AWK_RECORD" "$path") || {
    REC_ERR="cannot read release record $path"
    return 1
  }
  while IFS=$'\037' read -r key val; do
    case "$key" in
      ERR)
        REC_ERR="$path: no release header table with Target and Status rows (lint R002) — cannot read this record as a release narrative"
        return 1
        ;;
      V) REC_VERSION="$val" ;;
      S) REC_STATUS="$val" ;;
      P) REC_PREVIOUS="$val" ;;
      PD) REC_PREVIOUS_DATE="$val" ;;
      PL) REC_PLANNING="$val" ;;
      C) REC_CUT="$val" ;;
      SH) REC_SHIP="$val" ;;
      T) REC_TAG="$val" ;;
      W) REC_WARNINGS+=("$val") ;;
      L) raw_links+=("$val") ;;
      F) fallback+=("$val") ;;
      R) REC_REFS+=("$val") ;;
      I) REC_ITEMS+=("$val") ;;
    esac
  done <<< "$out"

  # Module links must name a file that really exists.
  for link in "${raw_links[@]}"; do
    if [[ -f "$link" ]]; then REC_LINKS+=("$link"); fi
  done
  # Documented fallback: the **Module specs:** list under ## Related, used
  # only when ## What Ships names no modules at all.
  if [[ ${#REC_LINKS[@]} -eq 0 && ${#REC_REFS[@]} -eq 0 ]]; then
    for link in "${fallback[@]}"; do
      if [[ -f "$link" ]]; then REC_LINKS+=("$link"); fi
    done
    if [[ ${#REC_LINKS[@]} -gt 0 ]]; then
      REC_WARNINGS+=("## What Ships names no modules; scoped from the **Module specs:** list under ## Related instead")
    fi
  fi
  return 0
}

# --- The plan tree ---------------------------------------------------------------------

# Load every module file and work item under every federated root (the same
# roots as aps next), keeping raw status text.
rel_load_tree() {
  local plans="$1" root index index_file moddir f out kind a b c intent until norm mid mi ii
  local -a roots=()
  REL_M_FILE=(); REL_M_ID=(); REL_M_INDEX=(); REL_M_STATUS=()
  REL_I_ID=(); REL_I_TITLE=(); REL_I_FILE=(); REL_I_STATUS=(); REL_I_MOD=()
  REL_I_INTENT=(); REL_I_UNTIL=()
  REL_M_BY_FILE=(); REL_FILE_ITEMS=(); REL_ITEM_BY_ID=(); REL_PREFIXES=()
  while IFS= read -r root; do
    if [[ -n "$root" ]]; then roots+=("$root"); fi
  done < <(orch_plan_roots "$plans")

  for root in "${roots[@]}"; do
    index=$(rel_join "$root" "index.aps.md")
    index_file=""
    if [[ -f "$index" ]]; then
      index_file=$(REL_P="$index" rel_awk 'BEGIN { print normalize_path(ENVIRON["REL_P"]) }' < /dev/null)
    fi
    moddir=$(rel_join "$root" "modules")
    [[ -d "$moddir" ]] || continue
    while IFS= read -r f; do
      [[ -n "$f" && -r "$f" ]] || continue
      out=$(REL_F="$f" rel_awk "$REL_AWK_TREE" "$f")
      norm=""
      mi=${#REL_M_FILE[@]}
      while IFS=$'\037' read -r kind a b intent until c; do
        case "$kind" in
          N) norm="$a" ;;
          M)
            mid="$a"
            if [[ -z "$mid" ]]; then
              # file_stem with every trailing ".aps" trimmed, upper-cased.
              mid="${norm##*/}"
              mid="${mid%.*}"
              while [[ "$mid" == *.aps ]]; do mid="${mid%.aps}"; done
              mid="${mid^^}"
            fi
            REL_M_FILE+=("$norm")
            REL_M_ID+=("$mid")
            REL_M_INDEX+=("$index_file")
            REL_M_STATUS+=("$b")
            if [[ -z "${REL_M_BY_FILE[$norm]+x}" ]]; then REL_M_BY_FILE["$norm"]=$mi; fi
            ;;
          I)
            ii=${#REL_I_ID[@]}
            REL_I_ID+=("$a")
            REL_I_TITLE+=("$b")
            REL_I_FILE+=("$norm")
            REL_I_STATUS+=("${c//$'\036'/$'\n'}")
            REL_I_INTENT+=("$intent")
            REL_I_UNTIL+=("$until")
            REL_I_MOD+=("${REL_M_ID[mi]}")
            REL_FILE_ITEMS["$norm"]+="$ii "
            if [[ -z "${REL_ITEM_BY_ID[$a]+x}" ]]; then REL_ITEM_BY_ID["$a"]=$ii; fi
            REL_PREFIXES["${a%%-*}"]=1
            ;;
        esac
      done <<< "$out"
    done < <(find -H "$moddir" -type f -name '*.aps.md' ! -name '.*' 2>/dev/null | sort)
  done
}

# module_label: plans/modules/monorepo.aps.md → monorepo.
rel_module_label() {
  local name="${1##*/}"
  while [[ "$name" == *.aps.md ]]; do name="${name%.aps.md}"; done
  REPLY="$name"
}

# Resolve a bare module name: file stem, metadata ID, or a unique stem that
# continues at a "-" boundary. REPLY = module index, or "" (ambiguity too).
rel_module_by_name() {
  local name="$1" i found=""
  name="${name#"${name%%[![:space:]]*}"}"
  name="${name%"${name##*[![:space:]]}"}"
  name="${name,,}"
  REPLY=""
  [[ -n "$name" ]] || return 0
  for i in "${!REL_M_FILE[@]}"; do
    rel_module_label "${REL_M_FILE[i]}"
    if [[ "${REPLY,,}" == "$name" ]]; then REPLY=$i; return 0; fi
  done
  for i in "${!REL_M_ID[@]}"; do
    if [[ "${REL_M_ID[i],,}" == "$name" ]]; then REPLY=$i; return 0; fi
  done
  REPLY=""
  ((${#name} >= 4)) || return 0
  for i in "${!REL_M_FILE[@]}"; do
    rel_module_label "${REL_M_FILE[i]}"
    if [[ "${REPLY,,}" == "$name-"* ]]; then
      if [[ -n "$found" ]]; then REPLY=""; return 0; fi
      found=$i
    fi
  done
  REPLY="$found"
}

# What the record says shipped, resolved against the tree: SCOPE_FILES
# (module files, record order), SCOPE_ITEMS (item indexes, deduped by ID),
# SCOPE_UNRESOLVED and SCOPE_WARNINGS. Shared by status / notes / close.
rel_build_scope() {
  local link name file id i
  local -A files=() seen=()
  SCOPE_FILES=(); SCOPE_ITEMS=(); SCOPE_UNRESOLVED=(); SCOPE_WARNINGS=()
  for link in "${REC_LINKS[@]}"; do
    if [[ -n "${REL_M_BY_FILE[$link]+x}" ]]; then
      if [[ -z "${files[$link]+x}" ]]; then
        files["$link"]=1
        SCOPE_FILES+=("$link")
      fi
    else
      SCOPE_WARNINGS+=("$link is linked as a module but is not a module plan in this tree")
    fi
  done
  for name in "${REC_REFS[@]}"; do
    rel_module_by_name "$name"
    [[ -n "$REPLY" ]] || continue
    file="${REL_M_FILE[REPLY]}"
    if [[ -z "${files[$file]+x}" ]]; then
      files["$file"]=1
      SCOPE_FILES+=("$file")
    fi
  done
  for file in "${SCOPE_FILES[@]}"; do
    for i in ${REL_FILE_ITEMS[$file]:-}; do
      id="${REL_I_ID[i]}"
      if [[ -z "${seen[$id]+x}" ]]; then
        seen["$id"]=1
        SCOPE_ITEMS+=("$i")
      fi
    done
  done
  for id in "${REC_ITEMS[@]}"; do
    # A prefix unknown to the tree is prose (ISO-8601), not a work item.
    [[ -n "${REL_PREFIXES[${id%%-*}]+x}" ]] || continue
    if [[ -n "${REL_ITEM_BY_ID[$id]+x}" ]]; then
      if [[ -z "${seen[$id]+x}" ]]; then
        seen["$id"]=1
        SCOPE_ITEMS+=("${REL_ITEM_BY_ID[$id]}")
      fi
      rel_item_life "${REL_ITEM_BY_ID[$id]}"
      if [[ "$REL_LIFE" == H ]]; then
        SCOPE_WARNINGS+=("the record says $id ships, but its release intent holds it back")
      fi
    else
      SCOPE_UNRESOLVED+=("$id")
    fi
  done
}

# Whether SCOPE_FILES contains $1.
rel_in_scope_files() {
  local f
  for f in "${SCOPE_FILES[@]}"; do
    [[ "$f" == "$1" ]] && return 0
  done
  return 1
}

# Resolve the plans root the way every other subcommand does; returns 1 when
# it is not a directory (after printing the error).
rel_check_plans() {
  if [[ ! -d "$1" ]]; then
    rel_error "Path not found: $1"
    return 1
  fi
}

# --- aps release new -------------------------------------------------------------------

# The embedded fallback template (byte-identical to templates/release.template.md,
# which the Rust binary embeds with include_str!; test/release-parity.sh guards
# the copy). A vendored bash CLI ships no templates/ directory.
rel_embedded_template() {
  cat <<'APS_RELEASE_TEMPLATE'
<!-- APS: See docs/workflow.md → "Release Narrative" for guidance -->
<!--
Filename: plans/releases/v[version].md  (e.g. v0.3.0.md, v1.2.0-beta.md)

A release narrative is richer than a CHANGELOG entry. CHANGELOG lists what
changed; the release doc tells the story of *why* this release is being
cut — its theme, success criteria, risks, and a map back to the APS
modules that shipped it.

When to write one:
- You are cutting a release that bundles work across multiple modules.
- A release marks a strategic shift you want future you to find easily.
- Skip for tiny patch releases — let CHANGELOG carry those.

Keep CHANGELOG entries terse and have them link here for context.
-->

# Release Plan: v[version]

| Field            | Value                                       |
| ---------------- | ------------------------------------------- |
| Target           | v[version]                                  |
| Cut from         | `main` (or your integration branch)         |
| Previous release | v[previous-version]                         |
| Status           | Planning / Cutting / Shipped / Archived     |
| Date             | YYYY-MM-DD (planning), YYYY-MM-DD (shipped) |

## Release Theme

**[Theme in 3-7 words]** — one short paragraph capturing the narrative arc
of the release. What changed strategically? What new capability does this
unlock for users? Write the version of this you would want to see six
months from now when you have forgotten the details.

## What Ships

Group by area (module, surface, or user-facing capability — whichever reads
best for this release). One table per area.

### [Area name] ([MODULE-ID(s) covered])

Short framing sentence about the area.

| Area         | Detail                                 |
| ------------ | -------------------------------------- |
| [Subsection] | One-line description of the capability |
| [Subsection] | Another capability                     |

**APS modules:** [MODULE-ID] (X/Y work items done), [MODULE-ID] (…)

### [Another area]

| Area | Detail |
| ---- | ------ |
| …    | …      |

## Success Criteria

How will we know this release is successful? Concrete, observable signals.

- [ ] [Criterion — usually a user-visible outcome, sometimes a metric]
- [ ] [Criterion]
- [ ] [Criterion]

## Risks

Surface the things most likely to go wrong, with mitigations.

| Risk               | Impact | Mitigation                   |
| ------------------ | ------ | ---------------------------- |
| [Risk description] | High   | [What we are doing about it] |
| [Risk description] | Medium | [What we are doing about it] |

## Out of Scope

Explicitly call out work that could be in this release but is intentionally
deferred — protects against scope creep mid-cut.

- [Capability] — deferred to v[next-version] because [reason]
- [Capability] — moved to backlog; revisit when [condition]

## Rollout

How does this release reach users?

- Distribution channels: [npm / cargo / homebrew / GitHub release / etc.]
- Migration steps required: [none / link to migration guide]
- Communication: [CHANGELOG entry, blog post, release announcement]

## Related

- **CHANGELOG entry:** [CHANGELOG.md#v[version]](../../CHANGELOG.md)
- **Completed roll-up:** [plans/completed.aps.md](../completed.aps.md)
- **Module specs:** links to the `plans/modules/*.aps.md` files covered
- **Decision records:** any ADRs in `plans/decisions/` that shaped the cut

## Retrospective _(after ship)_

Filled in once the release has been out long enough to learn from. Keep it
short — bullet points, not essays.

**What went well:**

- [Observation]

**What we would do differently:**

- [Observation]

**Surprises:**

- [Observation]
APS_RELEASE_TEMPLATE
}

cmd_release_new() {
  local plan_root="$1" version="$2" target dir local_tpl source template previous today i
  rel_check_plans "$plan_root" || return 1
  version=$(rel_normalize_version "$version")
  if [[ -z "$version" || "$version" != [0-9]* ]]; then
    rel_error "'$version' is not a version — expected 0.6.0 or v0.6.0"
    return 1
  fi
  dir=$(rel_join "$plan_root" "releases")
  target=$(rel_join "$dir" "v$version.md")
  if [[ -e "$target" ]]; then
    rel_error "$target already exists — refusing to overwrite a release record"
    return 1
  fi

  # A project's own template wins; the scaffolded copy lives beside the
  # records as a dotfile, which aps lint skips.
  local_tpl=$(rel_join "$dir" ".release.template.md")
  if [[ -f "$local_tpl" && -r "$local_tpl" ]]; then
    template=$(cat "$local_tpl"; printf x)
    template="${template%x}"
    source="$local_tpl"
  else
    template=$(rel_embedded_template; printf x)
    template="${template%x}"
    source="templates/release.template.md (embedded)"
  fi

  previous=""
  rel_list_records "$plan_root"
  for i in "${!REL_RECORD_VERSIONS[@]}"; do
    rel_version_cmp "${REL_RECORD_VERSIONS[i]}" "$version"
    if [[ "$REPLY" == -1 ]]; then previous="${REL_RECORD_VERSIONS[i]}"; fi
  done
  today=$(orch_today)

  if ! mkdir -p "$dir" 2>/dev/null; then
    rel_error "cannot create $dir: Permission denied (os error 13)"
    return 1
  fi
  if ! printf '%s' "$template" | REL_VERSION="$version" REL_PREVIOUS="$previous" REL_TODAY="$today" \
    rel_awk "$REL_AWK_RENDER" > "$target" 2>/dev/null; then
    rel_error "cannot write $target: Permission denied (os error 13)"
    return 1
  fi

  printf 'Created %s\n' "$target"
  printf '  from:     %s\n' "$source"
  printf '  version:  v%s\n' "$version"
  if [[ -z "$previous" ]]; then
    printf '  previous: (none found)\n'
  else
    printf '  previous: v%s\n' "$previous"
  fi
  printf '  planning: %s\n' "$today"
  printf 'Next: fill in ## Release Theme and ## What Ships, then `aps lint`.\n'
  return 0
}

# --- aps release status ------------------------------------------------------------------

cmd_release_status() {
  local plan_root="$1" version="$2" path file mi i n
  local complete=0 releasable=0 open=0 unshipped=0 closed=0 width=0 counts=0
  local -a held=()
  local -a row_id=() row_count=() row_note=()
  rel_check_plans "$plan_root" || return 1
  if [[ -n "$version" ]]; then
    version=$(rel_normalize_version "$version")
    path=$(rel_join "$(rel_join "$plan_root" "releases")" "v$version.md")
    if [[ ! -f "$path" ]]; then
      rel_error "no release record at $path"
      return 1
    fi
  else
    rel_list_records "$plan_root"
    n=${#REL_RECORD_PATHS[@]}
    if ((n == 0)); then
      rel_error "no release records under $(rel_join "$plan_root" "releases") — run \`aps release new <version>\`"
      return 1
    fi
    path="${REL_RECORD_PATHS[n - 1]}"
  fi

  if ! rel_parse_record "$path"; then
    rel_error "$REC_ERR"
    return 1
  fi
  rel_load_tree "$plan_root"

  printf 'Release v%s — %s\n' "$REC_VERSION" "${REC_STATUS:-(no Status row)}"
  printf 'Record:   %s\n' "$REC_PATH"
  printf 'Planning: %s   Cut: %s   Shipped: %s\n' "$(rel_dash "$REC_PLANNING")" "$(rel_dash "$REC_CUT")" "$(rel_dash "$REC_SHIP")"
  if [[ -z "$REC_PREVIOUS" ]]; then
    printf 'Previous: -   Tag: %s\n' "$(rel_dash "$REC_TAG")"
  else
    printf 'Previous: v%s   Tag: %s\n' "$REC_PREVIOUS" "$(rel_dash "$REC_TAG")"
  fi

  rel_build_scope
  for file in "${SCOPE_FILES[@]}"; do
    [[ -n "${REL_M_BY_FILE[$file]+x}" ]] || continue
    mi="${REL_M_BY_FILE[$file]}"
    local mc=0 mt=0 mr=0 mn=0 mx=0 held_before=${#held[@]} note
    for i in ${REL_FILE_ITEMS[$file]:-}; do
      mt=$((mt + 1))
      rel_item_life "$i"
      case "$REL_LIFE" in
        H) held+=("$i") ;;
        N) mn=$((mn + 1)); unshipped=$((unshipped + 1)) ;;
        X) mx=$((mx + 1)); closed=$((closed + 1)) ;;
        C) mc=$((mc + 1)); complete=$((complete + 1)) ;;
        R) mr=$((mr + 1)); releasable=$((releasable + 1)) ;;
        *) open=$((open + 1)) ;;
      esac
    done
    row_id+=("${REL_M_ID[mi]}")
    row_count+=("$mc/$mt complete")
    note="module: $(rel_dash "${REL_M_STATUS[mi]}")"
    if ((mr > 0)); then note+=", $mr awaiting closeout"; fi
    rel_extra_counts "$((${#held[@]} - held_before))" "$mn" "$mx"
    row_note+=("$note$REPLY")
  done
  # Items named directly but outside any scoped module still count.
  for i in "${SCOPE_ITEMS[@]}"; do
    if rel_in_scope_files "${REL_I_FILE[i]}"; then continue; fi
    rel_item_life "$i"
    case "$REL_LIFE" in
      H) held+=("$i") ;;
      N) unshipped=$((unshipped + 1)) ;;
      X) closed=$((closed + 1)) ;;
      C) complete=$((complete + 1)) ;;
      R) releasable=$((releasable + 1)) ;;
      *) open=$((open + 1)) ;;
    esac
  done

  printf '\n'
  if ((${#row_id[@]} == 0)); then
    printf 'Modules: none — this record names no module plans.\n'
    printf '  To map it to the plan tree, %s.\n' "$REL_NO_SCOPE_HINT"
  else
    printf 'Modules (%d):\n' "${#row_id[@]}"
    for i in "${!row_id[@]}"; do
      if ((${#row_id[i]} > width)); then width=${#row_id[i]}; fi
      if ((${#row_count[i]} > counts)); then counts=${#row_count[i]}; fi
    done
    for i in "${!row_id[@]}"; do
      printf '  '
      rel_pad "${row_id[i]}" "$width"
      printf '  '
      rel_pad "${row_count[i]}" "$counts"
      printf '  %s\n' "${row_note[i]}"
    done
  fi
  printf '\n'
  rel_extra_counts "${#held[@]}" "$unshipped" "$closed"
  printf 'Work items: %d in scope — %d Complete, %d awaiting closeout, %d open%s\n' \
    "$((complete + releasable + open + ${#held[@]} + unshipped + closed))" "$complete" "$releasable" "$open" "$REPLY"
  if ((releasable + unshipped > 0)); then
    printf 'Run `aps release close %s` to preview the closeout.\n' "$REC_VERSION"
  fi
  if ((${#SCOPE_UNRESOLVED[@]} > 0)); then
    local joined="" id
    for id in "${SCOPE_UNRESOLVED[@]}"; do
      joined+="${joined:+, }$id"
    done
    printf 'Unresolved: %s named but absent from the plan tree\n' "$joined"
  fi
  if ((${#held[@]} > 0)); then
    printf '\nHeld back from this release:\n'
    rel_print_held "${held[@]}"
  fi
  local w
  for w in "${REC_WARNINGS[@]}" "${SCOPE_WARNINGS[@]}"; do
    rel_warning "$w"
  done
  return 0
}

# --- aps release notes -----------------------------------------------------------------

cmd_release_notes() {
  local plan_root="$1" version="$2" path since="" since_days="" until_days="" prev_path
  local scoped=true file mi heading i date days label line
  local -a scope=() dated=() undated=() held=()
  local held_line
  rel_check_plans "$plan_root" || return 1
  version=$(rel_normalize_version "$version")
  path=$(rel_join "$(rel_join "$plan_root" "releases")" "v$version.md")
  if [[ ! -f "$path" ]]; then
    rel_error "no release record at $path — run \`aps release new $version\` first"
    return 1
  fi
  if ! rel_parse_record "$path"; then
    rel_error "$REC_ERR"
    return 1
  fi
  rel_load_tree "$plan_root"
  local rec_version="$REC_VERSION" rec_previous="$REC_PREVIOUS" rec_ship="$REC_SHIP"
  local -a rec_warnings=("${REC_WARNINGS[@]}")

  # Lower bound: the previous release's date from this record, else that
  # record's own shipped date. Without one, every dated Complete item counts.
  since="$REC_PREVIOUS_DATE"
  if [[ -z "$since" && -n "$rec_previous" ]]; then
    prev_path=$(rel_join "$(rel_join "$plan_root" "releases")" "v$rec_previous.md")
    local -a keep_links=("${REC_LINKS[@]}") keep_refs=("${REC_REFS[@]}") keep_items=("${REC_ITEMS[@]}")
    if [[ -f "$prev_path" ]] && rel_parse_record "$prev_path"; then
      since="$REC_SHIP"
    fi
    REC_LINKS=("${keep_links[@]}"); REC_REFS=("${keep_refs[@]}"); REC_ITEMS=("${keep_items[@]}")
  fi
  rel_civil_days "$since"; since_days="$REPLY"
  rel_civil_days "$rec_ship"; until_days="$REPLY"

  # Scope to the modules the record says shipped; a record fresh from the
  # template names none, so notes (read-only) falls back to the whole tree.
  rel_build_scope
  if ((${#SCOPE_FILES[@]} > 0)); then
    scope=("${SCOPE_FILES[@]}")
  else
    scoped=false
    scope=("${REL_M_FILE[@]}")
  fi

  for file in "${scope[@]}"; do
    [[ -n "${REL_M_BY_FILE[$file]+x}" ]] || continue
    mi="${REL_M_BY_FILE[$file]}"
    rel_module_label "$file"
    heading="$REPLY (${REL_M_ID[mi]})"
    for i in ${REL_FILE_ITEMS[$file]:-}; do
      held_line="- **${REL_I_ID[i]}:** ${REL_I_TITLE[i]} — until: ${REL_I_UNTIL[i]}"
      rel_item_life "$i"
      if [[ "$REL_LIFE" == H ]]; then held+=("$held_line"); fi
      [[ "$REL_LIFE" == C && "${REL_I_INTENT[i]}" != never ]] || continue
      rel_first_date "${REL_I_STATUS[i]}"
      date="$REPLY"
      if [[ -z "$date" ]]; then
        if [[ "${REL_I_INTENT[i]}" == hold ]]; then held+=("$held_line"); continue; fi
        undated+=("$heading"$'\037'"- **${REL_I_ID[i]}:** ${REL_I_TITLE[i]}")
        continue
      fi
      rel_civil_days "$date"; days="$REPLY"
      if [[ -n "$since_days" ]] && ((days <= since_days)); then continue; fi
      if [[ -n "$until_days" ]] && ((days > until_days)); then continue; fi
      if [[ "${REL_I_INTENT[i]}" == hold ]]; then held+=("$held_line"); continue; fi
      dated+=("$heading"$'\037'"- **${REL_I_ID[i]}:** ${REL_I_TITLE[i]} ($date)")
    done
  done

  if [[ -n "$rec_ship" ]]; then
    printf '## v%s — %s\n' "$rec_version" "$rec_ship"
  else
    printf '## v%s\n' "$rec_version"
  fi
  printf '\n'
  if [[ -n "$rec_previous" && -n "$since" ]]; then
    printf 'Complete work items since v%s (%s).\n' "$rec_previous" "$since"
  elif [[ -n "$rec_previous" ]]; then
    printf 'Complete work items since v%s.\n' "$rec_previous"
  else
    printf 'Complete work items to date.\n'
  fi

  if ((${#dated[@]} == 0 && ${#undated[@]} == 0)); then
    printf '\n_No Complete work items in scope._\n'
  fi
  local last=""
  if ((${#dated[@]} > 0)); then
    while IFS=$'\037' read -r label line; do
      if [[ "$label" != "$last" ]]; then
        printf '\n### %s\n\n' "$label"
        last="$label"
      fi
      printf '%s\n' "$line"
    done < <(printf '%s\n' "${dated[@]}" | sort)
  fi
  if ((${#undated[@]} > 0)); then
    printf '\n### Undated (verify manually)\n\n'
    printf '<!-- These items are Complete but carry no date, so they could not be filtered to this release window. -->\n'
    last=""
    while IFS=$'\037' read -r label line; do
      if [[ "$label" != "$last" ]]; then
        printf '\n**%s**\n\n' "$label"
        last="$label"
      fi
      printf '%s\n' "$line"
    done < <(printf '%s\n' "${undated[@]}" | sort)
  fi

  if ((${#held[@]} > 0)); then
    printf '\n### Held back (remove before publishing)\n\n'
    printf '%s\n' "${held[@]}" | sort
  fi

  if [[ "$scoped" == false ]]; then
    rel_warning "this record names no module plans, so notes cover the whole plan tree; $REL_NO_SCOPE_HINT"
  fi
  local w
  for w in "${rec_warnings[@]}" "${SCOPE_WARNINGS[@]}"; do
    rel_warning "$w"
  done
  return 0
}

# --- aps release close -------------------------------------------------------------------

# The evidence line stamped beside an advanced item.
rel_evidence_line() {
  local out="v$1 ($2"
  if [[ -n "$3" ]]; then out+=", tag \`$3\`"; fi
  out+=")"
  if [[ -n "$4" ]]; then out+=" — was $4"; fi
  REPLY="$out"
}

# Work out everything close would do into PLAN_* globals. Pure: writes
# nothing. Returns 1 with PLAN_ERR set on a fatal problem.
rel_plan_close() {
  local plans="$1" version="$2" tag_override="$3" has_tag="$4" date_override="$5" has_date="$6"
  local path i file idx kind module line col from mi all_terminal
  PLAN_ERR=""; PLAN_ADVANCES=(); PLAN_ROWS=(); PLAN_SKIPS=(); PLAN_WARNINGS=(); PLAN_HELD=()
  version=$(rel_normalize_version "$version")
  path=$(rel_join "$(rel_join "$plans" "releases")" "v$version.md")
  if [[ ! -f "$path" ]]; then
    PLAN_ERR="no release record at $path — run \`aps release new $version\` first"
    return 1
  fi
  if ! rel_parse_record "$path"; then
    PLAN_ERR="$REC_ERR"
    return 1
  fi
  rel_load_tree "$plans"

  PLAN_VERSION="$REC_VERSION"
  PLAN_RECORD="$REC_PATH"
  PLAN_STATUS="$REC_STATUS"
  if [[ "$has_tag" == true ]]; then PLAN_TAG="$tag_override"; else PLAN_TAG="$REC_TAG"; fi
  PLAN_WARNINGS=("${REC_WARNINGS[@]}")

  if [[ "$has_date" == true ]]; then
    rel_civil_days "$date_override"
    if [[ -z "$REPLY" ]] || ! rel_day_exists "$date_override"; then
      PLAN_ERR="--date $date_override is not a YYYY-MM-DD civil date"
      return 1
    fi
    PLAN_DATE="$date_override"
  elif [[ -n "$REC_SHIP" ]]; then
    PLAN_DATE="$REC_SHIP"
  else
    PLAN_DATE=$(orch_today)
    PLAN_WARNINGS+=("record carries no shipped date; stamping today ($PLAN_DATE) — override with --date")
  fi
  if [[ -z "$PLAN_TAG" ]]; then
    PLAN_WARNINGS+=("record carries no tag commit in its ship evidence; evidence will omit it — override with --tag")
  fi

  rel_build_scope
  PLAN_WARNINGS+=("${SCOPE_WARNINGS[@]}")
  PLAN_UNRESOLVED=("${SCOPE_UNRESOLVED[@]}")
  if ((${#SCOPE_ITEMS[@]} == 0)); then
    PLAN_WARNINGS+=("the record maps to no work items in this plan tree — nothing to close out; $REL_NO_SCOPE_HINT")
  fi

  # PLAN_ADVANCES / PLAN_SKIPS hold item indexes; PLAN_SKIP_REASON[idx].
  local -a adv=() skp=()
  PLAN_SKIP_REASON=(); PLAN_ADVANCED=()
  for i in "${SCOPE_ITEMS[@]}"; do
    rel_item_life "$i"
    case "$REL_LIFE" in
      H) PLAN_HELD+=("$i") ;;
      R|N)
        adv+=("${REL_I_ID[i]}"$'\037'"$i")
        PLAN_ADVANCED["${REL_I_FILE[i]}"$'\037'"${REL_I_ID[i]}"]=1
        ;;
      C)
        skp+=("${REL_I_ID[i]}"$'\037'"$i")
        PLAN_SKIP_REASON[$i]="already Complete"
        ;;
      *)
        skp+=("${REL_I_ID[i]}"$'\037'"$i")
        PLAN_SKIP_REASON[$i]="status '${REL_I_STATUS[i]:-(none)}' is not a release state"
        ;;
    esac
  done

  # A module row only advances when this closeout advanced items in it *and*
  # no item in it is unfinished. Touched files in sorted order.
  local -a touched=()
  if ((${#adv[@]} > 0)); then
    local entry
    while IFS= read -r file; do
      touched+=("$file")
    done < <(for entry in "${adv[@]}"; do printf '%s\n' "${REL_I_FILE[${entry#*$'\037'}]}"; done | sort -u)
  fi
  for file in "${touched[@]}"; do
    all_terminal=true
    for idx in ${REL_FILE_ITEMS[$file]:-}; do
      if [[ -n "${PLAN_ADVANCED["$file"$'\037'"${REL_I_ID[idx]}"]+x}" ]]; then continue; fi
      rel_lifecycle "${REL_I_STATUS[idx]}"
      if [[ "$REL_LIFE" != [CX] ]]; then all_terminal=false; break; fi
    done
    [[ "$all_terminal" == true ]] || continue
    [[ -n "${REL_M_BY_FILE[$file]+x}" ]] || continue
    mi="${REL_M_BY_FILE[$file]}"
    rel_lifecycle "${REL_M_STATUS[mi]}"
    [[ "$REL_LIFE" != [CX] ]] || continue
    [[ -r "$file" ]] || continue
    local cellout
    cellout=$(rel_awk "$REL_AWK_MODCELL" "$file")
    if [[ -n "$cellout" ]]; then
      IFS=$'\037' read -r line col from <<< "$cellout"
      PLAN_ROWS+=("module"$'\037'"${REL_M_ID[mi]}"$'\037'"$file"$'\037'"$line"$'\037'"$col"$'\037'"$from")
    fi
    local index_file="${REL_M_INDEX[mi]}"
    [[ -n "$index_file" && -r "$index_file" ]] || continue
    cellout=$(REL_INDEX="$index_file" REL_MODULE="$file" rel_awk "$REL_AWK_IDXCELL" "$index_file")
    if [[ -n "$cellout" ]]; then
      IFS=$'\037' read -r line col from <<< "$cellout"
      rel_lifecycle "$from"
      if [[ "$REL_LIFE" != [CX] ]]; then
        PLAN_ROWS+=("index"$'\037'"${REL_M_ID[mi]}"$'\037'"$index_file"$'\037'"$line"$'\037'"$col"$'\037'"$from")
      fi
    else
      PLAN_WARNINGS+=("$index_file has no row linking $file; its index status was left alone")
    fi
  done

  local entry
  if ((${#adv[@]} > 0)); then
    while IFS= read -r entry; do
      PLAN_ADVANCES+=("${entry#*$'\037'}")
    done < <(printf '%s\n' "${adv[@]}" | sort)
  fi
  if ((${#skp[@]} > 0)); then
    while IFS= read -r entry; do
      PLAN_SKIPS+=("${entry#*$'\037'}")
    done < <(printf '%s\n' "${skp[@]}" | sort)
  fi
  return 0
}

# Insert or replace "- **field:** value" right after an item's Status line.
rel_set_item_field() {
  local path="$1" id="$2" field="$3" value="$4" tmp trail rc=0
  tmp=$(mktemp) || { REPLY="cannot write $path: cannot create a temp file"; return 1; }
  trail=$(rel_trail "$path")
  REL_ID="$id" REL_FIELD="$field" REL_VALUE="$value" REL_TRAIL="$trail" \
    rel_awk "$REL_AWK_SETFIELD" "$path" > "$tmp" || rc=$?
  if ((rc == 3)); then
    rm -f "$tmp"
    REPLY="$id: no **Status:** line to anchor **$field:** in $path"
    return 1
  elif ((rc != 0)); then
    rm -f "$tmp"
    REPLY="cannot read $path"
    return 1
  fi
  cat "$tmp" > "$path"
  rm -f "$tmp"
}

# Replace a located table cell in a file (re-read after earlier rewrites).
rel_set_table_cell() {
  local path="$1" line="$2" col="$3" value="$4" tmp trail rc=0
  tmp=$(mktemp) || { REPLY="cannot write $path: cannot create a temp file"; return 1; }
  trail=$(rel_trail "$path")
  REL_LINE="$line" REL_COL="$col" REL_VALUE="$value" REL_TRAIL="$trail" \
    rel_awk "$REL_AWK_SETCELL" "$path" > "$tmp" || rc=$?
  if ((rc != 0)); then
    rm -f "$tmp"
    REPLY="$path: line $((line + 1)) vanished before the write"
    return 1
  fi
  cat "$tmp" > "$path"
  rm -f "$tmp"
}

# Apply a plan: item statuses and evidence first, then the table rows (whose
# cells are relocated against the rewritten files).
rel_apply_close() {
  local i file id to evidence row kind module rfile line col from cellout module_file other scratch
  local -A trails=()
  for i in "${PLAN_ADVANCES[@]}"; do
    file="${REL_I_FILE[i]}"
    [[ -n "${trails[$file]+x}" ]] || trails["$file"]=$(rel_trail "$file")
  done
  for i in "${PLAN_ADVANCES[@]}"; do
    file="${REL_I_FILE[i]}"; id="${REL_I_ID[i]}"
    to="Complete: $PLAN_DATE"
    rel_evidence_line "$PLAN_VERSION" "$PLAN_DATE" "$PLAN_TAG" "${REL_I_STATUS[i]}"
    evidence="$REPLY"
    # Rewrite a scratch copy, then copy it back over the original: that keeps
    # the file's mode (orch_rewrite_status renames a fresh temp file into
    # place), and orch_rewrite_status always ends the file with a newline,
    # whereas Rust's split/join keeps whatever the file had.
    scratch=$(mktemp) || { REPLY="cannot write $file: cannot create a temp file"; return 1; }
    cat "$file" > "$scratch"
    if ! orch_rewrite_status "$scratch" "$id" "$to" 2>/dev/null; then
      rm -f "$scratch"
      REPLY="Rewrite failed for $id in $file"
      return 1
    fi
    if [[ "${trails[$file]}" == 0 ]]; then
      rel_strip_final_newline "$scratch"
    fi
    cat "$scratch" > "$file"
    rm -f "$scratch"
    if [[ "${REL_I_INTENT[i]}" != never ]]; then
      rel_set_item_field "$file" "$id" "Released" "$evidence" || return 1
    fi
  done
  for row in "${PLAN_ROWS[@]}"; do
    IFS=$'\037' read -r kind module rfile line col from <<< "$row"
    if [[ "$kind" == module ]]; then
      cellout=$(rel_awk "$REL_AWK_MODCELL" "$rfile")
    else
      module_file=""
      for other in "${PLAN_ROWS[@]}"; do
        local okind omodule ofile
        IFS=$'\037' read -r okind omodule ofile _ <<< "$other"
        if [[ "$okind" == module && "$omodule" == "$module" ]]; then module_file="$ofile"; break; fi
      done
      cellout=$(REL_INDEX="$rfile" REL_MODULE="$module_file" rel_awk "$REL_AWK_IDXCELL" "$rfile")
    fi
    if [[ -z "$cellout" ]]; then
      REPLY="$rfile: the $kind Status cell for $module moved before the write"
      return 1
    fi
    IFS=$'\037' read -r line col from <<< "$cellout"
    rel_set_table_cell "$rfile" "$line" "$col" "Complete" || return 1
  done
}

# Drop exactly one trailing newline (restores a file that had none).
rel_strip_final_newline() {
  local path="$1" tmp
  tmp=$(mktemp) || return 0
  awk '{ if (NR > 1) printf "\n"; printf "%s", $0 }' "$path" > "$tmp" && cat "$tmp" > "$path"
  rm -f "$tmp"
}

cmd_release_close() {
  local plan_root="$1" version="$2" apply="$3" force="$4" tag="$5" has_tag="$6" date="$7" has_date="$8"
  local shipped=false i width=0 row kind module file line col from n complete=0 w
  rel_check_plans "$plan_root" || return 1
  if ! rel_plan_close "$plan_root" "$version" "$tag" "$has_tag" "$date" "$has_date"; then
    rel_error "$PLAN_ERR"
    return 1
  fi
  if rel_is_shipped "$PLAN_STATUS"; then shipped=true; fi

  printf 'Release v%s closeout — %s (%s)\n' "$PLAN_VERSION" "${PLAN_STATUS:-(no Status row)}" "$PLAN_RECORD"
  printf 'Release date: %s   Tag commit: %s\n' "$PLAN_DATE" "$(rel_dash "$PLAN_TAG")"
  if [[ "$apply" == true ]]; then
    printf 'Mode: apply — files will be written\n'
  else
    printf 'Mode: dry run — no files written\n'
  fi

  printf '\n'
  n=${#PLAN_ADVANCES[@]}
  if ((n == 0)); then
    if ((${#PLAN_HELD[@]} > 0)); then
      printf 'Advancing 0 work items — all merged work is held back.\n'
    else
      printf 'Advancing 0 work items — nothing is in a release state.\n'
    fi
  else
    printf 'Advancing %d work item(s):\n' "$n"
    for i in "${PLAN_ADVANCES[@]}"; do
      if ((${#REL_I_ID[i]} > width)); then width=${#REL_I_ID[i]}; fi
    done
    for i in "${PLAN_ADVANCES[@]}"; do
      rel_evidence_line "$PLAN_VERSION" "$PLAN_DATE" "$PLAN_TAG" "${REL_I_STATUS[i]}"
      printf '  '
      rel_pad "${REL_I_ID[i]}" "$width"
      printf '  %s  %s -> %s\n' "${REL_I_MOD[i]}" "${REL_I_STATUS[i]}" "Complete: $PLAN_DATE"
      if [[ "${REL_I_INTENT[i]}" == never ]]; then
        printf '    nothing to ship, so no Released line\n'
      else
        printf '    + - **Released:** %s\n' "$REPLY"
      fi
      printf '    in %s\n' "${REL_I_FILE[i]}"
    done
  fi

  if ((${#PLAN_ROWS[@]} > 0)); then
    printf '\nAdvancing %d status row(s):\n' "${#PLAN_ROWS[@]}"
    for row in "${PLAN_ROWS[@]}"; do
      IFS=$'\037' read -r kind module file line col from <<< "$row"
      printf '  '
      rel_pad "$kind" 6
      printf ' %s  %s -> Complete  (%s)\n' "$module" "$from" "$file"
    done
  fi

  if ((${#PLAN_HELD[@]} > 0)); then
    printf '\nHeld back %d work item(s) — status left as it is:\n' "${#PLAN_HELD[@]}"
    rel_print_held "${PLAN_HELD[@]}"
  fi

  if ((${#PLAN_SKIPS[@]} > 0)); then
    for i in "${PLAN_SKIPS[@]}"; do
      if [[ "${PLAN_SKIP_REASON[$i]}" == "already Complete" ]]; then complete=$((complete + 1)); fi
    done
    printf '\nSkipped %d work item(s) — %d already Complete:\n' "${#PLAN_SKIPS[@]}" "$complete"
    for i in "${PLAN_SKIPS[@]}"; do
      if [[ "${PLAN_SKIP_REASON[$i]}" != "already Complete" ]]; then
        printf '  %s: %s\n' "${REL_I_ID[i]}" "${PLAN_SKIP_REASON[$i]}"
      fi
    done
  fi

  if ((${#PLAN_UNRESOLVED[@]} > 0)); then
    printf '\nUnresolved %d work item(s) named by the record but absent from the plan tree:\n' "${#PLAN_UNRESOLVED[@]}"
    for i in "${PLAN_UNRESOLVED[@]}"; do
      printf '  %s\n' "$i"
    done
  fi

  for w in "${PLAN_WARNINGS[@]}"; do
    rel_warning "$w"
  done

  printf '\n'
  if [[ "$apply" != true ]]; then
    printf 'Dry run — no files changed. Re-run with --apply to advance %d item(s) and %d row(s).\n' \
      "${#PLAN_ADVANCES[@]}" "${#PLAN_ROWS[@]}"
    if [[ "$shipped" != true ]] && ((${#PLAN_ADVANCES[@]} > 0)); then
      rel_warning "record Status is '$(rel_dash "$PLAN_STATUS")', not Shipped/Released/Archived — --apply will refuse without --force"
    fi
    return 0
  fi

  if [[ "$shipped" != true && "$force" != true ]]; then
    rel_error "record Status is '$(rel_dash "$PLAN_STATUS")' — refusing to advance work items for a release that has not shipped (pass --force to override)"
    return 1
  fi
  if ((${#PLAN_ADVANCES[@]} == 0 && ${#PLAN_ROWS[@]} == 0)); then
    printf 'Nothing to apply — no files changed.\n'
    return 0
  fi
  if ! rel_apply_close; then
    rel_error "$REPLY"
    return 1
  fi
  printf 'Closeout complete — advanced %d work item(s) and %d status row(s) for v%s.\n' \
    "${#PLAN_ADVANCES[@]}" "${#PLAN_ROWS[@]}" "$PLAN_VERSION"
  return 0
}

# --- Dispatch -------------------------------------------------------------------------------

rel_usage() {
  cat <<'EOF'
Usage: aps release <command> [options]

Create, track, and close out release records under plans/releases/

Commands:
  new <version>       Create plans/releases/v<version>.md from the release template
  status [version]    Summarise work-item completion for a release (default: the newest)
  notes <version>     Draft markdown release notes from Complete items since the last release
  close <version>     Advance Merged/Released work items to Complete with release evidence

Options:
  --plans DIR         Plan root directory (default: plans)
  --strict            Fail when the project pins a different cli_version

close options:
  --apply             Write the changes (default: dry run)
  --dry-run           Preview only — never modify files (the default; wins over --apply)
  --force             Advance even when the record's Status is not Shipped/Released
  --tag SHA           Tag commit for the evidence line (default: from the record's prose)
  --date YYYY-MM-DD   Release date for the evidence line (default: the record's ship date)
EOF
}

cmd_release() {
  local -x LC_ALL=C
  local sub="${1:-}"
  case "$sub" in
    new|status|notes|close) shift ;;
    --help|-h|help)
      rel_usage
      return 0
      ;;
    "")
      rel_usage >&2
      return 2
      ;;
    *)
      rel_error "unrecognized subcommand '$sub'"
      rel_usage >&2
      return 2
      ;;
  esac

  local plan_root="" have_plans=false strict=false apply=false dry_run=false force=false
  local tag="" has_tag=false date="" has_date=false
  local -a positional=()
  local rel_seen_flags=" " flag
  while [[ $# -gt 0 ]]; do
    # clap rejects any repeated flag (exit 2, nothing written); match it.
    flag="${1%%=*}"
    case "$flag" in
      --plans|--tag|--date|--apply|--dry-run|--force|--strict)
        if [[ "$rel_seen_flags" == *" $flag "* ]]; then
          case "$flag" in
            --plans) rel_error "the argument '--plans <DIR>' cannot be used multiple times" ;;
            --tag) rel_error "the argument '--tag <SHA>' cannot be used multiple times" ;;
            --date) rel_error "the argument '--date <YYYY-MM-DD>' cannot be used multiple times" ;;
            *) rel_error "the argument '$flag' cannot be used multiple times" ;;
          esac
          return 2
        fi
        rel_seen_flags+="$flag "
        ;;
    esac
    case "$1" in
      --plans|--tag|--date)
        if [[ $# -lt 2 ]]; then
          rel_error "a value is required for '$1 <${1#--}>' but none was supplied"
          return 2
        fi
        case "$1" in
          --plans) plan_root="$2"; have_plans=true ;;
          --tag) tag="$2"; has_tag=true ;;
          --date) date="$2"; has_date=true ;;
        esac
        shift 2
        ;;
      --plans=*) plan_root="${1#--plans=}"; have_plans=true; shift ;;
      --tag=*) tag="${1#--tag=}"; has_tag=true; shift ;;
      --date=*) date="${1#--date=}"; has_date=true; shift ;;
      --strict) strict=true; shift ;;
      --apply|--dry-run|--force)
        if [[ "$sub" != close ]]; then
          rel_error "unexpected argument '$1' found"
          return 2
        fi
        case "$1" in
          --apply) apply=true ;;
          --dry-run) dry_run=true ;;
          --force) force=true ;;
        esac
        shift
        ;;
      --help|-h)
        rel_usage
        return 0
        ;;
      --)
        shift
        positional+=("$@")
        break
        ;;
      -?*)
        rel_error "unexpected argument '$1' found"
        return 2
        ;;
      *)
        positional+=("$1")
        shift
        ;;
    esac
  done
  if [[ "$sub" != close && ( "$has_tag" == true || "$has_date" == true ) ]]; then
    rel_error "unexpected argument found: --tag / --date apply to close only"
    return 2
  fi

  if [[ "$have_plans" != true ]]; then
    plan_root="$(aps_default_plans)"
    aps_check_cli_version "$strict"
  fi

  local version="${positional[0]:-}"
  if ((${#positional[@]} > 1)); then
    rel_error "unexpected argument '${positional[1]}' found"
    return 2
  fi
  if [[ "$sub" != status && ${#positional[@]} -eq 0 ]]; then
    rel_error "the following required arguments were not provided: <VERSION>"
    return 2
  fi

  case "$sub" in
    new) cmd_release_new "$plan_root" "$version" ;;
    status) cmd_release_status "$plan_root" "$version" ;;
    notes) cmd_release_notes "$plan_root" "$version" ;;
    close)
      # --dry-run is the default and always wins over --apply.
      if [[ "$dry_run" == true ]]; then apply=false; fi
      cmd_release_close "$plan_root" "$version" "$apply" "$force" "$tag" "$has_tag" "$date" "$has_date"
      ;;
  esac
}
