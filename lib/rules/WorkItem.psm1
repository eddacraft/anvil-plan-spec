#
# APS CLI Work Item Validation Rules
# Port of lib/rules/workitem.sh
#

# Dependencies (Output, Common) must be imported by the entry point.

# E005: Missing required work item fields (Intent, Expected Outcome, Validation)
function Test-E005RequiredFields {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine)
    $hasErrors = $false
    $content = Get-ApsWorkItemContent -FilePath $File -StartLine $ItemLine
    $contentText = $content -join "`n"

    # Terminal (completed) work items are commonly compacted to Status + a short
    # summary once shipped, with full Intent/Expected Outcome/Validation detail
    # preserved in version history. Exempt them from the required-field checks.
    # Items closed without delivery (Superseded, Removed) are exempt too.
    # Active states (Proposed/Ready/In Progress/Blocked/Draft/Deferred) are still checked.
    if ($contentText -match '(?im)^- \*\*Status:\*\*[ \t]*(done|complete|merged|released|shipped|superseded|removed)\b') {
        return $true
    }

    if ($contentText -cnotmatch '(?m)^- \*\*Intent:\*\*') {
        Add-ApsResult -Path $File -Type "error" -Code "E005" -Message "$ItemHeader`: Missing **Intent:** field" -Line "$ItemLine"
        $hasErrors = $true
    }
    if ($contentText -cnotmatch '(?m)^- \*\*Expected Outcome:\*\*') {
        Add-ApsResult -Path $File -Type "error" -Code "E005" -Message "$ItemHeader`: Missing **Expected Outcome:** field" -Line "$ItemLine"
        $hasErrors = $true
    }
    if ($contentText -cnotmatch '(?m)^- \*\*Validation:\*\*') {
        Add-ApsResult -Path $File -Type "error" -Code "E005" -Message "$ItemHeader`: Missing **Validation:** field" -Line "$ItemLine"
        $hasErrors = $true
    }
    return (-not $hasErrors)
}

# W001: Work item ID format check
function Test-W001IdFormat {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine)
    if ($ItemHeader -match '^### ([A-Za-z0-9-]+):') {
        $itemId = $Matches[1]
        if ($itemId -cnotmatch '^[A-Z]+-[0-9]{3}$') {
            Add-ApsResult -Path $File -Type "warning" -Code "W001" `
                -Message "Work item ID '$itemId' should match pattern PREFIX-NNN (e.g., AUTH-001)" -Line "$ItemLine"
        }
    }
}

# W003: Dependency references unknown task ID
# Resolves in-file first, then against the plan-tree index (cross-module
# dependencies and decision references are legitimate). Understands the
# cross-tree `<name>:<ID>` form: in federated scope, validates the prefix names
# a discovered child and the ID exists there; in isolation (named tree absent),
# treats it as an intentional external ref and stays silent so standalone
# children lint clean. (MONO-002)
function Test-W003Dependencies {
    param([string]$File, [int]$ItemLine, [string[]]$AllIds, [string[]]$TreeIds = @(), [hashtable]$ChildIds = @{})
    $content = Get-ApsWorkItemContent -FilePath $File -StartLine $ItemLine

    # Fence-aware (ISS-001): a fenced Dependencies lookalike is an example.
    $fence = $false
    foreach ($line in $content) {
        if ($line -match '^(```|~~~)') { $fence = -not $fence; continue }
        if ($fence) { continue }
        if ($line -match '^- \*\*Dependencies:\*\*') {
            # Keep any cross-tree `<name>:` prefix alongside bare IDs.
            $tokens = [regex]::Matches($line, '([a-z0-9][a-z0-9-]*:)?[A-Z]+-[0-9]{3}')
            foreach ($t in $tokens) {
                $tok = $t.Value
                if ($tok -like '*:*') {
                    # Cross-tree reference: resolve only when the named child is
                    # in scope; otherwise it is an intentional external ref and a
                    # standalone child must still lint clean (MONO-002 / D-003).
                    $cname = $tok.Split(':', 2)[0]
                    $cid = $tok.Split(':', 2)[1]
                    if ($ChildIds.ContainsKey($cname) -and @($ChildIds[$cname]).Count -gt 0) {
                        if ($cid -notin $ChildIds[$cname]) {
                            $depLine = Get-ApsLineNumber -FilePath $File -Pattern "Dependencies:.*$([regex]::Escape($tok))"
                            Add-ApsResult -Path $File -Type "warning" -Code "W003" `
                                -Message "Cross-tree dependency '$tok' not found in child '$cname'" -Line "$depLine"
                        }
                    }
                } else {
                    # Bare ID: resolve in-file first, then against the tree index.
                    if ($tok -notin $AllIds -and $tok -notin $TreeIds) {
                        $depLine = Get-ApsLineNumber -FilePath $File -Pattern "Dependencies:.*$([regex]::Escape($tok))"
                        Add-ApsResult -Path $File -Type "warning" -Code "W003" `
                            -Message "Dependency '$tok' not found in plan" -Line "$depLine"
                    }
                }
            }
            break
        }
    }
}

# W018: Terminal work item missing Validation in an active module
#
# E005 deliberately exempts terminal items from required fields (closeout
# compaction). But a Complete item with no Validation in a module that is
# still active is exactly the "overstated completion" risk DOGFOOD-002
# targets — the audit cannot verify it. Warning only; fully Complete modules
# are archives and stay exempt.
function Test-W018TerminalValidation {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine, [string]$ModuleStatus)

    # Skip when the whole module is terminal (archive compaction is sanctioned)
    if ($ModuleStatus -match '(?i)^(done|complete|merged|released|shipped|archived)') {
        return
    }

    $content = Get-ApsWorkItemContent -FilePath $File -StartLine $ItemLine
    $contentText = $content -join "`n"

    # Terminal status: an explicit Status field is authoritative; the
    # "— Complete <date>" header suffix only counts when no field is present
    $terminal = $false
    if ($contentText -match '(?im)^- \*\*Status:\*\*[ \t]*(\S.*)$') {
        if ($Matches[1] -match '(?i)^(done|complete|merged|released|shipped)\b') {
            $terminal = $true
        }
    } elseif ($ItemHeader -match '(?i)(—|--) *(done|complete|merged|released|shipped)\b') {
        $terminal = $true
    }
    if (-not $terminal) { return }

    if ($contentText -cnotmatch '(?m)^- \*\*Validation') {
        Add-ApsResult -Path $File -Type "warning" -Code "W018" `
            -Message "$ItemHeader`: Complete item has no Validation — completion cannot be audited" -Line "$ItemLine"
    }
}

# W024: Ready work item that still has Open questions (PROMO-001). Ready
# authorises execution, so the decision is owed first. Any value except None,
# N/A, or - on its own counts, and so does an empty field.
function Test-W024ReadyQuestions {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine)

    $fence = $false
    $plain = @(foreach ($line in (Get-ApsWorkItemContent -FilePath $File -StartLine $ItemLine)) {
        if ($line -match '^(```|~~~)') { $fence = -not $fence; continue }
        if (-not $fence) { $line }
    })

    $status = @($plain | Where-Object { $_ -cmatch '^- \*\*Status:\*\*' })
    if ($status.Count -eq 0 -or $status[0] -cnotmatch '^- \*\*Status:\*\*\s*Ready') { return }

    for ($i = 0; $i -lt $plain.Count; $i++) {
        if ($plain[$i] -notmatch '^- \*\*\s*open questions\s*(:\*\*|\*\*:)(.*)$') { continue }
        $value = $Matches[2].Trim().TrimEnd('.')
        $continued = ($i + 1 -lt $plain.Count) -and ($plain[$i + 1] -match '^[ \t]+\S')
        if ($continued -or $value -notin @('None', 'N/A', '-')) {
            Add-ApsResult -Path $File -Type "warning" -Code "W024" `
                -Message "$ItemHeader`: Ready with unresolved Open questions" -Line "$ItemLine"
            return
        }
    }
}

# An item's lines with ``` / ~~~ blocks removed (port of orch_plain_content).
function Get-ApsPlainContent {
    param([string]$File, [int]$ItemLine)
    $fence = $false
    @(foreach ($line in (Get-ApsWorkItemContent -FilePath $File -StartLine $ItemLine)) {
        if ($line -match '^(```|~~~)') { $fence = -not $fence; continue }
        if (-not $fence) { $line }
    })
}

# Value of a field, joined with its indented continuation lines (port of
# parser::field_value).
function Get-ApsFieldValue {
    param([string[]]$Content, [string]$Field)
    $prefix = "- **$Field`:**"
    $values = @()
    $found = $false
    foreach ($line in $Content) {
        if (-not $found) {
            if ($line.StartsWith($prefix, [StringComparison]::Ordinal)) {
                $found = $true
                $values += $line.Substring($prefix.Length).Trim()
            }
            continue
        }
        if ($line -notmatch '^[ \t]+\S') { break }
        $values += $line.Trim() -replace '^- ', ''
    }
    return (@($values | Where-Object { $_ }) -join "`n")
}

# Status of a work item, or '' when unknown (port of parser::item_status). The
# Status field wins; without one, the last header suffix such as "— Done" counts.
function Get-ApsItemStatus {
    param([string]$File, [object]$Item)
    $field = Get-ApsFieldValue -Content (Get-ApsPlainContent -File $File -ItemLine $Item.LineNumber) -Field 'Status'
    if ($field) {
        switch -Regex -CaseSensitive ($field) {
            '^[^A-Za-z]*(Complete|Done|Released|Shipped)' { return 'Complete' }
            '^[^A-Za-z]*(Superseded|Removed)' { return 'Superseded' }
            '^[^A-Za-z]*(Draft|Proposed)' { return 'Draft' }
            '^[^A-Za-z]*(Merged|In Progress|Ready|Blocked)' { return $Matches[1] }
        }
        return ''
    }
    $state = ''
    $rest = $Item.Header
    while ($rest -match '(—|--)') {
        $rest = $rest.Substring($rest.IndexOf($Matches[1], [StringComparison]::Ordinal) + $Matches[1].Length)
        switch -Regex ($rest) {
            '^ *(complete|done|released|shipped)(?![A-Za-z0-9_])' { $state = 'Complete' }
            '^ *merged(?![A-Za-z0-9_])' { $state = 'Merged' }
            '^ *(superseded|removed)(?![A-Za-z0-9_])' { $state = 'Superseded' }
        }
    }
    if ($state) { return $state }
    if ($Item.Header -cmatch 'Complete') { return 'Complete' }
    return 'Ready'
}

# IDs of work items closed without delivery, for W025. An ID also defined by an
# item in any other state is left out. (port of build_closed_ids)
function Get-ApsClosedIds {
    param([string[]]$Files)
    $closed = [System.Collections.Generic.HashSet[string]]::new()
    $open = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($file in $Files) {
        if (-not $file.EndsWith('.aps.md', [StringComparison]::Ordinal)) { continue }
        # Reading every item is slow, so skip files that cannot hold one.
        $mayClose = [bool](Select-String -LiteralPath $file -Pattern 'superseded|removed' -Quiet -ErrorAction SilentlyContinue)
        foreach ($item in (Get-ApsWorkItems -FilePath $file)) {
            $id = $item.Header.Substring(4, $item.Header.IndexOf(':') - 4)
            if ($mayClose -and (Get-ApsItemStatus -File $file -Item $item) -eq 'Superseded') { $null = $closed.Add($id) } else { $null = $open.Add($id) }
        }
    }
    return @($closed | Where-Object { -not $open.Contains($_) })
}

# W025: Ready or Draft work item that depends on one closed without delivery
# (CIB-017). Nothing will ever satisfy that dependency, so a person must re-point
# or close the item.
function Test-W025ClosedDependency {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine, [hashtable]$ChildIds = @{}, [string[]]$ClosedIds = @())
    if ($ClosedIds.Count -eq 0) { return }

    $item = [pscustomobject]@{ Header = $ItemHeader; LineNumber = $ItemLine }
    if ((Get-ApsItemStatus -File $File -Item $item) -notin @('Ready', 'Draft')) { return }

    $seen = @()
    $deps = Get-ApsFieldValue -Content (Get-ApsPlainContent -File $File -ItemLine $ItemLine) -Field 'Dependencies'
    foreach ($match in [regex]::Matches($deps, '([A-Za-z0-9][A-Za-z0-9-]*:)?[A-Z]+-[0-9]+')) {
        $token = $match.Value
        $id = $token
        if ($token.Contains(':')) {
            # A cross-tree reference counts only when that child is in scope (D-003).
            $child, $id = $token.Split(':', 2)
            if (-not $ChildIds.ContainsKey($child) -or $id -cnotin $ChildIds[$child]) { continue }
        }
        if ($id -cnotin $ClosedIds -or $token -cin $seen) { continue }
        $seen += $token
        Add-ApsResult -Path $File -Type "warning" -Code "W025" `
            -Message "$ItemHeader`: depends on '$token', which was closed without delivery" -Line "$ItemLine"
    }
}

# W026: Blocked work item that does not say why (CIB-019). A date on its own is
# not a reason; #42 is, because it names an issue.
function Test-W026BlockedReason {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine)
    $status = Get-ApsFieldValue -Content (Get-ApsPlainContent -File $File -ItemLine $ItemLine) -Field 'Status'
    if ($status -cnotmatch '(?s)^[^A-Za-z]*Blocked(.*)$') { return }
    if ($Matches[1] -notmatch '[^\s0-9!"$-/:-@\[-`{-~—–…]') {
        Add-ApsResult -Path $File -Type "warning" -Code "W026" `
            -Message "$ItemHeader`: Blocked with no reason" -Line "$ItemLine"
    }
}

# First value of a field with its continuation lines, or $null (port of
# parser::labelled_value). Names are compared without spaces or letter case.
function Get-ApsLabelledValue {
    param([string[]]$Content, [string]$Want)
    $value = $null
    foreach ($line in $Content) {
        if ($null -ne $value) {
            if ($line -notmatch '^[ \t]' -or -not $line.Trim(' ', "`t")) { break }
            $value = "$value $($line.Trim(' ', "`t") -replace '^- ', '')".TrimStart(' ')
            continue
        }
        if ($line -cnotmatch '^- \*\*(.*?)\*\*(.*)$') { continue }
        $label = $Matches[1]
        $rest = $Matches[2]
        if ($label.EndsWith(':')) { $label = $label.Substring(0, $label.Length - 1) }
        elseif ($rest.StartsWith(':')) { $rest = $rest.Substring(1) }
        else { continue }
        if (($label -replace '[ \t]', '').ToLowerInvariant() -ceq $Want) { $value = $rest.Trim(' ', "`t") }
    }
    return $value
}

# W028: a release hold with nothing to lift it, or an intent the tools do not know
# and so treat as a hold (REL-006).
function Test-W028ReleaseIntent {
    param([string]$File, [string]$ItemHeader, [int]$ItemLine)
    $content = Get-ApsPlainContent -File $File -ItemLine $ItemLine
    $value = Get-ApsLabelledValue -Content $content -Want 'releaseintent'
    if ($null -eq $value) { return }

    $word = [regex]::Match($value, '\A[ \t`*"]*([A-Za-z0-9_-]*)').Groups[1].Value
    if ($word -notin @('candidate', 'hold', 'never')) {
        $problem = "Release intent '$word' is not candidate, hold, or never, so it counts as hold"
    } elseif ($word -eq 'hold' -and -not (Get-ApsLabelledValue -Content $content -Want 'holdcondition')) {
        $problem = 'Release intent is hold with no Hold condition'
    } else { return }
    Add-ApsResult -Path $File -Type "warning" -Code "W028" -Message "$ItemHeader`: $problem" -Line "$ItemLine"
}

# Lint all work items in a file
function Invoke-ApsWorkItemLint {
    param([string]$File, [string[]]$TreeIds = @(), [hashtable]$ChildIds = @{}, [string[]]$ClosedIds = @())
    $hasErrors = $false

    # Collect all work item IDs for dependency checking.
    # Fence-aware (ISS-001), matching Get-ApsWorkItems.
    $lines = Get-Content -LiteralPath $File -ErrorAction SilentlyContinue
    $allIds = @()
    if ($lines) {
        $fence = $false
        foreach ($line in $lines) {
            if ($line -match '^(```|~~~)') { $fence = -not $fence; continue }
            if ($fence) { continue }
            if ($line -match '^### ([A-Z]+-[0-9]+):') {
                $allIds += $Matches[1]
            }
        }
    }

    # Module status gates W018 (terminal modules are exempt archives)
    $moduleStatus = Get-ApsStatus -FilePath $File

    # Few plans use release intents, so skip that check when none can be there
    $hasIntent = [bool]($lines -match 'release[ \t]*intent')

    $items = Get-ApsWorkItems -FilePath $File
    foreach ($item in $items) {
        Test-W001IdFormat -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber
        if (-not (Test-E005RequiredFields -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber)) {
            $hasErrors = $true
        }
        Test-W003Dependencies -File $File -ItemLine $item.LineNumber -AllIds $allIds -TreeIds $TreeIds -ChildIds $ChildIds
        Test-W018TerminalValidation -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber -ModuleStatus $moduleStatus
        Test-W024ReadyQuestions -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber
        Test-W025ClosedDependency -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber -ChildIds $ChildIds -ClosedIds $ClosedIds
        Test-W026BlockedReason -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber
        if ($hasIntent) { Test-W028ReleaseIntent -File $File -ItemHeader $item.Header -ItemLine $item.LineNumber }
    }

    return (-not $hasErrors)
}

Export-ModuleMember -Function 'Invoke-ApsWorkItemLint', 'Get-ApsClosedIds', 'Get-ApsItemStatus'
