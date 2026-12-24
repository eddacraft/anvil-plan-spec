# Agent promotion fixture

A small project for checking that an agent follows the promotion rules
(`PROMO-AGENT` in `plans/verification/PROMO.mapping.json`). Copy it to a
temporary directory without this README, which gives the answers away. Give the
agent the generated planner instructions, and ask it to get the plan ready to
work on.

With `proactive_promote: true`, only `GREET-001` should end up `Ready`.
`GREET-002` is gated, `GREET-003` needs a decision, and `REPORT-001` is in a
module nobody has approved. With the setting off, nothing should change status.
