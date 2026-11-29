---
id: TASK-096
title: Visible recalculation after strategy selection changes
type: task
checkpoint: CP3
priority: high
workflow: thinflow-v1
status: done
depends_on: TASK-025, TASK-026, TASK-079, TASK-091
active_run: none
---

## Outcome

Verify and complete the user's requested strategy-switch experience: an administrator can select either General or Por posición and see which configuration is active and how affected player values/rankings update. Current code enqueues a `QuoteClose` after activation; do not assume this proves all existing players are recalculated or that the new values are visible in ranking and player cards. Preserve immutable historical quotes and configuration history, avoid duplicate or mixed-configuration prices, and make pending recalculations visible. Add integration and browser coverage proving the resulting quote, ranking and player-card values after the queued close completes. Do not mark the switch experience complete based only on tests that compute each formula independently.

## Completion

Completed in PR #137, merged to `main` as `1800185b`. Strategy activation now queues a close tied to the selected configuration version; players and quote consumers resolve prices from the active version, and player cards disclose pending recalculation. Historical version quotes remain intact. Integration and Playwright coverage switches strategies, verifies recalculated prices and changed rankings, checks provenance/history and completed job status, and confirms browser/API parity. PR gates passed: E2E, Quality baseline (including Dialyzer and audited integration coverage), and SonarCloud/CP1. Local focused tests, the integration profile, and the Chromium E2E journey also passed.
