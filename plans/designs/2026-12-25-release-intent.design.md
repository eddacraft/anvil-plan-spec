# Release Intent

| Field   | Value                                                      |
| ------- | ---------------------------------------------------------- |
| Status  | Draft                                                      |
| Created | 2026-12-25                                                 |
| Modules | [release-planning](../modules/release-planning.aps.md)     |
| Scope   | Say that merged work must not ship yet, and what lifts that |

## Problem

A work item can be `Merged` while the team does not want it in a release yet: a
partner has not signed, a security review is open, or the feature is unfinished.
APS has nowhere to record that. `aps release status` counts the item as awaiting
closeout, and `aps release close` marks it `Complete` with a `Released:` line.
The plan then says it shipped.

anvil-001 already records this by hand. On 2026-12-25, 386 of its work items name a
release intent:

| Intent      | Items | Of which `Merged` |
| ----------- | ----- | ----------------- |
| `never`     | 153   | 53                |
| `candidate` | 125   | 74                |
| `hold`      | 53    | 5                 |
| `deferred`  | 42    | 38                |
| `none`      | 13    | 5                 |

There, `never` does not mean unwanted. It marks docs and internal work that has
nothing to ship.

## Constraints

- Both fields are optional. Items without them behave exactly as they do today.
- D-039: the behaviour lands in Rust, bash, and PowerShell.
- APS records intent. It cannot keep merged code out of a build; that takes a
  revert, a feature flag, or a separate branch.
- Tools never decide that a condition has been met. A person does.

## Design

### Fields

```markdown
- **Status:** Merged: 2026-12-20 via PR #41
- **Release intent:** hold
- **Hold condition:** The partner signs the data agreement
```

| `Release intent:` | Meaning                                                  |
| ----------------- | -------------------------------------------------------- |
| `candidate`       | May ship once merged. The same as leaving the field out  |
| `hold`            | Must not ship until `Hold condition:` is met             |
| `never`           | Nothing to ship, such as docs or internal work           |

The value is the first word, in any letter case, with or without backticks, so a
note may follow it. Any other value counts as `hold`, because wrongly recording
work as shipped is the worse mistake.

To lift a hold, change the intent to `candidate` or delete both fields.

The intent matters only once an item is `Merged`, `Released`, or `Shipped`. A
Draft item with `hold` is still just open work. Dependencies, `aps next`, and
`aps start` ignore the intent: work that waits for a release can still be built
on.

### What `aps release` does

| Command  | `hold`                                            | `never`                           |
| -------- | ------------------------------------------------- | --------------------------------- |
| `status` | Counted and listed as held, with its condition    | Counted as having nothing to ship |
| `notes`  | Left out of the notes; listed separately          | Left out                          |
| `close`  | Status unchanged; listed as held                  | Becomes `Complete`, with no `Released:` line (Q-001) |

`status` is the one to run before a cut, while there is still time to act:

```text
Work items: 12 in scope — 8 Complete, 2 awaiting closeout, 1 open, 1 held

Held back from this release:
  PAY-007  Export to partner
    until: The partner signs the data agreement
```

- A held item with no condition shows `until: no condition given`.
- When the release record names a held item under `## What Ships`, `status` and
  `close` warn that the two disagree. `close` still leaves the item alone.
- In `notes`, held items go under a last heading that says to remove it before
  publishing. This covers an item marked `Complete` while its hold was still set.
- The extra count and the extra sections appear only when there is something to
  put in them, so output for existing plans does not change.

### Closing modules

`close` marks a module `Complete` when nothing in it is unfinished. A held item
keeps its module open. A `never` item that `close` has just completed does not.

The same rule is why a `Superseded` item keeps a module open today (ISS-036). This
change touches that rule in all three CLIs, so it fixes ISS-036 too: closed items
no longer count as unfinished.

### Lint

A new warning, W028, in all three CLIs, on an item with:

- `Release intent: hold` and no `Hold condition:`
- a `Release intent:` value that is not one of the three

### Not included

- Keeping code out of a build, or making `aps release` fail when something is held
- Checking conditions automatically
- `changeType`, `releaseScope`, and `releaseNote`, which stay project-local (D-014
  in the [continuous-improvement backlog](../modules/continuous-improvement-backlog.aps.md))
- Changing `aps complete`. A held item should stay `Merged`; the docs will say so

## Alternatives Considered

| Alternative                                | Verdict                                                                 |
| ------------------------------------------ | ----------------------------------------------------------------------- |
| A `Held` status                            | Rejected: it would replace `Merged`, and dependants would stop           |
| Reuse `Blocked: reason`                    | Rejected: the work is finished; only its release waits                  |
| List held items in the release record      | Rejected: it must be repeated in every record until the hold is lifted  |
| Treat an unknown value as `candidate`      | Rejected: a typo in `hold` would record the work as shipped              |

## Decisions

All proposed, for the owner to accept or change.

- **D-001:** Two optional fields, `Release intent:` and `Hold condition:`, with the
  three values above.
- **D-002:** An unknown value counts as `hold`, and lint reports it.
- **D-003:** Only a person lifts a hold. Tools show the condition and never
  evaluate it.
- **D-004:** Nothing fails because of a hold. `aps release status` lists it and
  still exits 0.
- **D-005:** Fix ISS-036 in the same change.

## Open Questions

- **Q-001:** What should `close` do with a merged `never` item?
  _Proposed: mark it `Complete` with the release date, but add no `Released:`
  line._ Leaving it `Merged` would mean finishing each one by hand, and its module
  could not close; anvil-001 has 53 of them.
- **Q-002:** Should the tools also read anvil-001's spelling, `releaseIntent:` and
  `holdCondition:`?
  _Proposed: yes, when written as a list field at the start of a line._ That
  covers 249 of its intents without edits. Until the rest are rewritten, `close`
  would treat those items as having no intent.

## Testing

- `test/release-parity.sh` over a fixture with a candidate, a held, a never, and
  an unknown item, plus a held item with no condition and one named in the record.
  It covers `status`, `notes`, `close`, and `close --apply` in all three CLIs.
- Every existing release fixture gives the same output as before, except for the
  ISS-036 case.
- `test/cli-parity.sh` over a lint fixture for W028.
