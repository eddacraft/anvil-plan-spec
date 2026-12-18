# CI Parity Module

| ID  | Owner  | Priority | Status   |
| --- | ------ | -------- | -------- |
| CIP | @aneki | medium   | Complete |

## Purpose

Behavioural pwsh + cross-CLI parity checks in CI.

## Work Items

### CIP-001: Extend the behavioural PowerShell harness

- **Intent:** Behavioural coverage
- **Expected Outcome:** Fixtures execute under pwsh
- **Validation:** `true`
- **Status:** Complete

### CIP-002: Cross-CLI byte-diff parity harness

- **Intent:** Compare ordered findings
- **Expected Outcome:** CI diffs all three CLIs
- **Validation:** `true`
- **Status:** Complete
