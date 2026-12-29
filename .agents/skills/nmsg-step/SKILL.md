---
name: nmsg-step
description: Check game project status, show help, or run one game development stage (1-8).
argument-hint: "[state | help | 1-8 | setup|plan|slice|build|asset|polish|qa|ship]"
license: MIT
---

# Route one request

- `help`: summarize only `references/help.md`. Write nothing.
- No args, `state` or `status`: follow `references/state.md`. Ask before running the suggested stage.
- Match a number, alias or clear intent. Clarify ambiguity.

`1 setup · 2 plan · 3 slice · 4 build · 5 asset · 6 polish · 7 qa · 8 ship`

Read `.tools/nmsg-state.md`. Use `references/state.md` only if missing or incomplete. Load `references/run.md` and just `phases/NN-alias.md`.

Verify `## Check`. Credit only verified scope. A skeleton or one slice cannot complete the whole stage. Suggest `nmsg-loop` after 3, summarize release results after 8, otherwise suggest `nmsg-step <next>`.
