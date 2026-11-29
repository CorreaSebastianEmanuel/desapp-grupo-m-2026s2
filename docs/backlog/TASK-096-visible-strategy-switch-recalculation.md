---
id: TASK-096
title: Visible recalculation after strategy selection changes
type: task
checkpoint: CP3
priority: high
workflow: thinflow-v1
status: todo
depends_on: TASK-025, TASK-026, TASK-079, TASK-091
active_run: none
---

## Outcome

Verify and complete the user's requested strategy-switch experience: an administrator can select either General or Por posición and see which configuration is active and how affected player values/rankings update. Current code enqueues a `QuoteClose` after activation; do not assume this proves all existing players are recalculated or that the new values are visible in ranking and player cards. Preserve immutable historical quotes and configuration history, avoid duplicate or mixed-configuration prices, and make pending recalculations visible. Add integration and browser coverage proving the resulting quote, ranking and player-card values after the queued close completes. Do not mark the switch experience complete based only on tests that compute each formula independently.
