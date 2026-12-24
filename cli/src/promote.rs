//! `aps promote` and the automatic pass behind `proactive_promote` (PROMO).
//!
//! Moves Draft work items that pass a fixed eligibility check to Ready. The
//! rules are in plans/designs/2026-12-24-proactive-promotion.design.md; the
//! bash port is the `orch_promote_*` family in lib/orchestrate.sh. Output,
//! exit codes, and file edits must stay identical (D-039).
//!
//! Unclear input always holds an item back (design D-007).

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

use crate::config::{self, ProactivePromote};
use crate::date;
use crate::lint::{self, LintReport};
use crate::next::{self, PlanGraph, RefResolution, WorkItem};
use crate::orchestrate::{RewriteMode, rewrite_work_item};
use crate::parser::{self, PlanFile};

/// The result of one promotion pass over a plan tree.
#[derive(Debug, Default)]
struct Pass {
    /// Eligible items, in plan order.
    promoted: Vec<WorkItem>,
    /// Draft items left alone, each with every condition it fails.
    skipped: Vec<(WorkItem, Vec<String>)>,
    /// Items the module filter matched, whatever their status.
    matched: usize,
}

/// What the check needs from an item's own text, read once.
struct ItemFacts {
    status: String,
    /// Reasons that cannot change while the pass runs.
    fixed: Vec<String>,
    deps: String,
}

/// Decide what one pass over `tree` would promote, without writing.
///
/// `graph_root` supplies the dependency graph and may be a federated parent;
/// only items under `tree`'s own `modules/` directory are considered.
fn plan_pass(graph_root: &Path, tree: &Path, module_filter: &str) -> Result<Pass, String> {
    let mut graph = PlanGraph::load(graph_root)?;
    let (report, known_ids) = lint::lint_target_with_ids(&tree.to_string_lossy())?;
    let module_dir = tree.join("modules");

    let in_tree: Vec<usize> = (0..graph.items.len())
        .filter(|&i| Path::new(&graph.items[i].file).starts_with(&module_dir))
        .collect();
    let mut id_counts: HashMap<String, usize> = HashMap::new();
    for &i in &in_tree {
        *id_counts.entry(graph.items[i].id.clone()).or_default() += 1;
    }

    let mut pass = Pass::default();
    let mut files: HashMap<String, PlanFile> = HashMap::new();
    let mut open: Vec<(usize, ItemFacts)> = Vec::new();
    for &i in &in_tree {
        let item = &graph.items[i];
        if !graph.matches_module(item, module_filter) {
            continue;
        }
        pass.matched += 1;
        if !files.contains_key(&item.file) {
            let plan = PlanFile::load(&item.file)
                .map_err(|err| format!("Cannot read {}: {err}", item.file))?;
            files.insert(item.file.clone(), plan);
        }
        let duplicate = id_counts[&item.id] > 1;
        let facts = read_facts(&graph, item, &files[&item.file], &report, duplicate);
        if parser::normalize_status(&facts.status, "Ready") == "Draft" {
            open.push((i, facts));
        }
    }

    // A promotion can satisfy another item's dependency, so repeat until
    // nothing changes. Dependency cycles never become eligible.
    let mut promoted: Vec<usize> = Vec::new();
    loop {
        let before = promoted.len();
        open.retain(|(i, facts)| {
            let item = &graph.items[*i];
            if !facts.fixed.is_empty()
                || !dependency_reasons(&graph, item, &facts.deps, &known_ids).is_empty()
            {
                return true;
            }
            graph.items[*i].status = "Ready".to_string();
            promoted.push(*i);
            false
        });
        if promoted.len() == before {
            break;
        }
    }

    promoted.sort_unstable();
    pass.promoted = promoted.iter().map(|&i| graph.items[i].clone()).collect();
    for (i, facts) in open {
        let item = &graph.items[i];
        let mut reasons = facts.fixed;
        reasons.extend(dependency_reasons(&graph, item, &facts.deps, &known_ids));
        pass.skipped.push((item.clone(), reasons));
    }
    Ok(pass)
}

fn read_facts(
    graph: &PlanGraph,
    item: &WorkItem,
    plan: &PlanFile,
    report: &LintReport,
    duplicate: bool,
) -> ItemFacts {
    let block = plan.item_content(item.line);
    let last_line = item.line + block.len();
    let content = parser::outside_fences(&block);
    let status = parser::field_value(&content, "Status").trim().to_string();
    let mut fixed = Vec::new();

    if status != "Draft" && status != "Proposed" {
        fixed.push("Status carries a note".to_string());
    }
    let module_status = graph.module_status(&item.module, &item.child);
    if !matches!(module_status, "Ready" | "In Progress") {
        fixed.push(format!("module {} is {module_status}", item.module));
    }
    for field in ["Intent", "Expected Outcome", "Validation"] {
        if !is_filled_in(&parser::field_value(&content, field)) {
            fixed.push(format!("{field} is not filled in"));
        }
    }
    for finding in &report.findings {
        // E005 repeats the filled-in check above.
        if finding.path == item.file
            && finding.code != "E005"
            && finding
                .line
                .is_some_and(|line| (item.line..=last_line).contains(&line))
        {
            fixed.push(format!("lint {}: {}", finding.code, finding.message));
        }
    }
    if parser::gate_is_set(&content, "Open questions") {
        fixed.push("has Open questions".to_string());
    }
    if parser::gate_is_set(&content, "Approval Gate") {
        fixed.push("has an Approval Gate".to_string());
    }
    if parser::has_field(&content, "Promoted") {
        fixed.push("was promoted automatically before".to_string());
    }
    if duplicate {
        fixed.push("ID is defined more than once".to_string());
    }

    ItemFacts {
        status,
        fixed,
        deps: parser::field_value(&content, "Dependencies"),
    }
}

/// False for a missing or empty value, `TBD`, `TODO`, and a bracketed template
/// placeholder such as `[command]`.
fn is_filled_in(value: &str) -> bool {
    let value = value
        .trim()
        .trim_matches('`')
        .trim()
        .trim_end_matches('.')
        .to_ascii_lowercase();
    if matches!(value.as_str(), "" | "-" | "tbd" | "todo")
        || value.starts_with("tbd:")
        || value.starts_with("todo:")
    {
        return false;
    }
    // `[ -f x ]` is a shell test, not a placeholder.
    let placeholder = value.ends_with(']')
        && value
            .strip_prefix('[')
            .is_some_and(|rest| rest.starts_with(|c: char| c.is_ascii_alphanumeric()));
    !placeholder
}

/// Every reason an item's dependencies keep it in Draft. A dependency only has
/// to be Ready or later: `aps next` withholds the item until it is done.
fn dependency_reasons(
    graph: &PlanGraph,
    item: &WorkItem,
    deps: &str,
    known_ids: &HashSet<String>,
) -> Vec<String> {
    if next::deps_none(deps) {
        return Vec::new();
    }
    let tokens = parser::dep_refs(deps);
    let mut reasons = Vec::new();
    if has_prose(deps, &tokens) {
        let text = deps.split_whitespace().collect::<Vec<_>>().join(" ");
        reasons.push(format!("Dependencies cannot be checked: {text}"));
    }
    for token in &tokens {
        let is_item = token.contains(':') || parser::is_item_token(token);
        if !is_item {
            match graph.module_status(token, &item.child) {
                "Ready" | "In Progress" | "Complete" => {}
                "Unknown" => reasons.push(format!("depends on module {token} (not found)")),
                status => reasons.push(format!("depends on module {token} ({status})")),
            }
            continue;
        }
        if token.starts_with("D-") {
            if !known_ids.contains(token) {
                reasons.push(format!("depends on {token} (not found)"));
            }
            continue;
        }
        let found = if token.contains(':') {
            match graph.resolve_ref(token, "") {
                RefResolution::Found(dep) => Some(dep),
                _ => None,
            }
        } else {
            match graph.resolve_ref(token, &item.child) {
                RefResolution::Found(dep) => Some(dep),
                _ => graph.find(token),
            }
        };
        match found.map(|dep| dep.status.as_str()) {
            Some("Ready" | "In Progress" | "Merged" | "Complete") => {}
            Some(status) => reasons.push(format!("depends on {token} ({status})")),
            None => reasons.push(format!("depends on {token} (not found)")),
        }
    }
    reasons
}

/// True when `deps` holds words besides the recognised references and "and".
fn has_prose(deps: &str, tokens: &[String]) -> bool {
    let mut rest = deps;
    let mut words = String::new();
    for token in tokens {
        if let Some(at) = rest.find(token.as_str()) {
            words.push_str(&rest[..at]);
            words.push(' ');
            rest = &rest[at + token.len()..];
        }
    }
    words.push_str(rest);
    words
        .split(|c: char| !c.is_ascii_alphanumeric())
        .any(|word| !word.is_empty() && word != "and")
}

/// Write each promotion. Returns the items written and the first error.
fn apply(items: &[WorkItem]) -> (Vec<WorkItem>, Option<String>) {
    let today = date::today_utc_ymd();
    let mut written = Vec::new();
    for item in items {
        if rewrite_work_item(&item.file, &item.id, RewriteMode::Promote, &today).is_err() {
            return (
                written,
                Some(format!("Cannot promote {}: {}", item.id, item.file)),
            );
        }
        written.push(item.clone());
    }
    (written, None)
}

fn count(n: usize, noun: &str) -> String {
    format!("{n} {noun}{}", if n == 1 { "" } else { "s" })
}

fn print_promoted(verb: &str, items: &[WorkItem]) {
    println!("{verb} {} to Ready:", count(items.len(), "item"));
    for item in items {
        println!("  {}: {}", item.id, item.title);
    }
}

fn strip_slash(path: &str) -> &str {
    let trimmed = path.trim_end_matches('/');
    if trimmed.is_empty() { path } else { trimmed }
}

/// `aps promote [module] [--apply]`.
pub fn cmd_promote(plan_root: &str, module_filter: &str, write: bool) -> i32 {
    let root = Path::new(strip_slash(plan_root));
    if !root.is_dir() {
        eprintln!("error: Path not found: {plan_root}");
        return 1;
    }
    let pass = match plan_pass(root, root, module_filter) {
        Ok(pass) => pass,
        Err(message) => {
            eprintln!("error: {message}");
            return 1;
        }
    };
    if pass.matched == 0 && !module_filter.is_empty() {
        eprintln!("warning: No work items found for module: {module_filter}");
        return 1;
    }

    let (listed, failure) = if write {
        apply(&pass.promoted)
    } else {
        (pass.promoted, None)
    };
    if !listed.is_empty() {
        print_promoted(if write { "Promoted" } else { "Would promote" }, &listed);
    } else if failure.is_none() {
        println!("Nothing to promote");
    }
    if let Some(message) = failure {
        eprintln!("error: {message}");
        return 1;
    }
    if !pass.skipped.is_empty() {
        println!();
        println!("Skipped {}:", count(pass.skipped.len(), "Draft item"));
        for (item, reasons) in &pass.skipped {
            println!("  {}: {}", item.id, item.title);
            for reason in reasons {
                println!("    - {reason}");
            }
        }
    }
    if !write && !listed.is_empty() {
        println!();
        println!("Preview only. Run again with --apply to write.");
    }
    0
}

/// The automatic pass after a successful `aps complete`. Never fails the
/// completion: problems are reported as one warning.
pub fn after_complete(plan_root: &Path, completed_file: &str) {
    let Some(tree) = owning_tree(plan_root, completed_file) else {
        return;
    };
    match config::proactive_promote(&tree) {
        ProactivePromote::Off => return,
        ProactivePromote::Invalid(value) => {
            eprintln!(
                "warning: proactive_promote must be true or false (got '{value}'); treating it as false"
            );
            return;
        }
        ProactivePromote::On => {}
    }
    let pass = match plan_pass(plan_root, &tree, "") {
        Ok(pass) => pass,
        Err(message) => {
            eprintln!("warning: {message}");
            return;
        }
    };
    let (written, failure) = apply(&pass.promoted);
    if !written.is_empty() {
        print_promoted("Promoted", &written);
    }
    if let Some(message) = failure {
        eprintln!("warning: {message}");
    }
}

/// The plan root in the federation whose `modules/` directory holds `file`.
fn owning_tree(plan_root: &Path, file: &str) -> Option<PathBuf> {
    next::plan_roots(plan_root)
        .into_iter()
        .find(|root| Path::new(file).starts_with(root.join("modules")))
        .filter(|root| fs::metadata(root).is_ok())
}

#[cfg(test)]
#[path = "promote_tests.rs"]
mod tests;
