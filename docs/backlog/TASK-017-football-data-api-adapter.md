---
id: TASK-017
title: Football Data API adapter
type: task
checkpoint: CP2
priority: low
status: done
workflow: thinflow-v1
depends_on: TASK-016
active_run: none
---

## Outcome

Optional Football-Data.org current-catalog adapter already proposed in PR #28. Preserve its reviewed code and historical spec scope, but do not count it as complete player-performance ingestion. Review product value and free-tier feasibility before merge. TASK-055 owns the scraper; TASK-018/TASK-021 do not depend on this optional adapter. This item is not a new mandatory CP2 requirement.


See [PR reconciliation](../CP2_RECONCILIATION.md) and [CP2 architecture](../CP2_ARCHITECTURE.md). PR #28 retained its original implementation scope and is closed as a draft rather than silently claiming scraper coverage.

## Product decision

Reviewed on 2026-11-29. Football-Data.org's [Free plan](https://www.football-data.org/pricing) currently includes 12 competitions, delayed scores/schedules, fixtures and tables at 10 requests per minute; it does not list squads. Squads appear in paid coverage, with the entry "Free + Deep Data" package at €29/month and 30 requests per minute. The proposed adapter's own sizing example requires 523 requests to collect 20 teams, and the adapter does not provide the player performance statistics used by valuation. That makes it a poor fit for the free-tier goal and duplicates catalog responsibilities without advancing the requested scraping/valuation flow.

Decision: defer implementation until there is a funded product need for this provider's catalog data. The product-value/free-tier review is complete, so this backlog item is done as a deferral decision; the unmerged draft PR #28 remains closed and its code/history is preserved. Reopen the task only if the product need and provider budget change. This does not affect TASK-055's performance-data scraper or CP3 readiness.
