# 3. Slice

Use `.tools/design/CONTEXT.md` to read relevant approved sections. Plan 5-10 playable slices covering input, behavior, feedback and minimal UI. Prove the core loop first with placeholders.

Write `.tools/design/slices/NN_<slug>.md`. Use quoted dependency IDs like `["01"]`.

```markdown
---
status: pending
depends_on: []
needs_assets: false
---
# Slice NN — <title>
## Goal & Scope
- Behavior and exclusions
## References
- ../02_mechanics.md#movement
## Check
- [ ] Observable behavior or test
```

Keep valid links only. Include applicable `../04_architecture.md#heading` rules if present. Allow whole-file links. Build `slices/_index.md` from headers with `ID | Slice | Status | Depends On | Needs Assets | File`. Link it from `CONTEXT.md`.

## Check
- Obtain user approval of scope and order.
- Verify all three fields, links and testable checks.
- Reject duplicate, missing or circular IDs.
