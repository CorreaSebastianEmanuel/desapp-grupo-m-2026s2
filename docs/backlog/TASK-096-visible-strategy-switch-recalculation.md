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

Resolve and deliver the user's requested strategy-switch experience: an administrator can select either General or Por posición and see which configuration is active and how affected player values/rankings update. Preserve immutable historical quotes and configuration history, avoid duplicate or mixed-configuration prices, and make pending recalculations visible. Current behavior selects the new configuration for first quotes and later nightly closes; it does not immediately recalculate every existing player. Specify the transition and ordering rules, then add integration and browser coverage proving the resulting quote, ranking and player-card values. Do not mark the switch experience complete based only on tests that compute each formula independently.
