//! Tests for `aps promote` and the automatic pass, by obligation
//! (plans/verification/PROMO.mapping.json).

use super::*;

const CASES: &str = "../test/fixtures/promote-cases";

fn temp(tag: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("aps-promote-{tag}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(dir.join("plans/modules")).unwrap();
    dir
}

fn module(id: &str, status: &str, items: &str) -> String {
    format!(
        "# {id}\n\n| ID | Owner | Status |\n| --- | --- | --- |\n| {id} | @t | {status} |\n\n\
         ## Purpose\n\nx\n\n## Work Items\n\n{items}"
    )
}

fn item(id: &str, status: &str, extra: &str) -> String {
    format!(
        "### {id}: Item {id}\n\n- **Status:** {status}\n- **Intent:** a\n\
         - **Expected Outcome:** b\n- **Validation:** `true`\n{extra}\n"
    )
}

fn write_module(root: &Path, name: &str, text: &str) -> PathBuf {
    let path = root.join("plans/modules").join(name);
    fs::write(&path, text).unwrap();
    path
}

fn enable(root: &Path, value: &str) {
    fs::create_dir_all(root.join(".aps")).unwrap();
    fs::write(
        root.join(".aps/config.yml"),
        format!("plans_dir: plans/\nproactive_promote: {value}\n"),
    )
    .unwrap();
}

fn plans(root: &Path) -> String {
    root.join("plans").to_string_lossy().into_owned()
}

fn ids(items: &[WorkItem]) -> Vec<String> {
    items.iter().map(|item| item.id.clone()).collect()
}

fn run(root: &Path, filter: &str) -> Pass {
    let tree = root.join("plans");
    plan_pass(&tree, &tree, filter).unwrap()
}

fn status_of(root: &Path, id: &str) -> String {
    let graph = PlanGraph::load(&root.join("plans")).unwrap();
    graph.find(id).unwrap().status.clone()
}

// --- PROMO-ELIG@3, PROMO-EXPLAIN@1, PROMO-MATCH@1 ----------------------------

/// Run one .case file: `expect:` lines, then the module text; `@@ name` starts
/// another module file.
fn run_case(name: &str) {
    let text = fs::read_to_string(format!("{CASES}/{name}.case")).unwrap();
    let root = temp(name);
    let mut expects = Vec::new();
    let mut file = "case.aps.md".to_string();
    let mut body = String::new();
    for line in text.lines() {
        if let Some(expect) = line.strip_prefix("expect: ") {
            expects.push(expect.to_string());
        } else if let Some(next) = line.strip_prefix("@@ ") {
            write_module(&root, &file, &body);
            file = next.to_string();
            body.clear();
        } else {
            body.push_str(line);
            body.push('\n');
        }
    }
    write_module(&root, &file, &body);
    assert!(!expects.is_empty(), "{name}: no expect line");

    let preview = run(&root, "");
    let before = PlanGraph::load(&root.join("plans")).unwrap();
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    let after = PlanGraph::load(&root.join("plans")).unwrap();
    let changed: Vec<String> = before
        .items
        .iter()
        .zip(&after.items)
        .filter(|(old, new)| old.status != new.status)
        .map(|(_, new)| new.id.clone())
        .collect();
    assert_eq!(
        ids(&preview.promoted),
        changed,
        "{name}: preview and apply differ"
    );

    for expect in &expects {
        let (verdict, rest) = expect.split_once(' ').unwrap();
        let (id, reason) = rest.split_once(" | ").unwrap_or((rest, ""));
        let skipped: Vec<_> = preview.skipped.iter().filter(|(i, _)| i.id == id).collect();
        match verdict {
            "promote" => assert_eq!(changed, [id], "{name}: {:?}", preview.skipped),
            "hold" => {
                assert!(
                    !changed.contains(&id.to_string()),
                    "{name}: {id} was promoted"
                );
                assert!(!skipped.is_empty(), "{name}: {id} was not listed");
                for (_, reasons) in skipped {
                    assert!(
                        reasons.iter().any(|r| r == reason),
                        "{name}: wanted '{reason}', got {reasons:?}"
                    );
                }
            }
            "ignore" => {
                assert!(changed.is_empty(), "{name}: {id} was promoted");
                assert!(
                    skipped.is_empty(),
                    "{name}: {id} is not Draft but was listed"
                );
            }
            other => panic!("{name}: unknown verdict {other}"),
        }
    }
    fs::remove_dir_all(&root).ok();
}

macro_rules! cases {
    ($($name:ident,)*) => {
        const CASE_NAMES: &[&str] = &[$(stringify!($name)),*];
        // One test per domain entry, named for it.
        #[allow(non_snake_case)]
        mod promote_exhaustive_ {
            $(#[test] fn $name() { super::run_case(&stringify!($name).replace('_', "-")); })*
        }
    };
}

cases! {
    eligible_baseline,
    eligible_proposed_alias,
    eligible_module_in_progress,
    eligible_questions_none,
    eligible_questions_na,
    eligible_questions_dash,
    eligible_gate_none,
    eligible_gate_na,
    eligible_gate_dash,
    eligible_fenced_gate_fields,
    eligible_confidence_low,
    eligible_dep_none_lowercase,
    eligible_dep_ready,
    eligible_dep_in_progress,
    eligible_dep_merged,
    eligible_dep_complete,
    eligible_dep_decision,
    eligible_module_dep_ready,
    eligible_module_dep_in_progress,
    eligible_module_dep_complete,
    status_note,
    status_ready,
    status_blocked,
    status_missing,
    status_only_in_fence,
    module_draft,
    module_blocked,
    module_complete,
    module_unknown,
    intent_missing,
    intent_empty,
    intent_tbd,
    intent_only_in_fence,
    outcome_missing,
    outcome_todo,
    outcome_placeholder,
    validation_missing,
    validation_placeholder,
    lint_finding,
    dep_draft,
    dep_blocked,
    dep_missing,
    dep_self,
    dep_prose,
    dep_partly_prose,
    module_dep_draft,
    module_dep_blocked,
    module_dep_missing,
    questions_set,
    questions_empty,
    questions_mixed_case,
    questions_nested_list,
    gate_set,
    gate_empty,
    gate_mixed_case,
    promoted_before,
    promoted_mixed_case,
    duplicate_id,
    dep_decision_unknown,
    dep_decision_continuation,
    status_fenced_first,
    dep_status_fenced,
    fence_tilde,
    fence_nested,
    fence_unclosed,
    validation_tbd_note,
    validation_todo_note,
    validation_comment,
    validation_question_mark,
    validation_placeholder_note,
    eligible_validation_shell_test,
    eligible_validation_link,
    eligible_intent_todo_word,
    dep_prose_nonlatin,
    dep_partly_prose_nonlatin,
    module_note,
    module_id_shared,
    status_second,
    status_second_ready,
    dep_status_indented_fence,
    dep_status_comment,
    dep_status_second,
    module_dep_note,
    module_dep_shared,
    dep_ready_prose_nonlatin,
    eligible_dep_dash,
    fence_indented_section,
    fence_indented_item,
    comment_hides_gate,
    comment_unclosed,
    subheading_before_gate,
    dep_duplicate,
    dep_unclear_file,
    eligible_comment,
    eligible_indented_example,
    module_table_in_comment,
    module_table_in_fence,
    module_table_in_indented_fence,
    module_dep_table_in_comment,
    status_under_subheading,
    deps_under_subheading,
    deps_second,
    validation_second,
    eligible_template_module,
    eligible_template_simple,
    template_simple_same_id,
    eligible_comment_after_item,
    comment_item_before_gate,
    comment_field_in_item,
    dep_commented_item,
}

#[test]
fn promote_exhaustive_domain_matches_mapping() {
    let mut tests: Vec<String> = CASE_NAMES.iter().map(|n| n.replace('_', "-")).collect();
    tests.sort();
    let mut files: Vec<String> = fs::read_dir(CASES)
        .unwrap()
        .flatten()
        .filter_map(|e| {
            e.file_name()
                .to_string_lossy()
                .strip_suffix(".case")
                .map(str::to_string)
        })
        .collect();
    files.sort();
    assert_eq!(tests, files);

    // The mapping repeats the list for PROMO-ELIG and PROMO-EXPLAIN.
    let mapping = fs::read_to_string("../plans/verification/PROMO.mapping.json").unwrap();
    let mut domains = 0;
    for part in mapping.split("\"domain\": [").skip(1) {
        let mut listed: Vec<String> = part
            .split(']')
            .next()
            .unwrap()
            .split(',')
            .map(|entry| entry.trim().trim_matches('"').to_string())
            .collect();
        listed.sort();
        assert_eq!(tests, listed);
        domains += 1;
    }
    assert_eq!(domains, 2);
}

#[test]
fn promote_lists_every_failed_condition() {
    let root = temp("reasons");
    let text = "### AA-001: Many\n\n- **Status:** Draft: note\n- **Intent:** TBD\n\
                - **Dependencies:** ZZ-001, YY\n- **Open questions:** q\n- **Approval Gate:** g\n\
                - **Promoted:** auto 2026-01-01\n";
    write_module(&root, "aa.aps.md", &module("AA", "Draft", text));
    let pass = run(&root, "");
    assert_eq!(
        pass.skipped[0].1,
        [
            "Status carries a note",
            "module AA is Draft",
            "Intent is not filled in",
            "Expected Outcome is not filled in",
            "Validation is not filled in",
            "lint W003: Dependency 'ZZ-001' not found in plan",
            "has Open questions",
            "has an Approval Gate",
            "was promoted automatically before",
            "depends on ZZ-001 (not found)",
            "depends on module YY (not found)",
        ]
    );
    fs::remove_dir_all(&root).ok();
}

// --- PROMO-CHAIN@1 -----------------------------------------------------------

#[test]
fn promote_chain_in_one_pass_and_cycles_never() {
    let root = temp("chain");
    let items = [
        item("AA-003", "Draft", "- **Dependencies:** AA-002\n"),
        item("AA-002", "Draft", "- **Dependencies:** AA-001\n"),
        item("AA-001", "Draft", ""),
        item("AA-004", "Draft", "- **Dependencies:** AA-005\n"),
        item("AA-005", "Draft", "- **Dependencies:** AA-004\n"),
    ]
    .concat();
    let path = write_module(&root, "aa.aps.md", &module("AA", "Ready", &items));
    let preview = run(&root, "");
    assert_eq!(ids(&preview.promoted), ["AA-003", "AA-002", "AA-001"]);
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    for (id, status) in [
        ("AA-001", "Ready"),
        ("AA-002", "Ready"),
        ("AA-003", "Ready"),
        ("AA-004", "Draft"),
        ("AA-005", "Draft"),
    ] {
        assert_eq!(status_of(&root, id), status, "{id}");
    }
    let once = fs::read(&path).unwrap();
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    assert_eq!(fs::read(&path).unwrap(), once);
    fs::remove_dir_all(&root).ok();
}

// --- PROMO-PREVIEW@1, PROMO-WRITE@1 ------------------------------------------

#[test]
fn promote_preview_and_next_never_write() {
    let root = temp("preview");
    enable(&root, "true");
    let path = write_module(
        &root,
        "aa.aps.md",
        &module("AA", "Ready", &item("AA-001", "Draft", "")),
    );
    let before = fs::read(&path).unwrap();
    assert_eq!(cmd_promote(&plans(&root), "", false), 0);
    next::cmd_next(&plans(&root), "", "", "", false);
    assert_eq!(fs::read(&path).unwrap(), before);
    fs::remove_dir_all(&root).ok();
}

#[test]
fn promote_write_changes_only_the_promoted_item() {
    let root = temp("write");
    let today = date::today_utc_ymd();
    let fenced = "\n```markdown\n### AA-001: Lookalike\n\n- **Intent:** x\n```\n";
    let text = module(
        "AA",
        "Ready",
        &[
            item("AA-001", "Draft", fenced),
            item("AA-002", "Draft", "- **Approval Gate:** owner\n"),
        ]
        .concat(),
    );
    let text = text.trim_end().to_string(); // no trailing newline
    let expected = text.replacen(
        "- **Status:** Draft",
        &format!("- **Status:** Ready\n- **Promoted:** auto {today}"),
        1,
    );
    for crlf in [false, true] {
        let eol = |s: &str| {
            if crlf {
                s.replace('\n', "\r\n")
            } else {
                s.to_string()
            }
        };
        let path = write_module(&root, "aa.aps.md", &eol(&text));
        assert_eq!(cmd_promote(&plans(&root), "", true), 0);
        assert_eq!(
            fs::read_to_string(&path).unwrap(),
            eol(&expected),
            "crlf={crlf}"
        );
    }
    fs::remove_dir_all(&root).ok();
}

// --- PROMO-REVERSE@1 ---------------------------------------------------------

#[test]
fn promote_reversal_sticks_until_the_line_is_deleted() {
    use crate::orchestrate::{cmd_complete, cmd_start};
    let root = temp("reverse");
    let path = write_module(
        &root,
        "aa.aps.md",
        &module("AA", "Ready", &item("AA-001", "Draft", "")),
    );
    let line = format!("- **Promoted:** auto {}\n", date::today_utc_ymd());
    let read = || fs::read_to_string(&path).unwrap();
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    fs::write(&path, read().replace("Status:** Ready", "Status:** Draft")).unwrap();
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    assert_eq!(status_of(&root, "AA-001"), "Draft");
    fs::write(&path, read().replace(&line, "")).unwrap();
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    assert_eq!(status_of(&root, "AA-001"), "Ready");
    assert_eq!(cmd_start(&plans(&root), "AA-001", ""), 0);
    assert_eq!(
        cmd_complete(&plans(&root), "AA-001", Some("x"), "", false),
        0
    );
    assert!(read().contains(&line));
    fs::remove_dir_all(&root).ok();
}

// --- PROMO-FILTER@1, PROMO-MANUAL@1 ------------------------------------------

#[test]
fn promote_filter_limits_what_is_written() {
    let root = temp("filter");
    write_module(
        &root,
        "aa.aps.md",
        &module(
            "AA",
            "Ready",
            &item("AA-001", "Draft", "- **Dependencies:** BB-001\n"),
        ),
    );
    write_module(
        &root,
        "billing.aps.md",
        &module("BB", "Ready", &item("BB-001", "Draft", "")),
    );
    // The dependency is outside the filter, so it stays Draft and holds AA-001.
    assert_eq!(cmd_promote(&plans(&root), "aa", true), 0);
    assert_eq!(status_of(&root, "AA-001"), "Draft");
    assert_eq!(status_of(&root, "BB-001"), "Draft");
    assert_eq!(cmd_promote(&plans(&root), "billing", true), 0);
    assert_eq!(status_of(&root, "AA-001"), "Draft");
    assert_eq!(status_of(&root, "BB-001"), "Ready");
    assert_eq!(cmd_promote(&plans(&root), "AA", true), 0);
    assert_eq!(status_of(&root, "AA-001"), "Ready");
    assert_eq!(cmd_promote(&plans(&root), "nope", true), 1);
    // Nothing left to do is still success; a missing plan is not.
    assert_eq!(cmd_promote(&plans(&root), "", true), 0);
    assert_eq!(cmd_promote("/no/such/plans", "", true), 1);
    fs::remove_dir_all(&root).ok();
}

// --- PROMO-ON@1, PROMO-OFF@1, PROMO-SCOPE@1, PROMO-FAIL@1 --------------------

fn in_progress_and_draft(id: &str) -> String {
    module(
        id,
        "Ready",
        &[
            item(&format!("{id}-001"), "In Progress", ""),
            item(&format!("{id}-002"), "Draft", ""),
        ]
        .concat(),
    )
}

#[test]
fn promote_after_complete_follows_the_setting() {
    use crate::orchestrate::cmd_complete;
    for (value, merged, expected) in [
        (Some("true"), false, "Ready"),
        (Some("true"), true, "Ready"),
        (Some("\"True\"  # keep the queue full"), false, "Ready"),
        (Some("true # comment"), false, "Ready"),
        (Some("false"), false, "Draft"),
        (Some("yes"), false, "Draft"),
        (Some(""), false, "Draft"),
        (None, false, "Draft"),
    ] {
        let root = temp("setting");
        if let Some(value) = value {
            enable(&root, value);
        }
        write_module(&root, "aa.aps.md", &in_progress_and_draft("AA"));
        assert_eq!(
            cmd_complete(&plans(&root), "AA-001", Some("x"), "", merged),
            0
        );
        assert_eq!(status_of(&root, "AA-002"), expected, "{value:?}");
        fs::remove_dir_all(&root).ok();
    }
}

#[test]
fn promote_invalid_setting_is_reported() {
    let root = temp("invalid");
    for (value, expected) in [
        ("yes", ProactivePromote::Invalid("yes".into())),
        ("true#x", ProactivePromote::Invalid("true#x".into())),
        ("# off", ProactivePromote::Off),
        ("'true'", ProactivePromote::On),
    ] {
        enable(&root, value);
        assert_eq!(
            config::proactive_promote(&root.join("plans")),
            expected,
            "{value}"
        );
    }
    fs::remove_dir_all(&root).ok();
}

#[test]
fn promote_scope_is_the_tree_the_config_names() {
    use crate::orchestrate::cmd_complete;
    for child_opts_in in [false, true] {
        let root = temp("scope");
        let child = root.join("packages/core");
        fs::create_dir_all(child.join("plans/modules")).unwrap();
        fs::write(
            root.join("plans/index.aps.md"),
            "# P\n\n## Child Plans\n\n- [core](../packages/core/plans/index.aps.md)\n",
        )
        .unwrap();
        fs::write(child.join("plans/index.aps.md"), "# Core\n\n## Modules\n").unwrap();
        // The same IDs exist in both trees.
        write_module(&root, "aa.aps.md", &in_progress_and_draft("AA"));
        let extra = item("AA-003", "Draft", "");
        write_module(&child, "aa.aps.md", &(in_progress_and_draft("AA") + &extra));
        enable(if child_opts_in { &child } else { &root }, "true");
        let done = |id: &str| assert_eq!(cmd_complete(&plans(&root), id, Some("x"), "", false), 0);
        let child_status = |id: &str| {
            let graph = PlanGraph::load(&child.join("plans")).unwrap();
            graph.find(id).unwrap().status.clone()
        };
        done("core:AA-001");
        let expected = if child_opts_in { "Ready" } else { "Draft" };
        assert_eq!(child_status("AA-002"), expected);
        assert_eq!(child_status("AA-003"), expected);
        // The parent's own item is untouched by a completion in the child.
        let parent = fs::read_to_string(root.join("plans/modules/aa.aps.md")).unwrap();
        assert!(!parent.contains("Promoted"));
        fs::remove_dir_all(&root).ok();
    }
}

#[cfg(unix)]
#[test]
fn promote_failed_write_keeps_the_completion() {
    use crate::orchestrate::cmd_complete;
    use std::os::unix::fs::PermissionsExt;
    let root = temp("fail");
    enable(&root, "true");
    write_module(
        &root,
        "aa.aps.md",
        &module("AA", "Ready", &item("AA-001", "In Progress", "")),
    );
    let locked = write_module(
        &root,
        "bb.aps.md",
        &module("BB", "Ready", &item("BB-001", "Draft", "")),
    );
    fs::set_permissions(&locked, fs::Permissions::from_mode(0o444)).unwrap();
    if fs::OpenOptions::new().write(true).open(&locked).is_ok() {
        eprintln!("skipped: running as a user that ignores file permissions");
        return;
    }
    assert_eq!(
        cmd_complete(&plans(&root), "AA-001", Some("x"), "", false),
        0
    );
    assert_eq!(status_of(&root, "AA-001"), "Complete");
    assert_eq!(status_of(&root, "BB-001"), "Draft");
    assert_eq!(cmd_promote(&plans(&root), "", true), 1);
    fs::remove_dir_all(&root).ok();
}
