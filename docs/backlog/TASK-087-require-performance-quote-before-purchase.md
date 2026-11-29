---
id: TASK-087
title: Require a performance quote before player purchases
type: task
checkpoint: CP2
priority: high
workflow: thinflow-v1
status: done
depends_on: TASK-026, TASK-029, TASK-079
active_run: none
---

## Outcome

Treat initial issuance at one credit as a starting reference, not a tradable purchase price. Reject direct and conditional purchases until the player has a positive performance-derived quote, and show investors why the buy action is unavailable while only the issuance reference exists.

## Completion

The trading domain already rejected purchases against the initial issuance reference and left conditional orders pending until an eligible performance quote existed. This delivery also hides the conditional-order entry point until a performance quote is available, alongside the existing disabled buy button and explanation. Added regressions proving direct purchase rejection without a debit, a conditional order stays pending without creating a purchase and executes against the later performance quote, and the player card communicates the unavailable buy actions. The focused orders and LiveView suites pass (17 tests); the integration test inventory reconciles at 277 cases. Full PR checks are required before merge.
