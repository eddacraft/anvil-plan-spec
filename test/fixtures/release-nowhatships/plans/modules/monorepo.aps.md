# Monorepo Module

| ID   | Owner  | Priority | Status |
| ---- | ------ | -------- | ------ |
| MONO | @aneki | medium   | In Progress |

**Last reviewed:** 2026-07-01

## Purpose

Nested index.aps.md plans, federated lint + orchestration.

## Work Items

### MONO-001: Decision table for tags vs nested plans

- **Intent:** Document the two tiers
- **Expected Outcome:** A decision table
- **Validation:** `true`
- **Status:** Complete

### MONO-002: Federated lint traversal

- **Intent:** Lint a federation
- **Expected Outcome:** Transitive traversal
- **Validation:** `true`
- **Status:** Complete

### MONO-003: Federated orchestration

- **Intent:** Orchestrate a federation
- **Expected Outcome:** next/start/complete traverse
- **Validation:** `true`
- **Status:** Complete

### MONO-004: Root roll-up view

- **Intent:** Roll up child completion
- **Expected Outcome:** `aps rollup`
- **Validation:** `true`
- **Status:** Complete

### MONO-005: Scaffold nested layouts

- **Intent:** Scaffold a nested tree
- **Expected Outcome:** `--scope nested`
- **Validation:** `true`
- **Status:** Complete

### MONO-006: Nested-plans guide and worked example

- **Intent:** Document the tier
- **Expected Outcome:** Guide plus storefront example
- **Validation:** `true`
- **Status:** Complete

### MONO-007: Rust CLI parity for nested-plan lint

- **Intent:** Keep the three CLIs in lockstep
- **Expected Outcome:** Rust matches bash for federated lint
- **Validation:** `true`
- **Confidence:** high
- **Dependencies:** MONO-002 (complete)
- **Status:** Merged
- **Notes:** Completes MONO-002's parity contract (index D-039).

### MONO-008: Child-scoped module statuses

- **Intent:** Scope module statuses by child
- **Expected Outcome:** Statuses keyed by child in bash and Rust
- **Validation:** `true`
- **Confidence:** medium
- **Dependencies:** MONO-003 (complete)
- **Status:** Merged: 2026-07-10
- **Notes:** `ORCH_MODULE_STATUSES` / `PlanGraph.module_statuses`.

## Decisions

- D-040: Nested plans are opt-in.
