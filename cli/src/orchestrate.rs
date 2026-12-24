//! Native `aps start` / `aps complete` / `aps graph` (orchestration).
//!
//! Ports `cmd_start`, `cmd_complete`, `cmd_graph` and their helpers from
//! lib/orchestrate.sh. The status/learning rewrite mirrors the awk in
//! `orch_rewrite_work_item` line for line, and the context package matches
//! `orch_context_package` section for section — same output on the same input.

use std::fs;
use std::io::{self, IsTerminal, Write};
use std::path::{Path, PathBuf};

use crate::date;
use crate::next::{PlanGraph, RefResolution, WorkItem, deps_display};
use crate::parser::{self, PlanFile};

/// What `rewrite_work_item` edits inside the target item's block.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum RewriteMode {
    /// Replace (or insert) the `- **Status:**` line.
    Status,
    /// Insert a `- **Learning:** "..."` line after Validation.
    Learning,
    /// Set Status to Ready and insert `- **Promoted:** auto <value>` below it.
    Promote,
}

/// `^- \*\*[A-Za-z][^*]*:\*\*` — a `- **Field:**` metadata line.
fn is_meta_line(line: &str) -> bool {
    let Some(body) = line.strip_prefix("- **") else {
        return false;
    };
    let Some(idx) = body.find(":**") else {
        return false;
    };
    let name = &body[..idx];
    !name.is_empty() && name.as_bytes()[0].is_ascii_alphabetic() && !name.contains('*')
}

/// `^[[:space:]]+[^[:space:]]` — an indented continuation line.
fn is_continuation(line: &str) -> bool {
    let trimmed = line.trim_start();
    trimmed.len() != line.len() && !trimmed.is_empty()
}

/// Rewrite the buffered lines of a single work item (`flush_target`).
fn flush_target(buffer: &[String], mode: RewriteMode, value: &str) -> Vec<String> {
    let mut status_idx = None;
    let mut validation_idx = None;
    let mut last_meta: isize = -1;
    for (i, line) in buffer.iter().enumerate() {
        if line.starts_with("- **Status:**") {
            status_idx = Some(i);
        }
        if line.starts_with("- **Validation:**") {
            validation_idx = Some(i);
        }
        // A meta line, or an indented continuation of the last meta, extends
        // the metadata block (`last_meta`).
        if is_meta_line(line) || (is_continuation(line) && last_meta >= 0) {
            last_meta = i as isize;
        }
    }

    match mode {
        RewriteMode::Promote => {
            let mut out = buffer.to_vec();
            // Eligibility requires exactly one Status line, outside code blocks.
            if let Some(si) = status_idx {
                let eol = if out[si].ends_with('\r') { "\r" } else { "" };
                out[si] = format!("- **Status:** Ready{eol}");
                out.insert(si + 1, format!("- **Promoted:** auto {value}{eol}"));
            }
            out
        }
        RewriteMode::Status => {
            let status_line = format!("- **Status:** {value}");
            if let Some(si) = status_idx {
                let mut out = buffer.to_vec();
                out[si] = status_line;
                return out;
            }
            let last_meta = if last_meta < 0 {
                buffer.len() as isize - 1
            } else {
                last_meta
            } as usize;
            let mut out: Vec<String> = buffer[..=last_meta].to_vec();
            out.push(status_line);
            out.extend(buffer[last_meta + 1..].iter().cloned());
            out
        }
        RewriteMode::Learning => {
            let learning_line = format!("- **Learning:** \"{value}\"");
            let insert_idx = if let Some(vi) = validation_idx {
                let mut ii = vi;
                while ii + 1 < buffer.len() && is_continuation(&buffer[ii + 1]) {
                    ii += 1;
                }
                ii
            } else if last_meta >= 0 {
                last_meta as usize
            } else {
                buffer.len() - 1
            };
            let mut out: Vec<String> = buffer[..=insert_idx].to_vec();
            out.push(learning_line);
            out.extend(buffer[insert_idx + 1..].iter().cloned());
            out
        }
    }
}

/// True when `line` opens the target item's block (`^### <id>:`).
fn is_target_header(line: &str, id: &str) -> bool {
    line.strip_prefix("### ")
        .is_some_and(|rest| rest.starts_with(&format!("{id}:")))
}

/// Rewrite a work item's Status or Learning in place
/// (`orch_rewrite_work_item`). Byte-preserving except for the edited line.
pub fn rewrite_work_item(
    path: &str,
    id: &str,
    mode: RewriteMode,
    value: &str,
) -> Result<(), String> {
    let text = fs::read_to_string(path)
        .map_err(|err| format!("Cannot rewrite: file not found: {path} ({err})"))?;
    let lines: Vec<String> = text.split('\n').map(str::to_string).collect();

    let mut out: Vec<String> = Vec::with_capacity(lines.len() + 1);
    let mut buffer: Vec<String> = Vec::new();
    let mut in_target = false;
    // Promotion skips headings inside code blocks (ISS-001). The other modes keep
    // their long-standing behaviour, shared with the release closeout in all
    // three CLIs (ISS-027).
    let fenced = if mode == RewriteMode::Promote {
        parser::fence_mask(&lines)
    } else {
        vec![false; lines.len()]
    };

    for (index, line) in lines.into_iter().enumerate() {
        if fenced[index] {
            if in_target {
                buffer.push(line);
            } else {
                out.push(line);
            }
            continue;
        }
        if line.starts_with("### ") {
            if in_target {
                out.extend(flush_target(&buffer, mode, value));
                buffer.clear();
            }
            if is_target_header(&line, id) {
                in_target = true;
                buffer.clear();
                buffer.push(line);
            } else {
                in_target = false;
                out.push(line);
            }
            continue;
        }
        if in_target && line.starts_with("## ") {
            out.extend(flush_target(&buffer, mode, value));
            buffer.clear();
            in_target = false;
            out.push(line);
            continue;
        }
        if in_target {
            buffer.push(line);
        } else {
            out.push(line);
        }
    }
    if in_target {
        out.extend(flush_target(&buffer, mode, value));
    }

    let text = out.join("\n");
    let written = if mode == RewriteMode::Promote {
        replace_file(Path::new(path), &text)
    } else {
        fs::write(path, text)
    };
    written.map_err(|err| format!("Rewrite failed for {id} in {path}: {err}"))
}

/// Replace a file in one step, keeping its permissions, so that a failed write
/// leaves the original intact (`orch_replace_file`).
fn replace_file(path: &Path, text: &str) -> io::Result<()> {
    // A rename would replace a read-only file; honour its permissions instead.
    fs::OpenOptions::new().write(true).open(path)?;
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let sibling = path.with_file_name(format!(".{name}.aps-tmp.{}", std::process::id()));
    let result = fs::copy(path, &sibling)
        .and_then(|_| fs::write(&sibling, text))
        .and_then(|()| fs::rename(&sibling, path));
    if result.is_err() {
        let _ = fs::remove_file(&sibling);
    }
    result
}

/// `<plan_root>/../.aps/context` (`orch_context_root`).
fn context_root(plan_root: &Path) -> PathBuf {
    let parent = plan_root
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    parent.join(".aps/context")
}

/// Write `.aps/context/<id>.md` for a work item and return its path
/// (`orch_context_package`).
fn write_context_package(
    graph: &PlanGraph,
    item: &WorkItem,
    plan_root: &Path,
) -> Result<PathBuf, String> {
    let context_dir = context_root(plan_root);
    fs::create_dir_all(&context_dir).map_err(|err| {
        format!(
            "Cannot create context directory: {} ({err})",
            context_dir.display()
        )
    })?;
    let context_file = context_dir.join(format!("{}.md", item.id));

    // Read the item's module file fresh: `start` rewrites Status first, so the
    // Work Item section reflects the new "In Progress" state, matching bash.
    let plan =
        PlanFile::load(&item.file).map_err(|err| format!("Cannot read {}: {err}", item.file))?;
    let content = plan.item_content(item.line);
    let related = parser::field_value(&content, "Files");

    let mut out: Vec<String> = Vec::new();
    out.push(format!("# Context: {} - {}", item.id, item.title));
    out.push(String::new());
    out.push("## Work Item".to_string());
    out.extend(content.iter().map(|s| s.to_string()));
    out.push(String::new());
    out.push("## Module Scope".to_string());
    out.extend(plan.emit_section("Purpose").iter().map(|s| s.to_string()));
    out.push(String::new());
    out.extend(plan.emit_section("In Scope").iter().map(|s| s.to_string()));
    out.push(String::new());
    out.extend(
        plan.emit_section("Out of Scope")
            .iter()
            .map(|s| s.to_string()),
    );
    out.push(String::new());
    out.extend(
        plan.emit_section("Interfaces")
            .iter()
            .map(|s| s.to_string()),
    );
    out.push(String::new());
    out.push("## Decisions".to_string());
    out.extend(plan.emit_section("Decisions").iter().map(|s| s.to_string()));
    out.push(String::new());
    out.push("## Dependency Learnings".to_string());

    let mut found_learning = false;
    for dep in parser::dep_refs(&item.deps) {
        // Resolve cross-tree (child:ID) refs within the named tree and bare IDs
        // within the depending item's own tree (matching deps_complete), so a
        // learning is pulled from the right sibling, not a same-ID first match
        // in another tree.
        let dep_item = if dep.contains(':') {
            match graph.resolve_ref(&dep, "") {
                RefResolution::Found(it) => Some(it),
                _ => None,
            }
        } else {
            match graph.resolve_ref(&dep, &item.child) {
                RefResolution::Found(it) => Some(it),
                _ => graph.find(&dep),
            }
        };
        let Some(dep_item) = dep_item else {
            continue;
        };
        let Ok(dep_plan) = PlanFile::load(&dep_item.file) else {
            continue;
        };
        let dep_content = dep_plan.item_content(dep_item.line);
        let learning = parser::field_value(&dep_content, "Learning");
        if !learning.is_empty() {
            out.push(format!("- {dep}: {learning}"));
            found_learning = true;
        }
    }
    if !found_learning {
        out.push("- None".to_string());
    }

    out.push(String::new());
    out.push("## Related Files".to_string());
    if related.is_empty() {
        out.push("- None specified".to_string());
    } else {
        for line in related.lines() {
            out.push(format!("- {line}"));
        }
    }

    let mut body = out.join("\n");
    body.push('\n');
    fs::write(&context_file, body).map_err(|err| {
        format!(
            "Cannot write context package {}: {err}",
            context_file.display()
        )
    })?;
    Ok(context_file)
}

/// `aps start <ID>` — claim a Ready work item (`cmd_start`). In a federated
/// tree the ref may carry a `<child>:` prefix and `--child` scopes resolution.
pub fn cmd_start(plan_root: &str, id: &str, child_scope: &str) -> i32 {
    let root = Path::new(plan_root);
    if !root.is_dir() {
        eprintln!("error: Path not found: {plan_root}");
        return 1;
    }
    let graph = match PlanGraph::load(root) {
        Ok(graph) => graph,
        Err(message) => {
            eprintln!("error: {message}");
            return 1;
        }
    };

    let item = match graph.resolve_ref(id, child_scope) {
        RefResolution::Found(item) => item,
        RefResolution::NotFound => {
            eprintln!("error: Work item not found: {id}");
            return 1;
        }
        RefResolution::Ambiguous => {
            eprintln!(
                "error: Ambiguous work item '{id}' defined in multiple child trees; disambiguate with <child>:{id} or --child <name>"
            );
            return 1;
        }
    };
    // Use the resolved bare ID for markdown rewrites and messaging; the input
    // may carry a <child>: prefix that never appears in the file.
    let resolved_id = item.id.clone();

    let module_status = graph.module_status(&item.module, &item.child);
    if !matches!(module_status, "Ready" | "In Progress") {
        eprintln!(
            "error: {resolved_id} belongs to module {} (status: {module_status}) - module must be Ready or In Progress to start work items",
            item.module
        );
        return 1;
    }

    let already_started = match item.status.as_str() {
        "Ready" => false,
        "In Progress" => true,
        "Complete" | "Merged" => {
            eprintln!(
                "error: {resolved_id} is already {} - cannot restart",
                item.status
            );
            return 1;
        }
        other => {
            eprintln!("error: {resolved_id} has status '{other}' - cannot start (must be Ready)");
            return 1;
        }
    };

    if !graph.deps_complete(&item.deps, &item.child) {
        eprintln!(
            "error: {resolved_id} has unmet dependencies: {}",
            deps_display(&item.deps)
        );
        return 1;
    }

    if !already_started
        && let Err(err) =
            rewrite_work_item(&item.file, &resolved_id, RewriteMode::Status, "In Progress")
    {
        eprintln!("error: {err}");
        return 1;
    }

    let context_file = match write_context_package(&graph, item, root) {
        Ok(path) => path,
        Err(err) => {
            eprintln!("error: {err}");
            return 1;
        }
    };

    if already_started {
        eprintln!("warning: {resolved_id} is already In Progress (no status change)");
    } else {
        println!("Marked {resolved_id} as In Progress");
    }
    println!("Suggested branch: work/{}", resolved_id.to_lowercase());
    println!("File: {}", item.file);
    println!("Context package: {}", context_file.display());
    0
}

/// `aps complete <ID>` — close out an In Progress work item (`cmd_complete`).
/// In a federated tree the ref may carry a `<child>:` prefix and `--child`
/// scopes resolution.
///
/// With `merged`, the item stops at the optional `Merged` state (D-049)
/// instead of `Complete`; a later plain `complete` (or `aps release close`)
/// advances it.
pub fn cmd_complete(
    plan_root: &str,
    id: &str,
    learning: Option<&str>,
    child_scope: &str,
    merged: bool,
) -> i32 {
    let root = Path::new(plan_root);
    if !root.is_dir() {
        eprintln!("error: Path not found: {plan_root}");
        return 1;
    }
    let graph = match PlanGraph::load(root) {
        Ok(graph) => graph,
        Err(message) => {
            eprintln!("error: {message}");
            return 1;
        }
    };

    let item = match graph.resolve_ref(id, child_scope) {
        RefResolution::Found(item) => item,
        RefResolution::NotFound => {
            eprintln!("error: Work item not found: {id}");
            return 1;
        }
        RefResolution::Ambiguous => {
            eprintln!(
                "error: Ambiguous work item '{id}' defined in multiple child trees; disambiguate with <child>:{id} or --child <name>"
            );
            return 1;
        }
    };
    let resolved_id = item.id.clone();
    let file = item.file.clone();

    let target = if merged { "Merged" } else { "Complete" };
    match (item.status.as_str(), merged) {
        ("In Progress", _) | ("Merged", false) => {}
        ("Complete", _) | ("Merged", true) => {
            eprintln!(
                "warning: {resolved_id} is already {} (no change)",
                item.status
            );
            return 0;
        }
        (other, true) => {
            eprintln!(
                "error: {resolved_id} has status '{other}' - cannot mark Merged (must be In Progress)"
            );
            return 1;
        }
        (other, false) => {
            eprintln!(
                "error: {resolved_id} has status '{other}' - cannot complete (must be In Progress or Merged)"
            );
            return 1;
        }
    }

    // Prompt interactively when no learning was supplied and stdin is a TTY.
    let mut learning = learning.map(str::to_string).unwrap_or_default();
    if learning.is_empty() && io::stdin().is_terminal() {
        print!("Learning (optional): ");
        let _ = io::stdout().flush();
        let mut input = String::new();
        if io::stdin().read_line(&mut input).is_ok() {
            learning = input.trim_end_matches(['\n', '\r']).to_string();
        }
    }

    let today = date::today_utc_ymd();
    if let Err(err) = rewrite_work_item(
        &file,
        &resolved_id,
        RewriteMode::Status,
        &format!("{target}: {today}"),
    ) {
        eprintln!("error: {err}");
        return 1;
    }
    if !learning.is_empty()
        && let Err(err) = rewrite_work_item(&file, &resolved_id, RewriteMode::Learning, &learning)
    {
        eprintln!("error: {err}");
        return 1;
    }

    println!("Marked {resolved_id} as {target}: {today}");
    if !learning.is_empty() {
        println!("Learning recorded for {resolved_id}");
    }
    println!("File: {file}");
    crate::promote::after_complete(root, &file);
    0
}

/// `aps graph [module]` — render items and dependency arrows (`cmd_graph`).
/// From a federated root the graph spans the tree and keeps cross-tree
/// (`<name>:<ID>`) prefixes on dependency edges; `--child` scopes it.
pub fn cmd_graph(plan_root: &str, module_filter: &str, child_scope: &str) -> i32 {
    let root = Path::new(plan_root);
    if !root.is_dir() {
        eprintln!("error: Path not found: {plan_root}");
        return 1;
    }
    let graph = match PlanGraph::load(root) {
        Ok(graph) => graph,
        Err(message) => {
            eprintln!("error: {message}");
            return 1;
        }
    };

    let mut shown = false;
    for item in &graph.items {
        if !graph.matches_child(item, child_scope) {
            continue;
        }
        if !graph.matches_module(item, module_filter) {
            continue;
        }
        shown = true;
        println!("{} [{}] {}", item.id, item.status, item.title);

        let mut deps = String::new();
        for dep in parser::dep_refs(&item.deps) {
            if dep.contains(':') {
                // Cross-tree ref: keep the <name>: prefix, resolve in that child.
                match graph.resolve_ref(&dep, "") {
                    RefResolution::Found(dep_item) => {
                        deps.push_str(&format!(" {dep}[{}]", dep_item.status));
                    }
                    _ => deps.push_str(&format!(" {dep}[Unknown]")),
                }
            } else if let Some(dep_item) = graph.find(&dep) {
                deps.push_str(&format!(" {}[{}]", dep_item.id, dep_item.status));
            } else {
                deps.push_str(&format!(
                    " {dep}[{}]",
                    graph.module_status(&dep, &item.child)
                ));
            }
        }
        if deps.is_empty() {
            println!("  <- none");
        } else {
            println!("  <-{deps}");
        }
    }

    if !shown {
        let scope_note = if child_scope.is_empty() {
            String::new()
        } else {
            format!(" in child: {child_scope}")
        };
        if module_filter.is_empty() {
            eprintln!("warning: No work items found{scope_note}");
        } else {
            eprintln!("warning: No work items found for module: {module_filter}{scope_note}");
        }
        return 1;
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    fn work_copy(tag: &str) -> PathBuf {
        work_copy_of("orchestrate", tag)
    }

    fn work_copy_of(fixture: &str, tag: &str) -> PathBuf {
        let src = PathBuf::from("../test/fixtures").join(fixture);
        let dst = std::env::temp_dir().join(format!("aps-orch-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dst);
        copy_dir(&src, &dst);
        dst
    }

    fn copy_dir(src: &Path, dst: &Path) {
        fs::create_dir_all(dst).unwrap();
        for entry in fs::read_dir(src).unwrap().flatten() {
            let from = entry.path();
            let to = dst.join(entry.file_name());
            if from.is_dir() {
                copy_dir(&from, &to);
            } else {
                fs::copy(&from, &to).unwrap();
            }
        }
    }

    #[test]
    fn merged_dependency_unblocks_and_cannot_restart() {
        let root = work_copy_of("merged", "merged-deps");
        let plans = root.join("plans");
        let plans = plans.to_str().unwrap();
        let graph = PlanGraph::load(Path::new(plans)).unwrap();
        let status = |id: &str| {
            graph
                .items
                .iter()
                .find(|i| i.id == id)
                .unwrap()
                .status
                .clone()
        };
        assert_eq!(status("MRG-001"), "Merged");
        assert!(graph.deps_complete("MRG-001", ""));
        assert!(!graph.deps_complete("MRG-003", ""));
        // A Merged item is done: it cannot be restarted.
        assert_eq!(cmd_start(plans, "MRG-001", ""), 1);
        // Its dependant can start.
        assert_eq!(cmd_start(plans, "MRG-002", ""), 0);
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn complete_merged_then_complete() {
        let root = work_copy_of("merged", "merged-flow");
        let plans = root.join("plans");
        let plans_s = plans.to_str().unwrap();
        let module = plans.join("modules/merged.aps.md");

        // Dependant is blocked while MRG-003 is In Progress.
        assert_eq!(cmd_start(plans_s, "MRG-004", ""), 1);

        assert_eq!(cmd_complete(plans_s, "MRG-003", None, "", true), 0);
        let text = fs::read_to_string(&module).unwrap();
        let today = date::today_utc_ymd();
        assert!(text.contains(&format!("- **Status:** Merged: {today}")));
        // Re-marking Merged is a no-op warning; the dependant is now unblocked.
        assert_eq!(cmd_complete(plans_s, "MRG-003", None, "", true), 0);
        assert_eq!(cmd_start(plans_s, "MRG-004", ""), 0);

        // A plain complete promotes Merged to Complete.
        assert_eq!(cmd_complete(plans_s, "MRG-003", None, "", false), 0);
        let text = fs::read_to_string(&module).unwrap();
        assert!(text.contains(&format!("- **Status:** Complete: {today}")));
        // --merged on a Complete item is a no-op, never a demotion.
        assert_eq!(cmd_complete(plans_s, "MRG-003", None, "", true), 0);
        let after = fs::read_to_string(&module).unwrap();
        assert_eq!(text, after);

        // --merged on a Ready item is rejected.
        assert_eq!(cmd_complete(plans_s, "MRG-002", None, "", true), 1);
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn meta_and_continuation_detection() {
        assert!(is_meta_line("- **Status:** Ready"));
        assert!(is_meta_line("- **Validation:** `true`"));
        assert!(!is_meta_line("- plain bullet"));
        assert!(!is_meta_line("  indented"));
        assert!(is_continuation("  more text"));
        assert!(!is_continuation("flush left"));
        assert!(!is_continuation("   "));
    }

    #[test]
    fn start_marks_in_progress_and_writes_context() {
        let root = work_copy("start");
        let plans = root.join("plans");
        let code = cmd_start(plans.to_str().unwrap(), "AUTH-003", "");
        assert_eq!(code, 0);

        let auth = fs::read_to_string(plans.join("modules/auth.aps.md")).unwrap();
        assert!(auth.contains("- **Status:** In Progress"));

        let ctx = fs::read_to_string(root.join(".aps/context/AUTH-003.md")).unwrap();
        assert!(ctx.contains("# Context: AUTH-003 - Add token refresh"));
        assert!(ctx.contains("## Work Item"));
        assert!(ctx.contains("## Module Scope"));
        assert!(ctx.contains("## Dependency Learnings"));
        assert!(ctx.contains("CORE-001: \"Parser output is stable across modules\""));
        assert!(ctx.contains("- src/auth/refresh.sh"));

        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn start_rejects_unmet_deps_and_missing_items() {
        let root = work_copy("start-bad");
        let plans = root.join("plans");
        let plans = plans.to_str().unwrap();
        assert_eq!(cmd_start(plans, "AUTH-004", ""), 1); // AUTH-003 not complete
        assert_eq!(cmd_start(plans, "NOPE-999", ""), 1);
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn final_item_context_stops_at_next_section() {
        let root = work_copy("start-final");
        let plans = root.join("plans");
        assert_eq!(cmd_start(plans.to_str().unwrap(), "AUTH-006", ""), 0);
        let ctx = fs::read_to_string(root.join(".aps/context/AUTH-006.md")).unwrap();
        // The Work Item section must not bleed into the module's ## Decisions.
        let work_item = ctx.split("## Module Scope").next().unwrap();
        assert!(!work_item.contains("D-001"));
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn complete_stamps_status_and_learning() {
        let root = work_copy("complete");
        let plans = root.join("plans");
        let plans_s = plans.to_str().unwrap();
        assert_eq!(cmd_start(plans_s, "AUTH-003", ""), 0);
        let code = cmd_complete(
            plans_s,
            "AUTH-003",
            Some("Rotate refresh tokens"),
            "",
            false,
        );
        assert_eq!(code, 0);

        let auth = fs::read_to_string(plans.join("modules/auth.aps.md")).unwrap();
        assert!(auth.contains("- **Status:** Complete:"));
        assert!(auth.contains("- **Learning:** \"Rotate refresh tokens\""));
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn complete_rejects_non_in_progress() {
        let root = work_copy("complete-bad");
        let plans = root.join("plans");
        // AUTH-004 is Ready, not In Progress.
        assert_eq!(
            cmd_complete(plans.to_str().unwrap(), "AUTH-004", None, "", false),
            1
        );
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn graph_renders_items_and_arrows() {
        let root = work_copy("graph");
        let plans = root.join("plans");
        // Capture is awkward; assert exit code and rely on integration tests
        // for text. Unknown module → exit 1.
        assert_eq!(cmd_graph(plans.to_str().unwrap(), "auth", ""), 0);
        assert_eq!(cmd_graph(plans.to_str().unwrap(), "nope", ""), 1);
        fs::remove_dir_all(&root).ok();
    }

    fn monorepo_copy(tag: &str) -> PathBuf {
        let src = PathBuf::from("../test/fixtures/monorepo");
        let dst = std::env::temp_dir().join(format!("aps-orch-mono-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dst);
        copy_dir(&src, &dst);
        dst
    }

    #[test]
    fn start_writes_only_the_owning_child_file() {
        // MONO-003: starting a child work item from the federation root mutates
        // that child's module file and leaves sibling trees untouched.
        let root = monorepo_copy("start");
        let plans = root.join("plans");
        let core = root.join("packages/core/plans/modules/auth.aps.md");
        let api = root.join("packages/api/plans/modules/handlers.aps.md");
        let api_before = fs::read_to_string(&api).unwrap();

        assert_eq!(cmd_start(plans.to_str().unwrap(), "AUTH-001", ""), 0);
        assert!(
            fs::read_to_string(&core)
                .unwrap()
                .contains("- **Status:** In Progress")
        );
        assert_eq!(
            fs::read_to_string(&api).unwrap(),
            api_before,
            "sibling tree untouched"
        );
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn context_learnings_resolve_the_named_cross_tree() {
        // MONO-003 review: the Dependency Learnings section must pull the
        // explicitly-named tree's learning, not a same-ID first match. core
        // (loaded first) and api both define AUTH-001 with distinct learnings;
        // an api item depends on api:AUTH-001 and must see api's learning.
        let root = monorepo_copy("learn");
        let plans = root.join("plans");
        let core = root.join("packages/core/plans/modules/auth.aps.md");
        let api = root.join("packages/api/plans/modules/handlers.aps.md");

        let mut core_txt = fs::read_to_string(&core).unwrap();
        core_txt.push_str("- **Learning:** \"core-side learning\"\n");
        fs::write(&core, core_txt).unwrap();

        let mut api_txt = fs::read_to_string(&api).unwrap();
        api_txt.push_str(concat!(
            "\n### AUTH-001: Api twin\n\n",
            "- **Intent:** twin\n",
            "- **Expected Outcome:** done\n",
            "- **Validation:** `true`\n",
            "- **Status:** Complete\n",
            "- **Learning:** \"api-side learning\"\n\n",
            "### DEP-001: Depends on api:AUTH-001\n\n",
            "- **Intent:** verify context learning\n",
            "- **Expected Outcome:** ok\n",
            "- **Validation:** `true`\n",
            "- **Dependencies:** api:AUTH-001\n",
        ));
        fs::write(&api, api_txt).unwrap();

        assert_eq!(cmd_start(plans.to_str().unwrap(), "DEP-001", "api"), 0);
        let ctx = fs::read_to_string(root.join(".aps/context/DEP-001.md")).unwrap();
        assert!(ctx.contains("api-side learning"), "shows api's learning");
        assert!(!ctx.contains("core-side learning"), "not core's");
        fs::remove_dir_all(&root).ok();
    }

    #[test]
    fn ambiguous_id_requires_disambiguation() {
        // Rename api's HND-001 to AUTH-001 so the bare ID collides across trees.
        let root = monorepo_copy("ambig");
        let plans = root.join("plans");
        let api = root.join("packages/api/plans/modules/handlers.aps.md");
        let text = fs::read_to_string(&api)
            .unwrap()
            .replace("HND-001", "AUTH-001");
        fs::write(&api, text).unwrap();

        // Bare ID is now ambiguous.
        assert_eq!(cmd_start(plans.to_str().unwrap(), "AUTH-001", ""), 1);
        // A path-qualified ref resolves it and writes the core tree.
        assert_eq!(cmd_start(plans.to_str().unwrap(), "core:AUTH-001", ""), 0);
        let core = root.join("packages/core/plans/modules/auth.aps.md");
        assert!(
            fs::read_to_string(&core)
                .unwrap()
                .contains("- **Status:** In Progress")
        );
        fs::remove_dir_all(&root).ok();
    }
}
