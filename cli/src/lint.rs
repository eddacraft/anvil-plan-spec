//! Native `aps lint` (TUI-009, D-028).
//!
//! Implements the bash rule set from lib/rules/*.sh with the same E/W
//! codes, message text, output format, and exit behavior. Quirks of the
//! bash implementation (section-relative line numbers in W010/W011,
//! unescaped JSON strings) are preserved deliberately — the parity
//! contract is byte-identical output on the same input.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::io::IsTerminal;
use std::path::Path;

use crate::parser::{self, FileType, Intent, PlanFile};

/// Per-child work-item ID registry for cross-tree (`<name>:<ID>`) resolution
/// (MONO-007). Keyed by the path-derived child name.
type ChildRegistry = HashMap<String, HashSet<String>>;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    Error,
    Warning,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Finding {
    pub path: String,
    pub severity: Severity,
    pub code: &'static str,
    pub message: String,
    pub line: Option<usize>,
}

#[derive(Debug, Default)]
pub struct LintReport {
    /// (path, type) in lint order.
    pub files: Vec<(String, FileType)>,
    pub findings: Vec<Finding>,
}

impl LintReport {
    pub fn errors(&self) -> usize {
        self.findings
            .iter()
            .filter(|f| f.severity == Severity::Error)
            .count()
    }

    pub fn warnings(&self) -> usize {
        self.findings
            .iter()
            .filter(|f| f.severity == Severity::Warning)
            .count()
    }

    fn add(
        &mut self,
        path: &str,
        severity: Severity,
        code: &'static str,
        message: impl Into<String>,
        line: Option<usize>,
    ) {
        self.findings.push(Finding {
            path: path.to_string(),
            severity,
            code,
            message: message.into(),
            line,
        });
    }
}

/// Lint a target file or directory. Mirrors `cmd_lint` file collection:
/// directories are scanned recursively; the literal target `plans`/`plans/`
/// also picks up a sibling `designs/` directory.
pub fn lint_target(target: &str) -> Result<LintReport, String> {
    lint_target_with_ids(target).map(|(report, _)| report)
}

/// [`lint_target`] plus the work-item and decision IDs defined in the plan tree.
pub fn lint_target_with_ids(target: &str) -> Result<(LintReport, HashSet<String>), String> {
    let target_path = Path::new(target);
    if !target_path.exists() {
        return Err(format!("Path not found: {target}"));
    }

    let mut files = Vec::new();
    if target_path.is_file() {
        files.push(target.to_string());
    } else {
        files.extend(parser::find_aps_files(target_path));
        if (target == "plans" || target == "plans/") && Path::new("designs").is_dir() {
            files.extend(parser::find_aps_files(Path::new("designs")));
        }
        // MONO-007: follow ## Child Plans links so a federated parent root
        // validates its child plan trees as one plan (children live outside
        // the parent dir).
        expand_child_plans(&mut files);
    }

    if files.is_empty() {
        return Err(format!("No APS files found in: {target}"));
    }

    // Cross-file ID index (`build_id_index`). For a single-file target,
    // widen the index to the surrounding plan tree so cross-module
    // dependencies still resolve.
    let mut index_files = files.clone();
    if target_path.is_file()
        && let Some(parent) = target_path.parent()
    {
        let tdir = std::fs::canonicalize(if parent.as_os_str().is_empty() {
            Path::new(".")
        } else {
            parent
        })
        .unwrap_or_else(|_| parent.to_path_buf());
        let tdir_str = tdir.to_string_lossy().into_owned();
        // Climb out of modules/ (including nested subdirectories).
        let troot = match tdir_str.find("/modules") {
            Some(at)
                if tdir_str[at..] == *"/modules"
                    || tdir_str[at + "/modules".len()..].starts_with('/') =>
            {
                tdir_str[..at].to_string()
            }
            _ => tdir_str,
        };
        index_files.extend(parser::find_aps_files(Path::new(&troot)));
    }
    let tree_ids = build_id_index(&index_files);
    let closed_ids = build_closed_ids(&index_files);

    // MONO-007: per-child ID registry feeds prefix-aware W003; W020 surfaces
    // cross-tree ID collisions when a federation parent is in scope.
    let child_ids = build_child_registry(&files);
    let child_module_ids = build_child_module_registry(&files);

    let mut report = LintReport::default();
    check_cross_tree_collisions(&mut report, &files, &child_ids);
    check_cross_tree_module_collisions(&mut report, &files, &child_module_ids);
    for file in &files {
        lint_file(&mut report, file, &tree_ids, &child_ids, &closed_ids);
    }
    Ok((report, tree_ids))
}

/// True when `path`'s basename is `index.aps.md`.
fn is_index(path: &str) -> bool {
    Path::new(path).file_name().and_then(|n| n.to_str()) == Some("index.aps.md")
}

/// True when the plan declares a `## Child Plans` section. Trailing-whitespace
/// tolerant and consistent with the traversal detection in
/// `parser::resolve_child_plan_links` (bash `^## Child Plans[[:space:]]*$`), so
/// the W020 parent guard never disagrees with which trees were pulled in.
fn has_child_plans_section(plan: &PlanFile) -> bool {
    plan.lines.iter().any(|line| {
        line.strip_prefix("## ")
            .is_some_and(|rest| rest.trim() == "Child Plans")
    })
}

/// Expand `files` in place by following `## Child Plans` links transitively
/// (MONO-007 / `expand_child_plans`). Deduped on normalised paths; a federated
/// parent root thus validates its child plan trees as one plan even though the
/// children live outside the parent dir.
fn expand_child_plans(files: &mut Vec<String>) {
    let mut seen: HashSet<String> = HashSet::new();
    let mut result: Vec<String> = Vec::new();
    for f in files.iter() {
        if seen.insert(parser::normalize_path(f)) {
            result.push(f.clone());
        }
    }

    let mut queue: std::collections::VecDeque<String> = result.iter().cloned().collect();
    while let Some(current) = queue.pop_front() {
        if !is_index(&current) {
            continue;
        }
        for child_index in parser::resolve_child_plan_links(Path::new(&current)) {
            let child_dir = Path::new(&child_index)
                .parent()
                .map(Path::to_path_buf)
                .unwrap_or_else(|| Path::new(".").to_path_buf());
            for cf in parser::find_aps_files(&child_dir) {
                if seen.insert(parser::normalize_path(&cf)) {
                    result.push(cf.clone());
                    queue.push_back(cf);
                }
            }
        }
    }

    *files = result;
}

/// Build the per-child ID registry (`build_child_registry`). For each plan root
/// present (an `index.aps.md`), derive its child name — the segment above the
/// `plans/` dir — and collect the work-item IDs defined under that root (its
/// own index + modules, mirroring `find -maxdepth 2 -name '*.aps.md'`).
fn build_child_registry(files: &[String]) -> ChildRegistry {
    let mut registry: ChildRegistry = HashMap::new();
    for f in files {
        if !is_index(f) {
            continue;
        }
        // root = .../<name>/plans ; name = <name>
        let root = match Path::new(f).parent() {
            Some(root) => root,
            None => continue,
        };
        let name = match root
            .parent()
            .and_then(Path::file_name)
            .and_then(|n| n.to_str())
        {
            Some(name) if !name.is_empty() && name != "." && name != "/" => name.to_string(),
            _ => continue,
        };

        let root_files = child_root_files(root);
        if root_files.is_empty() {
            continue;
        }

        let entry = registry.entry(name).or_default();
        for rf in root_files {
            let Ok(plan) = PlanFile::load(&rf) else {
                continue;
            };
            let mut fence = false;
            for line in &plan.lines {
                if line.starts_with("```") || line.starts_with("~~~") {
                    fence = !fence;
                    continue;
                }
                if fence {
                    continue;
                }
                if let Some(id) = parser::parse_work_item_id(line) {
                    entry.insert(id.to_string());
                }
            }
        }
    }
    registry
}

/// A child root's own `*.aps.md` files at depth 1–2 below `root`
/// (`find "$root" -maxdepth 2 -type f -name '*.aps.md'`): the index plus its
/// `modules/` files, not deeper. Includes dotfiles, matching the bash pattern.
fn child_root_files(root: &Path) -> Vec<String> {
    let mut out = Vec::new();
    let is_aps = |p: &Path| {
        p.file_name()
            .and_then(|n| n.to_str())
            .is_some_and(|n| n.ends_with(".aps.md"))
    };
    let Ok(entries) = std::fs::read_dir(root) else {
        return out;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_file() {
            if is_aps(&path) {
                out.push(path.to_string_lossy().into_owned());
            }
        } else if path.is_dir()
            && let Ok(sub) = std::fs::read_dir(&path)
        {
            for e2 in sub.flatten() {
                let p2 = e2.path();
                if p2.is_file() && is_aps(&p2) {
                    out.push(p2.to_string_lossy().into_owned());
                }
            }
        }
    }
    out
}

/// W020 (`check_cross_tree_collisions`): the same work-item ID is defined in
/// more than one child tree. Bare IDs may legitimately collide across trees
/// (D-002), so this is a warning attached to the federation parent — the index
/// declaring `## Child Plans`. Only fires when such a parent is in scope.
fn check_cross_tree_collisions(
    report: &mut LintReport,
    files: &[String],
    child_ids: &ChildRegistry,
) {
    if child_ids.is_empty() {
        return;
    }

    let parent = files.iter().find(|f| {
        is_index(f)
            && PlanFile::load(f)
                .map(|p| has_child_plans_section(&p))
                .unwrap_or(false)
    });
    let Some(parent) = parent else {
        return;
    };

    // Map each ID to the distinct child names that define it. Sorted (BTree)
    // for deterministic, byte-identical output across all three linters — the
    // bash and PowerShell peers sort their W020 owners the same way (D-039).
    let mut id_owners: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    for (name, ids) in child_ids {
        for id in ids {
            id_owners
                .entry(id.clone())
                .or_default()
                .insert(name.clone());
        }
    }

    for (id, owners) in &id_owners {
        if owners.len() > 1 {
            let names: Vec<&str> = owners.iter().map(String::as_str).collect();
            report.add(
                parent,
                Severity::Warning,
                "W020",
                format!(
                    "Work-item ID '{id}' defined in multiple child trees: {}",
                    names.join(" ")
                ),
                None,
            );
        }
    }
}

/// Per-child module IDs for MONO-008. D-002 permits bare module IDs in each
/// child tree; this registry lets lint warn on federation-wide reuse.
fn build_child_module_registry(files: &[String]) -> ChildRegistry {
    let mut out: ChildRegistry = HashMap::new();
    for index in files.iter().filter(|f| is_index(f)) {
        let root = Path::new(index).parent().unwrap_or_else(|| Path::new(""));
        let name = root
            .parent()
            .and_then(|p| p.file_name())
            .and_then(|n| n.to_str())
            .unwrap_or("");
        if name.is_empty() || name == "." || name == "/" {
            continue;
        }
        let modules = root.join("modules");
        if !modules.is_dir() {
            continue;
        }
        for file in parser::find_aps_files(&modules) {
            if let Ok(plan) = PlanFile::load(&file)
                && let Some(id) = plan.module_id()
            {
                out.entry(name.to_string()).or_default().insert(id);
            }
        }
    }
    out
}

/// W021: module-level counterpart to W020. It warns on a permitted cross-tree
/// module-ID collision that would otherwise obscure orchestration gating.
fn check_cross_tree_module_collisions(
    report: &mut LintReport,
    files: &[String],
    child_module_ids: &ChildRegistry,
) {
    if child_module_ids.is_empty() {
        return;
    }
    let parent = files.iter().find(|f| {
        is_index(f)
            && PlanFile::load(f)
                .map(|p| has_child_plans_section(&p))
                .unwrap_or(false)
    });
    let Some(parent) = parent else {
        return;
    };

    let mut owners: BTreeMap<String, BTreeSet<String>> = BTreeMap::new();
    for (child, ids) in child_module_ids {
        for id in ids {
            owners.entry(id.clone()).or_default().insert(child.clone());
        }
    }
    for (id, children) in owners {
        if children.len() > 1 {
            report.add(
                parent,
                Severity::Warning,
                "W021",
                format!(
                    "Module ID '{id}' defined in multiple child trees: {}",
                    children.into_iter().collect::<Vec<_>>().join(" ")
                ),
                None,
            );
        }
    }
}

/// Work item and decision IDs from the plan tree (`build_id_index`).
/// Fence-aware: IDs inside ``` / ~~~ code blocks are examples, not
/// definitions.
fn build_id_index(files: &[String]) -> HashSet<String> {
    let mut ids = HashSet::new();
    for file in files {
        let Ok(plan) = PlanFile::load(file) else {
            continue;
        };
        let mut fence = false;
        for line in &plan.lines {
            if line.starts_with("```") || line.starts_with("~~~") {
                fence = !fence;
                continue;
            }
            if fence {
                continue;
            }
            // Work item headers: ### AUTH-001: title
            if let Some(id) = parser::parse_work_item_id(line) {
                ids.insert(id.to_string());
            }
            // Decision entries: - **D-026:** text
            if let Some(rest) = line.strip_prefix("- **D-") {
                let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
                if !digits.is_empty() && rest[digits.len()..].starts_with(':') {
                    ids.insert(format!("D-{digits}"));
                }
            }
        }
    }
    ids
}

/// IDs of work items closed without delivery (`build_closed_ids`), for W025. An
/// ID that is also defined by an item in any other state is left out.
fn build_closed_ids(files: &[String]) -> HashSet<String> {
    let mut closed = HashSet::new();
    let mut open = HashSet::new();
    for file in files.iter().filter(|file| file.ends_with(".aps.md")) {
        let Ok(plan) = PlanFile::load(file) else {
            continue;
        };
        for item in plan.work_items() {
            let Some(id) = parser::parse_work_item_id(&item.header) else {
                continue;
            };
            let content = parser::outside_fences(&plan.item_content(item.line));
            let field = parser::field_value(&content, "Status");
            if parser::item_status(&field, &item.header) == parser::SUPERSEDED {
                closed.insert(id.to_string());
            } else {
                open.insert(id.to_string());
            }
        }
    }
    closed.retain(|id| !open.contains(id));
    closed
}

fn lint_file(
    report: &mut LintReport,
    path: &str,
    tree_ids: &HashSet<String>,
    child_ids: &ChildRegistry,
    closed_ids: &HashSet<String>,
) {
    let kind = parser::file_type(path);
    report.files.push((path.to_string(), kind));

    let Ok(plan) = PlanFile::load(path) else {
        report.add(path, Severity::Error, "E000", "Cannot read file", None);
        return;
    };

    match kind {
        FileType::Index => lint_index(report, &plan),
        FileType::Module | FileType::Simple => {
            lint_module(report, &plan, tree_ids, child_ids, closed_ids)
        }
        FileType::Issues => lint_issues(report, &plan),
        FileType::Design => lint_design(report, &plan),
        FileType::Release => lint_release(report, &plan),
        FileType::Actions | FileType::Archive | FileType::Template => {}
        FileType::Unknown => {
            report.add(
                path,
                Severity::Warning,
                "W000",
                "Unknown file type, skipping validation",
                None,
            );
        }
    }
}

// --- Index rules ---------------------------------------------------------------

fn lint_index(report: &mut LintReport, plan: &PlanFile) {
    if !plan.has_section("## Modules") {
        report.add(
            &plan.path,
            Severity::Error,
            "E004",
            "Missing ## Modules section",
            None,
        );
    }
    check_w019_module_links(report, plan);
    check_w006_conductor_index(report, plan);
    for section in ["## Overview", "## Problem & Success Criteria", "## Modules"] {
        check_empty_section(report, plan, section);
    }
}

/// W006: a module listed under a `### Conductor / Crosscutting` index
/// subsection whose file exists but is not marked `Type: Conductor`. Keeps the
/// index's conductor grouping honest — the inverse of COND-003's module check.
/// Missing/non-module link targets are W019's job, so they are skipped here.
fn check_w006_conductor_index(report: &mut LintReport, plan: &PlanFile) {
    let dir = Path::new(&plan.path)
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| Path::new(".").to_path_buf());

    let mut in_conductor = false;
    for (index, line) in plan.lines.iter().enumerate() {
        if let Some(heading) = line.strip_prefix("### ") {
            let h = heading.to_lowercase();
            in_conductor = h.contains("conductor") || h.contains("crosscutting");
            continue;
        }
        // Any other heading ends the subsection.
        if line.starts_with("## ") {
            in_conductor = false;
        }
        if !in_conductor {
            continue;
        }

        for target in link_targets(line) {
            if !target.ends_with(".aps.md") {
                continue;
            }
            if link_escapes_root(&target) {
                continue; // outside the plan root → W019 reports it
            }
            let path = dir.join(&target);
            let Ok(module) = PlanFile::load(&path.to_string_lossy()) else {
                continue; // missing file → W019 already covers it
            };
            if !module.is_conductor() {
                report.add(
                    &plan.path,
                    Severity::Warning,
                    "W006",
                    format!(
                        "Module '{target}' is listed under Conductor / Crosscutting but its file is not marked `Type: Conductor`"
                    ),
                    Some(index + 1),
                );
            }
        }
    }
}

/// Resolve every `](target)` link target on a line, stripping titles, anchors,
/// and URI-scheme links. Shared by the index reference checks.
fn link_targets(line: &str) -> Vec<String> {
    let mut targets = Vec::new();
    let mut rest = line;
    while let Some(open) = rest.find("](") {
        let after = &rest[open + 2..];
        let Some(close) = after.find(')') else {
            break;
        };
        let mut target = after[..close].to_string();
        rest = &after[close + 1..];

        // Strip markdown link titles: ` "title"` / ` 'title'`.
        if let Some(at) = target.find([' ', '\t']) {
            let tail = target[at..].trim_start();
            if tail.starts_with('"') || tail.starts_with('\'') {
                target.truncate(at);
            }
        }
        if target.starts_with('#') || has_uri_scheme(&target) {
            continue;
        }
        let target = target.split('#').next().unwrap_or("");
        if !target.is_empty() {
            targets.push(target.to_string());
        }
    }
    targets
}

/// W019: link in ## Modules points to a non-existent file, or leaves the plan
/// root (ISS-002; see `link_escapes_root`). Warning, not error — the scaffold
/// seed index intentionally links a placeholder.
fn check_w019_module_links(report: &mut LintReport, plan: &PlanFile) {
    let dir = Path::new(&plan.path)
        .parent()
        .map(|p| p.to_path_buf())
        .unwrap_or_else(|| Path::new(".").to_path_buf());

    let mut in_modules = false;
    for (index, line) in plan.lines.iter().enumerate() {
        if line.starts_with("## Modules") {
            in_modules = true;
            continue;
        }
        if in_modules && line.starts_with("## ") {
            in_modules = false;
        }
        if !in_modules {
            continue;
        }

        // Every `](target)` on the line.
        let mut rest = line.as_str();
        while let Some(open) = rest.find("](") {
            let after = &rest[open + 2..];
            let Some(close) = after.find(')') else {
                break;
            };
            let mut target = after[..close].to_string();
            rest = &after[close + 1..];

            // Strip markdown link titles: ` "title"` / ` 'title'`.
            if let Some(at) = target.find([' ', '\t']) {
                let tail = target[at..].trim_start();
                if tail.starts_with('"') || tail.starts_with('\'') {
                    target.truncate(at);
                }
            }

            // Skip pure anchors and any URI scheme.
            if target.starts_with('#') || has_uri_scheme(&target) {
                continue;
            }
            // Strip anchor fragment.
            let target = target.split('#').next().unwrap_or("");
            if target.is_empty() {
                continue;
            }

            if link_escapes_root(target) {
                report.add(
                    &plan.path,
                    Severity::Warning,
                    "W019",
                    format!("Module link target outside plan root: {target}"),
                    Some(index + 1),
                );
            } else if !dir.join(target).exists() {
                report.add(
                    &plan.path,
                    Severity::Warning,
                    "W019",
                    format!("Module link target not found: {target}"),
                    Some(index + 1),
                );
            }
        }
    }
}

/// True when a module link target leaves the directory that holds the index
/// (ISS-002): an absolute path, or a relative path whose `..` segments climb
/// above it. Resolved lexically — no filesystem access — so the check is not an
/// existence oracle for out-of-tree paths and does not depend on symlinks or
/// the platform's path canonicalisation. Both `/` and `\\` separate segments.
pub(crate) fn link_escapes_root(target: &str) -> bool {
    if target.starts_with(['/', '\\']) {
        return true;
    }
    let mut depth: i64 = 0;
    for segment in target.split(['/', '\\']) {
        match segment {
            "" | "." => {}
            ".." => {
                depth -= 1;
                if depth < 0 {
                    return true;
                }
            }
            _ => depth += 1,
        }
    }
    false
}

/// `^[A-Za-z][A-Za-z0-9+.-]*:`
fn has_uri_scheme(target: &str) -> bool {
    let mut chars = target.chars();
    let Some(first) = chars.next() else {
        return false;
    };
    if !first.is_ascii_alphabetic() {
        return false;
    }
    for c in chars {
        if c == ':' {
            return true;
        }
        if !(c.is_ascii_alphanumeric() || matches!(c, '+' | '.' | '-')) {
            return false;
        }
    }
    false
}

fn check_empty_section(report: &mut LintReport, plan: &PlanFile, section: &str) {
    if plan.has_section(section) && !plan.section_has_content(section) {
        report.add(
            &plan.path,
            Severity::Warning,
            "W004",
            format!("Empty section: {section}"),
            plan.section_line(section),
        );
    }
}

// --- Module / simple rules -------------------------------------------------------

fn lint_module(
    report: &mut LintReport,
    plan: &PlanFile,
    tree_ids: &HashSet<String>,
    child_ids: &ChildRegistry,
    closed_ids: &HashSet<String>,
) {
    if !plan.has_section("## Purpose") {
        report.add(
            &plan.path,
            Severity::Error,
            "E001",
            "Missing ## Purpose section",
            None,
        );
    }
    if !plan.has_section("## Work Items") {
        report.add(
            &plan.path,
            Severity::Error,
            "E002",
            "Missing ## Work Items section",
            None,
        );
    }
    if !plan.has_metadata_table() {
        report.add(
            &plan.path,
            Severity::Error,
            "E003",
            "Missing ID/Status metadata table",
            None,
        );
    }

    for section in ["## Purpose", "## In Scope"] {
        check_empty_section(report, plan, section);
    }

    if plan.status().as_deref() == Some("Ready") && plan.work_items().is_empty() {
        report.add(
            &plan.path,
            Severity::Warning,
            "W005",
            "Status is Ready but no work items defined",
            None,
        );
    }

    check_w017_last_reviewed(report, plan);

    if plan.is_conductor() {
        check_w002_conductor_refs(report, plan, tree_ids);
    }

    check_w022_packages(report, plan);
    check_w023_reasoning(report, plan);
    check_w027_progress(report, plan);

    if plan.has_section("## Work Items") {
        lint_work_items(report, plan, tree_ids, child_ids, closed_ids);
    }
}

/// Workspace root for `Packages:` resolution: the path prefix before the last
/// `plans` component. `test/fixtures/x/plans/modules/a.aps.md` → `test/fixtures/x`;
/// a file with no `plans` ancestor has no workspace and the check is skipped.
fn workspace_root(path: &str) -> Option<std::path::PathBuf> {
    let p = Path::new(path);
    let components: Vec<_> = p.components().collect();
    let idx = components.iter().rposition(|c| c.as_os_str() == "plans")?;
    let mut root = std::path::PathBuf::new();
    if idx == 0 {
        root.push(".");
    } else {
        for c in &components[..idx] {
            root.push(c);
        }
    }
    Some(root)
}

/// One `Packages:` value: comma-separated entries, trimmed of whitespace and
/// backticks. Entries with characters outside `[A-Za-z0-9@._/-]` are prose
/// placeholders (e.g. `_(monorepo only)_`), not package names — skipped.
fn check_w022_entries(report: &mut LintReport, path: &str, value: &str, line: usize, root: &Path) {
    for raw in value.split(',') {
        let entry = raw.trim().trim_matches('`').trim();
        if entry.is_empty()
            || !entry
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '@' | '.' | '_' | '/' | '-'))
        {
            continue;
        }
        let resolves = root.join(entry).is_dir()
            || root.join("packages").join(entry).is_dir()
            || root.join("apps").join(entry).is_dir();
        if !resolves {
            report.add(
                path,
                Severity::Warning,
                "W022",
                format!("Packages entry '{entry}' does not resolve to a workspace directory"),
                Some(line),
            );
        }
    }
}

/// W022: a `Packages:` scope tag (metadata-table column or work-item field)
/// that resolves to no directory in the workspace — most likely a typo
/// (PKG-002, the tagged-monorepo analogue of W002/W006). Resolution tries the
/// entry as given plus the conventional `packages/<entry>` and `apps/<entry>`
/// roots. Silent when the workspace has no `packages/` or `apps/` directory,
/// so single-package projects never pay for the check.
fn check_w022_packages(report: &mut LintReport, plan: &PlanFile) {
    let Some(root) = workspace_root(&plan.path) else {
        return;
    };
    if !root.join("packages").is_dir() && !root.join("apps").is_dir() {
        return;
    }

    let is_id_header = |line: &str| {
        line.starts_with('|') && line.split('|').nth(1).is_some_and(|c| c.trim() == "ID")
    };

    let mut pkg_col: Option<usize> = None;
    let mut header_seen = false;
    let mut table_done = false;
    for (index, line) in plan.lines.iter().enumerate() {
        let ln = index + 1;
        if !table_done {
            if !header_seen {
                if is_id_header(line) {
                    pkg_col = line.split('|').position(|c| c.trim() == "Packages");
                    header_seen = true;
                    continue;
                }
            } else if line.starts_with('|') {
                // Skip separator rows and repeated headers; the first data row
                // is authoritative (mirrors `module_type`).
                if line.chars().all(|c| matches!(c, '|' | ':' | '-' | ' ')) || is_id_header(line) {
                    continue;
                }
                if let Some(col) = pkg_col {
                    let value = line.split('|').nth(col).unwrap_or("").trim().to_string();
                    if !value.is_empty() {
                        check_w022_entries(report, &plan.path, &value, ln, &root);
                    }
                }
                table_done = true;
            }
        }
        if let Some(rest) = line.trim_start().strip_prefix("- **Packages:**") {
            let value = rest.trim().to_string();
            if !value.is_empty() {
                check_w022_entries(report, &plan.path, &value, ln, &root);
            }
        }
    }
}

/// Canonical `Reasoning:` vocabulary (SPEC-002). Matched case-insensitively;
/// harnesses map `max` onto their own top tier (`xhigh`, `max`, …).
pub const REASONING_LEVELS: [&str; 4] = ["low", "medium", "high", "max"];

/// One `Reasoning:` value. Values with characters outside `[A-Za-z]` are
/// placeholder prose (e.g. `_(optional)_`, `low | medium | high`), not a level
/// — skipped, mirroring W022's placeholder rule.
fn check_w023_value(report: &mut LintReport, path: &str, value: &str, line: usize) {
    let value = value.trim().trim_matches('`').trim();
    if value.is_empty() || !value.chars().all(|c| c.is_ascii_alphabetic()) {
        return;
    }
    if !REASONING_LEVELS.contains(&value.to_ascii_lowercase().as_str()) {
        report.add(
            path,
            Severity::Warning,
            "W023",
            format!(
                "Reasoning level '{value}' is not one of {}",
                REASONING_LEVELS.join(", ")
            ),
            Some(line),
        );
    }
}

/// W023: a `Reasoning:` level (metadata-table column or work-item field)
/// outside the canonical `low | medium | high | max` vocabulary (SPEC-002).
/// The field is optional; only a present, malformed value warns. `Model:` is
/// deliberately unchecked — model identifiers are harness-specific.
fn check_w023_reasoning(report: &mut LintReport, plan: &PlanFile) {
    let is_id_header = |line: &str| {
        line.starts_with('|') && line.split('|').nth(1).is_some_and(|c| c.trim() == "ID")
    };

    let mut col: Option<usize> = None;
    let mut header_seen = false;
    let mut table_done = false;
    for (index, line) in plan.lines.iter().enumerate() {
        let ln = index + 1;
        if !table_done {
            if !header_seen {
                if is_id_header(line) {
                    col = line.split('|').position(|c| c.trim() == "Reasoning");
                    header_seen = true;
                    continue;
                }
            } else if line.starts_with('|') {
                // Skip separator rows and repeated headers; the first data row
                // is authoritative (mirrors `module_reasoning`).
                if line.chars().all(|c| matches!(c, '|' | ':' | '-' | ' ')) || is_id_header(line) {
                    continue;
                }
                if let Some(col) = col {
                    let value = line.split('|').nth(col).unwrap_or("").trim().to_string();
                    check_w023_value(report, &plan.path, &value, ln);
                }
                table_done = true;
            }
        }
        if let Some(rest) = line.trim_start().strip_prefix("- **Reasoning:**") {
            check_w023_value(report, &plan.path, rest, ln);
        }
    }
}

/// W027: a hand-written `N/M` count that disagrees with the module's work items
/// (CIB-020). It may be in a `Progress` column of the metadata table or on a
/// `- **Progress:**` line outside the work items. A count of coordinated items is
/// about other modules, and a journal module has its own rules (D-013).
fn check_w027_progress(report: &mut LintReport, plan: &PlanFile) {
    let mut stated: Vec<(usize, String)> = Vec::new();
    if let Some((line, value)) = plan.metadata_cell("Progress") {
        if value.to_lowercase().starts_with("journal") {
            return;
        }
        stated.push((line, value));
    }
    let (mut fence, mut in_item) = (false, false);
    for (index, line) in plan.lines.iter().enumerate() {
        if line.starts_with("```") || line.starts_with("~~~") {
            fence = !fence;
        } else if fence {
            continue;
        } else if line.starts_with("## ") || line.starts_with("### ") {
            in_item = parser::parse_work_item_id(line).is_some();
        } else if !in_item && let Some(value) = line.strip_prefix("- **Progress:**") {
            stated.push((index + 1, value.to_string()));
        }
    }
    let stated: Vec<(usize, usize, usize)> = stated
        .iter()
        .filter(|(_, value)| !value.to_lowercase().contains("coordinated"))
        .filter_map(|(line, value)| stated_count(value).map(|(done, total)| (*line, done, total)))
        .collect();
    if stated.is_empty() {
        return;
    }

    let (mut total, mut done, mut closed) = (0, 0, 0);
    for item in plan.work_items() {
        let content = parser::outside_fences(&plan.item_content(item.line));
        let status = parser::item_status(&parser::field_value(&content, "Status"), &item.header);
        total += 1;
        if crate::next::satisfies_dependency(&status) {
            done += 1;
        } else if status == parser::SUPERSEDED {
            closed += 1;
        }
    }
    if total == 0 {
        return;
    }

    for (line, says_done, says_total) in stated {
        // Items closed without delivery may be left out of the total.
        if says_done == done && (says_total == total || says_total == total - closed) {
            continue;
        }
        let note = if closed > 0 {
            format!(" ({closed} closed without delivery)")
        } else {
            String::new()
        };
        report.add(
            &plan.path,
            Severity::Warning,
            "W027",
            format!(
                "Progress says {says_done}/{says_total}, but {done} of {total} work items are finished{note}"
            ),
            Some(line),
        );
    }
}

/// The `N/M` at the start of a value: `^\s*[0-9]{1,6}\s*/\s*[0-9]{1,6}`, not
/// followed by another digit or slash, which would make it a date.
fn stated_count(value: &str) -> Option<(usize, usize)> {
    let number = |text: &str| {
        let end = text
            .find(|c: char| !c.is_ascii_digit())
            .unwrap_or(text.len());
        (1..=6)
            .contains(&end)
            .then(|| (text[..end].parse().ok(), text[end..].to_string()))
    };
    let (done, rest) = number(value.trim_start())?;
    let (total, rest) = number(rest.trim_start().strip_prefix('/')?.trim_start())?;
    if rest.starts_with('/') {
        return None;
    }
    Some((done?, total?))
}

/// W002: a conductor module's coordination sections reference a work-item ID
/// that resolves nowhere in the plan tree — most likely a typo. Conductor
/// modules legitimately reference IDs owned by other modules (that is the
/// point), so cross-file references are expected here; only unresolved ones
/// are flagged. Vertical-module dependency typos remain W003's job.
fn check_w002_conductor_refs(report: &mut LintReport, plan: &PlanFile, tree_ids: &HashSet<String>) {
    const SECTIONS: [&str; 2] = ["## Coordinated Modules", "## Cross-Module Work Items"];
    for section in SECTIONS {
        let Some(header_line) = plan.section_line(section) else {
            continue;
        };
        let mut in_comment = false;
        for (offset, line) in plan.section_content(section).iter().enumerate() {
            let trimmed = line.trim_start();
            if in_comment {
                if trimmed.contains("-->") {
                    in_comment = false;
                }
                continue;
            }
            if trimmed.starts_with("<!--") {
                in_comment = !trimmed.contains("-->");
                continue;
            }
            for id in extract_dep_ids(line) {
                if !tree_ids.contains(&id) {
                    report.add(
                        &plan.path,
                        Severity::Warning,
                        "W002",
                        format!("Cross-module reference '{id}' not found in plan tree"),
                        Some(header_line + 1 + offset),
                    );
                }
            }
        }
    }
}

/// W017: active module missing or stale `**Last reviewed:**` field.
/// Threshold configurable via APS_STALE_DAYS (default 60).
fn check_w017_last_reviewed(report: &mut LintReport, plan: &PlanFile) {
    let status = plan.status().unwrap_or_default().to_lowercase();
    if !(status.starts_with("ready") || status.starts_with("in progress")) {
        return;
    }

    let reviewed = plan.lines.iter().find_map(|line| {
        let rest = line.strip_prefix("**Last reviewed:**")?;
        let date = rest.trim_start_matches(' ');
        let date = date.get(..10)?;
        crate::date::parse_civil_date(date).map(|epoch_days| (date.to_string(), epoch_days))
    });

    let Some((date, reviewed_days)) = reviewed else {
        report.add(
            &plan.path,
            Severity::Warning,
            "W017",
            "Active module has no **Last reviewed:** field",
            None,
        );
        return;
    };

    let stale_days: i64 = std::env::var("APS_STALE_DAYS")
        .ok()
        .filter(|v| !v.is_empty() && v.chars().all(|c| c.is_ascii_digit()))
        .and_then(|v| v.parse().ok())
        .unwrap_or(60);

    let age_days = crate::date::today_civil_days() - reviewed_days;
    if age_days > stale_days {
        let line = plan
            .lines
            .iter()
            .position(|l| l.starts_with("**Last reviewed:**"))
            .map(|index| index + 1);
        report.add(
            &plan.path,
            Severity::Warning,
            "W017",
            format!("Last reviewed {date} is {age_days} days old (threshold: {stale_days})"),
            line,
        );
    }
}

fn lint_work_items(
    report: &mut LintReport,
    plan: &PlanFile,
    tree_ids: &HashSet<String>,
    child_ids: &ChildRegistry,
    closed_ids: &HashSet<String>,
) {
    // Uppercase-only IDs for the dependency known-set, matching
    // `grep -oE '^### [A-Z]+-[0-9]+:'`.
    let all_ids: Vec<String> = plan
        .work_items()
        .iter()
        .filter_map(|item| {
            let id = parser::parse_work_item_id(&item.header)?;
            id.chars()
                .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit() || c == '-')
                .then(|| id.to_string())
        })
        .collect();

    // Module status gates W018 (terminal modules are exempt archives).
    let module_status = plan.status().unwrap_or_default();

    for item in plan.work_items() {
        check_w001_id_format(report, plan, &item.header, item.line);
        check_e005_required_fields(report, plan, &item.header, item.line);
        check_w003_dependencies(report, plan, item.line, &all_ids, tree_ids, child_ids);
        check_w018_terminal_validation(report, plan, &item.header, item.line, &module_status);
        check_w024_ready_questions(report, plan, &item.header, item.line);
        check_w025_closed_dependency(report, plan, &item.header, item.line, child_ids, closed_ids);
        check_w026_blocked_reason(report, plan, &item.header, item.line);
        check_w028_release_intent(report, plan, &item.header, item.line);
    }
}

/// W024: a Ready work item that still has `Open questions:` (PROMO-001). Ready
/// authorises execution, so the decision is owed first.
fn check_w024_ready_questions(report: &mut LintReport, plan: &PlanFile, header: &str, line: usize) {
    let content = parser::outside_fences(&plan.item_content(line));
    let ready = parser::field_value(&content, "Status").starts_with("Ready");
    if ready && parser::gate_is_set(&content, "Open questions") {
        report.add(
            &plan.path,
            Severity::Warning,
            "W024",
            format!("{header}: Ready with unresolved Open questions"),
            Some(line),
        );
    }
}

/// W025: a Ready or Draft work item that depends on one closed without delivery
/// (CIB-017). Nothing will ever satisfy that dependency, so a person must
/// re-point or close the item.
fn check_w025_closed_dependency(
    report: &mut LintReport,
    plan: &PlanFile,
    header: &str,
    line: usize,
    child_ids: &ChildRegistry,
    closed_ids: &HashSet<String>,
) {
    if closed_ids.is_empty() {
        return;
    }
    let content = parser::outside_fences(&plan.item_content(line));
    let status = parser::item_status(&parser::field_value(&content, "Status"), header);
    if status != "Ready" && status != "Draft" {
        return;
    }

    let mut seen = HashSet::new();
    for token in parser::dep_refs(&parser::field_value(&content, "Dependencies")) {
        // A cross-tree reference counts only when that child is in scope (D-003).
        let id = match token.split_once(':') {
            Some((child, id)) => {
                if !child_ids.get(child).is_some_and(|ids| ids.contains(id)) {
                    continue;
                }
                id
            }
            None => token.as_str(),
        };
        if closed_ids.contains(id) && seen.insert(token.clone()) {
            report.add(
                &plan.path,
                Severity::Warning,
                "W025",
                format!("{header}: depends on '{token}', which was closed without delivery"),
                Some(line),
            );
        }
    }
}

/// W026: a Blocked work item that does not say why (CIB-019). A date on its own is
/// not a reason.
fn check_w026_blocked_reason(report: &mut LintReport, plan: &PlanFile, header: &str, line: usize) {
    let content = parser::outside_fences(&plan.item_content(line));
    let status = parser::field_value(&content, "Status");
    let letters = status.trim_start_matches(|c: char| !c.is_ascii_alphabetic());
    if let Some(reason) = letters.strip_prefix("Blocked")
        && !has_words(reason)
    {
        report.add(
            &plan.path,
            Severity::Warning,
            "W026",
            format!("{header}: Blocked with no reason"),
            Some(line),
        );
    }
}

/// W028: a release hold with nothing to lift it, or an intent the tools do not know
/// and so treat as a hold (REL-006).
fn check_w028_release_intent(report: &mut LintReport, plan: &PlanFile, header: &str, line: usize) {
    let content = parser::outside_fences(&plan.item_content(line));
    let release = parser::release_intent(&content);
    let message = if !release.known {
        format!(
            "{header}: Release intent '{}' is not candidate, hold, or never, so it counts as hold",
            release.word
        )
    } else if release.intent == Intent::Hold && release.condition.is_empty() {
        format!("{header}: Release intent is hold with no Hold condition")
    } else {
        return;
    };
    report.add(&plan.path, Severity::Warning, "W028", message, Some(line));
}

/// True when text holds anything besides digits, spaces, and punctuation. `#`
/// counts, because `#42` names an issue.
fn has_words(text: &str) -> bool {
    text.chars().any(|c| {
        c == '#'
            || !(c.is_whitespace()
                || c.is_ascii_digit()
                || c.is_ascii_punctuation()
                || matches!(c, '—' | '–' | '…'))
    })
}

/// W018: terminal work item missing Validation in an active module —
/// completion that the audit cannot verify. Warning only.
fn check_w018_terminal_validation(
    report: &mut LintReport,
    plan: &PlanFile,
    header: &str,
    line: usize,
    module_status: &str,
) {
    // Skip when the whole module is terminal (archive compaction is sanctioned).
    let module_lower = module_status.to_lowercase();
    if [
        "done", "complete", "merged", "released", "shipped", "archived",
    ]
    .iter()
    .any(|word| module_lower.starts_with(word))
    {
        return;
    }

    let content = plan.item_content(line);

    // An explicit Status field is authoritative; the header suffix only
    // counts when no field is present.
    let status = content
        .iter()
        .find_map(|l| l.strip_prefix("- **Status:**"))
        .map(str::trim_start);
    let terminal = match status {
        Some(value) if !value.is_empty() => is_terminal_status(value),
        _ => header_has_terminal_suffix(header),
    };
    if !terminal {
        return;
    }

    if !content.iter().any(|l| l.starts_with("- **Validation")) {
        report.add(
            &plan.path,
            Severity::Warning,
            "W018",
            format!("{header}: Complete item has no Validation — completion cannot be audited"),
            Some(line),
        );
    }
}

/// `(—|--) *(done|complete|merged|released|shipped)\b` (case-insensitive).
fn header_has_terminal_suffix(header: &str) -> bool {
    let lower = header.to_lowercase();
    let mut search = lower.as_str();
    loop {
        let (at, dash_len) = match (search.find('—'), search.find("--")) {
            (Some(em), Some(da)) if em <= da => (em, '—'.len_utf8()),
            (Some(em), None) => (em, '—'.len_utf8()),
            (_, Some(da)) => (da, 2),
            (None, None) => return false,
        };
        let rest = search[at + dash_len..].trim_start_matches(' ');
        if ["done", "complete", "merged", "released", "shipped"]
            .iter()
            .any(|word| {
                rest.starts_with(word)
                    && !rest[word.len()..]
                        .chars()
                        .next()
                        .is_some_and(|c| c.is_ascii_alphanumeric() || c == '_')
            })
        {
            return true;
        }
        search = &search[at + dash_len..];
    }
}

fn check_w001_id_format(report: &mut LintReport, plan: &PlanFile, header: &str, line: usize) {
    // `sed 's/^### \([A-Za-z0-9-]*\):.*/\1/'` then `^[A-Z]+-[0-9]{3}$`.
    let id = header
        .strip_prefix("### ")
        .and_then(|rest| rest.split(':').next())
        .unwrap_or(header);

    let valid = id.split_once('-').is_some_and(|(prefix, digits)| {
        !prefix.is_empty()
            && prefix.chars().all(|c| c.is_ascii_uppercase())
            && digits.len() == 3
            && digits.chars().all(|c| c.is_ascii_digit())
    });

    if !valid {
        report.add(
            &plan.path,
            Severity::Warning,
            "W001",
            format!("Work item ID '{id}' should match pattern PREFIX-NNN (e.g., AUTH-001)"),
            Some(line),
        );
    }
}

fn check_e005_required_fields(report: &mut LintReport, plan: &PlanFile, header: &str, line: usize) {
    let content = plan.item_content(line);

    // Finished and closed items are exempt:
    // `- **Status:** <done|complete|merged|released|shipped|superseded|removed>\b`.
    let status = content
        .iter()
        .find_map(|l| l.strip_prefix("- **Status:**"))
        .map(str::trim_start)
        .unwrap_or("");
    if is_terminal_status(status) || starts_with_word(status, &["superseded", "removed"]) {
        return;
    }

    for (field, label) in [
        ("- **Intent:**", "**Intent:**"),
        ("- **Expected Outcome:**", "**Expected Outcome:**"),
        ("- **Validation:**", "**Validation:**"),
    ] {
        if !content.iter().any(|l| l.starts_with(field)) {
            report.add(
                &plan.path,
                Severity::Error,
                "E005",
                format!("{header}: Missing {label} field"),
                Some(line),
            );
        }
    }
}

fn is_terminal_status(status: &str) -> bool {
    starts_with_word(
        status,
        &["done", "complete", "merged", "released", "shipped"],
    )
}

/// `^(word|…)\b`, case-insensitive.
fn starts_with_word(status: &str, words: &[&str]) -> bool {
    let lower = status.to_lowercase();
    words.iter().any(|word| {
        lower.starts_with(word)
            && !lower[word.len()..]
                .chars()
                .next()
                .is_some_and(|c| c.is_ascii_alphanumeric() || c == '_')
    })
}

fn check_w003_dependencies(
    report: &mut LintReport,
    plan: &PlanFile,
    item_line: usize,
    all_ids: &[String],
    tree_ids: &HashSet<String>,
    child_ids: &ChildRegistry,
) {
    // First `- **Dependencies:**` line after the header, before the next
    // heading. Fence-aware (ISS-001): a fenced Dependencies lookalike is an
    // example, and a fenced heading is not a terminator.
    let mask = parser::fence_mask(&plan.lines);
    let deps_line = plan.lines[item_line..]
        .iter()
        .enumerate()
        .take_while(|(offset, l)| {
            mask[item_line + offset] || (!l.starts_with("## ") && !l.starts_with("### "))
        })
        .find(|(offset, l)| !mask[item_line + offset] && l.starts_with("- **Dependencies:**"))
        .map(|(_, l)| l);
    let Some(deps_line) = deps_line else {
        return;
    };

    // `grep -oE '([a-z0-9][a-z0-9-]*:)?[A-Z]+-[0-9]{3}'` over the single line,
    // keeping any cross-tree `<name>:` prefix alongside bare IDs (MONO-007).
    for tok in extract_dep_tokens(deps_line) {
        if let Some((cname, cid)) = tok.split_once(':') {
            // Cross-tree reference: resolve only when the named child is in
            // scope (present with ≥1 ID); otherwise it is an intentional
            // external ref and a standalone child must still lint clean
            // (MONO-007 / D-003).
            if let Some(ids) = child_ids.get(cname)
                && !ids.is_empty()
                && !ids.contains(cid)
            {
                report.add(
                    &plan.path,
                    Severity::Warning,
                    "W003",
                    format!("Cross-tree dependency '{tok}' not found in child '{cname}'"),
                    dep_line_number(plan, &tok),
                );
            }
        } else if !all_ids.iter().any(|id| id == &tok) && !tree_ids.contains(&tok) {
            // Bare ID: resolve in-file first, then against the plan-tree index
            // (cross-module dependencies and decision references are legit).
            report.add(
                &plan.path,
                Severity::Warning,
                "W003",
                format!("Dependency '{tok}' not found in plan"),
                dep_line_number(plan, &tok),
            );
        }
    }
}

/// Line of the first `Dependencies:.*<token>` match in the file (1-based),
/// mirroring bash `grep -n "Dependencies:.*$tok"`.
fn dep_line_number(plan: &PlanFile, token: &str) -> Option<usize> {
    plan.lines
        .iter()
        .position(|l| {
            l.find("Dependencies:")
                .is_some_and(|at| l[at..].contains(token))
        })
        .map(|index| index + 1)
}

/// `grep -oE '([a-z0-9][a-z0-9-]*:)?[A-Z]+-[0-9]{3}'` — a work-item ID with an
/// optional cross-tree `<name>:` prefix. Leftmost, non-overlapping matches, as
/// POSIX `grep -oE` yields them.
fn extract_dep_tokens(line: &str) -> Vec<String> {
    let chars: Vec<char> = line.chars().collect();
    let mut tokens = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        if let Some(end) = match_token_at(&chars, i) {
            tokens.push(chars[i..end].iter().collect());
            i = end;
        } else {
            i += 1;
        }
    }
    tokens
}

/// End index (exclusive) of a token match beginning exactly at `i`, or None.
/// A prefix char (lowercase/digit) and an ID start (uppercase) are disjoint at
/// a given position, so at most one alternative can begin there.
fn match_token_at(chars: &[char], i: usize) -> Option<usize> {
    let c = chars[i];
    if c.is_ascii_lowercase() || c.is_ascii_digit() {
        // Optional prefix: `[a-z0-9][a-z0-9-]*:` then the ID immediately after.
        let mut j = i + 1;
        while j < chars.len()
            && (chars[j].is_ascii_lowercase() || chars[j].is_ascii_digit() || chars[j] == '-')
        {
            j += 1;
        }
        if j < chars.len() && chars[j] == ':' {
            return match_id_at(chars, j + 1);
        }
        return None;
    }
    match_id_at(chars, i)
}

/// End index (exclusive) of `[A-Z]+-[0-9]{3}` starting at `i`, or None. Takes
/// exactly three digits (grep `{3}` matches the first three of a longer run).
fn match_id_at(chars: &[char], i: usize) -> Option<usize> {
    if i >= chars.len() || !chars[i].is_ascii_uppercase() {
        return None;
    }
    let mut j = i;
    while j < chars.len() && chars[j].is_ascii_uppercase() {
        j += 1;
    }
    if j >= chars.len() || chars[j] != '-' {
        return None;
    }
    let ds = j + 1;
    let mut k = ds;
    while k < chars.len() && chars[k].is_ascii_digit() && k - ds < 3 {
        k += 1;
    }
    (k - ds == 3).then_some(k)
}

/// `grep -oE '[A-Z]+-[0-9]{3}'` — uppercase run + dash + exactly 3 digits
/// (longest digit run must be 3; grep would match the first 3 of 4+ digits,
/// mirror that).
fn extract_dep_ids(line: &str) -> Vec<String> {
    let chars: Vec<char> = line.chars().collect();
    let mut ids = Vec::new();
    let mut i = 0;
    while i < chars.len() {
        if chars[i].is_ascii_uppercase() {
            let start = i;
            while i < chars.len() && chars[i].is_ascii_uppercase() {
                i += 1;
            }
            if i < chars.len() && chars[i] == '-' {
                let digits_start = i + 1;
                let mut j = digits_start;
                while j < chars.len() && chars[j].is_ascii_digit() && j - digits_start < 3 {
                    j += 1;
                }
                if j - digits_start == 3 {
                    ids.push(chars[start..j].iter().collect());
                    i = j;
                }
            }
            continue;
        }
        i += 1;
    }
    ids
}

// --- Issues rules -----------------------------------------------------------------

fn lint_issues(report: &mut LintReport, plan: &PlanFile) {
    if !plan.has_section("## Issues") {
        report.add(
            &plan.path,
            Severity::Error,
            "E010",
            "Missing ## Issues section",
            None,
        );
    }
    if !plan.has_section("## Questions") {
        report.add(
            &plan.path,
            Severity::Error,
            "E011",
            "Missing ## Questions section",
            None,
        );
    }

    if plan.has_section("## Issues") {
        check_tracker_fields(
            report,
            plan,
            "## Issues",
            "ISS-",
            "W010",
            &["Status", "Discovered", "Severity"],
        );
        check_id_format(
            report,
            plan,
            "ISS-",
            "W012",
            "Issue ID should be ISS-NNN format (e.g., ISS-001)",
            "Issue ID prefix must be uppercase ISS- (found wrong casing)",
        );
    }
    if plan.has_section("## Questions") {
        check_tracker_fields(
            report,
            plan,
            "## Questions",
            "Q-",
            "W011",
            &["Status", "Discovered", "Priority"],
        );
        check_id_format(
            report,
            plan,
            "Q-",
            "W013",
            "Question ID should be Q-NNN format (e.g., Q-001)",
            "Question ID prefix must be uppercase Q- (found wrong casing)",
        );
    }
}

/// W010/W011 — note: line numbers are relative to the section content,
/// not the file (bash greps the extracted section text).
fn check_tracker_fields(
    report: &mut LintReport,
    plan: &PlanFile,
    section: &str,
    id_prefix: &str,
    code: &'static str,
    fields: &[&str],
) {
    let content = plan.section_content(section);
    let header_pattern = |line: &str| -> Option<String> {
        let rest = line.strip_prefix("### ")?;
        let rest = rest.strip_prefix(id_prefix)?;
        let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
        if digits.len() == 3 && rest[digits.len()..].starts_with(':') {
            Some(format!("{id_prefix}{digits}"))
        } else {
            None
        }
    };

    for (index, line) in content.iter().enumerate() {
        let Some(id) = header_pattern(line) else {
            continue;
        };
        let section_line = index + 1; // 1-based within the section content
        let entry: Vec<&str> = content[index + 1..]
            .iter()
            .take_while(|l| !l.starts_with("## ") && !l.starts_with("### "))
            .copied()
            .collect();

        for field in fields {
            let has_field = entry.iter().any(|l| {
                l.strip_prefix('|')
                    .map(|rest| rest.trim_start_matches(' '))
                    .and_then(|rest| rest.strip_prefix(field))
                    .map(|rest| rest.trim_start_matches(' ').starts_with('|'))
                    .unwrap_or(false)
            });
            if !has_field {
                let detail = match *field {
                    "Discovered" => format!("{id}: Missing Discovered field (traceability)"),
                    other => format!("{id}: Missing {other} field in metadata table"),
                };
                report.add(
                    &plan.path,
                    Severity::Warning,
                    code,
                    detail,
                    Some(section_line),
                );
            }
        }
    }
}

/// W012/W013 — headers with the right prefix but wrong format, plus
/// wrong-case prefixes. Line numbers are file lines here.
fn check_id_format(
    report: &mut LintReport,
    plan: &PlanFile,
    prefix: &str,
    code: &'static str,
    format_message: &str,
    case_message: &str,
) {
    for (index, line) in plan.lines.iter().enumerate() {
        let header_prefix = format!("### {prefix}");
        if line.starts_with(&header_prefix) {
            let rest = &line[header_prefix.len()..];
            let digits: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
            let well_formed = digits.len() == 3 && rest[digits.len()..].starts_with(':');
            if !well_formed {
                report.add(
                    &plan.path,
                    Severity::Warning,
                    code,
                    format_message,
                    Some(index + 1),
                );
            }
        }
    }
    // Wrong-case prefixes (e.g. `### iss-`, `### q-`).
    for (index, line) in plan.lines.iter().enumerate() {
        let lower = line.to_lowercase();
        let wanted = format!("### {}", prefix.to_lowercase());
        if lower.starts_with(&wanted) && !line.starts_with(&format!("### {prefix}")) {
            report.add(
                &plan.path,
                Severity::Warning,
                code,
                case_message,
                Some(index + 1),
            );
        }
    }
}

// --- Design rules ------------------------------------------------------------------

fn lint_design(report: &mut LintReport, plan: &PlanFile) {
    if !plan.has_section("## Problem") {
        report.add(
            &plan.path,
            Severity::Warning,
            "W014",
            "Missing ## Problem section",
            None,
        );
    }
    if !plan.has_section("## Design") {
        report.add(
            &plan.path,
            Severity::Warning,
            "W015",
            "Missing ## Design section",
            None,
        );
    }
    let head = plan.lines.iter().take(20);
    let has_field_header = head.clone().any(|l| table_row_starts_with(l, "Field"));
    let has_status_row = head.clone().any(|l| table_row_starts_with(l, "Status"));
    if !(has_field_header && has_status_row) {
        report.add(
            &plan.path,
            Severity::Warning,
            "W016",
            "Missing metadata table with Status field",
            None,
        );
    }
}

// --- Release rules -------------------------------------------------------------

/// Validate a release narrative under `plans/releases/` (REL-003). Release
/// files are versioned narratives, so the rules are structural: a versioned
/// filename, a header table that records the target and status, and the
/// Release Theme + What Ships sections that carry the narrative.
fn lint_release(report: &mut LintReport, plan: &PlanFile) {
    let normalized = plan.path.replace('\\', "/");
    let basename = normalized.rsplit('/').next().unwrap_or(&normalized);
    if !is_release_filename(basename) {
        report.add(
            &plan.path,
            Severity::Error,
            "R001",
            "Release file must be named v<version>.md (e.g. v0.3.0.md)",
            None,
        );
    }

    if !has_release_header(plan) {
        report.add(
            &plan.path,
            Severity::Error,
            "R002",
            "Missing release header table with Target and Status fields",
            None,
        );
    }

    if !plan.has_section("## Release Theme") {
        report.add(
            &plan.path,
            Severity::Error,
            "R003",
            "Missing ## Release Theme section",
            None,
        );
    }
    if !plan.has_section("## What Ships") {
        report.add(
            &plan.path,
            Severity::Error,
            "R004",
            "Missing ## What Ships section",
            None,
        );
    }
}

/// Three numeric components with optional dot-separated ASCII prerelease/build
/// identifiers. This checks a plausible version shape, not SemVer precedence.
fn is_release_filename(basename: &str) -> bool {
    let Some(version) = basename
        .strip_prefix('v')
        .and_then(|s| s.strip_suffix(".md"))
    else {
        return false;
    };
    let identifiers = |s: &str| {
        s.split('.').all(|part| {
            !part.is_empty() && part.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-')
        })
    };
    let core = if let Some((core, build)) = version.split_once('+') {
        if !identifiers(build) {
            return false;
        }
        core
    } else {
        version
    };
    let core = if let Some((core, pre)) = core.split_once('-') {
        if !identifiers(pre) {
            return false;
        }
        core
    } else {
        core
    };
    let parts: Vec<_> = core.split('.').collect();
    parts.len() == 3
        && parts
            .iter()
            .all(|part| !part.is_empty() && part.bytes().all(|c| c.is_ascii_digit()))
}

/// Target and Status must be body rows of one table in the first 20 lines.
/// Require a header row followed by a Markdown separator; ignore fenced examples.
fn has_release_header(plan: &PlanFile) -> bool {
    let mut previous_row = false;
    let mut table = false;
    let mut target = false;
    let mut status = false;
    let mut fence = false;
    for line in plan.lines.iter().take(20) {
        if line.starts_with("```") || line.starts_with("~~~") {
            fence = !fence;
        }
        if fence || !line.starts_with('|') {
            previous_row = false;
            table = false;
            target = false;
            status = false;
            continue;
        }
        let row = line
            .trim_end_matches([' ', '\r'])
            .strip_prefix('|')
            .unwrap();
        let cells: Vec<_> = row.strip_suffix('|').unwrap_or(row).split('|').collect();
        let separator = cells.len() >= 2
            && cells.iter().all(|cell| {
                let cell = cell.trim_matches(' ');
                let cell = cell.strip_prefix(':').unwrap_or(cell);
                let cell = cell.strip_suffix(':').unwrap_or(cell);
                cell.len() >= 3 && cell.bytes().all(|c| c == b'-')
            });
        if previous_row && separator {
            table = true;
            target = false;
            status = false;
        } else if table {
            target |= table_row_starts_with(line, "Target");
            status |= table_row_starts_with(line, "Status");
            if target && status {
                return true;
            }
        }
        previous_row = true;
    }
    false
}

fn table_row_starts_with(line: &str, cell: &str) -> bool {
    line.strip_prefix('|')
        .map(|rest| rest.trim_start_matches(' '))
        .and_then(|rest| rest.strip_prefix(cell))
        .map(|rest| rest.trim_start_matches(' ').starts_with('|'))
        .unwrap_or(false)
}

// --- Output ------------------------------------------------------------------------

struct Palette {
    red: &'static str,
    yellow: &'static str,
    green: &'static str,
    gray: &'static str,
    bold: &'static str,
    reset: &'static str,
}

impl Palette {
    fn detect() -> Self {
        if std::io::stdout().is_terminal() {
            Self {
                red: "\x1b[0;31m",
                yellow: "\x1b[1;33m",
                green: "\x1b[0;32m",
                gray: "\x1b[0;90m",
                bold: "\x1b[1m",
                reset: "\x1b[0m",
            }
        } else {
            Self {
                red: "",
                yellow: "",
                green: "",
                gray: "",
                bold: "",
                reset: "",
            }
        }
    }
}

/// Text output, matching `print_text_results`.
pub fn render_text(report: &LintReport) -> String {
    let palette = Palette::detect();
    let mut out = String::new();

    for (path, _) in &report.files {
        out.push_str(&format!("{}{}{}\n", palette.bold, path, palette.reset));
        let findings: Vec<&Finding> = report.findings.iter().filter(|f| &f.path == path).collect();
        if findings.is_empty() {
            out.push_str(&format!("  {}✓{} valid\n", palette.green, palette.reset));
        } else {
            for finding in findings {
                let color = match finding.severity {
                    Severity::Error => palette.red,
                    Severity::Warning => palette.yellow,
                };
                let line_info = finding
                    .line
                    .map(|line| format!(" {}(line {line}){}", palette.gray, palette.reset))
                    .unwrap_or_default();
                out.push_str(&format!(
                    "  {}{}:{} {}{}\n",
                    color, finding.code, palette.reset, finding.message, line_info
                ));
            }
        }
        out.push('\n');
    }

    let total_files = report.files.len();
    let errors = report.errors();
    let warnings = report.warnings();
    let mut summary = format!("{total_files} file");
    if total_files != 1 {
        summary.push('s');
    }
    summary.push_str(" checked");

    if errors == 0 && warnings == 0 {
        out.push_str(&format!(
            "{}{summary}, no issues{}\n",
            palette.green, palette.reset
        ));
    } else {
        let mut parts = Vec::new();
        if errors > 0 {
            let s = if errors != 1 { "s" } else { "" };
            parts.push(format!("{}{errors} error{s}{}", palette.red, palette.reset));
        }
        if warnings > 0 {
            let s = if warnings != 1 { "s" } else { "" };
            parts.push(format!(
                "{}{warnings} warning{s}{}",
                palette.yellow, palette.reset
            ));
        }
        out.push_str(&format!("{summary}, {}\n", parts.join(", ")));
    }

    out
}

/// JSON output, matching `print_json_results` byte-for-byte (single line,
/// strings unescaped exactly as bash interpolates them).
pub fn render_json(report: &LintReport) -> String {
    let mut json = String::from("{\"files\":[");

    for (index, (path, kind)) in report.files.iter().enumerate() {
        if index > 0 {
            json.push(',');
        }
        json.push_str(&format!(
            "{{\"path\":\"{path}\",\"type\":\"{}\",",
            kind.key()
        ));

        let entry = |finding: &Finding| {
            let mut item = format!(
                "{{\"code\":\"{}\",\"message\":\"{}\"",
                finding.code, finding.message
            );
            if let Some(line) = finding.line {
                item.push_str(&format!(",\"line\":{line}"));
            }
            item.push('}');
            item
        };

        let errors: Vec<String> = report
            .findings
            .iter()
            .filter(|f| &f.path == path && f.severity == Severity::Error)
            .map(entry)
            .collect();
        let warnings: Vec<String> = report
            .findings
            .iter()
            .filter(|f| &f.path == path && f.severity == Severity::Warning)
            .map(entry)
            .collect();

        json.push_str(&format!(
            "\"errors\":[{}],\"warnings\":[{}]}}",
            errors.join(","),
            warnings.join(",")
        ));
    }

    json.push_str(&format!(
        "],\"summary\":{{\"files\":{},\"errors\":{},\"warnings\":{}}}}}",
        report.files.len(),
        report.errors(),
        report.warnings()
    ));

    json
}

/// CLI entry. Returns the process exit code.
pub fn cmd_lint(target: &str, json: bool) -> i32 {
    match lint_target(target) {
        Ok(report) => {
            if json {
                println!("{}", render_json(&report));
            } else {
                print!("{}", render_text(&report));
            }
            if report.errors() > 0 { 1 } else { 0 }
        }
        Err(message) => {
            eprintln!("error: {message}");
            1
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn link_escapes_root_is_lexical() {
        for inside in [
            "./modules/a.aps.md",
            "modules/a.aps.md",
            "./modules/../modules/a.aps.md",
            "modules\\a.aps.md",
            ".",
        ] {
            assert!(!link_escapes_root(inside), "{inside} should stay inside");
        }
        for outside in [
            "../a.aps.md",
            "./modules/../../plans/a.aps.md",
            "/etc/hostname",
            "\\server\\share",
            "..\\a.aps.md",
            "modules/../..",
        ] {
            assert!(link_escapes_root(outside), "{outside} should escape");
        }
    }

    fn lint_text(path: &str, text: &str) -> LintReport {
        let mut report = LintReport::default();
        let plan = PlanFile::from_text(path, text);
        report
            .files
            .push((path.to_string(), parser::file_type(path)));
        let tree_ids = HashSet::new();
        let child_ids = ChildRegistry::new();
        match parser::file_type(path) {
            FileType::Index => lint_index(&mut report, &plan),
            FileType::Issues => lint_issues(&mut report, &plan),
            FileType::Design => lint_design(&mut report, &plan),
            FileType::Release => lint_release(&mut report, &plan),
            _ => lint_module(&mut report, &plan, &tree_ids, &child_ids, &HashSet::new()),
        }
        report
    }

    fn codes(report: &LintReport) -> Vec<&'static str> {
        report.findings.iter().map(|f| f.code).collect()
    }

    #[test]
    fn module_missing_sections_yield_errors() {
        let report = lint_text("plans/modules/x.aps.md", "# X\n\nNothing here.\n");
        assert_eq!(codes(&report), vec!["E001", "E002", "E003"]);
    }

    #[test]
    fn complete_items_skip_e005() {
        let text = "\
| ID | Status |\n| --- | --- |\n| X | Ready |\n\n## Purpose\n\ntext\n\n## Work Items\n\n### X-001: Done thing\n\n- **Status:** Complete 2026-01-01\n\n### X-002: Open thing\n\n- **Status:** Ready\n";
        let report = lint_text("plans/modules/x.aps.md", text);
        let e005: Vec<&Finding> = report
            .findings
            .iter()
            .filter(|f| f.code == "E005")
            .collect();
        assert_eq!(e005.len(), 3, "only X-002 misses all three fields");
        assert!(e005.iter().all(|f| f.message.contains("X-002")));
    }

    #[test]
    fn w003_flags_unknown_dependencies() {
        let text = "\
| ID | Status |\n| --- | --- |\n| X | Ready |\n\n## Purpose\n\ntext\n\n## Work Items\n\n### X-001: Thing\n\n- **Intent:** i\n- **Expected Outcome:** o\n- **Validation:** v\n- **Dependencies:** X-999\n";
        let report = lint_text("plans/modules/x.aps.md", text);
        assert!(codes(&report).contains(&"W003"));
        let w003 = report.findings.iter().find(|f| f.code == "W003").unwrap();
        assert!(w003.message.contains("X-999"));
    }

    #[test]
    fn w002_flags_conductor_typo_refs_but_not_valid_ones() {
        let text = "\
| ID | Type | Status |\n| --- | --------- | -------- |\n| REL | Conductor | Complete |\n\n\
## Purpose\n\ntext\n\n\
## Coordinated Modules\n\n\
| Module | Role | Status |\n| --- | --- | --- |\n| [install](./install.aps.md) | wires scaffold | Done |\n\n\
## Cross-Module Work Items\n\n\
- [INSTALL-014](./install.aps.md) — real, resolves in tree\n\
- [INSTALL-999](./install.aps.md) — typo, resolves nowhere\n\n\
## Work Items\n\n### REL-001: Thing\n\n- **Intent:** i\n- **Expected Outcome:** o\n- **Validation:** v\n";
        let plan = PlanFile::from_text("plans/modules/release-planning.aps.md", text);
        assert!(plan.is_conductor());
        let mut tree = HashSet::new();
        tree.insert("INSTALL-014".to_string());
        let mut report = LintReport::default();
        check_w002_conductor_refs(&mut report, &plan, &tree);
        let w002: Vec<&Finding> = report
            .findings
            .iter()
            .filter(|f| f.code == "W002")
            .collect();
        assert_eq!(
            w002.len(),
            1,
            "only INSTALL-999 is unresolved: {:?}",
            codes(&report)
        );
        assert!(w002[0].message.contains("INSTALL-999"));
    }

    #[test]
    fn w002_skipped_for_vertical_modules() {
        // A vertical module never carries these sections, and lint_module only
        // runs the conductor check when `is_conductor()`. An unmarked module
        // with a typo'd cross-ref in prose must not raise W002.
        let text = "\
| ID | Status |\n| --- | --- |\n| AUTH | Ready |\n\n\
## Purpose\n\nMentions FAKE-999 in passing.\n\n\
## Work Items\n\n### AUTH-001: Thing\n\n- **Intent:** i\n- **Expected Outcome:** o\n- **Validation:** v\n";
        let report = lint_text("plans/modules/auth.aps.md", text);
        assert!(
            !codes(&report).contains(&"W002"),
            "got {:?}",
            codes(&report)
        );
    }

    #[test]
    fn w006_flags_non_conductor_in_conductor_index_section() {
        use std::fs;
        let root = std::env::temp_dir().join("aps_w006_test");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("modules")).unwrap();
        // One conductor module, one vertical module mislisted as conductor.
        fs::write(
            root.join("modules/release-planning.aps.md"),
            "# Rel\n\n| ID | Type | Status |\n| --- | --- | --- |\n| REL | Conductor | Complete |\n\n## Purpose\n\nx\n\n## Work Items\n\n### REL-001: a\n",
        )
        .unwrap();
        fs::write(
            root.join("modules/auth.aps.md"),
            "# Auth\n\n| ID | Status |\n| --- | --- |\n| AUTH | Ready |\n\n## Purpose\n\nx\n\n## Work Items\n\n### AUTH-001: a\n",
        )
        .unwrap();
        let index = root.join("index.aps.md");
        fs::write(
            &index,
            "# Plan\n\n## Modules\n\n### Conductor / Crosscutting (Adopted)\n\n| Module | Status |\n| --- | --- |\n| [release-planning](./modules/release-planning.aps.md) | Complete |\n| [auth](./modules/auth.aps.md) | Ready |\n",
        )
        .unwrap();

        let plan = PlanFile::load(&index.to_string_lossy()).unwrap();
        let mut report = LintReport::default();
        check_w006_conductor_index(&mut report, &plan);

        let w006: Vec<&Finding> = report
            .findings
            .iter()
            .filter(|f| f.code == "W006")
            .collect();
        assert_eq!(
            w006.len(),
            1,
            "only auth is mislisted: {:?}",
            codes(&report)
        );
        assert!(w006[0].message.contains("auth.aps.md"));
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn w022_flags_unresolvable_packages_entries_only_in_monorepos() {
        use std::fs;
        let root = std::env::temp_dir().join("aps_w022_test");
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("packages/core")).unwrap();
        fs::create_dir_all(root.join("apps/api")).unwrap();
        fs::create_dir_all(root.join("plans/modules")).unwrap();
        let module = root.join("plans/modules/auth.aps.md");
        fs::write(
            &module,
            "# Auth\n\n| ID | Status | Packages |\n| --- | --- | --- |\n| AUTH | Complete | core, ghost |\n\n## Purpose\n\nx\n\n## Work Items\n\n### AUTH-001: a\n\n- **Status:** Complete\n- **Packages:** api, packages/core, _(monorepo only)_\n",
        )
        .unwrap();

        let plan = PlanFile::load(&module.to_string_lossy()).unwrap();
        let mut report = LintReport::default();
        check_w022_packages(&mut report, &plan);
        let w022: Vec<&Finding> = report
            .findings
            .iter()
            .filter(|f| f.code == "W022")
            .collect();
        // Only 'ghost' is unresolvable; 'core' (packages/), 'api' (apps/),
        // 'packages/core' (as given) resolve; placeholder prose is skipped.
        assert_eq!(w022.len(), 1, "got {:?}", codes(&report));
        assert!(w022[0].message.contains("ghost"));
        assert_eq!(w022[0].line, Some(5));

        // Without monorepo markers the check is silent even on bad entries.
        fs::remove_dir_all(root.join("packages")).unwrap();
        fs::remove_dir_all(root.join("apps")).unwrap();
        let mut quiet = LintReport::default();
        check_w022_packages(&mut quiet, &plan);
        assert!(
            !quiet.findings.iter().any(|f| f.code == "W022"),
            "gate must silence W022 without packages/ or apps/"
        );
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn w023_flags_reasoning_levels_outside_the_vocabulary() {
        let report = lint_text(
            "plans/modules/auth.aps.md",
            "# Auth\n\n| ID | Status | Model | Reasoning |\n| --- | --- | --- | --- |\n| AUTH | Complete | claude-opus-5 | Extreme |\n\n## Purpose\n\nx\n\n## Work Items\n\n### AUTH-001: a\n\n- **Status:** Complete\n- **Model:** anything-goes\n- **Reasoning:** High\n\n### AUTH-002: b\n\n- **Status:** Complete\n- **Reasoning:** hihg\n\n### AUTH-003: c\n\n- **Status:** Complete\n- **Reasoning:** low | medium | high | max\n",
        );
        let w023: Vec<&Finding> = report
            .findings
            .iter()
            .filter(|f| f.code == "W023")
            .collect();
        // Table 'Extreme' and item 'hihg' warn; 'High' is a case-insensitive
        // match; the placeholder prose is skipped; Model is never checked.
        assert_eq!(w023.len(), 2, "got {:?}", codes(&report));
        assert!(w023[0].message.contains("'Extreme'"));
        assert_eq!(w023[0].line, Some(5));
        assert!(w023[1].message.contains("'hihg'"));
        assert_eq!(w023[1].line, Some(22));
        assert!(
            !report
                .findings
                .iter()
                .any(|f| f.message.contains("anything-goes"))
        );
    }

    #[test]
    fn index_requires_modules_section() {
        let report = lint_text("plans/index.aps.md", "# Plan\n\n## Overview\n\ntext\n");
        assert_eq!(codes(&report), vec!["E004"]);
    }

    #[test]
    fn windows_index_path_uses_index_rules() {
        let report = lint_text(r"plans\index.aps.md", "# Plan\n\n## Overview\n\ntext\n");
        assert_eq!(codes(&report), vec!["E004"]);
    }

    #[test]
    fn issues_field_lines_are_section_relative() {
        let text = "\
# Issues\n\n## Issues\n\n### ISS-001: Broken\n\n| Status | Open |\n\n## Questions\n";
        let report = lint_text("plans/issues.md", text);
        let w010: Vec<&Finding> = report
            .findings
            .iter()
            .filter(|f| f.code == "W010")
            .collect();
        // Missing Discovered + Severity; header is line 2 of the section content.
        assert_eq!(w010.len(), 2);
        assert!(w010.iter().all(|f| f.line == Some(2)));
    }

    const VALID_RELEASE: &str = "\
# Release Plan: v0.3.0\n\n\
| Field  | Value   |\n| ------ | ------- |\n\
| Target | v0.3.0  |\n| Status | Shipped |\n\n\
## Release Theme\n\n\
**Theme** — narrative.\n\n\
## What Ships\n\n\
| Area | Detail |\n| ---- | ------ |\n| x | y |\n";

    #[test]
    fn valid_release_file_passes() {
        let report = lint_text("plans/releases/v0.3.0.md", VALID_RELEASE);
        assert!(
            codes(&report).is_empty(),
            "unexpected: {:?}",
            codes(&report)
        );
    }

    #[test]
    fn malformed_release_flags_all_codes() {
        // Wrong name, no header table, no sections.
        let report = lint_text("plans/releases/notes.md", "# Notes\n\nnothing\n");
        let mut found = codes(&report);
        found.sort_unstable();
        assert_eq!(found, vec!["R001", "R002", "R003", "R004"]);
    }

    #[test]
    fn release_naming_is_the_only_flag_when_structure_is_sound() {
        // Valid body, but the file is not named v<version>.md.
        let report = lint_text("plans/releases/draft.md", VALID_RELEASE);
        assert_eq!(codes(&report), vec!["R001"]);
    }

    #[test]
    fn release_rules_are_errors_not_warnings() {
        // Valid v-name, empty body → exactly R002 + R003 + R004 (no R001).
        let report = lint_text("plans/releases/v1.0.0.md", "# Empty\n");
        assert_eq!(report.errors(), 3);
        assert_eq!(report.warnings(), 0);
    }

    #[test]
    fn release_filename_validation() {
        for ok in [
            "v0.3.0.md",
            "v1.2.0-beta.md",
            "v10.0.0.md",
            "v1.2.3-rc.1+build.5.md",
            "v1.2.3+build.5.md",
        ] {
            assert!(is_release_filename(ok), "{ok} should be valid");
        }
        for bad in [
            "v0garbage.md",
            "v9.aps.md",
            "v1.2.md",
            "v1.2.3.4.md",
            "v1.2.3-beta..1.md",
            "v1.2.3+.md",
            "v1.2.3+build+5.md",
            "vfoo.md",
            "v.md",
            "version-1.md",
            "V1.0.0.md",
            "notes.md",
            "v1.0.0",
        ] {
            assert!(!is_release_filename(bad), "{bad} should be invalid");
        }
    }

    #[test]
    fn release_header_requires_one_real_table() {
        for header in [
            "| Field | Value |\n| --- | --- |\n| Target | v1.0.0 |\n\n| Field | Value |\n| --- | --- |\n| Status | Planning |",
            "| Target | v1.0.0 |\n| Status | Planning |",
            "```markdown\n| Field | Value |\n| --- | --- |\n| Target | v1.0.0 |\n| Status | Planning |\n```",
        ] {
            let body = format!("# Release\n\n{header}\n\n## Release Theme\n\n## What Ships\n");
            assert_eq!(
                codes(&lint_text("plans/releases/v1.0.0.md", &body)),
                vec!["R002"]
            );
        }
        let aligned = VALID_RELEASE.replace("| ------ | ------- |", "| :------ | -------: |");
        assert!(codes(&lint_text("plans/releases/v1.0.0.md", &aligned)).is_empty());
        let late = format!("{}{}", "\n".repeat(20), VALID_RELEASE);
        assert_eq!(
            codes(&lint_text("plans/releases/v1.0.0.md", &late)),
            vec!["R002"]
        );
    }

    #[test]
    fn aps_files_in_releases_keep_module_validation() {
        let report = lint_text("plans/releases/v9.aps.md", "# Misfiled Module\n");
        assert!(codes(&report).contains(&"E001"));
        assert!(!codes(&report).iter().any(|code| code.starts_with('R')));
    }

    #[test]
    fn render_text_matches_bash_shape() {
        let report = lint_text("plans/modules/x.aps.md", "# X\n");
        let text = render_text(&report);
        assert!(text.starts_with("plans/modules/x.aps.md\n"));
        assert!(text.contains("  E001: Missing ## Purpose section\n"));
        assert!(text.ends_with("1 file checked, 3 errors\n"));
    }

    #[test]
    fn render_json_matches_bash_shape() {
        let report = lint_text(
            "plans/index.aps.md",
            "## Modules\n\n| [a](x) | d | Ready |\n",
        );
        let json = render_json(&report);
        // W019 fires because the link target `x` does not exist on disk.
        assert_eq!(
            json,
            "{\"files\":[{\"path\":\"plans/index.aps.md\",\"type\":\"index\",\"errors\":[],\"warnings\":[{\"code\":\"W019\",\"message\":\"Module link target not found: x\",\"line\":3}]}],\"summary\":{\"files\":1,\"errors\":0,\"warnings\":1}}"
        );
    }

    // --- MONO-007: nested-plan (federated) lint parity ---------------------

    use std::path::PathBuf;

    fn w003(report: &LintReport) -> Vec<&Finding> {
        report
            .findings
            .iter()
            .filter(|f| f.code == "W003")
            .collect()
    }
    fn w020(report: &LintReport) -> Vec<&Finding> {
        report
            .findings
            .iter()
            .filter(|f| f.code == "W020")
            .collect()
    }
    fn w021(report: &LintReport) -> Vec<&Finding> {
        report
            .findings
            .iter()
            .filter(|f| f.code == "W021")
            .collect()
    }

    /// Recursively copy `src` into `dst` (created if absent).
    fn copy_tree(src: &Path, dst: &Path) {
        std::fs::create_dir_all(dst).unwrap();
        for entry in std::fs::read_dir(src).unwrap() {
            let entry = entry.unwrap();
            let from = entry.path();
            let to = dst.join(entry.file_name());
            if from.is_dir() {
                copy_tree(&from, &to);
            } else {
                std::fs::copy(&from, &to).unwrap();
            }
        }
    }

    /// Copy the monorepo fixture into a fresh temp tree and return its root.
    fn stage_fixture(tag: &str) -> PathBuf {
        let root = std::env::temp_dir().join(format!("aps_mono007_{tag}"));
        let _ = std::fs::remove_dir_all(&root);
        copy_tree(Path::new("../test/fixtures/monorepo"), &root);
        root
    }

    #[test]
    fn extract_dep_tokens_keeps_prefix_and_truncates_long_ids() {
        assert_eq!(
            extract_dep_tokens("- **Dependencies:** core:AUTH-001, MONO-002"),
            vec!["core:AUTH-001", "MONO-002"]
        );
        // grep `{3}` takes the first three digits of a longer run.
        assert_eq!(extract_dep_tokens("AUTH-0012"), vec!["AUTH-001"]);
        // A prefix with no following ID yields nothing.
        assert!(extract_dep_tokens("core: nothing here").is_empty());
    }

    #[test]
    fn nested_traversal_lints_child_trees_from_parent_root() {
        // Scenario 1 (federation clean): the parent root pulls both child trees
        // into the lint set and the cross-tree dep `core:AUTH-001` resolves.
        let report = lint_target("../test/fixtures/monorepo/plans").unwrap();
        let paths: Vec<&str> = report.files.iter().map(|(p, _)| p.as_str()).collect();
        assert_eq!(paths.len(), 5, "parent + two child trees: {paths:?}");
        assert!(paths.iter().any(|p| p.ends_with("core/plans/index.aps.md")));
        assert!(
            paths
                .iter()
                .any(|p| p.ends_with("core/plans/modules/auth.aps.md"))
        );
        assert!(
            paths
                .iter()
                .any(|p| p.ends_with("api/plans/modules/handlers.aps.md"))
        );
        assert!(w003(&report).is_empty(), "cross-tree dep should resolve");
        assert!(w020(&report).is_empty(), "no ID collides across trees");
    }

    #[test]
    fn isolated_child_keeps_external_cross_tree_ref_silent() {
        // Scenario 2 (child-alone clean): linted without its sibling `core`,
        // the `core:AUTH-001` ref is an intentional external ref — stays silent.
        let report = lint_target("../test/fixtures/monorepo/packages/api/plans").unwrap();
        assert!(
            w003(&report).is_empty(),
            "isolated child must not flag an external cross-tree ref: {:?}",
            w003(&report)
        );
    }

    #[test]
    fn bad_cross_tree_ref_warns_when_child_in_scope() {
        // Scenario 3: point the dep at a non-existent ID in an in-scope child.
        let root = stage_fixture("badref");
        let handlers = root.join("packages/api/plans/modules/handlers.aps.md");
        let text = std::fs::read_to_string(&handlers)
            .unwrap()
            .replace("core:AUTH-001", "core:AUTH-999");
        std::fs::write(&handlers, text).unwrap();

        let report = lint_target(root.join("plans").to_str().unwrap()).unwrap();
        let hits = w003(&report);
        assert_eq!(hits.len(), 1, "exactly one bad cross-tree ref: {hits:?}");
        assert_eq!(
            hits[0].message,
            "Cross-tree dependency 'core:AUTH-999' not found in child 'core'"
        );
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn cross_tree_id_collision_warns_w020_on_parent() {
        // Scenario 4: reuse core's AUTH-001 in the api tree.
        let root = stage_fixture("collision");
        let handlers = root.join("packages/api/plans/modules/handlers.aps.md");
        let text = std::fs::read_to_string(&handlers)
            .unwrap()
            .replace("HND-001", "AUTH-001");
        std::fs::write(&handlers, text).unwrap();

        let report = lint_target(root.join("plans").to_str().unwrap()).unwrap();
        let hits = w020(&report);
        assert_eq!(hits.len(), 1, "one colliding ID: {hits:?}");
        assert!(hits[0].message.contains("AUTH-001"));
        assert!(hits[0].message.contains("multiple child trees"));
        // Attached to the federation parent (the index declaring child plans).
        assert!(hits[0].path.ends_with("/plans/index.aps.md"));
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn cross_tree_module_collision_warns_w021_on_parent() {
        let root = stage_fixture("module_collision");
        let handlers = root.join("packages/api/plans/modules/handlers.aps.md");
        let text = std::fs::read_to_string(&handlers)
            .unwrap()
            .replacen("| HND", "| AUTH", 1);
        std::fs::write(&handlers, text).unwrap();

        let report = lint_target(root.join("plans").to_str().unwrap()).unwrap();
        let hits = w021(&report);
        assert_eq!(hits.len(), 1, "one colliding module ID: {hits:?}");
        assert_eq!(
            hits[0].message,
            "Module ID 'AUTH' defined in multiple child trees: api core"
        );
        assert!(hits[0].path.ends_with("/plans/index.aps.md"));
        let _ = std::fs::remove_dir_all(&root);
    }
}
