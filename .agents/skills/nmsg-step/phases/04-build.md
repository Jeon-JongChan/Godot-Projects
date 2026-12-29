# 4. Build

## First architecture
Only if `.tools/design/04_architecture.md` is absent, write it in one page and link it from `CONTEXT.md`.

- Existing code structure: document current module boundaries only. Do not scaffold.
- No code structure: define entry point, modules, scenes, input, state and persistence. Use local saves for solo play. For co-op or multiplayer cover server authority, validation and sync. Verify a minimal boot before implementation.

## Implement
Confirm the target if unclear. Read relevant architecture rules. Stay within `## Goal & Scope` and module boundaries. Use placeholders for later assets. Add a focused test or reproducible playtest for complex gameplay, state or security logic.

## Check
- Pass build, compile and lint.
- Verify scaffold boot or implemented slice criteria as applicable.
