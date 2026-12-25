# APS Rules for AI Agents

> This file guides AI agents working with APS specs in this repository.
> Keep it in `plans/` so agents discover it when exploring the planning directory.

## Core Principle

**Specs describe intent. Work items authorise execution. Actions are checkpoints, not tutorials.**

## Hierarchy

| Layer     | Purpose             | You Write                          | You DON'T Write        |
| --------- | ------------------- | ---------------------------------- | ---------------------- |
| Index     | Plan overview       | Modules, milestones, risks         | Implementation details |
| Module    | Bounded work area   | Interfaces, work items, boundaries | Code snippets          |
| Work Item | Execution authority | Outcome, validation command        | How to implement       |
| Action    | Checkpoint          | Observable state                   | Implementation steps   |

## Module Types: Vertical and Conductor

Most modules are **vertical** — they own a single domain (auth, billing, ui)
and all its work items end-to-end. This is the default; omit any type marker.

A **conductor** (crosscutting) module coordinates work _across_ vertical
modules — release cuts, security audits, perf budgets, migration waves. It
references work items other modules own, and "done" means the concern is
addressed for this slice, not that a feature is built. Mark it with a `Type`
column in the metadata table:

```markdown
| ID  | Type      | Owner     | Priority | Status   |
| --- | --------- | --------- | -------- | -------- |
| REL | Conductor | @username | medium   | Complete |
```

- Keep `ID` as the first column; `Type` goes after it. Vertical modules leave
  the column out.
- A module is **not** a conductor just because it is _about_ a crosscutting
  topic — only if coordinating other modules' work _is_ the work. When in
  doubt, prefer vertical.
- Conductors may use `Recurring` as a status when the concern never naturally
  completes (perf budget, ongoing security posture).
- `aps lint` validates cross-module references in a conductor's `## Coordinated
  Modules` / `## Cross-Module Work Items` sections (W002) and checks that
  modules listed under a `### Conductor / Crosscutting` index subsection carry
  `Type: Conductor` (W006).

Full guidance and a worked example: `docs/conductor-modules.md`. Template:
`templates/conductor.template.md`.

## Actions: The Lean Rule

Actions translate work item intent into **observable checkpoints**. They are NOT implementation guides.

### Format

```markdown
### 1. [Action verb] [target]

- **Checkpoint:** [Observable state — max 12 words]
- **Validate:** `[command]` (optional)
```

### What Goes WHERE

| Write in Action           | Write NOWHERE (emerges from patterns) |
| ------------------------- | ------------------------------------- |
| "Auth middleware exists"  | Which library to use                  |
| "Tests pass"              | Test implementation details           |
| "Migration applied"       | SQL schema definition                 |
| "Function handles errors" | Try/catch structure                   |

### Anti-Patterns (NEVER do this)

```markdown
# ❌ BAD: Implementation tutorial disguised as action

### 1. Create authentication middleware

- **Checkpoint:** Middleware created in src/middleware/auth.ts that:
  - Extracts JWT from Authorization header
  - Validates token using jsonwebtoken library
  - Decodes payload and extracts user ID
  - Attaches user object to request context
  - Returns 401 if token invalid or expired
- **Validate:** `npm test -- auth.middleware.test.ts`
```

```markdown
# ✅ GOOD: Observable checkpoint only

### 1. Create authentication middleware

- **Checkpoint:** Auth middleware validates requests, attaches user to context
- **Validate:** `npm test -- auth.middleware.test.ts`
```

### Why Lean Actions?

1. **Implementation emerges** from existing patterns + agent judgment
2. **Specs don't rot** — checkpoints stay valid even when code changes
3. **Agents stay autonomous** — they figure out HOW, you verify WHAT
4. **Review stays fast** — humans scan checkpoints, not implementation plans

## Work Item Rules

Work items are **execution authority** — permission to make changes.

### Required Fields

- **Intent:** One sentence — what outcome this achieves
- **Expected Outcome:** Testable/observable result
- **Validation:** Command to verify completion

### Status Vocabulary

Canonical values: `Draft`, `Ready`, `In Progress`, `Complete`, `Blocked`.

Accepted aliases (tools normalize these internally; do not rewrite your files):

- `Proposed` → `Draft` (not yet actionable)
- `Done` → `Complete` (terminal / compacted items)

Optional state: `Merged` — merged to the integration branch but not yet
released. It satisfies dependencies like `Complete`, cannot be restarted, and
advances to `Complete` with a plain `aps complete` or at release closeout
(`aps release close`). Set it with `aps complete <ID> --merged`, or by hand as
`Merged: YYYY-MM-DD` (evidence such as `via PR #N` may follow). Teams that do
not track merges separately never need it.

Terminal compaction may also use `Released` or `Shipped`; tools treat them like
`Complete`. A compacted item without a `Status:` field may carry its state as a
header suffix instead, such as `— Done` or `— Merged YYYY-MM-DD via PR #N`. A
`Status:` field always takes precedence over the header.

Optional state: `Superseded` (alias `Removed`) — closed without being delivered.
Say why after it, such as `Superseded by ADR-12`. It is never offered, cannot be
started, and does not satisfy dependencies. `aps lint` warns (W025) on each Ready
or Draft item that depends on one; re-point that item or close it too.

A `Blocked` status says why, what would lift it, and when it was set, such as
`Blocked: waiting on the vendor contract; lifts when it is signed (2026-12-25)`.
The lift condition must be something anyone can check. When you meet a blocked or
deferred item, check its condition against current evidence and either lift it or
update the reason and date; do not just repeat the old reason. `aps lint` warns
(W026) when the reason is missing.

Flow: `Draft` → `Ready` → `In Progress` → (`Merged` →) `Complete`. Only
`aps promote`, `aps start`, and `aps complete` change status; edit manually to
reset or block.

### Optional Fields

- **Scope/Non-scope:** What will and won't change
- **Dependencies:** Other work item IDs that must complete first
- **Confidence:** low/medium/high
- **Files:** Best-effort list (not exhaustive). Write `(new)` after a path the
  item will create; `aps audit` reports other paths that git does not track (A005)
- **Model:** AI model that should execute the item (e.g. `claude-opus-5`) —
  optional but preferred; inherits the module table's `Model` column
- **Reasoning:** `low | medium | high | max` — optional but preferred; inherits
  the module table's `Reasoning` column. `aps lint` warns (W023) on any other
  value; `Model` is never vocabulary-checked (identifiers are harness-specific)
- **Open questions:** Decisions needed before work starts. Remove the field once
  they are answered; `aps lint` warns (W024) if the item is already Ready
- **Approval Gate:** What a person must approve before this item becomes Ready
- **Promoted:** Written by `aps promote`; see below
- **Release intent:** Whether merged work may ship: `candidate` (the default),
  `hold` (not until `Hold condition:` is met), or `never` (nothing to ship, such
  as docs or internal work). `aps release` treats any other value as `hold`, and
  `aps lint` warns (W028) on it
- **Hold condition:** What must happen before held work ships, stated so that
  anyone can check it. Only a person lifts a hold: change the intent to
  `candidate` or remove both fields. Keep a held item `Merged` until then

A standing intake module, which stays open and keeps collecting small findings,
can add two triage fields to its items. Other modules do not need them:

- **Priority:** How much it matters: `high | medium | low`
- **Currency:** Whether to pick it up now: `current` (now), `next-cut` (the next
  release), `backlog` (later), or `stale` (check that it still applies first)

These are suggestions. `aps lint` does not check the values, and `aps next` does
not order by them.

### Cross-Module Callouts

To point at related work in another module, add one of these optional callouts to
an item, or to a module's `## Notes`:

- **Coordinates with:** Work to keep in step with, though neither waits for the
  other
- **Supersedes:** Earlier work that this replaces
- **Superseded by:** Later work that replaces this

They are prose for readers. Tools ignore them, so they never block an item or
satisfy a dependency: use `Dependencies:` for work that must finish first, and set
the item's status to `Superseded` to close it. When the work closes, sweep the
callouts that name it, in both modules, and update or remove any that no longer
help.

### Promotion to Ready

`Ready` authorises execution, so a person decides when a `Draft` item gets
there. Projects can make that a standing decision with `proactive_promote: true`
in `.aps/config.yml`: eligible items are then promoted automatically after
`aps complete`, and by agents running `aps promote --apply`. It is off by
default, covers only the plan named by `plans_dir` in the same file, and never
promotes modules. `aps promote --apply` itself does not check the setting.

An item is eligible when:

- its status is exactly `Draft` or `Proposed`, with no note
- its module is `Ready` or `In Progress`
- Intent, Expected Outcome, and Validation are filled in, and lint is clean
- every dependency is `Ready` or further along (`aps next` still waits for it to
  finish), and every `D-NNN` it names is recorded in the plan
- it has no `Open questions:` or `Approval Gate:`; an empty field counts, and
  only `None`, `N/A`, or `-` clears it
- it has not been promoted automatically before
- its ID is defined only once in the plan
- it is unambiguous: one `Status:` and at most one `Dependencies:` line, and no
  unclosed code block or comment, or one that could pass for plan text

Run `aps promote` to preview the result and see why each other item is held.
To undo a promotion, set the status back to `Draft` and keep the `Promoted:`
line, which stops it happening again. Delete the line to allow it.

### Work Item Anti-Patterns

| ❌ Don't                                   | ✅ Do                                 |
| ------------------------------------------ | ------------------------------------- |
| "Implement JWT auth using jsonwebtoken"    | "Add token-based authentication"      |
| "Create UserService class with methods..." | "User operations are encapsulated"    |
| "Add try/catch blocks to all handlers"     | "API errors return consistent format" |

## Action Plans: Waves and Parallel Execution

Action plans can optionally group actions into **waves** for parallel execution.
Actions in the same wave are independent — they can run concurrently. Each wave
completes before the next begins.

### Wave Table Format

```markdown
## Waves

| Wave | Actions | Gate                  |
| ---- | ------- | --------------------- |
| 1    | 1, 2    | Both checkpoints pass |
| 2    | 3       | Checkpoint passes     |
```

### Action-Level Fields

Actions support optional execution metadata:

- **Wave** N — which wave this action belongs to
- **Depends on** 1, 2 — action numbers that must complete first
- **Agent** type — agent type for dispatch (e.g., general-purpose, tdd-coach)

### When to Use Waves

| Use Waves                                 | Stay Sequential                     |
| ----------------------------------------- | ----------------------------------- |
| 3+ actions with independent work          | Each action depends on the previous |
| Multi-agent dispatch needed               | Single-agent linear execution       |
| Work item has natural parallel boundaries | Actions share mutable state         |

### When NOT to Use Waves

- Simple work items (< 4 actions)
- All actions modify the same files
- Actions are inherently sequential (schema → migration → seed)

### Anti-Pattern

```markdown
# ❌ BAD: Everything in one wave to look fast

## Waves

| Wave | Actions | Gate |
| 1 | 1, 2, 3, 4, 5 | All pass |
```

If all actions are truly independent, they probably belong in separate work items.

## Naming Conventions

### Module Files

Name module files with a numeric prefix based on dependency order:

```text
modules/
├── 01-core.aps.md      # Foundation, no dependencies
├── 02-auth.aps.md      # Depends on core
├── 03-payments.aps.md  # Depends on auth
└── 04-ui.aps.md        # Depends on all above
```

- Use zero-padded numbers (`01-`, `02-`, not `1-`, `2-`)
- Order matches dependency flow (foundational → dependent)
- Order should reflect the Modules table in `index.aps.md`

### Work Item IDs

Work items use the module's ID prefix: `AUTH-001`, `AUTH-002`, `CORE-001`, etc.

## Creating APS Documents

### When Asked to Plan

1. Read existing `plans/index.aps.md` if present
2. Identify which template fits (index, module, simple)
3. Fill sections with **intent**, not implementation
4. Mark assumptions explicitly
5. Leave work items empty until module is Ready

### When Asked to Execute

1. Find the work item in the relevant `.aps.md` file
2. Check work item has **Ready** status
3. Create an action plan in `plans/execution/` if complex
4. Execute one action at a time, validate checkpoint
5. Mark work item complete when validation passes

## File Locations

```text
designs/                       # Technical designs (optional, project root)
└── YYYY-MM-DD-slug.design.md  # Architecture/approach documents

plans/
├── aps-rules.md           # This file (agent guidance)
├── index.aps.md           # Root plan
├── issues.md              # Development-time discoveries (issues & questions, create manually)
├── modules/               # Module specs (numbered by dependency order)
│   ├── 01-core.aps.md
│   └── 02-auth.aps.md
├── execution/                 # Action plans
│   ├── [WORK-ITEM-ID].actions.md  # Per-work-item (complex projects)
│   └── [MODULE].actions.md        # Per-module (simple projects)
└── decisions/             # ADRs (optional)
    └── [NNN]-[title].md
```

## Design Documents

Design docs live in `designs/` at the project root. They capture architectural
thinking **before** committing to modules and work items.

### When to Create

- Multi-module work with non-obvious architecture
- Multiple viable approaches that need comparison
- Work that needs review before defining work items
- Cross-cutting concerns that span several modules

### When to Skip

- Straightforward single-module features
- Bug fixes or small enhancements
- Work where the approach is already well established

### Naming

`designs/YYYY-MM-DD-slug.design.md` — date-prefixed, descriptive slug.

### Linking

Reference designs from the Index or Module metadata:

```markdown
## Designs

- [Auth Architecture](../designs/2025-01-05-auth-architecture.design.md)
```

A design can cover one module or span multiple — the `Modules` field in the
design's metadata table links to the relevant module files.

### Accept-Then-Normalise

If a design doc already exists in free-form (created by another agent or human),
**accept it**. Don't reject it for missing sections. Instead:

1. Add the minimum fields: `## Problem`, `## Design`, and the Status metadata table
2. Don't rewrite the author's content — append missing sections or infer from
   existing content
3. This normalisation can happen in the background, after the main work

## Monorepo Conventions

For repositories with multiple packages/apps. See `docs/monorepo.md` for full guidance.

### Package Tagging

Every module declares `Packages: pkg1, pkg2` in metadata. Work items inherit or narrow the package scope.

### Session Start Ritual

Before touching code:

1. **Orient** — Read `plans/index.aps.md` "What's Next" section, then relevant module(s)
2. **Confirm authority** — Work item exists, status = Ready, packages are clear
3. **Declare intent** — State: "Executing AUTH-002 (core, api): [description]"

If no Ready work item exists:

- Create Draft work item first
- Ask human to mark Ready before proceeding, unless the project sets
  `proactive_promote: true` and `aps promote --apply` promotes it
- OR if trivial fix, note in session end summary

### Session End Ritual

After completing work:

1. **Update status** — Mark work items: `In Progress`, `Complete: YYYY-MM-DD`, or `Blocked: [reason]; lifts when [condition] (YYYY-MM-DD)`
2. **Capture discovered work** — Add as Draft items with package tags
3. **Log discoveries** — Add issues (ISS-NNN) or questions (Q-NNN) to `plans/issues.md`
4. **Update "What's Next"** — Remove completed, add new Ready items, re-sequence if needed
5. **Session summary** — Brief note: what completed, what discovered, what's next

**Key principle:** The next agent should pick up exactly where you left off without archaeology.

## Issues & Questions Tracker

Use `plans/issues.md` to log development-time discoveries:

- **Issues (ISS-NNN)** — Bugs, limitations, edge cases noticed during development
- **Questions (Q-NNN)** — Unknowns that need answers, deferred decisions

### When to Log

| Log as Issue                           | Log as Question                                   |
| -------------------------------------- | ------------------------------------------------- |
| "API rate-limits at 100 req/min"       | "Should retry logic live in client or transport?" |
| "Login fails intermittently on Safari" | "What's the session expiry policy?"               |
| "Edge case: empty array not handled"   | "Do we need to support IE11?"                     |

### Referencing

From work items, notes, or commits:

- `See ISS-001` or `Related: ISS-001, Q-002`
- In commits: `Addresses ISS-001`

### Not a Bug Tracker

This is for **planning-level visibility**, not routine bugs. Use your project's bug tracker for:

- User-reported bugs
- Production incidents
- Detailed reproduction steps

## Quick Reference

| If agent is...       | Check for...                                                        |
| -------------------- | ------------------------------------------------------------------- |
| Writing a design     | Problem + Design sections present? No implementation prescriptions? |
| Writing steps        | Max 12 words per checkpoint? No implementation detail?              |
| Writing tasks        | Outcome-focused? Has validation command?                            |
| Planning module      | Boundaries clear? No premature tasks?                               |
| Executing            | Work item status is Ready? Prerequisites met?                       |
| In monorepo          | Packages tagged? "What's Next" updated?                             |
| Found issue/question | Logged in issues.md with proper ID?                                 |
