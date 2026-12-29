# Antigravity & Codex Game Development Environment (Godot Projects)

본 프로젝트(`Godot-Projects`)는 **Antigravity**와 **Codex** 겸용 Godot 게임 개발 스튜디오 환경으로 구성되어 있습니다.
기본 프롬프트 비대화를 막기 위해 `.agents/skills/`(`.gemini/skills/` 정션 연동)에는 `nmsg` 3종 코어 메타 스킬만 유지하고, 실제 게임 개발 스킬 114종은 `.tools/skills/<stage>/`에 격리·인덱싱되어 있습니다.

---

## 1. 탑재된 오픈소스 스킬 및 도구 체계

```mermaid
graph TD
    A[Antigravity / Codex / Gemini] --> B[.agents/skills & .gemini/skills<br/>nmsg 3종 코어]
    B --> S[.tools/skills/<stage>/INDEX.md<br/>격리 스킬 114종]
    B --> D[.tools/design/ & .tools/nmsg-state.md]
    A --> C[.tools/ccgs/agents]
    A --> R[.tools/ccgs/rules]
    A --> K[.tools/engine-reference/godot]

    S --> E[Awesome Gamedev Godot 16종 + 보완 14종]
    S --> F[Game Studios 워크플로 78종]
    S --> G[pixelfx 2D VFX 툴킷]
    S --> H[agent-sprite-forge 5종]
```

### 1) `nmsg` 메타 스킬 코어 (3종)
경로: `.agents/skills/{nmsg-skills, nmsg-step, nmsg-loop}/`
- `nmsg-skills`: `.tools/skills/` 스캔·보안 검증·분류·인덱싱
- `nmsg-step`: 상태 점검(`.tools/nmsg-state.md`) 및 1~8단계(`setup`~`ship`) 플레이북 실행
- `nmsg-loop`: 버티컬 슬라이스 단위 구현·에셋·미니 QA 반복

### 2) 격리된 게임 개발 스킬 (114종)
경로: `.tools/skills/` (루트 `INDEX.md` 및 `01-setup`~`08-ship`, `shared` 스테이지별 `INDEX.md`)
- **Awesome Gamedev Agent Skills (30종, v3.1.0):** Godot 전용 16종 + 엔진 중립 보완 14종(`roguelike`, `rpg`, `save-systems`, `game-ui-ux`, `game-feel`, `input-systems`, `procedural-gen`, `dialogue-systems`, `camera-systems`, `audio-design`, `shader-programming`, `performance-optimization`, `steam-publish`, `itch-publish`)
- **Game Studios 프레임워크 (78종, v1.3.0):** 기획·아키텍처·스프린트·QA·릴리스 워크플로 (`.tools/ccgs/agents/` 49종·`.tools/ccgs/rules/` 14종 연동)
- **pixelfx (1종, v0.3.1, 승인 완료):** `.tools/skills/05-asset/pixelfx/` — 코드 기반 픽셀 VFX 엔진 및 스프라이트 시트 익스포터
- **agent-sprite-forge (5종, v0.7.0):** `.tools/skills/05-asset/{codeart2d, generate2dmap, generate2dmedia, generate2dsprite, video2dsprite}/`

---

## 2. 사용 및 개발 가이드

- Godot 4.x 기반 프로젝트 작업 시 정적 타입이 적용된 GDScript를 우선하며, 시그널 기반의 느슨한 결합(Decoupling)을 유지합니다.
- 새로운 VFX 생성 필요 시 pixelfx 라이브러리를 검색(`node .tools/skills/05-asset/pixelfx/tools/list.mjs <keyword>`)하여 기존 효과를 커스텀하거나 새 코드를 작성합니다.
- 캐릭터 스프라이트 및 애니메이션 필요 시 `.tools/skills/05-asset/generate2dsprite` 및 `video2dsprite` 스킬의 지침을 따릅니다.
