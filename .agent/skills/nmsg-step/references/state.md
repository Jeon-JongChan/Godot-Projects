# Check or bootstrap state

Inspect summaries in `.tools/nmsg-state.md`, `.tools/design/slices/_index.md` and `.tools/skills/INDEX.md`, engine markers and available MCP/CLI tools. Reconcile missing or stale counts from slice headers.

Preserve values and checkpoints. Infer gaps from disk. Ask only for essentials. Keep about 50 lines, one value per field. Set `skills_mode` from usable indexes, manual installs or built-ins.

```markdown
---
engine: godot | unity | unreal | web | roblox | custom
dimension: 2d | 3d | 2.5d
network: single | coop | multiplayer
platform: pc | mobile | web | console | platform-hosted
monetization: free | paid | iap-f2p
current_step: 1
skills_mode: indexed | manual | builtin
---
## Tools (MCP / CLI)
- <engine, assets, lint, tests>
## Stages
- [ ] 1. Setup
- [ ] 2. Plan
- [ ] 3. Slice
- [ ] 4. Build
- [ ] 5. Asset
- [ ] 6. Polish
- [ ] 7. QA
- [ ] 8. Ship
## Checkpoint
- Last done: <verified result>
- Next: <slice NN — task, or next command>
```

For explicit execution, return directly to the caller. For status, include `help.md` on first use. On return, give up to 10 lines on profile, tools, skills, stage, slice counts, blockers and next command. Suggest `nmsg-skills local` for unclassified folders.
