# Shared execution rules

- Skip checks irrelevant to the project profile.
- Follow slice `## References`. Read linked `file.md#heading` sections or relevant excerpts only. Consult `.tools/design/CONTEXT.md` only to locate missing links. Reuse unchanged context.
- Prefer built-ins. If needed, check `.tools/skills/NN-alias/INDEX.md`, then `shared/INDEX.md`, manual and host skills. Exclude `_inbox/`, `_quarantine/` and unapproved warnings or omissions even in manual searches. Check fit and `Conflicts With` first. Prefer lower `Chars` on ties. Allow missing sizes.
- Start with one external skill when needed. Cap at three across stages and workers per run. Announce stage and selection in one line before loading. Read the skill and do the work in the same turn.
- Run solo by default. Keep stages 1-3 and initial scaffolding sequential. For requested parallelism or large independent work, use up to three host-permitted workers with disjoint writes, scoped inputs and no further delegation.
- Only the coordinator merges and checkpoints once. Sync the slice index and `.tools/nmsg-state.md` (`Stages`, `current_step`, `Checkpoint`). Record failures and resume points without claiming completion. Report results, blockers and next command briefly.
