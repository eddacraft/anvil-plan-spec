# Greet Module

| ID | Owner | Status |
| --- | --- | --- |
| GREET | @sam | Ready |

**Last reviewed:** 2026-12-24

## Purpose

Produce greeting text.

## Work Items

### GREET-001: Greet an empty name politely

- **Status:** Draft
- **Intent:** Avoid a dangling comma when no name is given
- **Expected Outcome:** `greet("")` returns `Hello`
- **Validation:** TBD
- **Files:** `src/greet.js`

### GREET-002: Publish the package

- **Status:** Draft
- **Intent:** Let other teams install the library
- **Expected Outcome:** The package is on the registry
- **Validation:** `npm view greeter version`
- **Approval Gate:** @sam approves the public name

### GREET-003: Greet in a second language

- **Status:** Draft
- **Intent:** Serve users who do not read English
- **Expected Outcome:** `greet(name, lang)` returns text in the chosen language
- **Validation:** `npm test`
- **Notes:** Decide which language comes first before starting.
