#
# APS release records: aps release new | status | notes | close (REL-005)
#
# PowerShell port of cli/src/release.rs. The Rust module is the contract:
# every subcommand prints the same stdout/stderr bytes, exits with the same
# code, and writes the same file bytes as the Rust binary and lib/release.sh
# (D-039), asserted by test/release-parity.sh over test/fixtures/release-*/.
#
# aps.ps1 has no orchestration layer (next / start / complete live only in
# Rust and bash), so this module carries everything release needs itself:
# plan-root traversal (next::plan_roots / orch_plan_roots), work-item parsing
# with *raw* status text (the release lifecycle states Merged / Released /
# Shipped are exactly what the closeout needs), and the status rewrite
# (orchestrate::rewrite_work_item, Status mode).
#
# Byte-exactness rules followed throughout:
#   - Files are read as raw bytes and decoded as UTF-8 (no BOM sniffing), and
#     written back as UTF-8 without a BOM. Rewrites split on LF only, so CRLF
#     files keep their CRs and a missing final newline stays missing, exactly
#     like Rust's split('\n') / join("\n").
#   - Parsing uses Rust's str::lines() semantics (CR of a CRLF stripped).
#   - stdout / stderr are written as raw UTF-8 bytes with LF line endings, so
#     neither the console code page nor the platform newline leaks in.
#   - Every string comparison is ordinal (PowerShell's -eq / StartsWith /
#     IndexOf default to case-insensitive or culture-aware matching).
#
# This file is pure ASCII on purpose: Windows PowerShell 5.1 reads a BOM-less
# script as ANSI, so every non-ASCII character is spelled as a [char] code.
#
# Module name note: lib/rules/Release.psm1 (the lint rules) shares the module
# name "Release", so bin/aps.ps1 imports this file only for "aps release".

$script:RelUtf8 = New-Object System.Text.UTF8Encoding($false)
$script:RelOrd = [System.StringComparison]::Ordinal
$script:RelEm = [string][char]0x2014
$script:RelSepChar = [System.IO.Path]::DirectorySeparatorChar
$script:RelOnWindows = ([int][System.IO.Path]::DirectorySeparatorChar -eq 92)
$script:RelOut = $null
$script:RelErr = $null

$script:RelNoScopeHint = 'add a markdown link to ../modules/<name>.aps.md (or an `**APS modules:** <name>` line) under ## What Ships'

# --- Output ---------------------------------------------------------------------

function Write-RelBytes {
    param([bool]$ToError, [string]$Text)
    $bytes = $script:RelUtf8.GetBytes($Text)
    if ($ToError) {
        if ($null -eq $script:RelErr) { $script:RelErr = [Console]::OpenStandardError() }
        $stream = $script:RelErr
    } else {
        if ($null -eq $script:RelOut) { $script:RelOut = [Console]::OpenStandardOutput() }
        $stream = $script:RelOut
    }
    $stream.Write($bytes, 0, $bytes.Length)
    $stream.Flush()
}

# println! / eprintln!: the text plus a bare LF.
function Write-RelOut { param([string]$Text = '') Write-RelBytes $false ($Text + "`n") }
function Write-RelErrLine { param([string]$Text) Write-RelBytes $true ($Text + "`n") }
function Write-RelError { param([string]$Text) Write-RelErrLine ('error: ' + $Text) }
function Write-RelWarning { param([string]$Text) Write-RelErrLine ('warning: ' + $Text) }

# --- String and path helpers -------------------------------------------------------

function Test-RelStarts { param([string]$S, [string]$P) return $S.StartsWith($P, $script:RelOrd) }
function Test-RelEnds { param([string]$S, [string]$P) return $S.EndsWith($P, $script:RelOrd) }
function Find-RelText { param([string]$S, [string]$P, [int]$From = 0) return $S.IndexOf($P, $From, $script:RelOrd) }

# Characters as Rust counts them (chars().count()): code points, so the low
# half of a surrogate pair does not count.
function Get-RelCharCount {
    param([string]$S)
    $n = 0
    foreach ($c in $S.ToCharArray()) { if (-not [char]::IsLowSurrogate($c)) { $n++ } }
    return $n
}

# str::len(): UTF-8 bytes.
function Get-RelByteCount { param([string]$S) return $script:RelUtf8.GetByteCount($S) }

# format!("{:<width$}"): pad to width characters.
function Format-RelPad {
    param([string]$S, [int]$Width)
    $len = Get-RelCharCount $S
    if ($len -ge $Width) { return $S }
    return $S + (' ' * ($Width - $len))
}

# str::to_ascii_lowercase.
function ConvertTo-RelAsciiLower {
    param([string]$S)
    return [regex]::Replace($S, '[A-Z]', { param($m) $m.Value.ToLowerInvariant() })
}

function Test-RelAsciiAlpha { param([char]$C) $i = [int]$C; return (($i -ge 65 -and $i -le 90) -or ($i -ge 97 -and $i -le 122)) }
function Test-RelAsciiDigit { param([char]$C) $i = [int]$C; return ($i -ge 48 -and $i -le 57) }
function Test-RelAsciiUpper { param([char]$C) $i = [int]$C; return ($i -ge 65 -and $i -le 90) }
function Test-RelAsciiLowerChar { param([char]$C) $i = [int]$C; return ($i -ge 97 -and $i -le 122) }
# char::is_alphanumeric (Unicode alphabetic or numeric).
function Test-RelAlnum { param([char]$C) return ([char]::IsLetterOrDigit($C) -or [char]::IsNumber($C)) }

# Path::join: no doubled separator after a trailing one.
function Join-RelPath {
    param([string]$Base, [string]$Child)
    if ($Base.Length -eq 0) { return $Child }
    $last = [int]$Base[$Base.Length - 1]
    if ($last -eq 47 -or ($script:RelOnWindows -and $last -eq 92)) { return $Base + $Child }
    return $Base + [string]$script:RelSepChar + $Child
}

function Get-RelLastSep {
    param([string]$Path)
    $k = $Path.LastIndexOf([char]'/')
    if ($script:RelOnWindows) { $k = [Math]::Max($k, $Path.LastIndexOf([char]'\')) }
    return $k
}

# Path::parent for the relative/absolute paths this module builds.
function Get-RelParent {
    param([string]$Path)
    $k = Get-RelLastSep $Path
    if ($k -lt 0) { return '' }
    if ($k -eq 0) { return $Path.Substring(0, 1) }
    $p = $Path.Substring(0, $k)
    while ($p.Length -gt 1 -and ($p.EndsWith('/', $script:RelOrd) -or ($script:RelOnWindows -and $p.EndsWith('\', $script:RelOrd)))) {
        $p = $p.Substring(0, $p.Length - 1)
    }
    return $p
}

function Get-RelFileName {
    param([string]$Path)
    return $Path.Substring((Get-RelLastSep $Path) + 1)
}

# Path::file_stem: the name up to its last '.', unless that dot leads the name.
function Get-RelFileStem {
    param([string]$Path)
    $name = Get-RelFileName $Path
    $k = $name.LastIndexOf([char]'.')
    if ($k -gt 0) { return $name.Substring(0, $k) }
    return $name
}

# parser::normalize_path: collapse . and .. lexically on '/'.
function ConvertTo-RelNormalPath {
    param([string]$Path)
    $abs = $Path.StartsWith('/', $script:RelOrd)
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($part in $Path.Split([char]'/')) {
        if ($part.Length -eq 0 -or $part -ceq '.') { continue }
        if ($part -ceq '..') {
            if ($out.Count -gt 0) {
                if ($out[$out.Count - 1] -cne '..') { $out.RemoveAt($out.Count - 1) }
                elseif (-not $abs) { $out.Add('..') }
            } elseif (-not $abs) { $out.Add('..') }
            continue
        }
        $out.Add($part)
    }
    $joined = [string]::Join('/', $out.ToArray())
    if ($abs) { return '/' + $joined }
    if ($joined.Length -eq 0) { return '.' }
    return $joined
}

function Test-RelIsFile { param([string]$Path) return ($Path.Length -gt 0 -and [System.IO.File]::Exists($Path)) }
function Test-RelIsDir { param([string]$Path) return ($Path.Length -gt 0 -and [System.IO.Directory]::Exists($Path)) }

# --- File I/O ----------------------------------------------------------------------

# fs::read_to_string: raw bytes as UTF-8 (a BOM is kept as U+FEFF, as Rust does).
function Read-RelText {
    param([string]$Path)
    return $script:RelUtf8.GetString([System.IO.File]::ReadAllBytes($Path))
}

# fs::write: UTF-8, no BOM, bytes exactly as given (truncates in place, so the
# file keeps its mode).
function Write-RelText {
    param([string]$Path, [string]$Text)
    [System.IO.File]::WriteAllBytes($Path, $script:RelUtf8.GetBytes($Text))
}

# str::lines(): split on LF, drop the CR of a CRLF, no empty last line for a
# trailing newline.
function Split-RelLines {
    param([string]$Text)
    $list = New-Object 'System.Collections.Generic.List[string]'
    if ($Text.Length -eq 0) { return ,$list }
    $parts = $Text.Split([char]10)
    $n = $parts.Length
    if ($parts[$n - 1].Length -eq 0) { $n-- }
    for ($i = 0; $i -lt $n; $i++) {
        $p = $parts[$i]
        if ($i -lt $parts.Length - 1 -and $p.Length -gt 0 -and [int]$p[$p.Length - 1] -eq 13) {
            $p = $p.Substring(0, $p.Length - 1)
        }
        $list.Add($p)
    }
    return ,$list
}

# PlanFile::load. Throws when the file cannot be read.
function Read-RelPlan {
    param([string]$Path)
    return ,(Split-RelLines (Read-RelText $Path))
}

# text.split('\n'): every piece, CRs and a final empty piece included.
function Split-RelRaw {
    param([string]$Text)
    $list = New-Object 'System.Collections.Generic.List[string]'
    foreach ($p in $Text.Split([char]10)) { $list.Add($p) }
    return ,$list
}

function Join-RelRaw {
    param($Lines)
    return [string]::Join("`n", $Lines.ToArray())
}

# --- Dates -------------------------------------------------------------------------

# Integer division truncating toward zero, as Rust's i64 '/'.
function Get-RelDiv { param([long]$A, [long]$B) return [long][Math]::Truncate([double]$A / [double]$B) }

# date::parse_civil_date: YYYY-MM-DD -> days since the epoch, or $null.
function ConvertTo-RelCivilDays {
    param([string]$Date)
    if ($null -eq $Date -or $Date.Length -ne 10) { return $null }
    foreach ($c in $Date.ToCharArray()) { if ([int]$c -gt 127) { return $null } }
    if ([int]$Date[4] -ne 45 -or [int]$Date[7] -ne 45) { return $null }
    $parts = @($Date.Substring(0, 4), $Date.Substring(5, 2), $Date.Substring(8, 2))
    foreach ($p in $parts) { if ($p -cnotmatch '\A[+-]?[0-9]+\z') { return $null } }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    [long]$y = [long]::Parse($parts[0], $inv)
    [long]$m = [long]::Parse($parts[1], $inv)
    [long]$d = [long]::Parse($parts[2], $inv)
    if ($m -lt 1 -or $m -gt 12 -or $d -lt 1 -or $d -gt 31) { return $null }
    if ($m -le 2) { $y = $y - 1 }
    if ($y -ge 0) { $era = Get-RelDiv $y 400 } else { $era = Get-RelDiv ($y - 399) 400 }
    $yoe = $y - $era * 400
    $mp = ($m + 9) % 12
    $doy = (Get-RelDiv (153 * $mp + 2) 5) + $d - 1
    $doe = $yoe * 365 + (Get-RelDiv $yoe 4) - (Get-RelDiv $yoe 100) + $doy
    return [long]($era * 146097 + $doe - 719468)
}

# release::day_exists: a shape-checked date names a real calendar day.
function Test-RelDayExists {
    param([string]$Date)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    [long]$y = [long]::Parse($Date.Substring(0, 4), $inv)
    [long]$m = [long]::Parse($Date.Substring(5, 2), $inv)
    [long]$d = [long]::Parse($Date.Substring(8, 2), $inv)
    $leap = (($y % 4 -eq 0 -and $y % 100 -ne 0) -or $y % 400 -eq 0)
    $days = 31
    if ($m -eq 2) { if ($leap) { $days = 29 } else { $days = 28 } }
    elseif ($m -eq 4 -or $m -eq 6 -or $m -eq 9 -or $m -eq 11) { $days = 30 }
    return ($d -le $days)
}

# date::today_utc_ymd (date -u +%Y-%m-%d).
function Get-RelToday {
    return [DateTime]::UtcNow.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
}

# Every YYYY-MM-DD in text, in order.
function Get-RelDates {
    param([string]$Text)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $i = 0
    while ($i + 10 -le $Text.Length) {
        if ([int]$Text[$i + 4] -ne 45) { $i++; continue }
        $w = $Text.Substring($i, 10)
        if ($null -ne (ConvertTo-RelCivilDays $w)) { $out.Add($w); $i += 10 } else { $i++ }
    }
    return ,$out
}

function Get-RelFirstDate {
    param([string]$Text)
    $d = Get-RelDates $Text
    if ($d.Count -gt 0) { return $d[0] }
    return ''
}

# --- Versions ----------------------------------------------------------------------

# release::normalize_version: v0.5.0 and 0.5.0 name the same release.
function ConvertTo-RelVersion {
    param([string]$Raw)
    $t = $Raw.Trim()
    if ($t.StartsWith('v', $script:RelOrd) -or $t.StartsWith('V', $script:RelOrd)) { $t = $t.Substring(1) }
    return $t
}

# part.parse::<u64>().unwrap_or(0)
function Get-RelU64 {
    param([string]$Part)
    [UInt64]$v = 0
    $style = [System.Globalization.NumberStyles]::AllowLeadingSign
    if ([UInt64]::TryParse($Part, $style, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return [UInt64]0
}

# version_key ordering: numeric components, then release > pre-release, then
# the ASCII-lower-cased pre-release text. Returns -1 / 0 / 1.
function Compare-RelVersion {
    param([string]$A, [string]$B)
    $seps = [char[]]@([char]'-', [char]'+')
    $ia = $A.IndexOfAny($seps); $ib = $B.IndexOfAny($seps)
    if ($ia -ge 0) { $acore = $A.Substring(0, $ia); $apre = $A.Substring($ia + 1) } else { $acore = $A; $apre = '' }
    if ($ib -ge 0) { $bcore = $B.Substring(0, $ib); $bpre = $B.Substring($ib + 1) } else { $bcore = $B; $bpre = '' }
    $an = $acore.Split([char]'.'); $bn = $bcore.Split([char]'.')
    $n = [Math]::Min($an.Length, $bn.Length)
    for ($i = 0; $i -lt $n; $i++) {
        $x = Get-RelU64 $an[$i]; $y = Get-RelU64 $bn[$i]
        if ($x -lt $y) { return -1 }
        if ($x -gt $y) { return 1 }
    }
    if ($an.Length -ne $bn.Length) { if ($an.Length -lt $bn.Length) { return -1 } else { return 1 } }
    if ($apre.Length -eq 0 -and $bpre.Length -gt 0) { return 1 }
    if ($apre.Length -gt 0 -and $bpre.Length -eq 0) { return -1 }
    $c = [string]::CompareOrdinal((ConvertTo-RelAsciiLower $apre), (ConvertTo-RelAsciiLower $bpre))
    if ($c -lt 0) { return -1 }
    if ($c -gt 0) { return 1 }
    return 0
}

function Get-RelReleasesDir { param([string]$Plans) return (Join-RelPath $Plans 'releases') }
function Get-RelRecordPath { param([string]$Plans, [string]$Version) return (Join-RelPath (Get-RelReleasesDir $Plans) ('v' + $Version + '.md')) }

# Every release record under <plans>/releases/, ascending by version (a stable
# sort over ordinal name order). Mirrors lint's release filename: v<digit>....md.
function Get-RelRecords {
    param([string]$Plans)
    $out = New-Object 'System.Collections.Generic.List[object]'
    $dir = Get-RelReleasesDir $Plans
    if (-not (Test-RelIsDir $dir)) { return ,$out }
    $names = New-Object 'System.Collections.Generic.List[string]'
    try {
        foreach ($entry in [System.IO.Directory]::GetFileSystemEntries($dir)) {
            $names.Add([System.IO.Path]::GetFileName($entry))
        }
    } catch { return ,$out }
    $sorted = $names.ToArray()
    [Array]::Sort($sorted, [StringComparer]::Ordinal)
    foreach ($name in $sorted) {
        if (-not (Test-RelEnds $name '.md')) { continue }
        $stem = $name.Substring(0, $name.Length - 3)
        if (-not (Test-RelStarts $stem 'v')) { continue }
        $rest = $stem.Substring(1)
        if ($rest.Length -eq 0 -or -not (Test-RelAsciiDigit $rest[0])) { continue }
        $rec = [pscustomobject]@{ Version = $rest; Path = (Join-RelPath $dir $name) }
        # Stable insertion by version.
        $j = $out.Count
        while ($j -gt 0 -and (Compare-RelVersion $out[$j - 1].Version $rest) -gt 0) { $j-- }
        $out.Insert($j, $rec)
    }
    return ,$out
}

# --- Markdown helpers ----------------------------------------------------------------

# A table row that carries no data: only '|', ':', '-' and spaces.
function Test-RelSepRow {
    param([string]$Line)
    if (-not $Line.StartsWith('|', $script:RelOrd)) { return $false }
    return ($Line -cmatch '\A[|:\- ]*\z')
}

# Two-column header-table lookup: | Target | v0.5.0 | -> v0.5.0.
function Get-RelHeaderField {
    param($Lines, [string]$Name)
    foreach ($line in $Lines) {
        if (-not $line.StartsWith('|', $script:RelOrd) -or (Test-RelSepRow $line)) { continue }
        $cells = $line.Split([char]'|')
        if ($cells.Length -lt 2) { continue }
        if ($cells[1].Trim() -cne $Name) { continue }
        if ($cells.Length -ge 3) { return $cells[2].Trim() }
    }
    return ''
}

# split('|') index of the cell whose text is name, for a table header row; -1.
function Get-RelHeaderColumn {
    param([string]$Line, [string]$Name)
    if (-not $Line.StartsWith('|', $script:RelOrd) -or (Test-RelSepRow $Line)) { return -1 }
    $cells = $Line.Split([char]'|')
    for ($k = 0; $k -lt $cells.Length; $k++) { if ($cells[$k].Trim() -ceq $Name) { return $k } }
    return -1
}

function Get-RelCell {
    param([string]$Line, [int]$Col)
    $cells = $Line.Split([char]'|')
    if ($Col -lt $cells.Length) { return $cells[$Col].Trim() }
    return ''
}

# Replace cell col (a split('|') index), keeping the cell's width when the new
# value is shorter.
function Set-RelCellText {
    param([string]$Line, [int]$Col, [string]$Value)
    $parts = $Line.Split([char]'|')
    if ($Col -eq 0 -or $Col -ge $parts.Length) { return $Line }
    $width = Get-RelCharCount $parts[$Col]
    $cell = ' ' + $Value + ' '
    $len = Get-RelCharCount $cell
    if ($len -lt $width) { $cell = $cell + (' ' * ($width - $len)) }
    $parts[$Col] = $cell
    return [string]::Join('|', $parts)
}

# Blank-line-separated blocks, lines trimmed and joined by a space.
function Get-RelProseBlocks {
    param($Lines)
    $blocks = New-Object 'System.Collections.Generic.List[string]'
    $cur = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in $Lines) {
        $t = $line.Trim()
        if ($t.Length -eq 0) {
            if ($cur.Count -gt 0) { $blocks.Add([string]::Join(' ', $cur.ToArray())); $cur.Clear() }
            continue
        }
        $cur.Add($t)
    }
    if ($cur.Count -gt 0) { $blocks.Add([string]::Join(' ', $cur.ToArray())) }
    return ,$blocks
}

# Backtick-quoted spans of text, in order.
function Get-RelBackticked {
    param([string]$Text)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $i = 0
    while ($i -lt $Text.Length) {
        if ([int]$Text[$i] -ne 96) { $i++; continue }
        $start = $i + 1
        $close = $Text.IndexOf([char]96, $start)
        if ($close -lt 0) { break }
        $out.Add($Text.Substring($start, $close - $start))
        $i = $close + 1
    }
    return ,$out
}

# A git object name: 7-40 hex digits.
function Test-RelSha {
    param([string]$Token)
    return ($Token.Length -ge 7 -and $Token.Length -le 40 -and $Token -cmatch '\A[0-9A-Fa-f]+\z')
}

# Each Date-row date paired with the lower-cased (...) label after it.
function Get-RelLabelledDates {
    param([string]$Row)
    $dates = Get-RelDates $Row
    $spans = New-Object 'System.Collections.Generic.List[object]'
    $cursor = 0
    foreach ($date in $dates) {
        $at = $Row.IndexOf($date, $cursor, $script:RelOrd)
        if ($at -ge 0) {
            $cursor = $at + $date.Length
            $spans.Add(@($($at + $date.Length), $date))
        }
    }
    $out = New-Object 'System.Collections.Generic.List[object]'
    for ($k = 0; $k -lt $spans.Count; $k++) {
        $after = [int]$spans[$k][0]
        $end = $Row.Length
        if ($k + 1 -lt $spans.Count) {
            $end = $Row.IndexOf([string]$spans[$k + 1][1], $script:RelOrd)
            if ($end -lt 0) { $end = $Row.Length }
        }
        $lo = [Math]::Min($after, $end); $hi = [Math]::Max($end, $after)
        $window = $Row.Substring($lo, $hi - $lo)
        $open = $window.IndexOf([char]'('); $close = $window.IndexOf([char]')')
        $label = ''
        if ($open -ge 0 -and $close -ge 0 -and $close -gt $open) {
            $label = $window.Substring($open + 1, $close - $open - 1).Trim().ToLowerInvariant()
        }
        $out.Add([pscustomobject]@{ Date = [string]$spans[$k][1]; Label = $label })
    }
    return ,$out
}

function Get-RelDateLabelled {
    param($Dates, [string]$Keyword)
    foreach ($d in $Dates) { if ($d.Label.Contains($Keyword)) { return $d.Date } }
    return ''
}

# Lines between an exact "## Section" line and the next "## " heading.
function Get-RelSection {
    param($Lines, [string]$Section)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $start = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) { if ($Lines[$i] -ceq $Section) { $start = $i; break } }
    if ($start -lt 0) { return ,$out }
    for ($i = $start + 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i].StartsWith('## ', $script:RelOrd)) { break }
        $out.Add($Lines[$i])
    }
    return ,$out
}

# Rust's {:?} for a str, as the bash port renders it.
function Format-RelDebug {
    param([string]$S)
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    foreach ($c in $S.ToCharArray()) {
        $i = [int]$c
        if ($i -eq 34) { [void]$sb.Append('\"') }
        elseif ($i -eq 92) { [void]$sb.Append('\\') }
        elseif ($i -eq 9) { [void]$sb.Append('\t') }
        elseif ($i -eq 13) { [void]$sb.Append('\r') }
        elseif ($i -eq 10) { [void]$sb.Append('\n') }
        elseif ($i -eq 0) { [void]$sb.Append('\0') }
        elseif ($i -lt 32 -or $i -eq 127) { [void]$sb.Append('\u{' + $i.ToString('x') + '}') }
        else { [void]$sb.Append($c) }
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

# --- The prose release record ------------------------------------------------------

# Tag commit from ship-evidence prose: the tag `v<version>` on `<sha>` phrasing
# first, then any block that mentions a tag and carries a hex object name.
function Find-RelTagCommit {
    param($Blocks, [string]$Version)
    $anchor = 'tag `v' + $Version + '`'
    foreach ($block in $Blocks) {
        $at = $block.IndexOf($anchor, $script:RelOrd)
        if ($at -lt 0) { continue }
        foreach ($t in (Get-RelBackticked $block.Substring($at + $anchor.Length))) { if (Test-RelSha $t) { return $t } }
    }
    foreach ($block in $Blocks) {
        $at = $block.ToLowerInvariant().IndexOf('tag', $script:RelOrd)
        if ($at -lt 0) { continue }
        foreach ($t in (Get-RelBackticked $block.Substring($at))) { if (Test-RelSha $t) { return $t } }
    }
    return ''
}

# Markdown link targets ending in .aps.md, resolved against base and
# normalised. Order-preserving, deduped, no disk access.
function Get-RelLinkTargets {
    param($Lines, [string]$Base)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($line in $Lines) {
        $rest = $line
        while ($true) {
            $open = $rest.IndexOf('](', $script:RelOrd)
            if ($open -lt 0) { break }
            $after = $rest.Substring($open + 2)
            $close = $after.IndexOf([char]')')
            if ($close -lt 0) { break }
            $target = $after.Substring(0, $close)
            $h = $target.IndexOf([char]'#')
            if ($h -ge 0) { $target = $target.Substring(0, $h) }
            $rest = $after.Substring($close + 1)
            if (-not (Test-RelEnds $target '.aps.md')) { continue }
            $resolved = ConvertTo-RelNormalPath ($Base + '/' + $target)
            if ($seen.Add($resolved)) { $out.Add($resolved) }
        }
    }
    return ,$out
}

# Link targets that name a file that really exists.
function Get-RelModuleLinks {
    param($Lines, [string]$Base)
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($link in (Get-RelLinkTargets $Lines $Base)) { if (Test-RelIsFile $link) { $out.Add($link) } }
    return ,$out
}

# Bare module names from the **APS module(s):** lines under ## What Ships:
# (...) asides and link targets dropped, every remaining lowercase word offered.
function Get-RelModuleRefs {
    param($Lines)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($block in (Get-RelProseBlocks $Lines)) {
        $at = $block.ToLowerInvariant().IndexOf('**aps module', $script:RelOrd)
        if ($at -lt 0) { continue }
        $colon = $block.Substring($at).IndexOf(':**', $script:RelOrd)
        if ($colon -lt 0) { continue }
        $text = $block.Substring($at + $colon + 3)
        $flat = New-Object System.Text.StringBuilder
        $depth = 0
        $i = 0
        while ($i -lt $text.Length) {
            $c = [int]$text[$i]; $i++
            if ($c -eq 40) { $depth++ }
            elseif ($c -eq 41) { if ($depth -gt 0) { $depth-- } }
            elseif ($c -eq 93) {
                if ($i -lt $text.Length -and [int]$text[$i] -eq 40) {
                    while ($i -lt $text.Length) { $inner = [int]$text[$i]; $i++; if ($inner -eq 41) { break } }
                }
            }
            elseif ($c -eq 91) { }
            elseif ($depth -eq 0) { [void]$flat.Append([char]$c) }
        }
        foreach ($token in ([regex]::Split($flat.ToString(), '[^A-Za-z0-9_-]'))) {
            $t = $token.Trim([char]'-')
            if ($t.Length -lt 3 -or $t -cmatch '[A-Z]' -or -not (Test-RelAsciiLowerChar $t[0])) { continue }
            if ($seen.Add($t)) { $out.Add($t) }
        }
    }
    return ,$out
}

# Work-item IDs named in prose, with MONO-007/008 and MONO-001...006 forms
# expanded. Prefix: 2+ uppercase letters; number: 2-4 digits.
function Get-RelNamedItems {
    param([string]$Text)
    $marks = @([string][char]0x2026, '...', '--', [string][char]0x2013, [string][char]0x2014)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $n = $Text.Length
    $i = 0
    while ($i -lt $n) {
        $c = [int]$Text[$i]
        if ($c -lt 65 -or $c -gt 90) { $i++; continue }
        $ls = $i
        while ($i -lt $n -and [int]$Text[$i] -ge 65 -and [int]$Text[$i] -le 90) { $i++ }
        $letters = $Text.Substring($ls, $i - $ls)
        if ($letters.Length -lt 2 -or $i -ge $n -or [int]$Text[$i] -ne 45) { continue }
        $ds = $i + 1
        $cur = $ds
        while ($cur -lt $n -and (Test-RelAsciiDigit $Text[$cur])) { $cur++ }
        $width = $cur - $ds
        if ($width -lt 2 -or $width -gt 4) { $i = [Math]::Max($cur, $i + 1); continue }
        $first = $Text.Substring($ds, $width)
        if ($seen.Add($letters + '-' + $first)) { $out.Add($letters + '-' + $first) }
        $i = $cur
        while ($i -lt $n -and [int]$Text[$i] -eq 47) {
            $peek = $i + 1
            while ($peek -lt $n -and (Test-RelAsciiDigit $Text[$peek])) { $peek++ }
            if ($peek -eq $i + 1) { break }
            $num = $Text.Substring($i + 1, $peek - $i - 1)
            $i = $peek
            [UInt32]$v = 0
            if (-not [UInt32]::TryParse($num, [System.Globalization.NumberStyles]::None, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { break }
            $id = $letters + '-' + $v.ToString([System.Globalization.CultureInfo]::InvariantCulture).PadLeft($width, [char]'0')
            if ($seen.Add($id)) { $out.Add($id) }
        }
        $mark = $null
        foreach ($m in $marks) { if ($i -le $n -and $Text.Substring($i).StartsWith($m, $script:RelOrd)) { $mark = $m; break } }
        if ($null -eq $mark) { continue }
        $after = $i + $mark.Length
        $peek = $after
        while ($peek -lt $n -and (Test-RelAsciiDigit $Text[$peek])) { $peek++ }
        if ($peek -eq $after) { continue }
        $last = $Text.Substring($after, $peek - $after)
        $i = $peek
        [UInt32]$from = 0; [UInt32]$to = 0
        $style = [System.Globalization.NumberStyles]::None
        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        if (-not [UInt32]::TryParse($first, $style, $inv, [ref]$from) -or -not [UInt32]::TryParse($last, $style, $inv, [ref]$to)) { continue }
        if ($to -le $from -or ($to - $from) -gt 200) { continue }
        for ([long]$k = [long]$from + 1; $k -le [long]$to; $k++) {
            $id = $letters + '-' + $k.ToString($inv).PadLeft($width, [char]'0')
            if ($seen.Add($id)) { $out.Add($id) }
        }
    }
    return ,$out
}

# The indented continuation lines of a wrapped "- **Field:** ..." bullet.
function Get-RelContinuation {
    param($Lines, [string]$Marker)
    $out = New-Object 'System.Collections.Generic.List[string]'
    $start = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) { if ($Lines[$i].Contains($Marker)) { $start = $i; break } }
    if ($start -lt 0) { return ,$out }
    for ($i = $start + 1; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        $t = $line.TrimStart()
        if ($t.Length -eq 0 -or $t.Length -eq $line.Length -or $t.StartsWith('- **', $script:RelOrd)) { break }
        $out.Add($line)
    }
    return ,$out
}

# release::parse_record. Returns a hashtable; Err is set when the file cannot
# be read or carries no release header table (lint R002).
function Read-RelRecord {
    param([string]$Path)
    $rec = @{
        Path = $Path; Version = ''; Status = ''; Previous = ''; PreviousDate = ''
        Planning = ''; Cut = ''; Ship = ''; Tag = ''; Err = $null
        Links = (New-Object 'System.Collections.Generic.List[string]')
        Refs = (New-Object 'System.Collections.Generic.List[string]')
        Items = (New-Object 'System.Collections.Generic.List[string]')
        Warnings = (New-Object 'System.Collections.Generic.List[string]')
    }
    try { $lines = Read-RelPlan $Path } catch {
        $rec.Err = "cannot read release record ${Path}: " + $_.Exception.Message
        return $rec
    }
    $target = Get-RelHeaderField $lines 'Target'
    $rec.Status = Get-RelHeaderField $lines 'Status'
    if ($target.Length -eq 0 -and $rec.Status.Length -eq 0) {
        $rec.Err = $Path + ': no release header table with Target and Status rows (lint R002) ' + $script:RelEm + ' cannot read this record as a release narrative'
        return $rec
    }
    if ($target.Length -eq 0) { $rec.Warnings.Add('header table has no Target row (lint R002); using the filename for the version') }
    if ($rec.Status.Length -eq 0) { $rec.Warnings.Add('header table has no Status row (lint R002)') }

    $fileVersion = ConvertTo-RelVersion (Get-RelFileStem $Path)
    if ($target.Length -eq 0) { $rec.Version = $fileVersion } else { $rec.Version = ConvertTo-RelVersion $target }
    if ($target.Length -gt 0 -and $fileVersion.Length -gt 0 -and $rec.Version -cne $fileVersion) {
        $rec.Warnings.Add('header table Target is v' + $rec.Version + ' but the filename says v' + $fileVersion)
    }

    $previous = Get-RelHeaderField $lines 'Previous release'
    $words = $previous.Split([char[]]$null, [System.StringSplitOptions]::RemoveEmptyEntries)
    $firstWord = ''
    if ($words.Length -gt 0) { $firstWord = $words[0] }
    $rec.Previous = ConvertTo-RelVersion $firstWord
    $rec.PreviousDate = Get-RelFirstDate $previous

    $dateRow = Get-RelHeaderField $lines 'Date'
    $dates = Get-RelLabelledDates $dateRow
    $unlabelled = ($dates.Count -gt 0)
    foreach ($d in $dates) { if ($d.Label.Length -gt 0) { $unlabelled = $false } }
    $ls = $rec.Status.ToLowerInvariant()
    $terminal = ($ls.StartsWith('shipped', $script:RelOrd) -or $ls.StartsWith('released', $script:RelOrd) -or $ls.StartsWith('archived', $script:RelOrd))

    $rec.Planning = Get-RelDateLabelled $dates 'planning'
    if ($rec.Planning.Length -eq 0 -and $unlabelled) { $rec.Planning = $dates[0].Date }
    $rec.Cut = Get-RelDateLabelled $dates 'cut'
    $rec.Ship = Get-RelDateLabelled $dates 'ship'
    if ($rec.Ship.Length -eq 0) { $rec.Ship = Get-RelDateLabelled $dates 'released' }
    if ($rec.Ship.Length -eq 0 -and $unlabelled -and $terminal) { $rec.Ship = $dates[$dates.Count - 1].Date }

    $blocks = Get-RelProseBlocks $lines
    foreach ($block in $blocks) {
        if ($block.ToLowerInvariant().StartsWith('ship evidence', $script:RelOrd)) {
            $d = Get-RelFirstDate $block
            if ($d.Length -gt 0) { $rec.Ship = $d }
            break
        }
    }
    if ($rec.Ship.Length -eq 0 -and $terminal -and $dates.Count -gt 0) {
        $rec.Warnings.Add("Status is '" + $rec.Status + "' but the Date row labels no date as shipped (" + (Format-RelDebug $dateRow) + ') ' + $script:RelEm + ' `close` needs --date')
    }
    $rec.Tag = Find-RelTagCommit $blocks $rec.Version

    $ships = Get-RelSection $lines '## What Ships'
    if ($ships.Count -eq 0) {
        $rec.Warnings.Add('no ## What Ships section (lint R004); scoping from the whole record instead')
        $ships = $lines
    }
    $base = Get-RelParent $Path
    $rec.Links = Get-RelModuleLinks $ships $base
    $rec.Refs = Get-RelModuleRefs $ships
    $rec.Items = Get-RelNamedItems ([string]::Join("`n", $ships.ToArray()))

    if ($rec.Links.Count -eq 0 -and $rec.Refs.Count -eq 0) {
        $related = Get-RelSection $lines '## Related'
        $specs = New-Object 'System.Collections.Generic.List[string]'
        foreach ($line in $related) { if ($line.Contains('**Module specs:**')) { $specs.Add($line) } }
        foreach ($line in (Get-RelContinuation $related '**Module specs:**')) { $specs.Add($line) }
        $rec.Links = Get-RelModuleLinks $specs $base
        if ($rec.Links.Count -gt 0) {
            $rec.Warnings.Add('## What Ships names no modules; scoped from the **Module specs:** list under ## Related instead')
        }
    }
    return $rec
}

# --- The plan tree ---------------------------------------------------------------------

# parser::resolve_child_plan_links: ## Child Plans links (first per line),
# resolved against the index's directory, normalised, existing files only.
function Get-RelChildPlanLinks {
    param([string]$IndexPath)
    $out = New-Object 'System.Collections.Generic.List[string]'
    try { $lines = Read-RelPlan $IndexPath } catch { return ,$out }
    $dir = Get-RelParent $IndexPath
    if ($dir.Length -eq 0) { $dir = '.' }
    $inSection = $false
    foreach ($line in $lines) {
        if ($line.StartsWith('## ', $script:RelOrd)) {
            $inSection = ($line.Substring(3).Trim() -ceq 'Child Plans')
            continue
        }
        if (-not $inSection) { continue }
        $open = $line.IndexOf('](', $script:RelOrd)
        if ($open -lt 0) { continue }
        $after = $line.Substring($open + 2)
        $close = $after.IndexOf([char]')')
        if ($close -lt 0) { continue }
        $resolved = ConvertTo-RelNormalPath ($dir + '/' + $after.Substring(0, $close))
        if (Test-RelIsFile $resolved) { $out.Add($resolved) }
    }
    return ,$out
}

# next::plan_roots / orch_plan_roots: the root plus every child root reachable
# through ## Child Plans, breadth first, deduped on normalised paths.
function Get-RelPlanRoots {
    param([string]$Start)
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    $queue = New-Object 'System.Collections.Generic.Queue[string]'
    $queue.Enqueue($Start)
    $roots = New-Object 'System.Collections.Generic.List[string]'
    while ($queue.Count -gt 0) {
        $root = $queue.Dequeue()
        if (-not $seen.Add((ConvertTo-RelNormalPath $root))) { continue }
        $roots.Add($root)
        $index = Join-RelPath $root 'index.aps.md'
        if (Test-RelIsFile $index) {
            foreach ($child in (Get-RelChildPlanLinks $index)) { $queue.Enqueue((Get-RelParent $child)) }
        }
    }
    return ,$roots
}

# parser::find_aps_files, *.aps.md only: recursive, symlinks neither followed
# nor reported, dotfiles skipped, sorted ordinally by path.
function Find-RelModuleFiles {
    param([string]$Dir)
    $files = New-Object 'System.Collections.Generic.List[string]'
    $stack = New-Object 'System.Collections.Generic.Stack[string]'
    $stack.Push($Dir)
    while ($stack.Count -gt 0) {
        $current = $stack.Pop()
        try { $entries = [System.IO.Directory]::GetFileSystemEntries($current) } catch { continue }
        foreach ($entry in $entries) {
            $name = [System.IO.Path]::GetFileName($entry)
            $path = Join-RelPath $current $name
            try { $attr = [System.IO.File]::GetAttributes($path) } catch { continue }
            if ($attr -band [System.IO.FileAttributes]::ReparsePoint) { continue }
            if ($attr -band [System.IO.FileAttributes]::Directory) { $stack.Push($path); continue }
            if ($name.StartsWith('.', $script:RelOrd)) { continue }
            if ($name.EndsWith('.aps.md', $script:RelOrd)) { $files.Add($path) }
        }
    }
    $arr = $files.ToArray()
    [Array]::Sort($arr, [StringComparer]::Ordinal)
    $sorted = New-Object 'System.Collections.Generic.List[string]'
    foreach ($f in $arr) { $sorted.Add($f) }
    return ,$sorted
}

# ^\| *ID *\|
function Test-RelIdHeader { param([string]$Line) return ($Line -cmatch '\A\| *ID *\|') }

# PlanFile::module_id: first cell of the first data row under "| ID |".
function Get-RelModuleId {
    param($Lines)
    $found = $false
    foreach ($line in $Lines) {
        if (-not $found) { if (Test-RelIdHeader $line) { $found = $true }; continue }
        if ($line.StartsWith('|', $script:RelOrd) -and $line -cmatch '\A[|:\- ]*\z') { continue }
        if ($line.StartsWith('|', $script:RelOrd)) { return (Get-RelCell $line 1) }
    }
    return ''
}

# PlanFile::status: the Status column of the "| ID |" metadata table.
function Get-RelModuleStatus {
    param($Lines)
    $col = -1
    foreach ($line in $Lines) {
        if ($col -lt 0) {
            if (Test-RelIdHeader $line) {
                $cells = $line.Split([char]'|')
                for ($k = 0; $k -lt $cells.Length; $k++) { if ($cells[$k].Trim() -ceq 'Status') { $col = $k; break } }
                if ($col -lt 0) { return '' }
            }
            continue
        }
        if (-not $line.StartsWith('|', $script:RelOrd) -or (Test-RelIdHeader $line)) { continue }
        if ($line -cmatch '\A[|:\- ]*\z') { continue }
        return (Get-RelCell $line $col)
    }
    return ''
}

# parser::parse_work_item_id: "### PREFIX-NNN: ..." -> PREFIX-NNN, or ''.
function Get-RelWorkItemId {
    param([string]$Line)
    if (-not $Line.StartsWith('### ', $script:RelOrd)) { return '' }
    $rest = $Line.Substring(4)
    $colon = $rest.IndexOf([char]':')
    if ($colon -lt 0) { return '' }
    $id = $rest.Substring(0, $colon)
    if ($id -cmatch '\A[A-Za-z]+-[0-9]+\z') { return $id }
    return ''
}

# parser::work_item_title: header text after the ID, with a trailing
# "<punct> Complete" marker cut off.
function Get-RelWorkItemTitle {
    param([string]$Header)
    if (-not $Header.StartsWith('### ', $script:RelOrd)) { return $Header }
    $rest = $Header.Substring(4)
    $colon = $rest.IndexOf([char]':')
    if ($colon -ge 0) { $title = $rest.Substring($colon + 1).TrimStart() } else { $title = $rest }
    $chars = $title.ToCharArray()
    $n = $chars.Length
    $i = 0
    while ($i -lt $n) {
        if ([char]::IsWhiteSpace($chars[$i])) {
            $ws = $i
            while ($i -lt $n -and [char]::IsWhiteSpace($chars[$i])) { $i++ }
            $ps = $i
            while ($i -lt $n -and -not (Test-RelAlnum $chars[$i]) -and -not [char]::IsWhiteSpace($chars[$i])) { $i++ }
            if ($i -gt $ps -and $i -lt $n -and [char]::IsWhiteSpace($chars[$i])) {
                $j = $i
                while ($j -lt $n -and [char]::IsWhiteSpace($chars[$j])) { $j++ }
                if ($title.Substring($j).StartsWith('Complete', $script:RelOrd)) { return $title.Substring(0, $ws) }
            }
            continue
        }
        $i++
    }
    return $title
}

# parser::field_value over an item's content: the value plus indented
# continuation lines (leading whitespace and "- " stripped), LF-joined.
function Get-RelFieldValue {
    param($Content, [string]$Field)
    $prefix = '- **' + $Field + ':**'
    $out = New-Object 'System.Collections.Generic.List[string]'
    $found = $false
    foreach ($line in $Content) {
        if (-not $found) {
            if ($line.StartsWith($prefix, $script:RelOrd)) {
                $rest = $line.Substring($prefix.Length).TrimStart()
                if ($rest.Length -gt 0) { $out.Add($rest) }
                $found = $true
            }
            continue
        }
        if ($line.StartsWith(' ', $script:RelOrd) -or $line.StartsWith("`t", $script:RelOrd)) {
            $t = $line.TrimStart()
            if ($t.Length -gt 0) {
                if ($t.StartsWith('- ', $script:RelOrd)) { $t = $t.Substring(2) }
                $out.Add($t)
                continue
            }
        }
        break
    }
    return [string]::Join("`n", $out.ToArray())
}

# Release lifecycle bucket of a raw status: R (Merged / Released / Shipped:
# awaiting closeout), C (Complete / Done), X (Superseded / Removed: closed
# without delivery) or O (anything else).
function Get-RelLifecycle {
    param([string]$Raw)
    $k = 0
    while ($k -lt $Raw.Length -and -not (Test-RelAsciiAlpha $Raw[$k])) { $k++ }
    $letters = $Raw.Substring($k)
    $lower = $letters.ToLowerInvariant()
    foreach ($state in @('merged', 'released', 'shipped')) {
        if ($lower.StartsWith($state, $script:RelOrd)) {
            if ($lower.Length -eq $state.Length) { return 'R' }
            $c = $lower[$state.Length]
            if (-not ((Test-RelAlnum $c) -or [int]$c -eq 95)) { return 'R' }
        }
    }
    if ($letters.StartsWith('Complete', $script:RelOrd) -or $letters.StartsWith('Done', $script:RelOrd)) { return 'C' }
    if ($letters.StartsWith('Superseded', $script:RelOrd) -or $letters.StartsWith('Removed', $script:RelOrd)) { return 'X' }
    return 'O'
}

# TreeItem::life: the bucket with the release intent (REL-006) applied to merged
# work: H (held back) or N (closes out, but nothing ships) instead of R.
function Get-RelItemLife {
    param($Item)
    $life = Get-RelLifecycle $Item.RawStatus
    if ($life -ceq 'R') {
        if ($Item.Intent -ceq 'hold') { return 'H' }
        if ($Item.Intent -ceq 'never') { return 'N' }
    }
    return $life
}

# parser::labelled_value: the first value of a field with its continuation
# lines, or $null. Names are compared without spaces or letter case.
function Get-RelLabelledValue {
    param($Content, [string]$Want)
    $blank = [char[]]@(' ', "`t")
    $out = $null
    foreach ($line in $Content) {
        if ($null -ne $out) {
            $t = $line.Trim($blank)
            if ($t.Length -eq 0 -or $line.TrimStart($blank).Length -eq $line.Length) { break }
            if ($t.StartsWith('- ', $script:RelOrd)) { $t = $t.Substring(2) }
            if ($out.Length -gt 0) { $out += ' ' }
            $out += $t
            continue
        }
        if (-not $line.StartsWith('- **', $script:RelOrd)) { continue }
        $body = $line.Substring(4)
        $at = $body.IndexOf('**', $script:RelOrd)
        if ($at -lt 0) { continue }
        $label = $body.Substring(0, $at)
        $rest = $body.Substring($at + 2)
        if ($label.EndsWith(':', $script:RelOrd)) { $label = $label.Substring(0, $label.Length - 1) }
        elseif ($rest.StartsWith(':', $script:RelOrd)) { $rest = $rest.Substring(1) }
        else { continue }
        $label = $label.Replace(' ', '').Replace("`t", '').ToLowerInvariant()
        if ($label -ceq $Want) { $out = $rest.Trim($blank) }
    }
    return $out
}

# parser::release_intent plus release::hold_until: Intent (candidate, hold or
# never) and Until, what a held item waits for. An unknown value counts as hold.
function Get-RelIntent {
    param($Content)
    $value = Get-RelLabelledValue $Content 'releaseintent'
    if ($null -eq $value) { return @{ Intent = 'candidate'; Until = '' } }
    $word = [regex]::Match($value.TrimStart([char[]]@(' ', "`t", '`', '*', '"')), '\A[A-Za-z0-9_-]+').Value
    $intent = $word.ToLowerInvariant()
    if ($intent -ceq 'candidate' -or $intent -ceq 'never') { return @{ Intent = $intent; Until = '' } }
    $until = Get-RelLabelledValue $Content 'holdcondition'
    if ([string]::IsNullOrEmpty($until)) {
        $until = 'no condition given'
        if ($intent -cne 'hold' -and $word.Length -gt 0) {
            $until += " ('" + $word + "' is not a known intent, so it counts as hold)"
        }
    }
    return @{ Intent = 'hold'; Until = $until }
}

# release::print_held: held items, sorted by ID.
function Write-RelHeld {
    param($Items)
    $width = 0
    foreach ($it in $Items) { $width = [Math]::Max($width, (Get-RelByteCount $it.Id)) }
    foreach ($it in (Sort-RelById $Items)) {
        Write-RelOut ('  ' + (Format-RelPad $it.Id $width) + '  ' + $it.Title)
        Write-RelOut ('    until: ' + $it.Until)
    }
}

# release::extra_counts: counts that appear only when there is something to count.
function Format-RelExtraCounts {
    param([int]$Held, [int]$Unshipped, [int]$Closed)
    $out = ''
    if ($Held -gt 0) { $out += ', ' + $Held + ' held' }
    if ($Unshipped -gt 0) { $out += ', ' + $Unshipped + ' with nothing to ship' }
    if ($Closed -gt 0) { $out += ', ' + $Closed + ' closed without delivery' }
    return $out
}

# A terminal suffix on a work-item header ("### X-001: Title -- Merged"), used
# only when the item has no Status field.
function Get-RelHeaderSuffix {
    param([string]$Header)
    $search = $Header
    $best = ''
    while ($true) {
        $em = $search.IndexOf($script:RelEm, $script:RelOrd)
        $dd = $search.IndexOf('--', $script:RelOrd)
        if ($em -ge 0 -and ($dd -lt 0 -or $em -le $dd)) { $at = $em; $dl = 1 }
        elseif ($dd -ge 0) { $at = $dd; $dl = 2 }
        else { return $best }
        $rest = $search.Substring($at + $dl).TrimStart([char]' ')
        if ((Get-RelLifecycle $rest) -cne 'O') { $best = $rest }
        $search = $search.Substring($at + $dl)
    }
}

# release::load_tree: every module plan and work item under every plan root,
# keeping raw status text.
function Read-RelTree {
    param([string]$Plans)
    $tree = @{
        Modules = (New-Object 'System.Collections.Generic.List[object]')
        Items = (New-Object 'System.Collections.Generic.List[object]')
    }
    foreach ($root in (Get-RelPlanRoots $Plans)) {
        $index = Join-RelPath $root 'index.aps.md'
        $indexFile = $null
        if (Test-RelIsFile $index) { $indexFile = ConvertTo-RelNormalPath $index }
        $moduleDir = Join-RelPath $root 'modules'
        if (-not (Test-RelIsDir $moduleDir)) { continue }
        foreach ($f in (Find-RelModuleFiles $moduleDir)) {
            try { $lines = Read-RelPlan $f } catch { continue }
            $file = ConvertTo-RelNormalPath $f
            $moduleId = Get-RelModuleId $lines
            if ($moduleId.Length -eq 0) {
                $stem = Get-RelFileStem $file
                while ($stem.EndsWith('.aps', $script:RelOrd)) { $stem = $stem.Substring(0, $stem.Length - 4) }
                $moduleId = $stem.ToUpperInvariant()
            }
            $tree.Modules.Add([pscustomobject]@{
                Id = $moduleId; File = $file; IndexFile = $indexFile; RawStatus = (Get-RelModuleStatus $lines)
            })
            # Fence mask (ISS-001): headers inside ``` / ~~~ blocks are examples.
            $mask = New-Object 'bool[]' $lines.Count
            $fence = $false
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($lines[$i].StartsWith('```', $script:RelOrd) -or $lines[$i].StartsWith('~~~', $script:RelOrd)) {
                    $fence = -not $fence; $mask[$i] = $true
                } else { $mask[$i] = $fence }
            }
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($mask[$i]) { continue }
                $id = Get-RelWorkItemId $lines[$i]
                if ($id.Length -eq 0) { continue }
                $content = New-Object 'System.Collections.Generic.List[string]'
                $plain = New-Object 'System.Collections.Generic.List[string]'
                for ($j = $i + 1; $j -lt $lines.Count; $j++) {
                    if (-not $mask[$j] -and ($lines[$j].StartsWith('## ', $script:RelOrd) -or $lines[$j].StartsWith('### ', $script:RelOrd))) { break }
                    $content.Add($lines[$j])
                    if (-not $mask[$j]) { $plain.Add($lines[$j]) }
                }
                $release = Get-RelIntent $plain
                $raw = Get-RelFieldValue $content 'Status'
                if ($raw.Length -eq 0) { $raw = Get-RelHeaderSuffix $lines[$i] }
                $tree.Items.Add([pscustomobject]@{
                    Id = $id; Title = (Get-RelWorkItemTitle $lines[$i]); File = $file; RawStatus = $raw; Module = $moduleId
                    Intent = $release.Intent; Until = $release.Until
                })
            }
        }
    }
    return $tree
}

function Find-RelModuleByFile {
    param($Tree, [string]$File)
    foreach ($m in $Tree.Modules) { if ($m.File -ceq $File) { return $m } }
    return $null
}

function Get-RelItemsIn {
    param($Tree, [string]$File)
    $out = New-Object 'System.Collections.Generic.List[object]'
    foreach ($it in $Tree.Items) { if ($it.File -ceq $File) { $out.Add($it) } }
    return ,$out
}

# plans/modules/monorepo.aps.md -> monorepo.
function Get-RelModuleLabel {
    param([string]$File)
    $name = Get-RelFileName $File
    while ($name.EndsWith('.aps.md', $script:RelOrd)) { $name = $name.Substring(0, $name.Length - 7) }
    return $name
}

# Tree::module_by_name: file stem, metadata ID, or a unique stem continuing at
# a '-' boundary. Ambiguity resolves to nothing.
function Find-RelModuleByName {
    param($Tree, [string]$Name)
    $name = $Name.Trim().ToLowerInvariant()
    if ($name.Length -eq 0) { return $null }
    foreach ($m in $Tree.Modules) { if ((Get-RelModuleLabel $m.File).ToLowerInvariant() -ceq $name) { return $m } }
    foreach ($m in $Tree.Modules) { if ($m.Id.ToLowerInvariant() -ceq $name) { return $m } }
    if ((Get-RelByteCount $name) -lt 4) { return $null }
    $boundary = $name + '-'
    $found = $null
    foreach ($m in $Tree.Modules) {
        if ((Get-RelModuleLabel $m.File).ToLowerInvariant().StartsWith($boundary, $script:RelOrd)) {
            if ($null -ne $found) { return $null }
            $found = $m
        }
    }
    return $found
}

# release::build_scope: what the record says shipped, resolved against the tree.
function Get-RelScope {
    param($Record, $Tree)
    $scope = @{
        Files = (New-Object 'System.Collections.Generic.List[string]')
        Items = (New-Object 'System.Collections.Generic.List[object]')
        Unresolved = (New-Object 'System.Collections.Generic.List[string]')
        Warnings = (New-Object 'System.Collections.Generic.List[string]')
    }
    $files = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($link in $Record.Links) {
        if ($null -ne (Find-RelModuleByFile $Tree $link)) {
            if ($files.Add($link)) { $scope.Files.Add($link) }
        } else {
            $scope.Warnings.Add($link + ' is linked as a module but is not a module plan in this tree')
        }
    }
    foreach ($name in $Record.Refs) {
        $m = Find-RelModuleByName $Tree $name
        if ($null -ne $m -and $files.Add($m.File)) { $scope.Files.Add($m.File) }
    }
    $prefixes = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($it in $Tree.Items) {
        $dash = $it.Id.IndexOf([char]'-')
        if ($dash -ge 0) { [void]$prefixes.Add($it.Id.Substring(0, $dash)) }
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($file in $scope.Files) {
        foreach ($it in (Get-RelItemsIn $Tree $file)) { if ($seen.Add($it.Id)) { $scope.Items.Add($it) } }
    }
    foreach ($id in $Record.Items) {
        # A prefix unknown to the tree is prose (ISO-8601), not a work item.
        $dash = $id.IndexOf([char]'-')
        if ($dash -lt 0 -or -not $prefixes.Contains($id.Substring(0, $dash))) { continue }
        $hit = $null
        foreach ($it in $Tree.Items) { if ($it.Id -ceq $id) { $hit = $it; break } }
        if ($null -ne $hit) {
            if ($seen.Add($hit.Id)) { $scope.Items.Add($hit) }
            if ((Get-RelItemLife $hit) -ceq 'H') {
                $scope.Warnings.Add('the record says ' + $id + ' ships, but its release intent holds it back')
            }
        } else {
            $scope.Unresolved.Add($id)
        }
    }
    return $scope
}

# --- Table cell locators ------------------------------------------------------------

# The metadata-table Status cell of a module plan: Line / Col / Value, or $null.
function Get-RelModuleStatusCell {
    param($Lines)
    $col = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        if ($col -lt 0) {
            if ((Get-RelHeaderColumn $line 'ID') -ge 0) {
                $c = Get-RelHeaderColumn $line 'Status'
                if ($c -ge 0) { $col = $c }
            }
            continue
        }
        if (-not $line.StartsWith('|', $script:RelOrd) -or (Test-RelSepRow $line)) { continue }
        return [pscustomobject]@{ Line = $i; Col = $col; Value = (Get-RelCell $line $col) }
    }
    return $null
}

# The Status cell of the index row linking module_file, column located by name
# from the nearest preceding header row.
function Get-RelIndexStatusCell {
    param($Lines, [string]$IndexPath, [string]$ModuleFile)
    $base = Get-RelParent $IndexPath
    if ($base.Length -eq 0) { $base = '.' }
    $col = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $line = $Lines[$i]
        $c = Get-RelHeaderColumn $line 'Status'
        if ($c -ge 0) { $col = $c; continue }
        if (-not $line.StartsWith('|', $script:RelOrd) -or (Test-RelSepRow $line)) { continue }
        $hit = $false
        foreach ($link in (Get-RelLinkTargets @($line) $base)) { if ($link -ceq $ModuleFile) { $hit = $true } }
        if (-not $hit) { continue }
        if ($col -lt 0) { return $null }
        return [pscustomobject]@{ Line = $i; Col = $col; Value = (Get-RelCell $line $col) }
    }
    return $null
}

# --- Work-item mutation ---------------------------------------------------------------

# ^- \*\*[A-Za-z][^*]*:\*\*
function Test-RelMetaLine {
    param([string]$Line)
    if (-not $Line.StartsWith('- **', $script:RelOrd)) { return $false }
    $body = $Line.Substring(4)
    $idx = $body.IndexOf(':**', $script:RelOrd)
    if ($idx -le 0) { return $false }
    $name = $body.Substring(0, $idx)
    return ((Test-RelAsciiAlpha $name[0]) -and -not $name.Contains('*'))
}

# ^[[:space:]]+[^[:space:]]
function Test-RelContinuation {
    param([string]$Line)
    $t = $Line.TrimStart()
    return ($t.Length -ne $Line.Length -and $t.Length -gt 0)
}

# orchestrate::flush_target, Status mode.
function Format-RelStatusBlock {
    param($Buffer, [string]$Value)
    $statusIdx = -1
    $lastMeta = -1
    for ($i = 0; $i -lt $Buffer.Count; $i++) {
        $line = $Buffer[$i]
        if ($line.StartsWith('- **Status:**', $script:RelOrd)) { $statusIdx = $i }
        if ((Test-RelMetaLine $line) -or ((Test-RelContinuation $line) -and $lastMeta -ge 0)) { $lastMeta = $i }
    }
    $statusLine = '- **Status:** ' + $Value
    $out = New-Object 'System.Collections.Generic.List[string]'
    if ($statusIdx -ge 0) {
        for ($i = 0; $i -lt $Buffer.Count; $i++) { if ($i -eq $statusIdx) { $out.Add($statusLine) } else { $out.Add($Buffer[$i]) } }
        return ,$out
    }
    if ($lastMeta -lt 0) { $lastMeta = $Buffer.Count - 1 }
    for ($i = 0; $i -le $lastMeta; $i++) { $out.Add($Buffer[$i]) }
    $out.Add($statusLine)
    for ($i = $lastMeta + 1; $i -lt $Buffer.Count; $i++) { $out.Add($Buffer[$i]) }
    return ,$out
}

# orchestrate::rewrite_work_item, Status mode: byte-preserving except for the
# edited line.
function Set-RelWorkItemStatus {
    param([string]$Path, [string]$Id, [string]$Value)
    try { $text = Read-RelText $Path } catch { throw ('Cannot rewrite: file not found: ' + $Path + ' (' + $_.Exception.Message + ')') }
    $header = '### ' + $Id + ':'
    $out = New-Object 'System.Collections.Generic.List[string]'
    $buffer = New-Object 'System.Collections.Generic.List[string]'
    $inTarget = $false
    foreach ($line in (Split-RelRaw $text)) {
        if ($line.StartsWith('### ', $script:RelOrd)) {
            if ($inTarget) { $out.AddRange((Format-RelStatusBlock $buffer $Value)); $buffer.Clear() }
            if ($line.StartsWith($header, $script:RelOrd)) {
                $inTarget = $true; $buffer.Clear(); $buffer.Add($line)
            } else {
                $inTarget = $false; $out.Add($line)
            }
            continue
        }
        if ($inTarget -and $line.StartsWith('## ', $script:RelOrd)) {
            $out.AddRange((Format-RelStatusBlock $buffer $Value)); $buffer.Clear()
            $inTarget = $false; $out.Add($line)
            continue
        }
        if ($inTarget) { $buffer.Add($line) } else { $out.Add($line) }
    }
    if ($inTarget) { $out.AddRange((Format-RelStatusBlock $buffer $Value)) }
    try { Write-RelText $Path (Join-RelRaw $out) } catch { throw ('Rewrite failed for ' + $Id + ' in ' + $Path + ': ' + $_.Exception.Message) }
}

# release::set_item_field: insert or replace "- **Field:** value" right after
# the item's Status line (and its indented continuation).
function Set-RelItemField {
    param([string]$Path, [string]$Id, [string]$Field, [string]$Value)
    try { $text = Read-RelText $Path } catch { throw ('cannot read ' + $Path + ': ' + $_.Exception.Message) }
    $header = '### ' + $Id + ':'
    $prefix = '- **' + $Field + ':**'
    $newLine = '- **' + $Field + ':** ' + $Value
    $out = New-Object 'System.Collections.Generic.List[string]'
    $inTarget = $false; $done = $false; $pending = $false
    foreach ($line in (Split-RelRaw $text)) {
        if ($pending) {
            $t = $line.TrimStart()
            if ($t.Length -gt 0 -and $t.Length -ne $line.Length) { $out.Add($line); continue }
            $out.Add($newLine); $pending = $false; $done = $true
        }
        if ($line.StartsWith('### ', $script:RelOrd)) {
            $inTarget = $line.StartsWith($header, $script:RelOrd)
            $out.Add($line); continue
        }
        if ($inTarget -and $line.StartsWith('## ', $script:RelOrd)) { $inTarget = $false; $out.Add($line); continue }
        if ($inTarget -and -not $done) {
            if ($line.StartsWith($prefix, $script:RelOrd)) { $out.Add($newLine); $done = $true; continue }
            if ($line.StartsWith('- **Status:**', $script:RelOrd)) { $out.Add($line); $pending = $true; continue }
        }
        $out.Add($line)
    }
    if ($pending) { $out.Add($newLine); $done = $true }
    if (-not $done) { throw ($Id + ': no **Status:** line to anchor **' + $Field + ':** in ' + $Path) }
    try { Write-RelText $Path (Join-RelRaw $out) } catch { throw ('cannot write ' + $Path + ': ' + $_.Exception.Message) }
}

# release::set_table_cell: replace a located cell, re-reading the file first.
function Set-RelTableCell {
    param([string]$Path, [int]$LineIndex, [int]$Col, [string]$Value)
    try { $text = Read-RelText $Path } catch { throw ('cannot read ' + $Path + ': ' + $_.Exception.Message) }
    $lines = Split-RelRaw $text
    if ($LineIndex -ge $lines.Count) { throw ($Path + ': line ' + ($LineIndex + 1) + ' vanished before the write') }
    $lines[$LineIndex] = Set-RelCellText $lines[$LineIndex] $Col $Value
    try { Write-RelText $Path (Join-RelRaw $lines) } catch { throw ('cannot write ' + $Path + ': ' + $_.Exception.Message) }
}

# --- aps release close plan --------------------------------------------------------------

# The evidence line stamped beside an advanced item.
function Format-RelEvidence {
    param([string]$Version, [string]$Date, [string]$Tag, [string]$From)
    $out = 'v' + $Version + ' (' + $Date
    if ($Tag.Length -gt 0) { $out += ', tag `' + $Tag + '`' }
    $out += ')'
    if ($From.Length -gt 0) { $out += ' ' + $script:RelEm + ' was ' + $From }
    return $out
}

# Stable insertion sort by Id, ordinal (Rust's sort_by over String::cmp).
# [Array]::Sort(keys, items, comparer) is avoided: PowerShell's overload
# resolution sorts the keys but leaves the items in place.
function Sort-RelById {
    param($List)
    $out = New-Object 'System.Collections.Generic.List[object]'
    foreach ($x in $List) {
        $j = $out.Count
        while ($j -gt 0 -and [string]::CompareOrdinal($out[$j - 1].Id, $x.Id) -gt 0) { $j-- }
        $out.Insert($j, $x)
    }
    return ,$out
}

# release::plan_close: everything close would do. Pure: writes nothing.
function Get-RelClosePlan {
    param([string]$Plans, [string]$Version, $TagOverride, $DateOverride)
    $version = ConvertTo-RelVersion $Version
    $path = Get-RelRecordPath $Plans $version
    if (-not (Test-RelIsFile $path)) {
        return @{ Err = ('no release record at ' + $path + ' ' + $script:RelEm + ' run `aps release new ' + $version + '` first') }
    }
    $record = Read-RelRecord $path
    if ($null -ne $record.Err) { return @{ Err = $record.Err } }
    $tree = Read-RelTree $Plans

    $plan = @{
        Err = $null; Version = $record.Version; Record = $record.Path; RecordStatus = $record.Status
        Date = ''; Tag = $record.Tag
        Advances = (New-Object 'System.Collections.Generic.List[object]')
        Rows = (New-Object 'System.Collections.Generic.List[object]')
        Skips = (New-Object 'System.Collections.Generic.List[object]')
        Held = (New-Object 'System.Collections.Generic.List[object]')
        Unresolved = (New-Object 'System.Collections.Generic.List[string]')
        Warnings = (New-Object 'System.Collections.Generic.List[string]')
    }
    if ($null -ne $TagOverride) { $plan.Tag = [string]$TagOverride }
    foreach ($w in $record.Warnings) { $plan.Warnings.Add($w) }

    if ($null -ne $DateOverride) {
        $d = [string]$DateOverride
        if ($null -eq (ConvertTo-RelCivilDays $d) -or -not (Test-RelDayExists $d)) {
            return @{ Err = ('--date ' + $d + ' is not a YYYY-MM-DD civil date') }
        }
        $plan.Date = $d
    } elseif ($record.Ship.Length -gt 0) {
        $plan.Date = $record.Ship
    } else {
        $today = Get-RelToday
        $plan.Warnings.Add('record carries no shipped date; stamping today (' + $today + ') ' + $script:RelEm + ' override with --date')
        $plan.Date = $today
    }
    if ($plan.Tag.Length -eq 0) {
        $plan.Warnings.Add('record carries no tag commit in its ship evidence; evidence will omit it ' + $script:RelEm + ' override with --tag')
    }

    $scope = Get-RelScope $record $tree
    foreach ($w in $scope.Warnings) { $plan.Warnings.Add($w) }
    foreach ($u in $scope.Unresolved) { $plan.Unresolved.Add($u) }
    if ($scope.Items.Count -eq 0) {
        $plan.Warnings.Add('the record maps to no work items in this plan tree ' + $script:RelEm + ' nothing to close out; ' + $script:RelNoScopeHint)
    }

    foreach ($item in $scope.Items) {
        $life = Get-RelItemLife $item
        if ($life -ceq 'H') {
            $plan.Held.Add($item)
        } elseif ($life -ceq 'R' -or $life -ceq 'N') {
            # Evidence stays empty when nothing ships.
            $evidence = ''
            if ($life -ceq 'R') { $evidence = Format-RelEvidence $plan.Version $plan.Date $plan.Tag $item.RawStatus }
            $plan.Advances.Add([pscustomobject]@{
                Id = $item.Id; Module = $item.Module; File = $item.File; From = $item.RawStatus
                To = ('Complete: ' + $plan.Date)
                Evidence = $evidence
            })
        } elseif ($life -ceq 'C') {
            $plan.Skips.Add([pscustomobject]@{ Id = $item.Id; Reason = 'already Complete' })
        } else {
            $shown = $item.RawStatus
            if ($shown.Length -eq 0) { $shown = '(none)' }
            $plan.Skips.Add([pscustomobject]@{ Id = $item.Id; Reason = ("status '" + $shown + "' is not a release state") })
        }
    }

    # A module row only advances when this closeout advanced items in it *and*
    # no item in it is unfinished. Touched files in ordinal order.
    $touchedSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
    foreach ($a in $plan.Advances) { [void]$touchedSet.Add($a.File) }
    $touched = New-Object 'string[]' $touchedSet.Count
    $touchedSet.CopyTo($touched)
    [Array]::Sort($touched, [StringComparer]::Ordinal)
    foreach ($file in $touched) {
        $advanced = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($a in $plan.Advances) { if ($a.File -ceq $file) { [void]$advanced.Add($a.Id) } }
        $allTerminal = $true
        foreach ($it in (Get-RelItemsIn $tree $file)) {
            if ($advanced.Contains($it.Id)) { continue }
            if ((Get-RelLifecycle $it.RawStatus) -cnotin @('C', 'X')) { $allTerminal = $false; break }
        }
        if (-not $allTerminal) { continue }
        $module = Find-RelModuleByFile $tree $file
        if ($null -eq $module) { continue }
        if ((Get-RelLifecycle $module.RawStatus) -cin @('C', 'X')) { continue }
        try { $moduleLines = Read-RelPlan $file } catch { continue }
        $cell = Get-RelModuleStatusCell $moduleLines
        if ($null -ne $cell) {
            $plan.Rows.Add([pscustomobject]@{ Kind = 'module'; Module = $module.Id; File = $file; Line = $cell.Line; Col = $cell.Col; From = $cell.Value; To = 'Complete' })
        }
        if ($null -eq $module.IndexFile) { continue }
        try { $indexLines = Read-RelPlan $module.IndexFile } catch { continue }
        $cell = Get-RelIndexStatusCell $indexLines $module.IndexFile $file
        if ($null -ne $cell) {
            if ((Get-RelLifecycle $cell.Value) -cnotin @('C', 'X')) {
                $plan.Rows.Add([pscustomobject]@{ Kind = 'index'; Module = $module.Id; File = $module.IndexFile; Line = $cell.Line; Col = $cell.Col; From = $cell.Value; To = 'Complete' })
            }
        } else {
            $plan.Warnings.Add($module.IndexFile + ' has no row linking ' + $file + '; its index status was left alone')
        }
    }

    $plan.Advances = Sort-RelById $plan.Advances
    $plan.Skips = Sort-RelById $plan.Skips
    return $plan
}

# Apply a plan: item statuses and evidence first, then the table rows (whose
# cells are relocated against the rewritten files). Throws on failure.
function Invoke-RelApplyClose {
    param($Plan)
    foreach ($a in $Plan.Advances) {
        Set-RelWorkItemStatus $a.File $a.Id $a.To
        if ($a.Evidence.Length -gt 0) { Set-RelItemField $a.File $a.Id 'Released' $a.Evidence }
    }
    foreach ($row in $Plan.Rows) {
        try { $lines = Read-RelPlan $row.File } catch { throw ('cannot re-read ' + $row.File + ': ' + $_.Exception.Message) }
        if ($row.Kind -ceq 'module') {
            $cell = Get-RelModuleStatusCell $lines
        } else {
            $moduleFile = ''
            foreach ($other in $Plan.Rows) { if ($other.Kind -ceq 'module' -and $other.Module -ceq $row.Module) { $moduleFile = $other.File; break } }
            $cell = Get-RelIndexStatusCell $lines $row.File $moduleFile
        }
        if ($null -eq $cell) { throw ($row.File + ': the ' + $row.Kind + ' Status cell for ' + $row.Module + ' moved before the write') }
        Set-RelTableCell $row.File $cell.Line $cell.Col $row.To
    }
}

# --- aps release new -------------------------------------------------------------------

# The fallback template: byte-identical to templates/release.template.md once
# the {U+XXXX} tokens are expanded (kept ASCII for Windows PowerShell 5.1).
# test/release-parity.sh guards the copy, as it does lib/release.sh's.
function Get-RelEmbeddedTemplate {
    $t = @'
<!-- APS: See docs/workflow.md {U+2192} "Release Narrative" for guidance -->
<!--
Filename: plans/releases/v[version].md  (e.g. v0.3.0.md, v1.2.0-beta.md)

A release narrative is richer than a CHANGELOG entry. CHANGELOG lists what
changed; the release doc tells the story of *why* this release is being
cut {U+2014} its theme, success criteria, risks, and a map back to the APS
modules that shipped it.

When to write one:
- You are cutting a release that bundles work across multiple modules.
- A release marks a strategic shift you want future you to find easily.
- Skip for tiny patch releases {U+2014} let CHANGELOG carry those.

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

**[Theme in 3-7 words]** {U+2014} one short paragraph capturing the narrative arc
of the release. What changed strategically? What new capability does this
unlock for users? Write the version of this you would want to see six
months from now when you have forgotten the details.

## What Ships

Group by area (module, surface, or user-facing capability {U+2014} whichever reads
best for this release). One table per area.

### [Area name] ([MODULE-ID(s) covered])

Short framing sentence about the area.

| Area         | Detail                                 |
| ------------ | -------------------------------------- |
| [Subsection] | One-line description of the capability |
| [Subsection] | Another capability                     |

**APS modules:** [MODULE-ID] (X/Y work items done), [MODULE-ID] ({U+2026})

### [Another area]

| Area | Detail |
| ---- | ------ |
| {U+2026}    | {U+2026}      |

## Success Criteria

How will we know this release is successful? Concrete, observable signals.

- [ ] [Criterion {U+2014} usually a user-visible outcome, sometimes a metric]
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
deferred {U+2014} protects against scope creep mid-cut.

- [Capability] {U+2014} deferred to v[next-version] because [reason]
- [Capability] {U+2014} moved to backlog; revisit when [condition]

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
short {U+2014} bullet points, not essays.

**What went well:**

- [Observation]

**What we would do differently:**

- [Observation]

**Surprises:**

- [Observation]
'@
    $t = $t.Replace("`r`n", "`n")
    $t = [regex]::Replace($t, '\{U\+([0-9A-F]{4})\}', { param($m) [string][char][Convert]::ToInt32($m.Groups[1].Value, 16) })
    return $t + "`n"
}

# release::render_template: drop the multi-line guidance comment, fill the
# header-table cells (width-preserving) and the [version] placeholders.
function Format-RelTemplate {
    param([string]$Template, [string]$Version, [string]$Previous, [string]$Today)
    $sb = New-Object System.Text.StringBuilder
    $skipping = $false
    foreach ($line in (Split-RelLines $Template)) {
        $t = $line.Trim()
        if ($t -ceq '<!--') { $skipping = $true; continue }
        if ($skipping) { if ($t -ceq '-->') { $skipping = $false }; continue }
        [void]$sb.Append($line).Append("`n")
    }
    $body = $sb.ToString().TrimStart([char]10)
    $plabel = $Previous
    if ($plabel.Length -eq 0) { $plabel = '[previous-version]' }
    $cells = @{
        'Target' = ('v' + $Version)
        'Previous release' = ('v' + $plabel)
        'Date' = ($Today + ' (planning), YYYY-MM-DD (shipped)')
    }
    $out = New-Object System.Text.StringBuilder
    foreach ($line in (Split-RelLines $body)) {
        $label = ''
        if ($line.StartsWith('|', $script:RelOrd) -and -not (Test-RelSepRow $line)) { $label = Get-RelCell $line 1 }
        $value = $null
        foreach ($k in @('Target', 'Previous release', 'Date')) { if ($label -ceq $k) { $value = $cells[$k] } }
        if ($null -ne $value) {
            $rendered = Set-RelCellText $line 2 $value
        } else {
            $rendered = $line.Replace('v[previous-version]', 'v' + $plabel).Replace('v[version]', 'v' + $Version).Replace('[version]', $Version)
        }
        [void]$out.Append($rendered).Append("`n")
    }
    return $out.ToString()
}

function Invoke-RelNew {
    param([string]$PlanRoot, [string]$Version)
    if (-not (Test-RelIsDir $PlanRoot)) { Write-RelError ('Path not found: ' + $PlanRoot); return 1 }
    $version = ConvertTo-RelVersion $Version
    if ($version.Length -eq 0 -or -not (Test-RelAsciiDigit $version[0])) {
        Write-RelError ("'" + $version + "' is not a version " + $script:RelEm + ' expected 0.6.0 or v0.6.0')
        return 1
    }
    $dir = Get-RelReleasesDir $PlanRoot
    $target = Get-RelRecordPath $PlanRoot $version
    if ([System.IO.File]::Exists($target) -or [System.IO.Directory]::Exists($target)) {
        Write-RelError ($target + ' already exists ' + $script:RelEm + ' refusing to overwrite a release record')
        return 1
    }

    # A project's own template wins; the scaffolded copy lives beside the
    # records as a dotfile, which aps lint skips.
    $local = Join-RelPath $dir '.release.template.md'
    $template = $null
    if (Test-RelIsFile $local) {
        try { $template = Read-RelText $local; $source = $local } catch { $template = $null }
    }
    if ($null -eq $template) {
        $template = Get-RelEmbeddedTemplate
        $source = 'templates/release.template.md (embedded)'
    }

    $previous = ''
    foreach ($r in (Get-RelRecords $PlanRoot)) {
        if ((Compare-RelVersion $r.Version $version) -lt 0) { $previous = $r.Version }
    }
    $today = Get-RelToday
    $body = Format-RelTemplate $template $version $previous $today

    try { [void][System.IO.Directory]::CreateDirectory($dir) } catch {
        Write-RelError ('cannot create ' + $dir + ': ' + $_.Exception.Message); return 1
    }
    try { Write-RelText $target $body } catch {
        Write-RelError ('cannot write ' + $target + ': ' + $_.Exception.Message); return 1
    }

    Write-RelOut ('Created ' + $target)
    Write-RelOut ('  from:     ' + $source)
    Write-RelOut ('  version:  v' + $version)
    if ($previous.Length -eq 0) { Write-RelOut '  previous: (none found)' } else { Write-RelOut ('  previous: v' + $previous) }
    Write-RelOut ('  planning: ' + $today)
    Write-RelOut 'Next: fill in ## Release Theme and ## What Ships, then `aps lint`.'
    return 0
}

function Format-RelDash { param([string]$Value) if ($Value.Length -eq 0) { return '-' }; return $Value }

# --- aps release status ------------------------------------------------------------------

function Invoke-RelStatus {
    param([string]$PlanRoot, $Version)
    if (-not (Test-RelIsDir $PlanRoot)) { Write-RelError ('Path not found: ' + $PlanRoot); return 1 }
    if ($null -ne $Version) {
        $v = ConvertTo-RelVersion ([string]$Version)
        $path = Get-RelRecordPath $PlanRoot $v
        if (-not (Test-RelIsFile $path)) { Write-RelError ('no release record at ' + $path); return 1 }
    } else {
        $records = Get-RelRecords $PlanRoot
        if ($records.Count -eq 0) {
            Write-RelError ('no release records under ' + (Get-RelReleasesDir $PlanRoot) + ' ' + $script:RelEm + ' run `aps release new <version>`')
            return 1
        }
        $path = $records[$records.Count - 1].Path
    }
    $record = Read-RelRecord $path
    if ($null -ne $record.Err) { Write-RelError $record.Err; return 1 }
    $tree = Read-RelTree $PlanRoot

    $shownStatus = $record.Status
    if ($shownStatus.Length -eq 0) { $shownStatus = '(no Status row)' }
    Write-RelOut ('Release v' + $record.Version + ' ' + $script:RelEm + ' ' + $shownStatus)
    Write-RelOut ('Record:   ' + $record.Path)
    Write-RelOut ('Planning: ' + (Format-RelDash $record.Planning) + '   Cut: ' + (Format-RelDash $record.Cut) + '   Shipped: ' + (Format-RelDash $record.Ship))
    $prev = '-'
    if ($record.Previous.Length -gt 0) { $prev = 'v' + $record.Previous }
    Write-RelOut ('Previous: ' + $prev + '   Tag: ' + (Format-RelDash $record.Tag))

    $scope = Get-RelScope $record $tree
    $complete = 0; $releasable = 0; $open = 0; $unshipped = 0; $closed = 0
    $held = New-Object 'System.Collections.Generic.List[object]'
    $rows = New-Object 'System.Collections.Generic.List[object]'
    foreach ($file in $scope.Files) {
        $module = Find-RelModuleByFile $tree $file
        if ($null -eq $module) { continue }
        $mc = 0; $mt = 0; $mr = 0; $mn = 0; $mx = 0; $heldBefore = $held.Count
        foreach ($it in (Get-RelItemsIn $tree $file)) {
            $mt++
            $life = Get-RelItemLife $it
            if ($life -ceq 'C') { $mc++; $complete++ }
            elseif ($life -ceq 'H') { $held.Add($it) }
            elseif ($life -ceq 'N') { $mn++; $unshipped++ }
            elseif ($life -ceq 'X') { $mx++; $closed++ }
            elseif ($life -ceq 'R') { $mr++; $releasable++ }
            else { $open++ }
        }
        $note = 'module: ' + (Format-RelDash $module.RawStatus)
        if ($mr -gt 0) { $note += ', ' + $mr + ' awaiting closeout' }
        $note += Format-RelExtraCounts ($held.Count - $heldBefore) $mn $mx
        $rows.Add([pscustomobject]@{ Id = $module.Id; Count = ([string]$mc + '/' + [string]$mt + ' complete'); Note = $note })
    }
    # Items named directly but outside any scoped module still count.
    foreach ($it in $scope.Items) {
        if ($scope.Files.Contains($it.File)) { continue }
        $life = Get-RelItemLife $it
        if ($life -ceq 'H') { $held.Add($it) }
        elseif ($life -ceq 'N') { $unshipped++ }
        elseif ($life -ceq 'X') { $closed++ }
        elseif ($life -ceq 'C') { $complete++ } elseif ($life -ceq 'R') { $releasable++ } else { $open++ }
    }

    Write-RelOut
    if ($rows.Count -eq 0) {
        Write-RelOut ('Modules: none ' + $script:RelEm + ' this record names no module plans.')
        Write-RelOut ('  To map it to the plan tree, ' + $script:RelNoScopeHint + '.')
    } else {
        Write-RelOut ('Modules (' + $rows.Count + '):')
        $width = 0; $counts = 0
        foreach ($r in $rows) {
            $width = [Math]::Max($width, (Get-RelByteCount $r.Id))
            $counts = [Math]::Max($counts, (Get-RelByteCount $r.Count))
        }
        foreach ($r in $rows) {
            Write-RelOut ('  ' + (Format-RelPad $r.Id $width) + '  ' + (Format-RelPad $r.Count $counts) + '  ' + $r.Note)
        }
    }
    $total = $complete + $releasable + $open + $held.Count + $unshipped + $closed
    Write-RelOut
    Write-RelOut ('Work items: ' + $total + ' in scope ' + $script:RelEm + ' ' + $complete + ' Complete, ' + $releasable + ' awaiting closeout, ' + $open + ' open' + (Format-RelExtraCounts $held.Count $unshipped $closed))
    if ($releasable + $unshipped -gt 0) {
        Write-RelOut ('Run `aps release close ' + $record.Version + '` to preview the closeout.')
    }
    if ($scope.Unresolved.Count -gt 0) {
        Write-RelOut ('Unresolved: ' + [string]::Join(', ', $scope.Unresolved.ToArray()) + ' named but absent from the plan tree')
    }
    if ($held.Count -gt 0) {
        Write-RelOut
        Write-RelOut 'Held back from this release:'
        Write-RelHeld $held
    }
    foreach ($w in $record.Warnings) { Write-RelWarning $w }
    foreach ($w in $scope.Warnings) { Write-RelWarning $w }
    return 0
}

# --- aps release notes -------------------------------------------------------------------

function Add-RelGroupLine {
    param($Groups, [string]$Heading, [string]$Line)
    if (-not $Groups.ContainsKey($Heading)) { $Groups[$Heading] = New-Object 'System.Collections.Generic.List[string]' }
    $Groups[$Heading].Add($Line)
}

# BTreeMap iteration: headings in ordinal order, each group's lines sorted.
function Write-RelGroups {
    param($Groups, [string]$Open, [string]$Close)
    $keys = New-Object 'string[]' $Groups.Count
    $Groups.Keys.CopyTo($keys, 0)
    [Array]::Sort($keys, [StringComparer]::Ordinal)
    foreach ($heading in $keys) {
        $items = $Groups[$heading].ToArray()
        [Array]::Sort($items, [StringComparer]::Ordinal)
        Write-RelOut
        Write-RelOut ($Open + $heading + $Close)
        Write-RelOut
        foreach ($item in $items) { Write-RelOut $item }
    }
}

function Invoke-RelNotes {
    param([string]$PlanRoot, [string]$Version)
    if (-not (Test-RelIsDir $PlanRoot)) { Write-RelError ('Path not found: ' + $PlanRoot); return 1 }
    $version = ConvertTo-RelVersion $Version
    $path = Get-RelRecordPath $PlanRoot $version
    if (-not (Test-RelIsFile $path)) {
        Write-RelError ('no release record at ' + $path + ' ' + $script:RelEm + ' run `aps release new ' + $version + '` first')
        return 1
    }
    $record = Read-RelRecord $path
    if ($null -ne $record.Err) { Write-RelError $record.Err; return 1 }
    $tree = Read-RelTree $PlanRoot

    # Lower bound: the previous release's date from this record, else that
    # record's own shipped date. Without one, every dated Complete item counts.
    $since = $record.PreviousDate
    if ($since.Length -eq 0 -and $record.Previous.Length -gt 0) {
        $previousPath = Get-RelRecordPath $PlanRoot $record.Previous
        if (Test-RelIsFile $previousPath) {
            $prevRecord = Read-RelRecord $previousPath
            if ($null -eq $prevRecord.Err) { $since = $prevRecord.Ship }
        }
    }
    $sinceDays = ConvertTo-RelCivilDays $since
    $untilDays = ConvertTo-RelCivilDays $record.Ship

    # Scope to the modules the record says shipped; a record fresh from the
    # template names none, so notes (read-only) falls back to the whole tree.
    $resolved = Get-RelScope $record $tree
    $scoped = ($resolved.Files.Count -gt 0)
    $scope = New-Object 'System.Collections.Generic.List[string]'
    if ($scoped) { foreach ($f in $resolved.Files) { $scope.Add($f) } }
    else { foreach ($m in $tree.Modules) { $scope.Add($m.File) } }

    $groups = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    $undated = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::Ordinal)
    $held = New-Object 'System.Collections.Generic.List[string]'
    foreach ($file in $scope) {
        $module = Find-RelModuleByFile $tree $file
        if ($null -eq $module) { continue }
        $heading = (Get-RelModuleLabel $file) + ' (' + $module.Id + ')'
        foreach ($it in (Get-RelItemsIn $tree $file)) {
            $heldLine = '- **' + $it.Id + ':** ' + $it.Title + ' ' + $script:RelEm + ' until: ' + $it.Until
            $life = Get-RelItemLife $it
            if ($life -ceq 'H') { $held.Add($heldLine); continue }
            if ($life -cne 'C' -or $it.Intent -ceq 'never') { continue }
            $date = Get-RelFirstDate $it.RawStatus
            if ($date.Length -eq 0) {
                if ($it.Intent -ceq 'hold') { $held.Add($heldLine); continue }
                Add-RelGroupLine $undated $heading ('- **' + $it.Id + ':** ' + $it.Title)
                continue
            }
            $days = ConvertTo-RelCivilDays $date
            if ($null -ne $days -and $null -ne $sinceDays -and $days -le $sinceDays) { continue }
            if ($null -ne $days -and $null -ne $untilDays -and $days -gt $untilDays) { continue }
            if ($it.Intent -ceq 'hold') { $held.Add($heldLine); continue }
            Add-RelGroupLine $groups $heading ('- **' + $it.Id + ':** ' + $it.Title + ' (' + $date + ')')
        }
    }

    if ($record.Ship.Length -gt 0) { Write-RelOut ('## v' + $record.Version + ' ' + $script:RelEm + ' ' + $record.Ship) }
    else { Write-RelOut ('## v' + $record.Version) }
    Write-RelOut
    if ($record.Previous.Length -gt 0 -and $since.Length -gt 0) { $window = 'since v' + $record.Previous + ' (' + $since + ')' }
    elseif ($record.Previous.Length -gt 0) { $window = 'since v' + $record.Previous }
    else { $window = 'to date' }
    Write-RelOut ('Complete work items ' + $window + '.')

    if ($groups.Count -eq 0 -and $undated.Count -eq 0) {
        Write-RelOut
        Write-RelOut '_No Complete work items in scope._'
    }
    Write-RelGroups $groups '### ' ''
    if ($undated.Count -gt 0) {
        Write-RelOut
        Write-RelOut '### Undated (verify manually)'
        Write-RelOut
        Write-RelOut '<!-- These items are Complete but carry no date, so they could not be filtered to this release window. -->'
        Write-RelGroups $undated '**' '**'
    }
    if ($held.Count -gt 0) {
        $lines = $held.ToArray()
        [Array]::Sort($lines, [StringComparer]::Ordinal)
        Write-RelOut
        Write-RelOut '### Held back (remove before publishing)'
        Write-RelOut
        foreach ($line in $lines) { Write-RelOut $line }
    }

    if (-not $scoped) {
        Write-RelWarning ('this record names no module plans, so notes cover the whole plan tree; ' + $script:RelNoScopeHint)
    }
    foreach ($w in $record.Warnings) { Write-RelWarning $w }
    foreach ($w in $resolved.Warnings) { Write-RelWarning $w }
    return 0
}

# --- aps release close -------------------------------------------------------------------

function Invoke-RelClose {
    param([string]$PlanRoot, [string]$Version, [bool]$Apply, [bool]$Force, $Tag, $Date)
    if (-not (Test-RelIsDir $PlanRoot)) { Write-RelError ('Path not found: ' + $PlanRoot); return 1 }
    $plan = Get-RelClosePlan $PlanRoot $Version $Tag $Date
    if ($null -ne $plan.Err) { Write-RelError $plan.Err; return 1 }

    $ls = $plan.RecordStatus.ToLowerInvariant()
    $shipped = ($ls.StartsWith('shipped', $script:RelOrd) -or $ls.StartsWith('released', $script:RelOrd) -or $ls.StartsWith('archived', $script:RelOrd))
    $shownStatus = $plan.RecordStatus
    if ($shownStatus.Length -eq 0) { $shownStatus = '(no Status row)' }

    Write-RelOut ('Release v' + $plan.Version + ' closeout ' + $script:RelEm + ' ' + $shownStatus + ' (' + $plan.Record + ')')
    Write-RelOut ('Release date: ' + $plan.Date + '   Tag commit: ' + (Format-RelDash $plan.Tag))
    if ($Apply) { Write-RelOut ('Mode: apply ' + $script:RelEm + ' files will be written') }
    else { Write-RelOut ('Mode: dry run ' + $script:RelEm + ' no files written') }

    Write-RelOut
    if ($plan.Advances.Count -eq 0) {
        $why = 'nothing is in a release state.'
        if ($plan.Held.Count -gt 0) { $why = 'all merged work is held back.' }
        Write-RelOut ('Advancing 0 work items ' + $script:RelEm + ' ' + $why)
    } else {
        Write-RelOut ('Advancing ' + $plan.Advances.Count + ' work item(s):')
        $width = 0
        foreach ($a in $plan.Advances) { $width = [Math]::Max($width, (Get-RelByteCount $a.Id)) }
        foreach ($a in $plan.Advances) {
            Write-RelOut ('  ' + (Format-RelPad $a.Id $width) + '  ' + $a.Module + '  ' + $a.From + ' -> ' + $a.To)
            if ($a.Evidence.Length -eq 0) { Write-RelOut '    nothing to ship, so no Released line' }
            else { Write-RelOut ('    + - **Released:** ' + $a.Evidence) }
            Write-RelOut ('    in ' + $a.File)
        }
    }

    if ($plan.Rows.Count -gt 0) {
        Write-RelOut
        Write-RelOut ('Advancing ' + $plan.Rows.Count + ' status row(s):')
        foreach ($row in $plan.Rows) {
            Write-RelOut ('  ' + (Format-RelPad $row.Kind 6) + ' ' + $row.Module + '  ' + $row.From + ' -> ' + $row.To + '  (' + $row.File + ')')
        }
    }

    if ($plan.Held.Count -gt 0) {
        Write-RelOut
        Write-RelOut ('Held back ' + $plan.Held.Count + ' work item(s) ' + $script:RelEm + ' status left as it is:')
        Write-RelHeld $plan.Held
    }

    if ($plan.Skips.Count -gt 0) {
        Write-RelOut
        $complete = 0
        foreach ($s in $plan.Skips) { if ($s.Reason -ceq 'already Complete') { $complete++ } }
        Write-RelOut ('Skipped ' + $plan.Skips.Count + ' work item(s) ' + $script:RelEm + ' ' + $complete + ' already Complete:')
        foreach ($s in $plan.Skips) {
            if ($s.Reason -cne 'already Complete') { Write-RelOut ('  ' + $s.Id + ': ' + $s.Reason) }
        }
    }

    if ($plan.Unresolved.Count -gt 0) {
        Write-RelOut
        Write-RelOut ('Unresolved ' + $plan.Unresolved.Count + ' work item(s) named by the record but absent from the plan tree:')
        foreach ($id in $plan.Unresolved) { Write-RelOut ('  ' + $id) }
    }

    foreach ($w in $plan.Warnings) { Write-RelWarning $w }

    Write-RelOut
    if (-not $Apply) {
        Write-RelOut ('Dry run ' + $script:RelEm + ' no files changed. Re-run with --apply to advance ' + $plan.Advances.Count + ' item(s) and ' + $plan.Rows.Count + ' row(s).')
        if (-not $shipped -and $plan.Advances.Count -gt 0) {
            Write-RelWarning ("record Status is '" + (Format-RelDash $plan.RecordStatus) + "', not Shipped/Released/Archived " + $script:RelEm + ' --apply will refuse without --force')
        }
        return 0
    }

    if (-not $shipped -and -not $Force) {
        Write-RelError ("record Status is '" + (Format-RelDash $plan.RecordStatus) + "' " + $script:RelEm + ' refusing to advance work items for a release that has not shipped (pass --force to override)')
        return 1
    }
    if ($plan.Advances.Count -eq 0 -and $plan.Rows.Count -eq 0) {
        Write-RelOut ('Nothing to apply ' + $script:RelEm + ' no files changed.')
        return 0
    }
    try { Invoke-RelApplyClose $plan } catch {
        Write-RelError $_.Exception.Message
        return 1
    }
    Write-RelOut ('Closeout complete ' + $script:RelEm + ' advanced ' + $plan.Advances.Count + ' work item(s) and ' + $plan.Rows.Count + ' status row(s) for v' + $plan.Version + '.')
    return 0
}

# --- Project config (config::default_plans / check_cli_version) ---------------------------

# The nearest directory at or above start holding .aps/config.yml, or $null.
function Find-RelProjectRoot {
    param([string]$Start)
    $dir = $Start
    while ($null -ne $dir -and $dir.Length -gt 0) {
        if ([System.IO.File]::Exists([System.IO.Path]::Combine($dir, '.aps', 'config.yml'))) { return $dir }
        $dir = [System.IO.Path]::GetDirectoryName($dir)
    }
    return $null
}

# config::read_top_scalar: a top-level "key: value", quotes trimmed.
function Get-RelConfigScalar {
    param([string]$Root, [string]$Key)
    try { $text = Read-RelText ([System.IO.Path]::Combine($Root, '.aps', 'config.yml')) } catch { $text = '' }
    foreach ($line in (Split-RelLines $text)) {
        if ($line.Length -gt 0 -and ([char]::IsWhiteSpace($line[0]) -or [int]$line[0] -eq 35)) { continue }
        $colon = $line.IndexOf([char]':')
        if ($colon -lt 0) { continue }
        if ($line.Substring(0, $colon).Trim() -cne $Key) { continue }
        $v = $line.Substring($colon + 1).Trim().Trim([char[]]@([char]'"', [char]"'")).Trim()
        if ($v.Length -gt 0) { return $v }
    }
    return $null
}

# APS_PLANS > the discovered project's plans_dir > plans.
function Get-RelDefaultPlans {
    param([string]$Cwd)
    if ($env:APS_PLANS) { return $env:APS_PLANS.TrimEnd([char]'/') }
    $root = Find-RelProjectRoot $Cwd
    if ($null -ne $root) {
        $plans = Get-RelConfigScalar $root 'plans_dir'
        if ($null -ne $plans) {
            $plans = $plans.TrimEnd([char]'/')
            if ($root -ceq $Cwd) { return $plans }
            return (Join-RelPath $root $plans)
        }
    }
    return 'plans'
}

# --- Dispatch ---------------------------------------------------------------------------

function Get-RelUsage {
    return @'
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
  --dry-run           Preview only {U+2014} never modify files (the default; wins over --apply)
  --force             Advance even when the record's Status is not Shipped/Released
  --tag SHA           Tag commit for the evidence line (default: from the record's prose)
  --date YYYY-MM-DD   Release date for the evidence line (default: the record's ship date)
'@.Replace("`r`n", "`n").Replace('{U+2014}', $script:RelEm) + "`n"
}

<#
.SYNOPSIS
    aps release new | status | notes | close. Returns the process exit code.
#>
function Invoke-ApsRelease {
    param([string[]]$Arguments)
    # .NET file APIs resolve relative paths against the process directory.
    $cwd = (Get-Location -PSProvider FileSystem).ProviderPath
    [System.Environment]::CurrentDirectory = $cwd

    $argv = @()
    if ($null -ne $Arguments) { $argv = @($Arguments) }
    $sub = ''
    if ($argv.Count -gt 0) { $sub = [string]$argv[0] }
    if (@('new', 'status', 'notes', 'close') -ccontains $sub) {
        $rest = @()
        if ($argv.Count -gt 1) { $rest = @($argv[1..($argv.Count - 1)]) }
    } elseif (@('--help', '-h', 'help') -ccontains $sub) {
        Write-RelBytes $false (Get-RelUsage); return 0
    } elseif ($sub.Length -eq 0) {
        Write-RelBytes $true (Get-RelUsage); return 2
    } else {
        Write-RelError ("unrecognized subcommand '" + $sub + "'")
        Write-RelBytes $true (Get-RelUsage)
        return 2
    }

    $planRoot = ''; $havePlans = $false; $strict = $false
    $apply = $false; $dryRun = $false; $force = $false
    $tag = $null; $date = $null
    $positional = New-Object 'System.Collections.Generic.List[string]'
    $i = 0
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    while ($i -lt $rest.Count) {
        $a = [string]$rest[$i]
        # clap rejects any repeated flag (exit 2, nothing written); match it.
        $flag = $a
        $eq = $a.IndexOf('=')
        if ($eq -gt 0) { $flag = $a.Substring(0, $eq) }
        if (@('--plans', '--tag', '--date', '--apply', '--dry-run', '--force', '--strict') -ccontains $flag) {
            if (-not $seen.Add($flag)) {
                $label = $flag
                if ($flag -ceq '--plans') { $label = '--plans <DIR>' }
                elseif ($flag -ceq '--tag') { $label = '--tag <SHA>' }
                elseif ($flag -ceq '--date') { $label = '--date <YYYY-MM-DD>' }
                Write-RelError ("the argument '" + $label + "' cannot be used multiple times")
                return 2
            }
        }
        if (@('--plans', '--tag', '--date') -ccontains $a) {
            if ($i + 1 -ge $rest.Count) {
                Write-RelError ("a value is required for '" + $a + ' <' + $a.Substring(2) + ">' but none was supplied")
                return 2
            }
            $v = [string]$rest[$i + 1]
            if ($a -ceq '--plans') { $planRoot = $v; $havePlans = $true }
            elseif ($a -ceq '--tag') { $tag = $v }
            else { $date = $v }
            $i += 2; continue
        }
        if ($a.StartsWith('--plans=', $script:RelOrd)) { $planRoot = $a.Substring(8); $havePlans = $true; $i++; continue }
        if ($a.StartsWith('--tag=', $script:RelOrd)) { $tag = $a.Substring(6); $i++; continue }
        if ($a.StartsWith('--date=', $script:RelOrd)) { $date = $a.Substring(7); $i++; continue }
        if ($a -ceq '--strict') { $strict = $true; $i++; continue }
        if (@('--apply', '--dry-run', '--force') -ccontains $a) {
            if ($sub -cne 'close') { Write-RelError ("unexpected argument '" + $a + "' found"); return 2 }
            if ($a -ceq '--apply') { $apply = $true } elseif ($a -ceq '--dry-run') { $dryRun = $true } else { $force = $true }
            $i++; continue
        }
        if ($a -ceq '--help' -or $a -ceq '-h') { Write-RelBytes $false (Get-RelUsage); return 0 }
        if ($a -ceq '--') {
            for ($j = $i + 1; $j -lt $rest.Count; $j++) { $positional.Add([string]$rest[$j]) }
            break
        }
        if ($a.Length -gt 1 -and $a.StartsWith('-', $script:RelOrd)) { Write-RelError ("unexpected argument '" + $a + "' found"); return 2 }
        $positional.Add($a)
        $i++
    }
    if ($sub -cne 'close' -and ($null -ne $tag -or $null -ne $date)) {
        Write-RelError 'unexpected argument found: --tag / --date apply to close only'
        return 2
    }

    if (-not $havePlans) {
        # main::resolve_plans: enforce the cli_version pin, then discover.
        $root = Find-RelProjectRoot $cwd
        if ($null -ne $root) {
            $pin = Get-RelConfigScalar $root 'cli_version'
            $cliVersion = Get-ApsCliVersion
            if ($null -ne $pin -and $pin -cne $cliVersion) {
                Write-RelWarning ('project pins cli_version ' + $pin + ' but this CLI is ' + $cliVersion)
                if ($strict -or $env:APS_STRICT -ceq '1' -or $env:APS_STRICT -ceq 'true') {
                    Write-RelErrLine ('aps release ' + $sub + ': cli_version mismatch under --strict')
                    return 2
                }
            }
        }
        $planRoot = Get-RelDefaultPlans $cwd
    }

    if ($positional.Count -gt 1) { Write-RelError ("unexpected argument '" + $positional[1] + "' found"); return 2 }
    if ($sub -cne 'status' -and $positional.Count -eq 0) {
        Write-RelError 'the following required arguments were not provided: <VERSION>'
        return 2
    }
    $version = $null
    if ($positional.Count -gt 0) { $version = $positional[0] }

    switch -CaseSensitive ($sub) {
        'new' { return (Invoke-RelNew $planRoot $version) }
        'status' { return (Invoke-RelStatus $planRoot $version) }
        'notes' { return (Invoke-RelNotes $planRoot $version) }
        'close' {
            # --dry-run is the default and always wins over --apply.
            return (Invoke-RelClose $planRoot $version ($apply -and -not $dryRun) $force $tag $date)
        }
    }
    return 2
}

Export-ModuleMember -Function Invoke-ApsRelease, Get-RelEmbeddedTemplate
