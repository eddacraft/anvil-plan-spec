//! Shared `.aps.md` document model (TUI-009, D-028/D-031).
//!
//! One parser serving `aps lint`, `aps next`, and future orchestration
//! commands. Behavior deliberately mirrors the bash implementation in
//! `lib/rules/common.sh` and `lib/orchestrate.sh` — including its quirks —
//! because the parity contract is "same output on the same input".

use std::fs;
use std::io;
use std::path::Path;

/// File classification by path, mirroring `get_file_type` in lib/lint.sh.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileType {
    Template,
    Index,
    Archive,
    Issues,
    Design,
    Actions,
    Module,
    Simple,
    Release,
    Unknown,
}

impl FileType {
    pub fn key(self) -> &'static str {
        match self {
            Self::Template => "template",
            Self::Index => "index",
            Self::Archive => "archive",
            Self::Issues => "issues",
            Self::Design => "design",
            Self::Actions => "actions",
            Self::Module => "module",
            Self::Simple => "simple",
            Self::Release => "release",
            Self::Unknown => "unknown",
        }
    }
}

/// True when `path` sits anywhere under a `releases/` directory.
pub fn in_releases_dir(path: &str) -> bool {
    let path = path.replace('\\', "/");
    path.contains("/releases/") || path.starts_with("releases/")
}

pub fn file_type(path: &str) -> FileType {
    // Paths discovered on Windows contain backslashes. Normalise at the
    // classification boundary so every path rule has the same semantics on
    // Unix and Windows (CIB-004 / ISS-006).
    let normalized = path.replace('\\', "/");
    let path = normalized.as_str();
    let basename = path.rsplit('/').next().unwrap_or(path);
    let dirname = match path.rfind('/') {
        Some(index) => &path[..index],
        None => ".",
    };

    if basename.starts_with('.') {
        FileType::Template
    } else if basename == "index.aps.md" {
        FileType::Index
    } else if basename == "completed.aps.md" {
        FileType::Archive
    } else if basename == "issues.md" {
        FileType::Issues
    } else if basename.ends_with(".design.md")
        && (path.contains("/designs/") || path.starts_with("designs/"))
    {
        FileType::Design
    } else if path.contains("/execution/") && basename.ends_with(".actions.md") {
        FileType::Actions
    } else if in_releases_dir(path)
        && basename.ends_with(".md")
        && !basename.ends_with(".aps.md")
        && basename != "README.md"
    {
        // Release narratives live in releases/ as `v<version>.md`. README.md
        // is the directory guide, and `.`-prefixed templates were already
        // classified above. Other non-APS Markdown here is a (possibly misnamed)
        // release file — R001 flags the naming.
        FileType::Release
    } else if dirname.ends_with("/modules") || dirname.contains("/modules/") {
        FileType::Module
    } else if basename.ends_with(".aps.md") {
        FileType::Simple
    } else {
        FileType::Unknown
    }
}

/// Recursively find APS files (`*.aps.md`, `*.actions.md`, `*.design.md`,
/// `issues.md`), excluding dotfiles, sorted by path — mirrors
/// `find_aps_files` (`find … | sort`).
pub fn find_aps_files(dir: &Path) -> Vec<String> {
    let mut files = Vec::new();
    let mut stack = vec![dir.to_path_buf()];
    while let Some(current) = stack.pop() {
        let Ok(entries) = fs::read_dir(&current) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            // Do not traverse directory links (including cycles), or discover file links.
            // Explicit file targets remain supported, matching the shell CLIs.
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            if kind.is_symlink() {
                continue;
            }
            if kind.is_dir() {
                stack.push(path);
                continue;
            }
            if !kind.is_file() {
                continue;
            }
            let name = entry.file_name();
            let name = name.to_string_lossy();
            if name.starts_with('.') {
                continue;
            }
            let path_str = path.to_string_lossy();
            if name.ends_with(".aps.md")
                || name.ends_with(".actions.md")
                || name.ends_with(".design.md")
                || name == "issues.md"
                // Release narratives (`v<version>.md`) live under releases/.
                // README.md is the dir guide; dotfiles are already skipped.
                || (in_releases_dir(&path_str) && name.ends_with(".md") && name != "README.md")
            {
                files.push(path_str.into_owned());
            }
        }
    }
    files.sort();
    files
}

/// A loaded plan document. Line numbers are 1-based throughout, matching
/// grep/awk output in the bash implementation.
#[derive(Debug)]
pub struct PlanFile {
    pub path: String,
    pub lines: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WorkItemHeader {
    /// 1-based line number of the `### ID: title` header.
    pub line: usize,
    pub header: String,
}

impl PlanFile {
    pub fn load(path: &str) -> io::Result<Self> {
        let text = fs::read_to_string(path)?;
        Ok(Self {
            path: path.to_string(),
            lines: text.lines().map(str::to_string).collect(),
        })
    }

    /// Test helper — build a document from inline text.
    #[cfg(test)]
    pub fn from_text(path: &str, text: &str) -> Self {
        Self {
            path: path.to_string(),
            lines: text.lines().map(str::to_string).collect(),
        }
    }

    /// Exact-line section check (`has_section`).
    pub fn has_section(&self, section: &str) -> bool {
        self.lines.iter().any(|line| line == section)
    }

    /// 1-based line number of the section header.
    pub fn section_line(&self, section: &str) -> Option<usize> {
        self.lines
            .iter()
            .position(|line| line == section)
            .map(|index| index + 1)
    }

    /// Lines between the section header and the next `## ` heading
    /// (`get_section_content`).
    pub fn section_content(&self, section: &str) -> Vec<&str> {
        let Some(start) = self.lines.iter().position(|line| line == section) else {
            return Vec::new();
        };
        self.lines[start + 1..]
            .iter()
            .take_while(|line| !line.starts_with("## "))
            .map(String::as_str)
            .collect()
    }

    /// Non-empty content ignoring blanks and HTML comments
    /// (`section_has_content`).
    pub fn section_has_content(&self, section: &str) -> bool {
        self.section_content(section).iter().any(|line| {
            let trimmed = line.trim_start();
            if trimmed.is_empty() {
                return false;
            }
            // `^[[:space:]]*<!--.*-->$` and `^<!--` filters.
            if trimmed.starts_with("<!--") && line.trim_end().ends_with("-->") {
                return false;
            }
            if line.starts_with("<!--") {
                return false;
            }
            !line.is_empty()
        })
    }

    /// `| ID |` table header within the first 20 lines
    /// (`has_metadata_table`).
    pub fn has_metadata_table(&self) -> bool {
        self.lines
            .iter()
            .take(20)
            .any(|line| is_id_header_row(line))
    }

    /// First cell of the first data row under the `| ID |` header
    /// (`get_module_id`).
    pub fn module_id(&self) -> Option<String> {
        let mut found = false;
        for line in &self.lines {
            if !found {
                if is_id_header_row(line) {
                    found = true;
                }
                continue;
            }
            // Skip the separator row (only -,:,| and spaces).
            if line.starts_with('|') && line.chars().all(|c| matches!(c, '|' | '-' | ':' | ' ')) {
                continue;
            }
            if line.starts_with('|') {
                let id = line.split('|').nth(1).unwrap_or("").trim().to_string();
                return Some(id).filter(|id| !id.is_empty());
            }
        }
        None
    }

    /// Value of the Status column in the metadata table (`get_status`).
    pub fn status(&self) -> Option<String> {
        let mut status_col = None;
        for line in &self.lines {
            match status_col {
                None => {
                    if is_id_header_row(line) {
                        let col = line.split('|').position(|cell| cell.trim() == "Status")?;
                        status_col = Some(col);
                    }
                }
                Some(col) => {
                    if !line.starts_with('|') || is_id_header_row(line) {
                        continue;
                    }
                    // Skip separator rows: nothing left after removing |:- and spaces.
                    if line.chars().all(|c| matches!(c, '|' | ':' | '-' | ' ')) {
                        continue;
                    }
                    let value = line.split('|').nth(col).unwrap_or("").trim().to_string();
                    return Some(value);
                }
            }
        }
        None
    }

    /// Value of the `Type` column in the metadata table, if present
    /// (`get_module_type`). Vertical modules omit the column and return None.
    pub fn module_type(&self) -> Option<String> {
        let mut type_col = None;
        for line in &self.lines {
            match type_col {
                None => {
                    if is_id_header_row(line) {
                        type_col = Some(line.split('|').position(|cell| cell.trim() == "Type")?);
                    }
                }
                Some(col) => {
                    if !line.starts_with('|') || is_id_header_row(line) {
                        continue;
                    }
                    if line.chars().all(|c| matches!(c, '|' | ':' | '-' | ' ')) {
                        continue;
                    }
                    let value = line.split('|').nth(col).unwrap_or("").trim().to_string();
                    return Some(value).filter(|v| !v.is_empty());
                }
            }
        }
        None
    }

    /// True when the metadata table marks this as a conductor (crosscutting)
    /// module (`Type: Conductor`, case-insensitive).
    /// The `Packages` column of the metadata table — same first-data-row
    /// semantics as `module_type` (PKG-001, tagged monorepo tier).
    pub fn module_packages(&self) -> Option<String> {
        self.metadata_column("Packages")
    }

    /// The `Model` column of the metadata table — the module-wide model
    /// routing hint (SPEC-002). Work items inherit it when they omit `Model:`.
    pub fn module_model(&self) -> Option<String> {
        self.metadata_column("Model")
    }

    /// The `Reasoning` column of the metadata table — the module-wide
    /// reasoning-level hint (SPEC-002). Work items inherit it when they omit
    /// `Reasoning:`.
    pub fn module_reasoning(&self) -> Option<String> {
        self.metadata_column("Reasoning")
    }

    /// Generic metadata-table column read: find the `| ID |` header row,
    /// locate the named column, return the first data row's value.
    fn metadata_column(&self, name: &str) -> Option<String> {
        self.metadata_cell(name).map(|(_, value)| value)
    }

    /// `metadata_column` with the 1-based line the value is on.
    pub fn metadata_cell(&self, name: &str) -> Option<(usize, String)> {
        let mut col = None;
        for (index, line) in self.lines.iter().enumerate() {
            match col {
                None => {
                    if is_id_header_row(line) {
                        col = Some(line.split('|').position(|cell| cell.trim() == name)?);
                    }
                }
                Some(idx) => {
                    if !line.starts_with('|') || is_id_header_row(line) {
                        continue;
                    }
                    if line.chars().all(|c| matches!(c, '|' | ':' | '-' | ' ')) {
                        continue;
                    }
                    let value = line.split('|').nth(idx).unwrap_or("").trim().to_string();
                    return Some((index + 1, value)).filter(|(_, v)| !v.is_empty());
                }
            }
        }
        None
    }

    pub fn is_conductor(&self) -> bool {
        self.module_type()
            .is_some_and(|t| t.eq_ignore_ascii_case("Conductor"))
    }

    /// All `### PREFIX-NNN:` work item headers (`get_work_items`).
    /// Fence-aware (ISS-001): headers inside ``` / ~~~ blocks are examples,
    /// not real work items.
    pub fn work_items(&self) -> Vec<WorkItemHeader> {
        let mask = fence_mask(&self.lines);
        self.lines
            .iter()
            .enumerate()
            .filter(|(index, line)| !mask[*index] && is_work_item_header(line))
            .map(|(index, line)| WorkItemHeader {
                line: index + 1,
                header: line.trim_start().to_string(),
            })
            .collect()
    }

    /// A `## <section>` heading and its body up to (excluding) the next
    /// `## ` heading, header line included (`orch_emit_section`). Empty when
    /// the section is absent.
    pub fn emit_section(&self, section: &str) -> Vec<&str> {
        let header = format!("## {section}");
        let Some(start) = self.lines.iter().position(|line| *line == header) else {
            return Vec::new();
        };
        let mut out = vec![self.lines[start].as_str()];
        out.extend(
            self.lines[start + 1..]
                .iter()
                .take_while(|line| !line.starts_with("## "))
                .map(String::as_str),
        );
        out
    }

    /// Lines after a work item header until the next `## `/`### ` heading
    /// (`orch_item_content` and the E005 extraction). Fence-aware (ISS-001):
    /// a heading-lookalike inside a ``` / ~~~ block is content, not a
    /// terminator.
    pub fn item_content(&self, header_line: usize) -> Vec<&str> {
        let mask = fence_mask(&self.lines);
        self.lines[header_line..]
            .iter()
            .enumerate()
            .take_while(|(offset, line)| {
                mask[header_line + offset]
                    || (!line.starts_with("## ") && !line.starts_with("### "))
            })
            .map(|(_, line)| line.as_str())
            .collect()
    }
}

/// Per-line fence mask: true when the line is a ``` / ~~~ delimiter or sits
/// inside an open fence (ISS-001). Matches the shared awk toggle
/// `/^(```|~~~)/ { fence = !fence; next } fence { next }`.
pub fn fence_mask(lines: &[String]) -> Vec<bool> {
    let mut fence = false;
    lines
        .iter()
        .map(|line| {
            if line.starts_with("```") || line.starts_with("~~~") {
                fence = !fence;
                true
            } else {
                fence
            }
        })
        .collect()
}

fn is_id_header_row(line: &str) -> bool {
    // `^\| *ID *\|`
    let Some(rest) = line.strip_prefix('|') else {
        return false;
    };
    let rest = rest.trim_start_matches(' ');
    let Some(rest) = rest.strip_prefix("ID") else {
        return false;
    };
    rest.trim_start_matches(' ').starts_with('|')
}

/// `^### [A-Za-z]+-[0-9]+:` (any indentation is NOT allowed — anchored).
pub fn is_work_item_header(line: &str) -> bool {
    parse_work_item_id(line).is_some()
}

/// Extract the `PREFIX-NNN` ID from a `### PREFIX-NNN: …` header.
pub fn parse_work_item_id(line: &str) -> Option<&str> {
    let rest = line.strip_prefix("### ")?;
    let colon = rest.find(':')?;
    let id = &rest[..colon];
    let dash = id.find('-')?;
    let (prefix, digits) = (&id[..dash], &id[dash + 1..]);
    if !prefix.is_empty()
        && prefix.chars().all(|c| c.is_ascii_alphabetic())
        && !digits.is_empty()
        && digits.chars().all(|c| c.is_ascii_digit())
    {
        Some(id)
    } else {
        None
    }
}

/// Title from a work item header, stripping any trailing
/// `<punct> Complete …` suffix (mirrors the orchestrate sed expression
/// `s/[[:space:]]+[^[:alnum:][:space:]]+[[:space:]]+Complete.*$//`).
pub fn work_item_title(header: &str) -> String {
    let Some(rest) = header.strip_prefix("### ") else {
        return header.to_string();
    };
    let title = match rest.find(':') {
        Some(colon) => rest[colon + 1..].trim_start(),
        None => rest,
    };

    // Find ` <non-alnum-run> Complete` and cut there.
    let chars: Vec<char> = title.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i].is_whitespace() {
            let ws_start = i;
            while i < chars.len() && chars[i].is_whitespace() {
                i += 1;
            }
            let punct_start = i;
            while i < chars.len() && !chars[i].is_alphanumeric() && !chars[i].is_whitespace() {
                i += 1;
            }
            if i > punct_start && i < chars.len() && chars[i].is_whitespace() {
                let mut j = i;
                while j < chars.len() && chars[j].is_whitespace() {
                    j += 1;
                }
                if chars[j..]
                    .iter()
                    .collect::<String>()
                    .starts_with("Complete")
                {
                    return chars[..ws_start].iter().collect();
                }
            }
            continue;
        }
        i += 1;
    }
    title.to_string()
}

/// Field value with indented continuation lines
/// (`orch_field_value`): `- **Field:** value` plus following indented
/// lines (leading whitespace and `- ` stripped), newline-joined.
pub fn field_value(content: &[&str], field: &str) -> String {
    let prefix = format!("- **{field}:**");
    let mut out: Vec<String> = Vec::new();
    let mut found = false;

    for line in content {
        if !found {
            if let Some(rest) = line.strip_prefix(&prefix) {
                let rest = rest.trim_start();
                if !rest.is_empty() {
                    out.push(rest.to_string());
                }
                found = true;
            }
            continue;
        }
        // Continuation: indented non-blank line.
        if line.starts_with(' ') || line.starts_with('\t') {
            let trimmed = line.trim_start();
            if !trimmed.is_empty() {
                out.push(trimmed.strip_prefix("- ").unwrap_or(trimmed).to_string());
                continue;
            }
        }
        break;
    }

    out.join("\n")
}

/// An item's lines with ``` / ~~~ blocks removed (`orch_plain_content`).
pub fn outside_fences<'a>(content: &[&'a str]) -> Vec<&'a str> {
    let mut fence = false;
    content
        .iter()
        .filter(|line| {
            if line.starts_with("```") || line.starts_with("~~~") {
                fence = !fence;
                return false;
            }
            !fence
        })
        .copied()
        .collect()
}

/// Compare what a Markdown renderer shows with what the simple line-based readers
/// here take as plan text (`orch_check_structure`). The readers know only code
/// blocks that start at the beginning of a line, toggle on every fence, look for
/// the module table everywhere, and do not know HTML comments.
///
/// Returns the 1-based lines of work item headings inside comments, such as the
/// format example in the module templates: those are not real items. Returns
/// `None` when the two could disagree about a real item or the module table: an
/// unclosed block or comment; a block holding another fence or a module table; an
/// indented block holding a heading or field; or a comment that holds a fence, a
/// module table, or text that changes the item around it.
pub fn commented_items(lines: &[String]) -> Option<Vec<usize>> {
    enum Inside {
        Fence(char, usize, bool),
        Comment,
    }
    let mut inside = None;
    let mut commented = Vec::new();
    // Whether a real item is open, and whether a comment has cut it short for
    // the readers.
    let (mut in_item, mut cut) = (false, false);
    for (index, line) in lines.iter().enumerate() {
        let text = line.trim_start_matches([' ', '\t']);
        let indented = text.len() != line.len();
        let fence = ['`', '~'].into_iter().find_map(|mark| {
            let rest = text.trim_start_matches(mark);
            let length = text.len() - rest.len();
            (length >= 3).then_some((mark, length, rest))
        });
        let table = is_id_header_row(line);
        let field = line.starts_with("- **");
        let read_as_plan =
            table || field || !indented && (fence.is_some() || line.starts_with('#'));
        let item = line.starts_with("### ") && parse_work_item_id(line).is_some();
        let section = line.starts_with("## ");
        match inside {
            None => {
                if let Some((mark, length, rest)) = fence {
                    // Backticks after the marks make it inline code, not a block.
                    if mark == '~' || !rest.contains('`') {
                        inside = Some(Inside::Fence(mark, length, indented));
                        continue;
                    }
                    if !indented {
                        return None;
                    }
                }
                if item || section {
                    (in_item, cut) = (item, false);
                } else if field && in_item && cut {
                    return None;
                }
                if opens_comment(line) {
                    inside = Some(Inside::Comment);
                }
            }
            Some(Inside::Fence(mark, length, opened_indented)) => match fence {
                Some((m, n, rest)) if m == mark && n >= length && rest.trim().is_empty() => {
                    if indented != opened_indented {
                        return None;
                    }
                    inside = None;
                }
                Some(_) if !indented => return None,
                _ if table || opened_indented && read_as_plan => return None,
                _ => {}
            },
            Some(Inside::Comment) => {
                if table || fence.is_some() && !indented {
                    return None;
                }
                if in_item && !cut {
                    if field || line.starts_with("### ") && !item {
                        return None;
                    }
                    cut = item || section;
                }
                if item {
                    commented.push(index + 1);
                }
                if let Some((_, after)) = line.split_once("-->") {
                    inside = opens_comment(after).then_some(Inside::Comment);
                }
            }
        }
    }
    inside.is_none().then_some(commented)
}

/// True when a line starts an HTML comment that does not end on it. Text in
/// inline code does not count.
fn opens_comment(line: &str) -> bool {
    let parts: Vec<&str> = line.split('`').collect();
    let last = parts.len() - 1;
    let text: String = parts
        .iter()
        .enumerate()
        .filter(|(i, _)| i % 2 == 0 || *i == last)
        .map(|(_, part)| *part)
        .collect();
    text.rsplit_once("<!--")
        .is_some_and(|(_, after)| !after.contains("-->"))
}

/// The value after a `- **Name:**` or `- **Name**:` label, matching the name in
/// any letter case. `None` when the line is not that field.
fn field_line_value<'a>(line: &'a str, name: &str) -> Option<&'a str> {
    let body = line.strip_prefix("- **")?;
    let (label, rest) = body.split_once("**")?;
    let (label, value) = match label.strip_suffix(':') {
        Some(label) => (label, rest),
        None => (label, rest.strip_prefix(':')?),
    };
    label.trim().eq_ignore_ascii_case(name).then_some(value)
}

/// True when the item carries the field at all, whatever its value.
pub fn has_field(content: &[&str], name: &str) -> bool {
    content
        .iter()
        .any(|line| field_line_value(line, name).is_some())
}

/// True when a gate field (`Open questions:`, `Approval Gate:`) holds an item
/// back. Only `None`, `N/A`, or `-` on its own clears it, so an empty field
/// still counts (PROMO design D-007).
pub fn gate_is_set(content: &[&str], name: &str) -> bool {
    content.iter().enumerate().any(|(index, line)| {
        let Some(value) = field_line_value(line, name) else {
            return false;
        };
        let value = value.trim().trim_end_matches('.').to_ascii_lowercase();
        let continued = content
            .get(index + 1)
            .is_some_and(|next| next.starts_with([' ', '\t']) && !next.trim().is_empty());
        continued || !matches!(value.as_str(), "none" | "n/a" | "-")
    })
}

/// What a work item says about shipping its merged work (REL-006).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Intent {
    Candidate,
    Hold,
    Never,
}

/// The `Release intent:` and `Hold condition:` fields of a work item.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReleaseIntent {
    pub intent: Intent,
    /// The value as written, without the note that may follow it.
    pub word: String,
    /// False when the value is not `candidate`, `hold`, or `never`.
    pub known: bool,
    pub condition: String,
}

/// Read an item's release intent (`ORCH_AWK_INTENT`). An unknown value counts as a
/// hold, because recording work as shipped by mistake is worse than waiting.
/// `content` must not include code blocks.
pub fn release_intent(content: &[&str]) -> ReleaseIntent {
    let condition = labelled_value(content, "holdcondition").unwrap_or_default();
    let Some(value) = labelled_value(content, "releaseintent") else {
        return ReleaseIntent {
            intent: Intent::Candidate,
            word: String::new(),
            known: true,
            condition,
        };
    };
    let word: String = value
        .trim_start_matches([' ', '\t', '`', '*', '"'])
        .chars()
        .take_while(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-'))
        .collect();
    let (intent, known) = match word.to_ascii_lowercase().as_str() {
        "candidate" => (Intent::Candidate, true),
        "hold" => (Intent::Hold, true),
        "never" => (Intent::Never, true),
        _ => (Intent::Hold, false),
    };
    ReleaseIntent {
        intent,
        word,
        known,
        condition,
    }
}

/// First value of a field on one line, with its continuation lines. The name is
/// compared without spaces or letter case, so `releaseIntent` matches
/// `Release intent`.
fn labelled_value(content: &[&str], want: &str) -> Option<String> {
    const BLANK: [char; 2] = [' ', '\t'];
    let mut lines = content.iter();
    let mut out = lines.find_map(|line| {
        let (label, rest) = line.strip_prefix("- **")?.split_once("**")?;
        let (label, rest) = match label.strip_suffix(':') {
            Some(label) => (label, rest),
            None => (label, rest.strip_prefix(':')?),
        };
        let label = label.replace(BLANK, "").to_ascii_lowercase();
        (label == want).then(|| rest.trim_matches(BLANK).to_string())
    })?;
    for line in lines {
        let text = line.trim_matches(BLANK);
        if !line.starts_with(BLANK) || text.is_empty() {
            break;
        }
        if !out.is_empty() {
            out.push(' ');
        }
        out.push_str(text.strip_prefix("- ").unwrap_or(text));
    }
    Some(out)
}

/// Normalize a status string (`orch_normalize_status`): strip leading
/// non-letters, then prefix-match the known states.
pub fn normalize_status(raw: &str, fallback: &str) -> String {
    if raw.is_empty() {
        return fallback.to_string();
    }
    let stripped: String = raw
        .chars()
        .skip_while(|c| !c.is_ascii_alphabetic())
        .collect();

    const ALIASES: &[(&str, &str)] = &[
        ("Complete", "Complete"),
        ("Done", "Complete"),
        ("Merged", "Merged"),
        ("In Progress", "In Progress"),
        ("Ready", "Ready"),
        ("Proposed", "Draft"),
        ("Draft", "Draft"),
        ("Blocked", "Blocked"),
    ];
    for (prefix, canonical) in ALIASES {
        if stripped.starts_with(prefix) {
            return canonical.to_string();
        }
    }
    "Unknown".to_string()
}

/// Closed without being delivered (CIB-017). Never offered or started, and does
/// not satisfy a dependency. `Removed` is an alias.
pub const SUPERSEDED: &str = "Superseded";

/// Status of a work item (`orch_item_status`). The `Status:` field wins; without
/// one, the header suffix of a compacted item counts, then `Ready`. `Released`
/// and `Shipped` read as `Complete` here but not in [`normalize_status`], because
/// `aps release` must still tell them apart.
pub fn item_status(field: &str, header: &str) -> String {
    if field.is_empty() {
        return match header_state(header) {
            Some(state) => state.to_string(),
            None if header.contains("Complete") => "Complete".to_string(),
            None => "Ready".to_string(),
        };
    }
    let letters = field.trim_start_matches(|c: char| !c.is_ascii_alphabetic());
    if letters.starts_with("Released") || letters.starts_with("Shipped") {
        return "Complete".to_string();
    }
    if letters.starts_with("Superseded") || letters.starts_with("Removed") {
        return SUPERSEDED.to_string();
    }
    normalize_status(field, "Ready")
}

/// State named by the last `— Done` / `-- Merged …` style suffix of a header
/// (`orch_header_state`). Recognises the same suffixes as lint.
fn header_state(header: &str) -> Option<&'static str> {
    const STATES: &[(&str, &str)] = &[
        ("complete", "Complete"),
        ("done", "Complete"),
        ("released", "Complete"),
        ("shipped", "Complete"),
        ("merged", "Merged"),
        ("superseded", SUPERSEDED),
        ("removed", SUPERSEDED),
    ];
    let lower = header.to_ascii_lowercase();
    let mut rest = lower.as_str();
    let mut state = None;
    loop {
        let (at, dash) = match (rest.find('—'), rest.find("--")) {
            (Some(em), Some(hyphens)) if hyphens < em => (hyphens, 2),
            (Some(em), _) => (em, '—'.len_utf8()),
            (None, Some(hyphens)) => (hyphens, 2),
            (None, None) => return state,
        };
        rest = &rest[at + dash..];
        let suffix = rest.trim_start_matches(' ');
        for (word, canonical) in STATES {
            if suffix.strip_prefix(word).is_some_and(|after| {
                !after.starts_with(|c: char| c.is_ascii_alphanumeric() || c == '_')
            }) {
                state = Some(*canonical);
            }
        }
    }
}

/// True when a dependency token names a work item (`^[A-Z]+-[0-9]+$`).
pub fn is_item_token(token: &str) -> bool {
    let Some(dash) = token.find('-') else {
        return false;
    };
    let (prefix, digits) = (&token[..dash], &token[dash + 1..]);
    !prefix.is_empty()
        && prefix.chars().all(|c| c.is_ascii_uppercase())
        && !digits.is_empty()
        && digits.chars().all(|c| c.is_ascii_digit())
}

/// Extract dependency tokens, preserving an optional `<name>:` cross-tree
/// prefix (MONO-003) so `core:AUTH-001` survives as one token. Mirrors the bash
/// grammar `([A-Za-z0-9][A-Za-z0-9-]*:)?[A-Z]+-[0-9]+|[A-Z]{2,}` in
/// `orch_dep_refs`: uppercase runs optionally followed by `-digits` to form an
/// item ID, or a bare `[A-Z]{2,}` module token. The prefix is matched in any
/// case (child names are compared case-insensitively) so an all-caps
/// `CORE:AUTH-001` isn't split into a bogus module dep + bare ID.
pub fn dep_refs(text: &str) -> Vec<String> {
    let chars: Vec<char> = text.chars().collect();
    let n = chars.len();
    let mut tokens = Vec::new();
    let mut i = 0;

    while i < n {
        let c = chars[i];

        // Any alnum run followed by `:` and an item ID is a `<name>:<ID>` ref.
        // This attempt never advances `i` on failure, so a bare uppercase ID
        // (no colon) falls through to the item/module branch below unchanged.
        if c.is_ascii_alphanumeric() {
            let start = i;
            let mut j = i;
            while j < n && (chars[j].is_ascii_alphanumeric() || chars[j] == '-') {
                j += 1;
            }
            if j < n && chars[j] == ':' {
                let mut k = j + 1;
                let id_start = k;
                while k < n && chars[k].is_ascii_uppercase() {
                    k += 1;
                }
                if k > id_start && k < n && chars[k] == '-' {
                    let mut m = k + 1;
                    while m < n && chars[m].is_ascii_digit() {
                        m += 1;
                    }
                    if m > k + 1 {
                        tokens.push(chars[start..m].iter().collect());
                        i = m;
                        continue;
                    }
                }
            }
        }

        if c.is_ascii_uppercase() {
            let start = i;
            while i < n && chars[i].is_ascii_uppercase() {
                i += 1;
            }
            let run_end = i;
            if i < n && chars[i] == '-' {
                let mut j = i + 1;
                while j < n && chars[j].is_ascii_digit() {
                    j += 1;
                }
                if j > i + 1 {
                    tokens.push(chars[start..j].iter().collect());
                    i = j;
                    continue;
                }
            }
            if run_end - start >= 2 {
                tokens.push(chars[start..run_end].iter().collect());
            }
            continue;
        }

        i += 1;
    }

    tokens
}

/// Lexically normalise a path (collapse `.`/`..` without touching disk),
/// preserving relative vs absolute. Mirrors bash `normalize_path` so child-plan
/// links dedupe cleanly against recursively-found paths. (MONO-003)
pub fn normalize_path(path: &str) -> String {
    let is_abs = path.starts_with('/');
    let mut out: Vec<&str> = Vec::new();
    for part in path.split('/') {
        match part {
            "" | "." => {}
            ".." => {
                if let Some(&last) = out.last() {
                    if last != ".." {
                        out.pop();
                    } else if !is_abs {
                        out.push("..");
                    }
                } else if !is_abs {
                    out.push("..");
                }
            }
            other => out.push(other),
        }
    }
    let joined = out.join("/");
    if is_abs {
        format!("/{joined}")
    } else if joined.is_empty() {
        ".".to_string()
    } else {
        joined
    }
}

/// Child-plan index paths declared in a parent index's `## Child Plans` section
/// (MONO-003), resolved against the parent dir, normalised, and filtered to
/// existing files. One link per line (the first `](…)`), mirroring bash
/// `resolve_child_plan_links`.
pub fn resolve_child_plan_links(index_path: &Path) -> Vec<String> {
    let Ok(plan) = PlanFile::load(&index_path.to_string_lossy()) else {
        return Vec::new();
    };
    let dir = index_path
        .parent()
        .map(|p| p.to_string_lossy().into_owned())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| ".".to_string());

    let mut result = Vec::new();
    let mut in_section = false;
    for line in &plan.lines {
        if let Some(rest) = line.strip_prefix("## ") {
            in_section = rest.trim() == "Child Plans";
            continue;
        }
        if !in_section {
            continue;
        }
        if let Some(open) = line.find("](") {
            let after = &line[open + 2..];
            if let Some(close) = after.find(')') {
                let link = &after[..close];
                let resolved = normalize_path(&format!("{dir}/{link}"));
                if Path::new(&resolved).is_file() {
                    result.push(resolved);
                }
            }
        }
    }
    result
}

/// Module table rows from an index file (`orch_load_index_modules`):
/// lines `| [name](…) | … | status |` → (NAME uppercased, raw status).
pub fn index_modules(plan: &PlanFile) -> Vec<(String, String)> {
    let mut modules = Vec::new();
    for line in &plan.lines {
        // `^\| *\[`
        let Some(rest) = line.strip_prefix('|') else {
            continue;
        };
        if !rest.trim_start_matches(' ').starts_with('[') {
            continue;
        }
        let cells: Vec<&str> = line.split('|').collect();
        if cells.len() < 4 {
            continue;
        }
        let module = cells[1];
        let module = match (module.find('['), module.rfind(']')) {
            (Some(open), Some(close)) if close > open => &module[open + 1..close],
            _ => continue,
        };
        let status = cells[3].trim();
        if !module.is_empty() && !status.is_empty() {
            modules.push((module.to_uppercase(), status.to_string()));
        }
    }
    modules
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classifies_file_types_by_path() {
        assert_eq!(file_type("plans/index.aps.md"), FileType::Index);
        assert_eq!(file_type("plans/completed.aps.md"), FileType::Archive);
        assert_eq!(file_type("plans/issues.md"), FileType::Issues);
        assert_eq!(
            file_type("plans/designs/2026-01-01-x.design.md"),
            FileType::Design
        );
        assert_eq!(
            file_type("plans/execution/TUI-001.actions.md"),
            FileType::Actions
        );
        assert_eq!(file_type("plans/modules/auth.aps.md"), FileType::Module);
        assert_eq!(file_type("plans/feature.aps.md"), FileType::Simple);
        assert_eq!(
            file_type("plans/modules/.module.template.md"),
            FileType::Template
        );
        assert_eq!(file_type("README.md"), FileType::Unknown);
    }

    #[test]
    fn classifies_windows_paths_by_file_role() {
        assert_eq!(file_type(r"plans\index.aps.md"), FileType::Index);
        assert_eq!(file_type(r"plans\modules\auth.aps.md"), FileType::Module);
        assert_eq!(
            file_type(r"plans\execution\AUTH-001.actions.md"),
            FileType::Actions
        );
        assert_eq!(file_type(r"plans\releases\v0.6.0.md"), FileType::Release);
        assert_eq!(
            file_type(r"plans\releases\.release.template.md"),
            FileType::Template
        );
    }

    #[test]
    fn in_releases_dir_matches_both_anchors() {
        assert!(in_releases_dir("plans/releases/v0.3.0.md")); // nested
        assert!(in_releases_dir("releases/v0.3.0.md")); // repo-relative root
        assert!(in_releases_dir(r"plans\releases\v0.3.0.md")); // Windows
        assert!(!in_releases_dir("plans/modules/auth.aps.md"));
        assert!(!in_releases_dir("releases.md")); // not a dir segment
    }

    #[test]
    fn classifies_release_files() {
        // Versioned narratives are releases; so are misnamed siblings (so
        // R001 can flag them).
        assert_eq!(file_type("plans/releases/v0.3.0.md"), FileType::Release);
        assert_eq!(file_type("plans/releases/draft.md"), FileType::Release);
        assert_eq!(file_type("plans/releases/v9.aps.md"), FileType::Simple);
        assert_eq!(
            file_type("plans/releases/modules/v9.aps.md"),
            FileType::Module
        );
        // The directory guide and dotfile template are not release files.
        assert_eq!(file_type("plans/releases/README.md"), FileType::Unknown);
        assert_eq!(
            file_type("plans/releases/.release.template.md"),
            FileType::Template
        );
    }

    #[test]
    fn find_aps_files_includes_releases_excludes_readme() {
        let root = std::env::temp_dir().join(format!("aps-find-rel-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let releases = root.join("releases");
        fs::create_dir_all(&releases).unwrap();
        fs::write(releases.join("v0.3.0.md"), "# r\n").unwrap();
        fs::write(releases.join("README.md"), "# guide\n").unwrap();
        fs::write(releases.join(".release.template.md"), "# t\n").unwrap();

        let found = find_aps_files(&root);
        assert!(found.iter().any(|f| f.ends_with("releases/v0.3.0.md")));
        assert!(!found.iter().any(|f| f.ends_with("README.md")));
        assert!(!found.iter().any(|f| f.contains(".release.template.md")));

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn extracts_metadata_table_values() {
        let plan = PlanFile::from_text(
            "x.aps.md",
            "# Title\n\n| ID  | Owner | Status |\n| --- | ----- | ------ |\n| TUI | @me   | In Progress |\n",
        );

        assert!(plan.has_metadata_table());
        assert_eq!(plan.module_id().as_deref(), Some("TUI"));
        assert_eq!(plan.status().as_deref(), Some("In Progress"));
        assert_eq!(plan.module_type(), None);
        assert!(!plan.is_conductor());
    }

    #[test]
    fn detects_conductor_type_column() {
        // Type column sits after ID; ID and Status are still read correctly.
        let plan = PlanFile::from_text(
            "x.aps.md",
            "# Title\n\n| ID  | Type      | Owner | Status   |\n| --- | --------- | ----- | -------- |\n| REL | Conductor | @me   | Complete |\n",
        );

        assert_eq!(plan.module_id().as_deref(), Some("REL"));
        assert_eq!(plan.status().as_deref(), Some("Complete"));
        assert_eq!(plan.module_type().as_deref(), Some("Conductor"));
        assert!(plan.is_conductor());
    }

    #[test]
    fn finds_work_items_and_content() {
        let plan = PlanFile::from_text(
            "x.aps.md",
            "## Work Items\n\n### AUTH-001: Login\n\n- **Intent:** allow login\n- **Status:** Ready\n\n### AUTH-002: Logout\n",
        );

        let items = plan.work_items();
        assert_eq!(items.len(), 2);
        assert_eq!(items[0].line, 3);
        assert_eq!(items[0].header, "### AUTH-001: Login");

        let content = plan.item_content(items[0].line);
        assert!(content.contains(&"- **Intent:** allow login"));
        assert!(!content.iter().any(|line| line.contains("AUTH-002")));
    }

    #[test]
    fn work_items_and_content_are_fence_aware() {
        // ISS-001: fenced headers are examples — invisible to work_items(),
        // inert as item_content() terminators.
        let plan = PlanFile::from_text(
            "x.aps.md",
            "## Work Items\n\n### AUTH-001: Login\n\n- **Intent:** allow login\n\n```markdown\n### FAKE-999: example only\n```\n\n- **Validation:** after the fence, still AUTH-001 content\n\n~~~text\n### TILDE-777: example only\n~~~\n\n### AUTH-002: Logout\n",
        );

        let items = plan.work_items();
        let ids: Vec<&str> = items
            .iter()
            .filter_map(|item| parse_work_item_id(&item.header))
            .collect();
        assert_eq!(ids, vec!["AUTH-001", "AUTH-002"]);

        let content = plan.item_content(items[0].line);
        assert!(content.contains(&"### FAKE-999: example only"));
        assert!(
            content.contains(&"- **Validation:** after the fence, still AUTH-001 content"),
            "fenced header must not terminate item content"
        );
        assert!(!content.iter().any(|line| line.contains("AUTH-002")));
    }

    #[test]
    fn field_value_handles_continuations() {
        let content = vec![
            "- **Dependencies:** AUTH-001,",
            "  AUTH-002",
            "- **Status:** Ready",
        ];
        assert_eq!(field_value(&content, "Dependencies"), "AUTH-001,\nAUTH-002");
        assert_eq!(field_value(&content, "Status"), "Ready");
        assert_eq!(field_value(&content, "Missing"), "");
    }

    #[test]
    fn status_normalization_matches_bash() {
        assert_eq!(normalize_status("Complete 2026-04-26", "Ready"), "Complete");
        assert_eq!(normalize_status("Done 2026-04-26", "Ready"), "Complete");
        assert_eq!(normalize_status("— Complete", "Ready"), "Complete");
        assert_eq!(normalize_status("— Done", "Ready"), "Complete");
        assert_eq!(
            normalize_status("Merged: 2026-12-01 via PR #5", "Ready"),
            "Merged"
        );
        assert_eq!(normalize_status("Released", "Ready"), "Unknown");
        assert_eq!(normalize_status("Proposed", "Ready"), "Draft");
        assert_eq!(normalize_status("In Progress", "Ready"), "In Progress");
        assert_eq!(normalize_status("", "Draft"), "Draft");
        assert_eq!(normalize_status("Shipped", "Ready"), "Unknown");
    }

    #[test]
    fn release_intent_reads_both_spellings_and_defaults_to_hold() {
        for (line, intent, word, known) in [
            (
                "- **Release intent:** candidate",
                Intent::Candidate,
                "candidate",
                true,
            ),
            (
                "- **releaseIntent:** `Hold` for now",
                Intent::Hold,
                "Hold",
                true,
            ),
            (
                "- **Release Intent**: never, docs",
                Intent::Never,
                "never",
                true,
            ),
            (
                "- **Release intent:** deferred",
                Intent::Hold,
                "deferred",
                false,
            ),
            (
                "- **Release intent:** candidate-later",
                Intent::Hold,
                "candidate-later",
                false,
            ),
            ("- **Release intent:**", Intent::Hold, "", false),
            ("**releaseIntent:** hold", Intent::Candidate, "", true),
        ] {
            let got = release_intent(&[line]);
            assert_eq!(
                (got.intent, got.word.as_str(), got.known),
                (intent, word, known),
                "{line}"
            );
        }
        let content = [
            "- **Release intent:**",
            "  hold",
            "- **holdCondition:** The partner signs,",
            "  - and legal agrees",
            "",
            "  not part of it",
        ];
        let got = release_intent(&content);
        assert_eq!(got.intent, Intent::Hold);
        assert_eq!(got.condition, "The partner signs, and legal agrees");
    }

    #[test]
    fn item_status_reads_released_and_header_suffixes() {
        for (field, header, expected) in [
            ("Released/Shipped via v1.0", "### A-001: T", "Complete"),
            ("Shipped", "### A-001: T", "Complete"),
            ("Superseded by ADR-12", "### A-001: T", "Superseded"),
            ("Removed: 2026-12-01", "### A-001: T", "Superseded"),
            ("", "### A-001: T — Superseded by A-002", "Superseded"),
            ("", "### A-001: Remove the superseded banner", "Ready"),
            ("In Progress", "### A-001: T — Merged", "In Progress"),
            ("", "### A-001: T — Done", "Complete"),
            ("", "### A-001: T — Merged 2026-12-01 via PR #9", "Merged"),
            ("", "### A-001: T — Released", "Complete"),
            ("", "### A-001: T -- shipped in v1.0", "Complete"),
            (
                "",
                "### A-001: T — Merged 2026-12-01 — Released",
                "Complete",
            ),
            ("", "### A-001: T ✅ Complete", "Complete"),
            ("", "### A-001: Merged cells", "Ready"),
            ("", "### A-001: Exports — Releasedate", "Ready"),
            ("", "### A-001: T", "Ready"),
        ] {
            assert_eq!(item_status(field, header), expected, "{field:?} {header}");
        }
    }

    #[test]
    fn work_item_title_strips_complete_suffix() {
        assert_eq!(
            work_item_title("### TUI-001: Project setup — Complete 2026-04-26"),
            "Project setup"
        );
        assert_eq!(work_item_title("### TUI-002: Plain title"), "Plain title");
    }

    #[test]
    fn dep_ref_extraction_matches_grep() {
        assert_eq!(
            dep_refs("AUTH-001, AUTH-002, CORE-001"),
            vec!["AUTH-001", "AUTH-002", "CORE-001"]
        );
        assert_eq!(dep_refs("INSTALL (In Progress)"), vec!["INSTALL"]);
        assert_eq!(dep_refs("D-026, D-027"), vec!["D-026", "D-027"]);
        assert_eq!(dep_refs("none"), Vec::<String>::new());
        // Cross-tree prefixes survive as one token, in any case (MONO-003).
        assert_eq!(dep_refs("core:AUTH-001"), vec!["core:AUTH-001"]);
        assert_eq!(dep_refs("CORE:AUTH-001"), vec!["CORE:AUTH-001"]);
        // A bare uppercase ID (no colon) is not mistaken for a prefix.
        assert_eq!(dep_refs("AUTH-001"), vec!["AUTH-001"]);
    }

    #[test]
    fn index_module_rows_parse() {
        let plan = PlanFile::from_text(
            "plans/index.aps.md",
            "| Module | Description | Status |\n| [auth](./modules/auth.aps.md) | Login | Ready |\n| [tui](./modules/tui.aps.md) | Wizard | In Progress |\n",
        );
        assert_eq!(
            index_modules(&plan),
            vec![
                ("AUTH".to_string(), "Ready".to_string()),
                ("TUI".to_string(), "In Progress".to_string()),
            ]
        );
    }
}
