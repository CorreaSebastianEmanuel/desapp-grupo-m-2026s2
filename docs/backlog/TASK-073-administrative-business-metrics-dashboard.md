---
id: TASK-073
title: Administrative business metrics dashboard
type: task
checkpoint: CP3
priority: medium
workflow: thinflow-v1
status: in_progress
depends_on: TASK-040, TASK-046
active_run: none
---

## Outcome

Deliver a read-only, authenticated frontend dashboard for the business metrics exposed by TASK-040, covering quotes, conditional orders, portfolio activity, ingestion and job outcomes with clear empty, stale and unavailable states. Refresh the snapshot periodically, preserve the last usable values when a refresh fails, and visibly clear the stale state after recovery. Label the snapshot as counts over retained local records and show its `as_of` timestamp; do not imply lifetime totals because Oban prunes job history. Align authorization and navigation with the existing administrator workspace. Do not add new metric calculations or mutate market data. Include a visible navigation entry for administrators and prove investors cannot access the dashboard.

## Delivery status

Implementation is present on the current checkout. The LiveView, administrator navigation, localized aggregate labels, anonymous return path and stale/unavailable/recovery behavior are covered by focused `admin_live_test.exs` cases; the module compiles and the integration inventory reconciles. Keep this task open until ThinFlow checks, independent evaluation and exact-head CI are recorded. The ThinFlow launcher/checker is absent from this checkout, so no publication-ready verdict is claimed.
