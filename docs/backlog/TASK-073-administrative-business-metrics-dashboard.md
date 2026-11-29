---
id: TASK-073
title: Administrative business metrics dashboard
type: task
checkpoint: CP3
priority: medium
workflow: thinflow-v1
status: done
depends_on: TASK-040, TASK-046
active_run: none
---

## Outcome

Deliver a read-only, authenticated frontend dashboard for the business metrics exposed by TASK-040, covering quotes, conditional orders, portfolio activity, ingestion and job outcomes with clear empty, stale and unavailable states. Refresh the snapshot periodically, preserve the last usable values when a refresh fails, and visibly clear the stale state after recovery. Label the snapshot as counts over retained local records and show its `as_of` timestamp; do not imply lifetime totals because Oban prunes job history. Align authorization and navigation with the existing administrator workspace. Do not add new metric calculations or mutate market data. Include a visible navigation entry for administrators and prove investors cannot access the dashboard.

## Delivery status

Completed by PR #131, merged as `be3137041f242c47fa9b567b676677c947e7802d`. Focused admin tests passed (4), business-metrics tests passed (5), the 264-case integration inventory reconciled, Credo and Sobelow passed, independent evaluation returned PASS, and the exact PR head passed ThinFlow required, Quality baseline, E2E and SonarCloud.
