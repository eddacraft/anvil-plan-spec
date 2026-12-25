# Closed Module

| ID  | Owner | Priority | Status      |
| --- | ----- | -------- | ----------- |
| SUP | @test | high     | In Progress |

**Last reviewed:** 2026-12-25

## Purpose

Closed items, each with dependants in different states.

## Work Items

### SUP-001: Compacted and superseded

- **Status:** Superseded by ADR-12

### SUP-002: Compacted and removed

- **Status:** Removed: 2026-12-01

### SUP-003: Ready behind a superseded item

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`
- **Dependencies:** SUP-001
- **Status:** Ready

### SUP-004: Draft behind a removed item

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`
- **Dependencies:** SUP-002
- **Status:** Draft

### SUP-005: Closed in the header — Superseded by SUP-006

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`

### SUP-006: Already started

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`
- **Dependencies:** SUP-005
- **Status:** In Progress

### SUP-007: No Status field and two closed dependencies

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`
- **Dependencies:** SUP-001,
  SUP-005

### SUP-008: Remove the superseded banner

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`
- **Status:** Ready

### SUP-009: Behind an item that only mentions the words

- **Intent:** Cover work closed without delivery
- **Expected Outcome:** Its dependants are reported, not silently stranded
- **Validation:** `true`
- **Dependencies:** SUP-008
- **Status:** Ready
