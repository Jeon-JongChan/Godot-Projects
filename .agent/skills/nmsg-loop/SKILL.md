---
name: nmsg-loop
description: Build one unblocked game slice, add required assets, run mini-QA and checkpoint.
argument-hint: "[slice-id | parallel]"
license: MIT
---

# Run one cycle

Resolve playbooks under `../nmsg-step/` without invoking the runner. If unavailable, skip missing playbooks and run these steps solo with built-in tools.

## Select

Read `.tools/nmsg-state.md` (use `references/state.md` only for gaps) and `.tools/design/slices/_index.md`. If slices are absent or need rescoping, stop and suggest `nmsg-step slice`.
Verify candidates and dependencies against slice headers. Reconcile missing or stale indexes, stalls and completion from headers. If all are `done`, stop and suggest another milestone or `nmsg-step polish`.

Require every `depends_on` ID to be `done`. Honor an eligible requested ID, else pick the first eligible of: the slice in `Checkpoint` `Next`, `in_progress` in ID order, `pending` in ID order. Ignore `Next` if it names no slice or that slice is `done` or blocked. Report blocking IDs and stop on invalid references, cycles, a blocked request or no eligible work.

## Execute

Use `references/run.md` once. Default to one slice. For `parallel` use one disjoint batch. Keep status changes in memory. Skip start-of-cycle status writes. Exception: if a requested ID differs from the default pick, set `- Next: slice NN — <task>` in `.tools/nmsg-state.md` alongside the first work calls, not in a separate turn.

- Only if `.tools/design/04_architecture.md` is absent, read `phases/04-build.md` and follow its first-architecture step. On failure, checkpoint and stop.
- Read the selected `NN_*.md` and linked `## References` sections. If none links to `04_architecture.md`, read that file once, except for asset-only or tuning-only slices. Reuse it while unchanged in context. Implement only `## Goal & Scope` within module boundaries. Use placeholders and add a focused test or reproducible playtest for complex logic.
- Only for `needs_assets: true` read `phases/05-asset.md` and integrate required assets.
- Verify every `## Check` via build, lint, console and target tests or playthrough. Fix causes and retest.

## Checkpoint once

On exit, including interruption, batch all started slice files, `_index.md` and `.tools/nmsg-state.md` in one edit. Mark verified passes `done` with one line of evidence. Mark only unfinished or interrupted attempts `in_progress` with a resume point. Set `Next` to the same slice if unfinished, else to the next target. Report done/total, blockers and next target. Stop.
