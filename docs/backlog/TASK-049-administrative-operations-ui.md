---
id: TASK-049
title: Administrative operations UI
type: task
checkpoint: CP3
priority: medium
status: todo
workflow: thinflow-v1
depends_on: TASK-019, TASK-025, TASK-046
active_run: none
---

## Outcome

Provide an administrator workspace for starting authorized synchronization and recalculation, and inspecting durable job status. Strategy selection already exists at `/administration` and is covered by TASK-091; do not duplicate it. Keep this operations interface distinct from the read-only business-metrics dashboard in TASK-073.

## Current state

Still `todo`: the strategy selector does not satisfy this task's outstanding synchronization, recalculation, or durable job-inspection workflows. The development-only `/__local/ops` page is not the administrator product surface.

