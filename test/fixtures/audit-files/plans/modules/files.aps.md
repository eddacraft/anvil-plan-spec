# Files Module

| ID  | Owner | Priority | Status      |
| --- | ----- | -------- | ----------- |
| FIL | @test | high     | In Progress |

**Last reviewed:** 2026-12-25

## Purpose

Items whose Files name live, dead, and planned paths.

## Work Items

### FIL-001: Live path

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/live.rs`
- **Status:** Ready

### FIL-002: Dead path is reported

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/live.rs`, `src/gone.rs`
- **Status:** Ready

### FIL-003: New path

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/planned.rs` (new)
- **Status:** Ready

### FIL-004: New marker on its own line

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/live.rs`, `src/planned.rs`
  (new)
- **Status:** Ready

### FIL-005: One dead name in a brace list is reported

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/{live,gone}.rs`
- **Status:** Ready

### FIL-006: Globs that match

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/*.rs`, `src/**/*.md`, `docs/`
- **Status:** Ready

### FIL-007: Glob that matches nothing is reported

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/*.py`
- **Status:** Ready

### FIL-008: Untracked file is reported

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** src/untracked.rs, src/live.rs
- **Status:** Ready

### FIL-009: Path from the repository root

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `packages/app/src/live.rs`
- **Status:** Ready

### FIL-010: Prose and placeholders

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** TBD, see the design, `plans/{name}.md`
- **Status:** Ready

### FIL-011: Finished items are not checked

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/gone.rs`
- **Status:** Complete

### FIL-012: Route file names

- **Intent:** Cover one form of the Files field
- **Expected Outcome:** The title says what is reported
- **Validation:** `true`
- **Files:** `src/(auth)/[id].ts`
- **Status:** Ready
