class_name MonsterDb
extends RefCounted

## 수인(Beastmen) 종족 몬스터 카탈로그, 회랑별 3×3 적 진형 프리셋, 보스 순환 규칙을 관리한다.

const ID_SHADOW_HOUND := "shadow_hound"
const ID_IRONCLAW_BERSERKER := "ironclaw_berserker"
const ID_FENRIR_WARCHIEF := "fenrir_warchief"
const ID_GOLDFANG_WOLF_LORD := "goldfang_wolf_lord"
const ID_ANCIENT_WOLF_TOTEM := "ancient_wolf_totem"

## 기본 체력·공격력 기준치 (난이도/활성도/회랑 배율 적용 전)
const BASE_HP := 55.0
const BASE_ATK := 12.0

## 수인 5종 고유 전투 밸런스 상수
const HOUND_PACK_ATK_PER_ALLY := 0.15
const HOUND_BLEED_TURNS := 2
const HOUND_BLEED_ATK_RATIO := 0.30
const BERSERKER_ENRAGE_HP_RATIO := 0.50
const WARCHIEF_ROAR_ATK_BONUS := 0.25
const TOTEM_BOSS_DR := 0.30
const TOTEM_SPAWN_CELL := Vector2i(0, 1)
const GOLDFANG_PHASE2_HP_RATIO := 0.50
const GOLDFANG_SWEEP_ATK_MULT := 0.85

## 몬스터 ID별 기본 스탯 배율, 크기, 스케일 및 전용 스프라이트 경로 정의
const DEFINITIONS: Dictionary = {
	ID_SHADOW_HOUND: {
		"id": ID_SHADOW_HOUND,
		"name": "섀도우 하운드",
		"rank": "minion",
		"hp_mult": 0.55,
		"atk_mult": 0.65,
		"size_cells": Vector2i(1, 1),
		"visual_scale": 0.92,
		"can_attack": true,
		"sprite": "res://assets/sprites/characters/mob_shadow_hound.png",
		"role": "무리 협공(동료당 ATK +15%) · 출혈 물기(2턴)",
	},
	ID_IRONCLAW_BERSERKER: {
		"id": ID_IRONCLAW_BERSERKER,
		"name": "아이언클로 버서커",
		"rank": "normal",
		"hp_mult": 1.00,
		"atk_mult": 1.00,
		"size_cells": Vector2i(1, 1),
		"visual_scale": 1.00,
		"can_attack": true,
		"sprite": "res://assets/sprites/characters/mob_ironclaw_berserker.png",
		"role": "전열 돌파 · 광폭화(HP 50% 이하 시 2회 공격)",
	},
	ID_FENRIR_WARCHIEF: {
		"id": ID_FENRIR_WARCHIEF,
		"name": "펜리르 워치프",
		"rank": "miniboss",
		"hp_mult": 1.85,
		"atk_mult": 1.25,
		"size_cells": Vector2i(1, 1),
		"visual_scale": 1.30,
		"can_attack": true,
		"sprite": "res://assets/sprites/characters/mob_fenrir_warchief.png",
		"role": "전쟁 포효(전체 ATK +25%, 버서커 광폭화)",
	},
	ID_GOLDFANG_WOLF_LORD: {
		"id": ID_GOLDFANG_WOLF_LORD,
		"name": "베오울프 골드팽",
		"rank": "boss",
		"hp_mult": 3.20,
		"atk_mult": 1.40,
		"size_cells": Vector2i(2, 3),
		"visual_scale": 1.80,
		"can_attack": true,
		"sprite": "res://assets/sprites/characters/mob_goldfang_wolf_lord.png",
		"role": "1P 토템 소환 / 2P 아군 전열 전체 쓸기",
	},
	ID_ANCIENT_WOLF_TOTEM: {
		"id": ID_ANCIENT_WOLF_TOTEM,
		"name": "고대 늑대 토템",
		"rank": "summon",
		"hp_mult": 0.65,
		"atk_mult": 0.0,
		"size_cells": Vector2i(1, 1),
		"visual_scale": 1.00,
		"can_attack": false,
		"sprite": "res://assets/sprites/characters/mob_ancient_wolf_totem.png",
		"role": "생존 중 골드팽 피해 -30% 감소",
	},
}


## 현 세대 원정 클리어 횟수 기준으로 이번 3회랑이 종족 보스(베오울프 골드팽) 순번인지 판정한다.
## 클리어 0·1회 → 펜리르 워치프, 클리어 2회(3번째 원정) → 베오울프 골드팽 (이후 3회마다 반복).
static func is_tribe_boss_turn(expeditions_cleared_this_gen: int) -> bool:
	return maxi(0, expeditions_cleared_this_gen) % 3 == 2


## 현재 원정의 3회랑 마지막 전투에 등장할 보스 명칭을 반환한다.
static func stage_boss_name(expeditions_cleared_this_gen: int, is_deep_boss: bool = false) -> String:
	if is_deep_boss:
		return "심연의 군주"
	return "베오울프 골드팽" if is_tribe_boss_turn(expeditions_cleared_this_gen) else "펜리르 워치프"


## 지정 몬스터 ID의 메타 정의 딕셔너리를 반환한다 (미등록 ID는 버서커로 폴백).
static func get_def(monster_id: String) -> Dictionary:
	if DEFINITIONS.has(monster_id):
		return DEFINITIONS[monster_id]
	return DEFINITIONS[ID_IRONCLAW_BERSERKER]


## 몬스터 ID에 매핑된 전용 스프라이트 경로를 반환한다.
static func sprite_path_for(monster_id: String) -> String:
	if DEFINITIONS.has(monster_id):
		return str(DEFINITIONS[monster_id].get("sprite", ""))
	return ""


## 단일 몬스터 인스턴스 딕셔너리를 생성한다 (3×3 진형 좌표, 점유 칸, 스케일, 고유 상태 초기화 포함).
static func create_instance(
	monster_id: String,
	grid_cell: Vector2i,
	scale_mult: float,
	suffix: String = ""
) -> Dictionary:
	var def: Dictionary = get_def(monster_id)
	var hp: int = maxi(1, int(round(BASE_HP * float(def["hp_mult"]) * scale_mult)))
	var atk: int = 0
	if bool(def.get("can_attack", true)):
		atk = maxi(1, int(round(BASE_ATK * float(def["atk_mult"]) * scale_mult)))
	var display_name: String = str(def["name"]) if suffix.is_empty() else "%s%s" % [str(def["name"]), suffix]
	var size_cells: Vector2i = def["size_cells"]
	var occupied: Array[Vector2i] = []
	if monster_id == ID_GOLDFANG_WOLF_LORD:
		# 베오울프 골드팽은 중열(열 1)·후열(열 2) 전체 6칸을 점유한다.
		for col in [1, 2]:
			for row in [0, 1, 2]:
				occupied.append(Vector2i(col, row))
	else:
		occupied.append(grid_cell)

	return {
		"id": monster_id,
		"name": display_name,
		"rank": str(def["rank"]),
		"hp": hp,
		"max_hp": hp,
		"attack": atk,
		"grid_cell": grid_cell,
		"size_cells": size_cells,
		"occupied_cells": occupied,
		"visual_scale": float(def["visual_scale"]),
		"can_attack": bool(def.get("can_attack", true)),
		"sprite": str(def["sprite"]),
		"role": str(def.get("role", "")),
		"scale_mult": scale_mult,
		"enraged": false,
		"phase": 1,
	}


## 회랑 번호(1~3)와 보스 순번에 따라 수인 3×3 적 진형 편성을 생성한다.
## 괄호 표기 유닛은 50% 확률로 추가 스폰된다.
static func build_stage_encounter(
	stage: int,
	max_stage: int,
	expeditions_cleared_this_gen: int,
	scale_mult: float,
	rng: RandomNumberGenerator
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var roll_half := func() -> bool:
		return rng.randi_range(0, 1) == 1 if rng != null else true

	if stage >= max_stage:
		if is_tribe_boss_turn(expeditions_cleared_this_gen):
			# ④ 3회차 원정 마지막 전투 — 종족 보스 베오울프 골드팽 (2×3 거대 보스전)
			# 전열 중앙(0,1)은 1P 고대 늑대 토템 소환 칸으로 비워 둔다.
			out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(0, 0), scale_mult))
			out.append(create_instance(ID_SHADOW_HOUND, Vector2i(0, 2), scale_mult))
			out.append(create_instance(ID_GOLDFANG_WOLF_LORD, Vector2i(1, 1), scale_mult))
		else:
			# ③ 1·2회차 원정 마지막 전투 — 중간보스 펜리르 워치프 (5마리 풀 편성)
			out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(0, 0), scale_mult, "1"))
			out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(0, 2), scale_mult, "2"))
			out.append(create_instance(ID_FENRIR_WARCHIEF, Vector2i(1, 1), scale_mult))
			out.append(create_instance(ID_SHADOW_HOUND, Vector2i(2, 0), scale_mult, "1"))
			out.append(create_instance(ID_SHADOW_HOUND, Vector2i(2, 2), scale_mult, "2"))
		return out

	if stage == 1:
		# ① 1회랑 — 수인 정찰대 (3~4마리, 기본스폰 1형태)
		out.append(create_instance(ID_SHADOW_HOUND, Vector2i(0, 0), scale_mult, "1"))
		out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(1, 1), scale_mult, "1"))
		out.append(create_instance(ID_SHADOW_HOUND, Vector2i(0, 2), scale_mult, "2"))
		if roll_half.call():
			out.append(create_instance(ID_SHADOW_HOUND, Vector2i(2, 1), scale_mult, "3"))
		return out

	# ② 2회랑 — 강철발톱 습격대 (4~5마리, 기본스폰 2형태)
	out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(0, 0), scale_mult, "1"))
	out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(1, 1), scale_mult, "2"))
	out.append(create_instance(ID_IRONCLAW_BERSERKER, Vector2i(0, 2), scale_mult, "3"))
	out.append(create_instance(ID_SHADOW_HOUND, Vector2i(2, 0), scale_mult, "1"))
	if roll_half.call():
		out.append(create_instance(ID_SHADOW_HOUND, Vector2i(2, 2), scale_mult, "2"))
	return out
