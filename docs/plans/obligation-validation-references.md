# Research proposal for durable obligation and validation references

A delivery item can close while the behaviour it established remains a
requirement. How could a team using only APS, Markdown and its existing tests
find that requirement, see which revision a result covered, and notice when a
later edit makes the reference stale?

This is a design question for the upstream SPEC and VAL maintainers. The
current module template requires Intent, Expected Outcome and Validation.
A team can try ordinary links in an adjacent versioned document today,
keeping its executable Validation command in place.
No new field name, status transition, diagnostic or execution authority is
proposed for immediate adoption.

## Smallest portable experiment

Use a synthetic catalogue of book loans. Give the rule “returning an already
returned loan leaves the balance unchanged” a durable local identity and a
revision. Give a separate rule for late fees its own identity. Describe a
delivery item that establishes the former and a later refactor that preserves
it. To amend a rule, retain the old statement and link the replacement revision
and the owner's decision. For example, a refactor cites `LOAN-RETURN@1`
with the relationship “preserves”. If the owner changes the rule to revision 2,
a result that cites revision 1 stays visible with its original meaning.
Readers should find the current rule after the
delivery item moves into the completion archive.

For each claimed validation, record the obligation and revision, method, exact
subject revision, scope and bounds, assumptions, expected observation, residual
checks and an immutable result reference where available. For the return rule,
an example test can exercise two returns against a local ledger. Its result
says nothing about simultaneous requests or a remote payment provider. Name
those gaps. A reference with no result is proposed validation. Reference
resolution establishes traceability only.

## Questions and acceptance criteria for a later pilot

1. With no extension present, a legacy plan retains its validation command,
   lint outcome, exports and lifecycle behaviour. Start with a side document.
   Before proposing syntax, inventory identifier collisions, unknown-field
   handling, strict readers, relative paths, archival moves and versioning.
2. With only public, synthetic files, a second reader can follow the two
   obligation revisions without a hosted service or a specialist verifier.
   Given the same inputs, diagnostics distinguish a missing target, a missing
   evidence mapping and evidence bound to an earlier specification revision.
   A broken reference leaves behaviour unknown. Contradiction requires an
   appropriate observation of the property.
3. Supply shared fixtures for legacy, optional, revised, ambiguous and archived
   cases. Compare the Rust, Bash and PowerShell readers on each supported
   surface under upstream decision D-039. Use the existing W002, W003 and W020
   reference checks as controls and report any new findings distinctly.
   Document differences in lint and export, migration and fallback
   before choosing representation. Read untrusted plans without executing
   Validation. Use read-only audit mode where supported.
4. An independent reviewer can reproduce the mapping with ordinary tests and
   check the limits of each claim. Record time to maintain the links after
   a rule change. Keep core APS small if ordinary documents meet the need.

## Dependencies and handoff

A willing downstream consumer first trials the linked-document approach and
brings back synthetic fixtures plus evidence of a repeatable gap. SPEC owns
the vocabulary and compatibility decision. VAL and the maintainers of each
reader review the fixtures and diagnostic semantics. Upstream maintainer
approval and a separately scoped work item precede any parser, lint, export,
template or migration change. Downstream consumers adopt the released
semantics and shared fixtures. Local execution profiles and planning review
practices stay with the adopting project.

The pilot excludes proof engines, mandatory method selection, admission,
receipt storage, autonomous waivers and any change to testing or CI policy.

Reviewed against upstream main at
`7c3e9136167da38b04dfadc98cbe77fff6bdaa47`.

## Repository sources

The [decision register](../../plans/index.aps.md) records three-reader parity.
The [CLI guide](../usage.md) documents reference diagnostics and read-only audit.

- [Module template](../../templates/module.template.md) and
  [planning reference](../../aps-planning/reference.md)
- [Specification ownership](../../plans/modules/spec.aps.md) and
  [validation ownership](../../plans/modules/validation.aps.md)
- [Reader and execution boundaries](../architecture.md) and
  [upstream contribution process](../../CONTRIBUTING.md)
