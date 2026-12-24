# Proactive Promotion

| Field   | Value                                                            |
| ------- | ---------------------------------------------------------------- |
| Status  | Accepted                                                         |
| Created | 2026-12-24                                                       |
| Modules | [proactive-promotion](../modules/proactive-promotion.aps.md)     |
| Scope   | Opt-in promotion of eligible Draft items so the queue stays Ready |

## Problem

`aps next` can only offer items that are already `Ready`. Nothing in APS moves
an item from `Draft` to `Ready`: the planner prompts reserve that for a human,
one item at a time. When nobody does it, execution stops while usable work sits
in Draft.

On 2026-12-24 this repo's `aps next` found nothing ready, while CIB-016 to
CIB-023 were all Draft. Two of them (CIB-019, CIB-023) had no open question or
unmet dependency.

## Constraints

- `Ready` remains the authority to execute. This design changes who may grant
  it, not what it means.
- Off by default. Projects that do not opt in see no behaviour change beyond
  D-008.
- No daemon or hosted service.
- Minimal templates gain no required field.
- D-039: orchestration lands in Rust and bash. PowerShell has no orchestration
  surface, so its share is lint.

## Design

### Setting

```yaml
# .aps/config.yml
proactive_promote: true   # default: false
```

Turning it on is the human decision: a standing approval for every item that
passes the eligibility check. The file is committed, so the policy applies to
everyone working in the project.

### Eligibility

An item is promoted only when all of these hold:

1. Its status is exactly `Draft` (or the `Proposed` alias). A status that
   carries a note, such as `Draft — waiting on legal`, is left alone.
2. Its module is `Ready` or `In Progress`. Module status is never changed
   automatically.
3. Intent, Expected Outcome, and Validation are filled in, and lint reports
   nothing against the item. Empty values, `TBD`, `TODO`, and bracketed
   template placeholders such as `[command]` do not count.
4. Every item dependency is `Ready`, `In Progress`, `Merged`, or `Complete`;
   every module dependency is `Ready`, `In Progress`, or `Complete`.
5. It has no unresolved `Open questions:`.
6. It has no `Approval Gate:`.
7. It has not been promoted automatically before (see Provenance).
8. Its ID is defined once in the tree being promoted, so a write cannot land on
   another item. The same ID in a sibling child plan is not a duplicate.

Decision dependencies (`D-NNN`) count as met when the decision is recorded in the
plan; an unknown one holds the item back. Text in `Dependencies:` that is
not a recognisable reference holds the item back.

Dependencies need not be finished, because `aps next` already withholds an item
until they are. A pass repeats until nothing changes, so a chain of eligible
items is promoted together.

Items drafted by agents are eligible on the same terms. The approved module is
the boundary on what agents can authorise for themselves.

### New work-item fields

| Field             | Meaning                                                       |
| ----------------- | ------------------------------------------------------------- |
| `Open questions:` | Decisions needed before work starts. Remove it once answered  |
| `Approval Gate:`  | A human must promote this item. Already used in work-surfaces |
| `Promoted:`       | `auto YYYY-MM-DD`, written by the CLI                         |

All are optional. An `Open questions:` or `Approval Gate:` field counts unless
its value is `None`, `N/A`, or `-`; an empty field counts, so a mistake holds the
item back rather than releasing it. Field names match in any letter case.
Fenced code blocks are ignored. Because an example must never pass for the real
thing, an item is held when:

- it has a second `Status:` or `Dependencies:` line, one below a `###`
  subheading, or a `Status:` line inside a code block
- its module file has a code block or HTML comment that is unclosed, or that holds
  a fence, field, heading, or module table that could change how the item or its
  module is read

An item held for these reasons never satisfies another item's dependency. A
commented example outside an item, as in the module templates, does no harm: it is
never promoted and never satisfies a dependency. A dependency also needs an ID
that is defined once, and a module dependency a status with no note.

Like every APS field, these count only as `- **Name:**` at the start of a line. A
`###` subheading does not end the search for a gate. A `##` heading ends the item,
and other HTML such as `<pre>` is not interpreted. A decision counts as recorded
when the plan has a `- **D-NNN:**` entry for it, as in lint.

Questions left in `Notes:` cannot be detected reliably, which
is why they need a field.

### Provenance and reversal

Automatic promotion sets `Status: Ready` and adds `Promoted: auto YYYY-MM-DD`.
It is a separate line so it survives later status changes.

To reverse a promotion, set the status back to `Draft` and leave the
`Promoted:` line. It stops the next pass from promoting the item again.
Deleting the line makes the item eligible once more.

### Command

```text
aps promote [module]          preview: what would be promoted, and why not
aps promote [module] --apply  write the changes
```

Preview is the default, matching `aps release close`. Every skipped Draft item
is listed with each condition it fails. That list is the preparation queue.
The command works with the setting off, for a person to run by hand. It exits 0
whether or not anything is eligible.

### When it runs

With the setting on:

- `aps complete` runs a pass after a successful completion and prints what it
  promoted. A failed pass is a warning; the completion stands.
- The planner agent runs a pass after changing plan items.
- The conductor agent runs a pass when `aps next` finds nothing.

`aps next` stays read-only. Between these triggers nothing runs, so
"continuous" means that every change to the queue refills it.

### Preparation

The CLI decides eligibility; agents make items eligible. For each skipped item
the planner fills missing fields, corrects validation commands, and answers
questions the repository can settle, recording the answer in the module's
`## Decisions`. Anything needing a person stays in `Open questions:` with a
proposed default. Agents never remove an `Approval Gate:`, clear a question
without recording its answer, or change module status to make an item pass.

### Which plan the setting covers

The setting covers the plan tree named by `plans_dir` in the same config file.
A child plan, or another tree passed with `--plans`, is covered only by a config
of its own. `aps promote` likewise writes only to the tree it is pointed at. Items
in other trees still count when resolving dependencies.

## Alternatives Considered

| Alternative                          | Verdict                                                          |
| ------------------------------------ | ---------------------------------------------------------------- |
| `aps next` promotes when queue is dry | Rejected: a read command would modify plans                      |
| Background watcher                   | Rejected: adds a process to manage; the triggers cover the need  |
| Treat eligible Drafts as Ready       | Rejected: authority would be implied and leave no record         |
| Agents judge readiness from prose    | Rejected: results would vary and could not be tested             |
| Exclude agent-drafted items          | Rejected 2026-12-24: module approval is the chosen boundary      |

## Decisions

- **D-001:** Opt-in through `proactive_promote`, off by default. _Agreed
  2026-12-24._
- **D-002:** Agent-drafted items are eligible inside approved modules. _Agreed
  2026-12-24._
- **D-003:** Module promotion always stays with a human. _Agreed 2026-12-24._
- **D-004:** `aps next` stays read-only. _Agreed 2026-12-24._
- **D-005:** Use a separate `Promoted:` line that also prevents re-promotion
  after a reversal. _Agreed 2026-12-24._
- **D-006:** `aps promote` previews unless given `--apply`. _Agreed 2026-12-24._
- **D-007:** Unclear input holds an item back: annotated item or module
  statuses, empty gate fields, placeholders, `TBD` or `TODO` with a note,
  duplicate IDs, and code blocks that readers could interpret differently are all
  ineligible. _Decided during
  delivery, 2026-12-24._
- **D-008:** Two changes reach projects that do not opt in: `Dependencies: none`
  counts as no dependencies in any letter case (and bash reads non-Latin text
  there the same way in every locale), and lint warns (W024) on a Ready
  item with unresolved `Open questions:`. _Decided during delivery,
  2026-12-24._

## Resolved Questions

- **Q-001:** `Confidence: low` does not prevent automatic promotion.
  Uncertainty that matters belongs in `Open questions:`. _Accepted
  2026-12-24._
- **Q-002:** In a nested plan, a pass covers only the plan tree whose config
  enables the setting. _Accepted 2026-12-24._
