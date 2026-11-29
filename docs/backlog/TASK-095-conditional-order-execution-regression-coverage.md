---
id: TASK-095
title: Conditional order execution regression coverage
type: task
checkpoint: CP3
priority: high
workflow: thinflow-v1
status: todo
depends_on: TASK-059, TASK-060, TASK-061
active_run: none
---

## Outcome

Add end-to-end regression coverage for the conditional purchase flow that previously failed to execute reliably. Exercise creation, durable job admission after quote publication, worker execution and recovery, and visible final order state. Cover price above the maximum, expiry, cancellation races, insufficient credits, insufficient inventory, stale/changed quote, retries, duplicate jobs and concurrent evaluations. Assert exactly one purchase and one balance/inventory mutation on success, with explicit pending or terminal outcomes for every failure case. Keep this task focused on proving the existing order contract; record any behavior defect as a separate repair before changing financial rules.
