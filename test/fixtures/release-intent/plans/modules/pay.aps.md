# Payments

| ID | Owner | Status |
| --- | --- | --- |
| PAY | @test | In Progress |

**Last reviewed:** 2026-12-25

## Purpose

One item for each kind of intent.

## Work Items

### PAY-001: Candidate ships

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-10 via PR #1
- **Release intent:** candidate

### PAY-002: No intent ships

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-10

### PAY-003: Hold waits for its condition

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-11
- **Release intent:** hold
- **Hold condition:** The partner signs the data agreement,
  and legal confirms it

### PAY-004: Hold with no condition

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Released
- **Release intent:** `Hold` for now

### PAY-005: Unknown intent counts as hold

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-11
- **releaseIntent:** deferred

### PAY-006: Other spelling, nothing to ship

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-11
- **releaseIntent:** never
- **holdCondition:** Ignored without a hold

### PAY-007: Draft hold is open work

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Draft
- **Release intent:** hold
- **Hold condition:** Nothing merged yet

### PAY-008: Complete while still held

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Complete: 2026-12-12
- **Release intent:** hold
- **Hold condition:** Pricing is announced

### PAY-009: Complete with nothing to ship

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Complete: 2026-12-12
- **Release intent:** never

### PAY-010: Complete before the last release

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Complete: 2026-11-01
- **Release intent:** hold
- **Hold condition:** Outside this release window

### PAY-011: Intent in a code block is an example

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-12

```markdown
- **Release intent:** hold
```

### PAY-012: Empty intent counts as hold

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Merged: 2026-12-12
- **Release intent:**

### PAY-013: Complete and undated while still held

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Complete
- **Release intent**: hold
- **Hold condition:**
  - Pricing is announced

### PAY-014: Complete and shipped

- **Intent:** Cover one way of writing a release intent
- **Expected Outcome:** The title says what the tools do
- **Validation:** `true`
- **Status:** Complete: 2026-12-12
