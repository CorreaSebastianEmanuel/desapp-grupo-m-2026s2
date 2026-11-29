---
id: TASK-047
title: Catalog quotes and ranking UI
type: task
checkpoint: CP3
priority: high
status: done
workflow: thinflow-v1
depends_on: TASK-011, TASK-012, TASK-027, TASK-033, TASK-046, TASK-048, TASK-056, TASK-061
active_run: none
---

## Outcome

Deliver an authenticated player search and filtered catalog, player detail, quote evolution, and ranking screens. Search runs only after the user submits a name or filter; results identify the player clearly and open that player's detail. The detail exposes available statistics freshness/update state and links into the available buy or conditional-order flow.

Follow [player search workflow](../docs/PLAYER_SEARCH_WORKFLOW.md) and [CP2 architecture](../docs/CP2_ARCHITECTURE.md).

## Delivery status

Completed by PR #132 plus the catalog first-query follow-up. The catalog now loads filter choices without querying results on initial navigation; search and unfiltered browsing require an explicit submission, and browser/integration regressions cover this distinction.

