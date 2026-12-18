# Merged Lifecycle Module

| ID  | Owner | Status      |
| --- | ----- | ----------- |
| MRG | @test | Ready       |

## Purpose

Validate the optional Merged state: merged to the integration branch, not yet
released.

## In Scope

- Merged items satisfying dependencies
- `aps complete --merged` and promotion from Merged to Complete

## Out of Scope

- Release closeout (`aps release close`)

## Work Items

### MRG-001: Merged but unreleased

- **Intent:** Represent work merged ahead of a release
- **Expected Outcome:** Dependants treat this item as done
- **Validation:** `true`
- **Status:** Merged: 2026-12-01 via PR #5

### MRG-002: Ready behind a Merged dependency

- **Intent:** Prove a Merged dependency unblocks selection
- **Expected Outcome:** `aps next` returns this item
- **Validation:** `true`
- **Dependencies:** MRG-001
- **Status:** Ready

### MRG-003: In flight

- **Intent:** Be marked Merged, then Complete
- **Expected Outcome:** Status moves In Progress → Merged → Complete
- **Validation:** `true`
- **Status:** In Progress

### MRG-004: Ready behind an In Progress dependency

- **Intent:** Stay blocked until MRG-003 is at least Merged
- **Expected Outcome:** Selectable once MRG-003 is Merged
- **Validation:** `true`
- **Dependencies:** MRG-003
- **Status:** Ready
