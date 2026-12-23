class_name DungeonScene
extends Control

## 다키스트 던전 1 스타일의 2D 사이드뷰 턴제 전투 씬.
## 상단 횃불 광원(Torchlight) 미터 게이지 및 원정 퀘스트 배너,
## 2단 고딕 컨트롤 패널(영웅 초상화, 4대 스킬 슬롯, 6대 스탯 그리드, 대장간 장비 정보, 미니맵/전투로그 탭)을 제공하며
## 캐릭터별 턴 진행, 돌진 공격, 피격 넉백, 플로팅 텍스트 등의 역동적인 연출을 수행합니다.

const BattleUnitScene = preload("res://scenes/expedition/entities/battle_unit.gd")
const FloatingTextScene = preload("res://scenes/expedition/entities/floating_text.gd")

## [유한 상태 기계] 전투 진행 단계 정의
enum BattleState { ROUND_START, ALLY_TURN, ALLY_ACTING, MONSTER_TURN, FINISHED }
## 3×3 던전 탐험 방 상태 (미발견 / 발견됨 / 클리어)
enum RoomState { HIDDEN, REVEALED, CLEARED }

## 몬스터 스케일링 기준 최대 단계 (1·2: 일반 방, 3: 10번 숨겨진 보스방)
const MAX_STAGE: int = 3
## 3×3 기본 방 수, 중앙 시작 방 ID, 9/9 클리어 시 해금되는 보스방 ID
const GRID_ROOM_COUNT: int = 9
const START_ROOM_ID: int = 5
const BOSS_ROOM_ID: int = 10
## 방 이동 시 목적지까지 걸어가는 연출 시간(초)
const WALK_SEC: float = 1.4

## 방 종류 (몬스터/보물/이벤트/상점). 10번 방은 보스 고정.
const DEST_TYPES: Array[String] = ["monster", "treasure", "event", "shop"]
## 일반 방 추첨 가중치 (합계 100 — 전투 중심: 몬스터 65%, 이벤트 15%, 보물 12%, 상점 8%)
const DEST_WEIGHTS: Dictionary = {"monster": 65, "event": 15, "treasure": 12, "shop": 8}
const DEST_GLYPH := {"start": "⚑", "monster": "⚔", "treasure": "💰", "event": "❗", "shop": "🏪", "boss": "☠"}
const DEST_NAME := {"start": "시작 방", "monster": "몬스터", "treasure": "보물", "event": "이벤트", "shop": "상점", "boss": "숨겨진 보스방"}

# ── 노드 및 데이터 ──
var _root: MarginContainer
var _stage_panel: Control
var _stage_content: Control
var _party_units: Array = []
var _monster_units: Array = []

var _current_stage: int = 1
var _expedition_cycle: int = 1
var _rooms: Dictionary = {}
var _current_room: int = START_ROOM_ID
var _cleared_count: int = 1
var _boss_unlocked: bool = false
var _explore_banner: Label = null
var _monsters_data: Array[Dictionary] = []
var _base_gold: int = 0
var _round: int = 0
var _log: Array[String] = []
var _finished: bool = false
var _is_busy: bool = false

# 탐험 진행 상태: "map"(미니맵 방 선택) / "walk"(이동 중) / "node"(상호작용) / "battle"(전투)
var _phase: String = "map"
## 선택한 방의 목적지를 복도에 보여주는 월드 오브젝트(상자·포털·상인·몬스터 실루엣)
var _marker: DungeonEncounterMarker = null
## 이동 중 영웅들이 걷는 듯 위아래로 흔들리는 트윈 목록
var _walk_bobs: Array[Tween] = []
## 이동 중 미리 뽑아 둔 조우 몬스터를 전투가 그대로 쓰는지 여부(실루엣과 실제 적을 일치시킨다)
var _encounter_ready: bool = false
var _shop_panel: Control = null

# ── 횃불 광원(Torchlight) 시스템 (0 ~ 100) ──
var _torchlight: int = 85
var _dungeon_atmosphere: ColorRect = null
var _bg_canvas: DungeonCombatBackgroundCanvas = null

# ── [유한 상태 기계 / 책임 연쇄 / 오브젝트 풀] ──
var _top_bar := DungeonTopBar.new()
var _hero_panel := DungeonHeroPanel.new()
var _minimap := DungeonMinimap.new()
var _fsm: StateMachine = StateMachine.new()
var _dmg_pipeline: DamagePipeline = DamagePipeline.new()
var _ft_pool: ObjectPool = null
var _sfx_pool: ObjectPool = null

# ── 턴 진행 변수 ──
var _turn_queue: Array = []
var _current_actor = null
var _selected_target = null
var _pending_action: String = ""
var _auto_play: bool = false
var _info_popup: PanelContainer = null
var _info_unit = null

# ── 하단 고딕 UI 패널 참조 ──

# 6대 스탯 라벨들 (ACC, CRIT, DMG, DODGE, PROT, SPD)

# 4개 스킬 아이콘 슬롯 버튼

# 우측 패널 (미니맵 & 전투 로그 탭)


func _ready() -> void:
	UiKit.background(self, UiKit.BG)

	_root = MarginContainer.new()
	_root.set_anchors_preset(PRESET_FULL_RECT)
	add_child(_root)

	# 3×3 던전 탐험 원정 초기화 (1/2/3클 순환: 탐험+보스1 → 탐험+보스2 → 탐험+보스3)
	_current_stage = 1
	_expedition_cycle = (maxi(0, GameState.expeditions_cleared_this_gen) % 3) + 1
	_monsters_data = []
	_base_gold = 120 + GameState.dungeon_activity + GameState.rng().randi_range(0, 60)
	_init_exploration_grid()
	_log.append("어둠의 균열 제 %d원정에 진입했다. 하단 미니맵에서 탐험할 방을 선택하라." % _expedition_cycle)

	_build_scene_layout()
	_setup_fsm_and_pools()
	_spawn_units()
	_begin_room_select()


## 씬 이탈/종료 시 활성 이동 트윈·마커·정보 팝업을 정리해 Tween/노드 누수를 방지한다.
func _exit_tree() -> void:
	_stop_walk_bob()
	_clear_marker(0.0)
	_close_unit_info_popup()


## [유한 상태 기계 & 오브젝트 풀] 전투 상태 전이 표와 데미지 텍스트/효과음 풀을 초기화합니다.
func _setup_fsm_and_pools() -> void:
	_fsm.add(BattleState.ROUND_START, func(): _is_busy = false, Callable(), [BattleState.ROUND_START, BattleState.ALLY_TURN, BattleState.MONSTER_TURN, BattleState.FINISHED])
	_fsm.add(BattleState.ALLY_TURN, func(): _is_busy = false, Callable(), [BattleState.ROUND_START, BattleState.ALLY_ACTING, BattleState.MONSTER_TURN, BattleState.FINISHED])
	_fsm.add(BattleState.ALLY_ACTING, func(): _is_busy = true; _set_controls_enabled(false), Callable(), [BattleState.ROUND_START, BattleState.ALLY_TURN, BattleState.MONSTER_TURN, BattleState.FINISHED])
	_fsm.add(BattleState.MONSTER_TURN, func(): _is_busy = true; _set_controls_enabled(false), Callable(), [BattleState.ROUND_START, BattleState.ALLY_TURN, BattleState.MONSTER_TURN, BattleState.FINISHED])
	_fsm.add(BattleState.FINISHED, func(): _finished = true; _is_busy = false; _set_controls_enabled(false), Callable(), [BattleState.FINISHED])

	_ft_pool = ObjectPool.new(func(): return FloatingTextScene.new(), _stage_content, 6)
	_sfx_pool = ObjectPool.new(func():
		var p := AudioStreamPlayer.new()
		p.finished.connect(func(): _sfx_pool.release(p))
		return p, self, 4)


## 전체 화면 레이아웃 (상단 다키스트 횃불 및 퀘스트 배너, 중앙 배틀 스테이지, 하단 고딕 2단 패널)을 구성합니다.
func _build_scene_layout() -> void:
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	_root.add_child(vbox)

	# 1. 상단 다키스트 던전 시그니처 횃불 광원 게이지 및 퀘스트 배너 바 (높이 54px)
	var top_bar := _top_bar.build()
	vbox.add_child(top_bar)

	# 2. 중앙 2D 배틀 스테이지 (높이 410px, 가로·세로 반응형 확장)
	_stage_panel = Control.new()
	_stage_panel.custom_minimum_size = Vector2(0, 410)
	_stage_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	_stage_panel.size_flags_vertical = SIZE_EXPAND_FILL
	_stage_panel.clip_contents = true
	_stage_panel.resized.connect(_on_stage_resized)
	vbox.add_child(_stage_panel)

	# 화면 흔들림 시 전체 레이아웃에 영향을 주지 않도록 내부 컨테이너 분리
	_stage_content = Control.new()
	_stage_content.set_anchors_preset(PRESET_FULL_RECT)
	_stage_panel.add_child(_stage_content)

	_build_stage_background(_stage_content)
	_dungeon_atmosphere = UiKit.attach_gothic_atmosphere(_stage_panel, 0.44, 0.18, 0.0)
	_top_bar.set_atmosphere(_dungeon_atmosphere)
	_top_bar.update_torchlight(_torchlight)

	# 3. 하단 2단 고딕 다키스트 던전 컨트롤 패널 (높이 256px, 1280px 뷰포트 수납 보장)
	var bottom_panel := PanelContainer.new()
	bottom_panel.custom_minimum_size = Vector2(0, 256)
	bottom_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	bottom_panel.add_theme_stylebox_override("panel", UiKit.style_texture(UiKit.UI_PANEL_GOTHIC, 16, 10, 8))
	vbox.add_child(bottom_panel)

	var b_margin := MarginContainer.new()
	b_margin.add_theme_constant_override("margin_left", 10)
	b_margin.add_theme_constant_override("margin_right", 10)
	b_margin.add_theme_constant_override("margin_top", 8)
	b_margin.add_theme_constant_override("margin_bottom", 8)
	bottom_panel.add_child(b_margin)

	var bottom_hbox := HBoxContainer.new()
	bottom_hbox.add_theme_constant_override("separation", 10)
	b_margin.add_child(bottom_hbox)

	# 하단 좌측: 영웅 정보 박스 (초상화, 스킬 4슬롯, 6대 스탯 그리드, 장비 정보)
	_hero_panel.attack_pressed.connect(_on_attack_pressed)
	_hero_panel.skill_pressed.connect(_on_skill_pressed)
	_hero_panel.defend_pressed.connect(_on_defend_pressed)
	_hero_panel.focus_pressed.connect(_on_focus_pressed)
	bottom_hbox.add_child(_hero_panel.build())

	# 하단 우측: 3×3 던전 미니맵 패널 + 스테이지 위 대형 고딕 탐사 지도 오버레이
	_minimap.auto_turn_pressed.connect(_on_auto_turn_pressed)
	_minimap.retreat_pressed.connect(func(): _end("retreat"))
	_minimap.room_selected.connect(_on_room_selected)
	var right_box := _minimap.build(MAX_STAGE, _log)
	bottom_hbox.add_child(right_box)
	_minimap.build_map_overlay(_stage_panel)


## 3×3 (전열 3 · 중열 3 · 후열 3 = 9칸) 전투 필드 진형 좌표 상수 (1280×410 기준; 실제 배치는 스테이지 중앙 오프셋 반영)
const ALLY_GRID_COL_X: Array[float] = [440.0, 300.0, 160.0] # [FRONT=0, MID=1, BACK=2]
const ENEMY_GRID_COL_X: Array[float] = [740.0, 880.0, 1020.0] # [적 전열=0, 적 중열=1, 적 후열=2]
const GRID_SLOT_Y: Array[float] = [132.0, 178.0, 224.0] # 석조 바닥 상 / 중 / 하 3단


## 현재 스테이지 실제 크기(_stage_panel.size)와 1280×410 기준 크기 차이에 따른 중앙 정렬 오프셋을 반환합니다.
func _stage_center_offset() -> Vector2:
	if _stage_panel == null or _stage_panel.size.x <= 0.0:
		return Vector2.ZERO
	return Vector2((_stage_panel.size.x - 1280.0) * 0.5, (_stage_panel.size.y - 410.0) * 0.5)


## 창 크기·해상도·전체화면 전환 시 전장 유닛과 정보 팝업 좌표를 새 스테이지 중앙에 맞춰 재정렬합니다.
func _on_stage_resized() -> void:
	var offset: Vector2 = _stage_center_offset()
	for u in _party_units:
		if is_instance_valid(u) and u.has_meta("grid_origin"):
			var origin: Vector2 = u.get_meta("grid_origin")
			u.base_position = origin + offset
			if _phase != "walk":
				u.position = u.base_position
	for m in _monster_units:
		if is_instance_valid(m) and m.has_meta("grid_origin"):
			var origin: Vector2 = m.get_meta("grid_origin")
			m.base_position = origin + offset
			m.position = m.base_position
	if _info_popup != null and is_instance_valid(_info_popup) and _info_unit != null:
		_info_popup.position = Vector2(maxf(20.0, _stage_panel.size.x - 330.0), 14.0) if _info_unit.is_ally else Vector2(20.0, 14.0)


## 다키스트 던전 특유의 어둡고 음산한 석조 회랑 및 원근 바닥을 그립니다.
func _build_stage_background(parent: Control) -> void:
	_bg_canvas = DungeonCombatBackgroundCanvas.new()
	_bg_canvas.set_anchors_preset(PRESET_FULL_RECT)
	_bg_canvas.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(_bg_canvas)


## 아군 용병들과 적 몬스터 유닛들을 3×3 (전열3·중열3·후열3 = 9칸) 진형 좌표에 배치합니다.
func _spawn_units() -> void:
	_party_units.clear()
	_monster_units.clear()

	# 1. 아군 용병 배치 (각 용병의 row: 전열/중열/후열 × 바닥 상/중/하 3슬롯)
	var row_counts := [0, 0, 0]
	for m in GameState.party:
		var r_idx: int = clampi(m.row, Mercenary.Row.FRONT, Mercenary.Row.BACK)
		var slot_idx: int = mini(row_counts[r_idx], 2)
		row_counts[r_idx] += 1

		var unit = BattleUnitScene.new()
		_stage_content.add_child(unit)

		# 뒤쪽(상단)에서 앞쪽(하단)으로 미세 원근 오프셋을 주어 겹침 없이 바닥에 배치 (해상도 변경 시 중앙 정렬 유지)
		var slot_x: float = ALLY_GRID_COL_X[r_idx] + float(slot_idx - 1) * 14.0
		var slot_y: float = GRID_SLOT_Y[slot_idx]
		var origin := Vector2(slot_x, slot_y)
		unit.set_meta("grid_origin", origin)
		unit.position = origin + _stage_center_offset()
		unit.base_position = unit.position
		unit.scale = Vector2(0.84, 0.84)
		unit.z_index = slot_idx
		unit.floating_text_pool = _ft_pool
		unit.sfx_pool = _sfx_pool
		unit.setup_as_mercenary(m)
		unit.clicked.connect(_on_unit_clicked)
		unit.info_requested.connect(_on_unit_info_requested)
		_party_units.append(unit)

	# 2. 적 몬스터 배치 (현재 회랑)
	_spawn_stage_monsters()


## 현재 회랑 데이터(_monsters_data)를 바탕으로 적 몬스터 유닛을 우측 3×3 (9칸) 진형에 소환합니다.
func _spawn_stage_monsters() -> void:
	_clear_monster_units()

	var monster_count := _monsters_data.size()
	var fallback_slots: Array[Vector2i] = []
	match monster_count:
		1:
			fallback_slots = [Vector2i(0, 1)]
		2:
			fallback_slots = [Vector2i(0, 1), Vector2i(1, 1)]
		3:
			fallback_slots = [Vector2i(0, 0), Vector2i(0, 2), Vector2i(1, 1)]
		_:
			for idx in range(monster_count):
				fallback_slots.append(Vector2i(int(idx / 3) % 3, idx % 3))

	for i in monster_count:
		var mon: Dictionary = _monsters_data[i]
		_spawn_single_monster_unit(mon, fallback_slots[i])

	_select_default_target()
	var room_title: String = "숨겨진 보스방" if _current_room == BOSS_ROOM_ID else "%d번 방" % _current_room
	_top_bar.set_quest_text("제 %d원정 · %s (%d/9) · 처치: 0 / %d" % [_expedition_cycle, room_title, _cleared_count, _monster_units.size()])


## 단일 몬스터 데이터를 3×3 적 진형 좌표(또는 2×3 거대 보스 중심 좌표)에 소환하여 등록합니다.
func _spawn_single_monster_unit(mon: Dictionary, fallback_cell: Vector2i = Vector2i(0, 1)):
	var unit = BattleUnitScene.new()
	_stage_content.add_child(unit)

	var cell: Vector2i = mon.get("grid_cell", fallback_cell)
	var size_cells: Vector2i = mon.get("size_cells", Vector2i(1, 1))
	var slot_x: float
	var slot_y: float
	if size_cells.x >= 2 and size_cells.y >= 3:
		# 2×3 거대 보스(베오울프 골드팽): 중열(1)·후열(2) 6칸 중앙에 배치
		slot_x = (ENEMY_GRID_COL_X[1] + ENEMY_GRID_COL_X[2]) * 0.5
		slot_y = GRID_SLOT_Y[1]
		unit.z_index = 1
	else:
		slot_x = ENEMY_GRID_COL_X[clampi(cell.x, 0, 2)] - float(cell.y - 1) * 14.0
		slot_y = GRID_SLOT_Y[clampi(cell.y, 0, 2)]
		unit.z_index = clampi(cell.y, 0, 2)

	var origin := Vector2(slot_x, slot_y)
	unit.set_meta("grid_origin", origin)
	unit.position = origin + _stage_center_offset()
	unit.base_position = unit.position
	unit.scale = Vector2(0.84, 0.84)
	unit.floating_text_pool = _ft_pool
	unit.sfx_pool = _sfx_pool
	unit.setup_as_monster(mon)
	unit.clicked.connect(_on_unit_clicked)
	unit.info_requested.connect(_on_unit_info_requested)
	_monster_units.append(unit)
	return unit


## 현재 전장에 생존 중인 고대 늑대 토템이 있는지 반환합니다.
func _has_alive_totem() -> bool:
	for m in _monster_units:
		if is_instance_valid(m) and not m.is_dead and m.monster_id == MonsterDb.ID_ANCIENT_WOLF_TOTEM:
			return true
	return false


## 살아있는 첫 번째 적 몬스터를 기본 타겟으로 설정합니다.
func _select_default_target() -> void:
	for mon in _monster_units:
		if not mon.is_dead:
			_set_target(mon)
			break


## 타겟 유닛을 지정하고 마커를 표시합니다.
func _set_target(target) -> void:
	for m in _monster_units:
		m.set_target_selected(false)
	_selected_target = target
	if target != null:
		target.set_target_selected(true)


## 유닛 클릭 이벤트 핸들러 (3단계 대상 선택 실행 / 캐릭터 정보창 팝업)
func _on_unit_clicked(unit) -> void:
	if _finished or unit == null or unit.is_dead:
		return
	if _phase == "battle" and not _is_busy and not _pending_action.is_empty() and not unit.is_ally:
		var act := _pending_action
		_clear_pending_action()
		_set_target(unit)
		_execute_ally_attack(1.4 if act == "skill" else 1.0, act == "skill")
		return
	if unit.is_ally:
		if _phase != "battle":
			_hero_panel.update_hero(unit)
		_show_unit_info_popup(unit)
		return
	if not _is_busy:
		_set_target(unit)
	_show_unit_info_popup(unit)


## 우클릭 시 대상 선택 여부와 무관하게 캐릭터 정보창 팝업을 엽니다.
func _on_unit_info_requested(unit) -> void:
	if _finished or unit == null or unit.is_dead:
		return
	_show_unit_info_popup(unit)


## 캐릭터 상세 스탯 및 버프/디버프 잔여 라운드를 보여주는 정보창 팝업을 표시합니다.
func _show_unit_info_popup(unit) -> void:
	_close_unit_info_popup()
	if unit == null or not is_instance_valid(unit):
		return
	_info_unit = unit

	_info_popup = UiKit.panel(Color(0.06, 0.05, 0.05, 0.95), UiKit.GOLD, 10)
	_info_popup.custom_minimum_size = Vector2(300, 0)
	# 클릭한 유닛을 가리지 않도록 아군은 우측 상단, 적은 좌측 상단에 배치 (스테이지 너비에 반응)
	var stage_w: float = _stage_panel.size.x if _stage_panel.size.x > 0.0 else 1280.0
	_info_popup.position = Vector2(maxf(20.0, stage_w - 330.0), 14.0) if unit.is_ally else Vector2(20.0, 14.0)
	_info_popup.z_index = 40
	_stage_panel.add_child(_info_popup)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_info_popup.add_child(vbox)

	# 상단 제목 행 (이름 + 진영 태그 + 닫기 버튼)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)

	var side_tag := "[아군]" if unit.is_ally else "[적군]"
	var title := UiKit.label("%s %s" % [side_tag, unit.unit_name], 14, UiKit.GOLD if unit.is_ally else Color("ff7a7a"))
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(title)

	var close_btn := UiKit.button("✕", UiKit.TEXT)
	close_btn.custom_minimum_size = Vector2(26, 24)
	close_btn.pressed.connect(_close_unit_info_popup)
	header.add_child(close_btn)

	# 직업/등급 및 현재 라운드 행동 상태 (컬러/흑백)
	var turn_state := "현재 턴" if unit.is_active_turn else ("행동 완료 (흑백)" if unit.has_acted_round else "행동 대기 (컬러)")
	var sub_lbl := UiKit.label("%s · %s" % [unit.category_job, turn_state], 11, Color("b8aa96"))
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(sub_lbl)

	# HP & 스트레스
	var hp_text := "HP: %d / %d" % [unit.current_hp, unit.max_hp]
	if unit.is_ally:
		hp_text += "   |   스트레스: %d / %d" % [unit.current_stress, unit.max_stress]
	vbox.add_child(UiKit.label(hp_text, 12, UiKit.WHITE))

	# 6대 스탯 요약 (ATK / DEF / SPD / CRIT / ACC / DODGE)
	var atk_str: String
	var def_str: String
	var spd_str: String
	var crit_str: String
	var acc_str: String
	var dodge_str: String
	if unit.is_ally and unit.merc_data != null:
		var m: Mercenary = unit.merc_data
		var atk_mult: float = maxf(0.1, 1.0 + unit.get_stat_buff("ATK") / 100.0)
		var dmin: int = maxi(1, int(round(float(m.get_dmg_min()) * atk_mult)))
		var dmax: int = maxi(dmin, int(round(float(m.get_dmg_max()) * atk_mult)))
		atk_str = "%d-%d" % [dmin, dmax]
		def_str = "%d%%" % clampi(m.get_prot() + int(round(unit.get_stat_buff("PROT"))), 0, 80)
		spd_str = "%d" % unit.get_effective_spd()
		crit_str = "%.1f%%" % (m.get_crit() + unit.get_stat_buff("CRIT"))
		acc_str = "%d" % m.get_acc()
		dodge_str = "%d" % m.get_dodge()
	else:
		atk_str = "%d" % _effective_monster_attack(unit)
		def_str = "%d%%" % int(round(unit.get_stat_buff("PROT")))
		spd_str = "%d" % unit.get_effective_spd()
		crit_str = "%.1f%%" % (10.0 + unit.get_stat_buff("CRIT"))
		acc_str = "90"
		dodge_str = "5"

	var stat_grid := GridContainer.new()
	stat_grid.columns = 2
	stat_grid.add_theme_constant_override("h_separation", 14)
	stat_grid.add_theme_constant_override("v_separation", 3)
	vbox.add_child(stat_grid)
	for pair in [
		["ATK", atk_str], ["DEF(PROT)", def_str],
		["SPD", spd_str], ["CRIT", crit_str],
		["ACC", acc_str], ["DODGE", dodge_str],
	]:
		stat_grid.add_child(UiKit.label("%s: %s" % [pair[0], pair[1]], 11, Color("e6decb")))

	# 버프/디버프 잔여 라운드 목록 (영지 도핑·노숙 디버프 포함)
	if unit.is_ally and unit.merc_data != null:
		var m_ref: Mercenary = unit.merc_data
		if not m_ref.doping_buff.is_empty():
			vbox.add_child(UiKit.label("• %s (이번 원정 한정)" % m_ref.doping_label(), 11, UiKit.BLUE.lightened(0.2)))
		if not m_ref.debuffs.is_empty():
			vbox.add_child(UiKit.label("• 노숙 디버프: %s" % ", ".join(m_ref.debuff_names()), 11, UiKit.RED.lightened(0.2)))
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color("3b3124")
	vbox.add_child(sep)

	vbox.add_child(UiKit.label("적용 중인 버프 / 디버프", 11, UiKit.GOLD))
	if unit.active_buffs.is_empty():
		vbox.add_child(UiKit.label("• 없음", 11, Color("8a7f70")))
	else:
		for b in unit.active_buffs:
			var b_name: String = str(b.get("name", "효과"))
			var b_stat: String = str(b.get("stat", ""))
			var b_val: float = float(b.get("value", 0.0))
			var b_turns: int = int(b.get("turns", 0))
			var is_debuff: bool = (b_val < 0.0 or b_stat == "BLEED")
			var val_txt: String
			if b_stat == "BLEED":
				val_txt = "매 라운드 -%d HP" % absi(int(round(b_val)))
			elif b_stat == "ATK" or b_stat == "PROT" or b_stat == "CRIT":
				val_txt = "%s%s%.0f%%" % [b_stat, "+" if b_val >= 0.0 else "", b_val]
			else:
				val_txt = "%s%s%.0f" % [b_stat, "+" if b_val >= 0.0 else "", b_val]
			var line_col := Color("ff7878") if is_debuff else Color("7de0a8")
			vbox.add_child(UiKit.label("• %s (%s) — %d라운드" % [b_name, val_txt, b_turns], 11, line_col))


## 열려 있는 캐릭터 정보창 팝업을 닫습니다.
func _close_unit_info_popup() -> void:
	if _info_popup != null and is_instance_valid(_info_popup):
		_info_popup.queue_free()
	_info_popup = null
	_info_unit = null


## 새로운 전투 라운드를 시작합니다. 횃불 광원 감소, 출혈 정산, 속도+난수 혼합 턴 큐 생성을 수행합니다.
func _start_next_round() -> void:
	if _finished or not _fsm.go(BattleState.ROUND_START):
		return
	_round += 1
	_reset_round_flags()
	var room_label: String = "숨겨진 보스방" if _current_room == BOSS_ROOM_ID else "%d번 방" % _current_room
	_top_bar.set_round_text("제 %d원정 · %s · %d 라운드" % [_expedition_cycle, room_label, _round])
	_minimap.set_retreat_disabled(_round < 1)

	# 라운드 경과에 따른 횃불 광원 감소 (긴장감 부여)
	_torchlight = maxi(5, _torchlight - 4)
	_top_bar.update_torchlight(_torchlight)

	_add_log("[제 %d 라운드] 교전이 격화됩니다. (광원 %d%%)" % [_round, _torchlight])

	# 2라운드부터 아군 출혈 지속 피해 정산 (지속 라운드 감소는 라운드 종료 시 일괄 수행)
	if _round > 1:
		for ally in _party_units:
			if is_instance_valid(ally) and not ally.is_dead and ally.bleed_turns > 0:
				var bdmg: int = ally.tick_bleed()
				if bdmg > 0:
					_add_log("🩸 %s 출혈 피해 -%d (남은 %d라운드)" % [ally.unit_name, bdmg, ally.bleed_turns])
					if ally.current_hp <= 0:
						_add_log("☠ %s 출혈로 쓰러짐!" % ally.unit_name)
		if _check_battle_end():
			return

	_build_round_turn_queue()
	_run_round_sequence()


## 매 라운드 시작 시 생존한 아군·적군 전원의 최종 행동력(속도 + Random(0,10) + 버프 - 디버프)을 계산해 정렬합니다.
func _build_round_turn_queue() -> void:
	_turn_queue.clear()
	var rng := GameState.rng()
	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead:
			var eff_spd: int = u.get_effective_spd()
			var init_val: int = eff_spd + rng.randi_range(0, 10)
			u.set_meta("eff_spd", eff_spd)
			u.set_meta("initiative", init_val)
			_turn_queue.append(u)
	for m in _monster_units:
		if is_instance_valid(m) and not m.is_dead and m.can_attack:
			var eff_spd: int = m.get_effective_spd()
			var init_val: int = eff_spd + rng.randi_range(0, 10)
			m.set_meta("eff_spd", eff_spd)
			m.set_meta("initiative", init_val)
			_turn_queue.append(m)
	_turn_queue.sort_custom(_compare_turn_order)


## 속도+난수 행동력 내림차순 비교자.
## 난수 범위가 0~10이므로 실효 속도 격차가 10 이상이면 init_a >= init_b 가 항상 성립하며,
## 동점 시 속도 우선 판정으로 스탯 격차 10 이상 시 100% 선공을 보장합니다.
func _compare_turn_order(a, b) -> bool:
	var init_a: int = int(a.get_meta("initiative", 0))
	var init_b: int = int(b.get_meta("initiative", 0))
	if init_a != init_b:
		return init_a > init_b
	var spd_a: int = int(a.get_meta("eff_spd", 0))
	var spd_b: int = int(b.get_meta("eff_spd", 0))
	if spd_a != spd_b:
		return spd_a > spd_b
	return a.is_ally and not b.is_ally


## 현재 라운드 큐에서 아직 행동하지 않은 다음 생존 유닛을 반환합니다.
func _get_next_turn_actor():
	for u in _turn_queue:
		if is_instance_valid(u) and not u.is_dead and not u.get_meta("acted", false):
			return u
	return null


## 라운드 종료 시 생존한 모든 아군·적군의 버프/디버프 지속 라운드를 1 감소시킵니다.
func _end_round_tick_buffs() -> void:
	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead and not u.active_buffs.is_empty():
			var expired: Array[String] = u.tick_round_buffs()
			for b_name in expired:
				_add_log("⏳ %s 의 [%s] 효과가 종료되었다." % [u.unit_name, b_name])
	for m in _monster_units:
		if is_instance_valid(m) and not m.is_dead and not m.active_buffs.is_empty():
			m.tick_round_buffs()
	if _info_popup != null and is_instance_valid(_info_popup) and is_instance_valid(_info_unit) and not _info_unit.is_dead:
		_show_unit_info_popup(_info_unit)


## 라운드 내 아군·적군 혼합 속도순 턴을 1명씩 순차 진행합니다.
func _run_round_sequence() -> void:
	if _check_battle_end():
		return

	var actor = _get_next_turn_actor()
	if actor == null:
		# 라운드 내 모든 생존 유닛 행동 완료 → 버프 지속시간 1 감소 후 다음 라운드 시작
		_current_actor = null
		_clear_pending_action()
		_end_round_tick_buffs()
		if not _check_battle_end():
			_auto_play = false
			_reset_round_flags()
			_start_next_round()
		return

	if actor.is_ally:
		# 1단계: 속도순 아군 캐릭터 활성화
		_fsm.go(BattleState.ALLY_TURN)
		_current_actor = actor
		_clear_pending_action()
		actor.set_active_turn(true)
		_hero_panel.update_hero(actor)
		UiKit.play_ui_sfx(self, "turn")

		if _auto_play:
			_set_controls_enabled(false)
			await get_tree().create_timer(0.2).timeout
			if not is_instance_valid(self) or not is_inside_tree() or _finished:
				return
			if _fsm.is_in(BattleState.ALLY_TURN) and _current_actor == actor:
				_execute_ally_attack(1.0)
		else:
			_set_controls_enabled(true)
	else:
		_current_actor = null
		_clear_pending_action()
		_hero_panel.update_hero(null)
		await _run_single_monster_turn(actor)
		if not is_instance_valid(self) or not is_inside_tree() or _finished:
			return
		if not _check_battle_end():
			_run_round_sequence()


## 라운드 플래그 및 흑백/컬러 시각 상태를 초기화합니다 (라운드 시작 시 전원 컬러 복귀).
func _reset_round_flags() -> void:
	for u in _party_units:
		if is_instance_valid(u):
			u.set_meta("acted", false)
			u.set_turn_consumed(false)
	for u in _monster_units:
		if is_instance_valid(u):
			u.set_meta("acted", false)
			u.set_turn_consumed(false)


## 2단계 행동 선택 → 3단계 유효 대상 하이라이트 상태로 진입합니다.
func _enter_target_select(action_type: String, skill_idx: int) -> void:
	_pending_action = action_type
	_hero_panel.set_selected_skill(skill_idx)
	for m in _monster_units:
		if is_instance_valid(m) and not m.is_dead:
			m.set_valid_target(true)
	var label := "강타" if action_type == "skill" else "일반 공격"
	_show_explore_banner("🎯 [%s] 대상 선택: 하이라이트된 적을 클릭하세요 (동일 스킬 재입력 시 선택 대상 공격 · ESC 취소)" % label)


## 대기 중인 대상 선택 상태를 해제하고 유효 타겟 하이라이트를 정리합니다.
func _clear_pending_action() -> void:
	_pending_action = ""
	_hero_panel.set_selected_skill(-1)
	for m in _monster_units:
		if is_instance_valid(m):
			m.set_valid_target(false)
	if _phase == "battle" and _explore_banner != null and is_instance_valid(_explore_banner):
		_explore_banner.visible = false


## 전투 중 키보드 단축키(1~4) 및 ESC(팝업/대상선택 취소)를 처리합니다.
func _unhandled_input(event: InputEvent) -> void:
	if _finished:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			_minimap.toggle_overlay()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_ESCAPE:
			if _minimap.is_overlay_visible():
				_minimap.set_overlay_visible(false)
				get_viewport().set_input_as_handled()
				return
			if _info_popup != null and is_instance_valid(_info_popup):
				_close_unit_info_popup()
				get_viewport().set_input_as_handled()
				return
			if not _pending_action.is_empty():
				_clear_pending_action()
				get_viewport().set_input_as_handled()
				return
		if _phase != "battle" or _is_busy or _auto_play or _current_actor == null:
			return
		match event.keycode:
			KEY_1, KEY_KP_1:
				_on_attack_pressed()
				get_viewport().set_input_as_handled()
			KEY_2, KEY_KP_2:
				_on_skill_pressed()
				get_viewport().set_input_as_handled()
			KEY_3, KEY_KP_3:
				_on_defend_pressed()
				get_viewport().set_input_as_handled()
			KEY_4, KEY_KP_4:
				_on_focus_pressed()
				get_viewport().set_input_as_handled()


## 1번 스킬: 일반 공격 대상 선택(2→3단계) 또는 동일 스킬 재입력 시 즉시 실행
func _on_attack_pressed() -> void:
	if _is_busy or _auto_play or _current_actor == null:
		return
	if _pending_action == "attack":
		_clear_pending_action()
		_execute_ally_attack(1.0, false)
	else:
		_enter_target_select("attack", 0)


## 2번 스킬: 강타 대상 선택(2→3단계) 또는 동일 스킬 재입력 시 즉시 실행 (1.4배 피해)
func _on_skill_pressed() -> void:
	if _is_busy or _auto_play or _current_actor == null:
		return
	if _pending_action == "skill":
		_clear_pending_action()
		_execute_ally_attack(1.4, true)
	else:
		_enter_target_select("skill", 1)


## 3번 스킬: 방어 태세 (스트레스 10 진정 + 2라운드 방어율 +25% 버프 즉시 적용)
func _on_defend_pressed() -> void:
	if _is_busy or _auto_play or _current_actor == null or not _fsm.go(BattleState.ALLY_ACTING):
		return

	_clear_pending_action()
	var actor = _current_actor
	actor.set_meta("acted", true)
	_set_controls_enabled(false)

	actor.add_buff("방어 태세", "PROT", 25.0, 2)
	_hero_panel.update_hero(actor)
	_add_log("🛡 %s 이(가) 방어 태세를 취한다. (2라운드 PROT +25%%, 스트레스 -10)" % actor.unit_name)
	actor.heal_stress(10)
	actor.play_defend_effect()

	# 방어 자세 펄스 애니메이션
	var tween := create_tween()
	tween.tween_property(actor, "modulate", Color(1.2, 1.2, 1.5), 0.2)
	tween.tween_property(actor, "modulate", Color.WHITE, 0.2)

	await get_tree().create_timer(0.5).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _finished:
		return
	actor.set_active_turn(false)
	actor.set_turn_consumed(true)
	_is_busy = false

	if _check_battle_end():
		return
	_run_round_sequence()


## 4번 스킬: 집중 (체력 12 회복 + 2라운드 공격력 +20% / 치명타 +15% 버프 즉시 적용)
func _on_focus_pressed() -> void:
	if _is_busy or _auto_play or _current_actor == null or not _fsm.go(BattleState.ALLY_ACTING):
		return

	_clear_pending_action()
	var actor = _current_actor
	actor.set_meta("acted", true)
	_set_controls_enabled(false)

	var heal_amt := 12
	actor.current_hp = mini(actor.max_hp, actor.current_hp + heal_amt)
	if actor.merc_data != null:
		actor.merc_data.hp = actor.current_hp
	actor.add_buff("집중", "ATK", 20.0, 2)
	actor.add_buff("집중 조준", "CRIT", 15.0, 2)
	_hero_panel.update_hero(actor)

	_add_log("✦ %s 이(가) 집중했다. (+%d HP, 2라운드 ATK +20%% · CRIT +15%%)" % [actor.unit_name, heal_amt])

	# 치유 플로팅 텍스트 팝업
	var ft: FloatingText = null
	if _ft_pool != null:
		ft = _ft_pool.acquire() as FloatingText
		ft.on_finished = func(n: Node): _ft_pool.release(n)
	else:
		ft = FloatingTextScene.new()
		_stage_content.add_child(ft)
	ft.popup("+%d HP" % heal_amt, Color("2ecc71"), actor.global_position + Vector2(actor.size.x * 0.5, 0), false)

	# 절제된 치유 펄스 연출 (어색한 pixelfx 시트 대신 영웅 본체 에메랄드 글로우 적용)
	var heal_tw := create_tween()
	heal_tw.tween_property(actor, "modulate", Color(0.85, 1.28, 0.92), 0.22)
	heal_tw.tween_property(actor, "modulate", Color.WHITE, 0.28)

	await get_tree().create_timer(0.55).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _finished:
		return
	actor.set_active_turn(false)
	actor.set_turn_consumed(true)
	_is_busy = false

	if _check_battle_end():
		return
	_run_round_sequence()


## 턴 일괄 자동 진행 버튼 핸들러
func _on_auto_turn_pressed() -> void:
	if _is_busy or _auto_play:
		return
	_clear_pending_action()
	_auto_play = true
	_set_controls_enabled(false)
	if _current_actor != null:
		_execute_ally_attack(1.0)
	else:
		_run_round_sequence()


## 아군 공격 애니메이션 및 데미지 적용 (버프 ATK/CRIT 반영 + 행동 완료 흑백 전환)
func _execute_ally_attack(multiplier: float = 1.0, is_skill: bool = false) -> void:
	if _current_actor == null or not _fsm.go(BattleState.ALLY_ACTING):
		return

	_clear_pending_action()
	var target = _selected_target
	if target == null or target.is_dead:
		_select_default_target()
		target = _selected_target

	if target == null:
		_is_busy = false
		_check_battle_end()
		return

	var actor = _current_actor
	actor.set_meta("acted", true)

	var atk_buff_mult: float = maxf(0.1, 1.0 + actor.get_stat_buff("ATK") / 100.0)
	var eff_mult: float = multiplier * atk_buff_mult
	var crit_bonus: float = GameState.party_crit_bonus() + actor.get_stat_buff("CRIT")

	var eval := _dmg_pipeline.resolve_attack(
		actor.merc_data,
		null,
		int(actor.attack_power),
		eff_mult,
		is_skill,
		GameState.party_attack_bonus(),
		GameState.rng(),
		crit_bonus
	)
	var final_dmg: int = int(eval.get("damage", 1))
	var is_crit: bool = eval.get("is_crit", false)
	var totem_note := ""
	if target.monster_id == MonsterDb.ID_GOLDFANG_WOLF_LORD and _has_alive_totem():
		final_dmg = maxi(1, int(round(float(final_dmg) * (1.0 - MonsterDb.TOTEM_BOSS_DR))))
		totem_note = " (토템 보호 -30%)"

	var skill_text := "강타!" if is_skill else "공격!"
	_add_log("%s 의 %s → %s 에게 %d 피해%s%s" % [
		actor.unit_name, skill_text, target.unit_name, final_dmg,
		" (치명타!)" if is_crit else "", totem_note
	])

	# 직업별 공격 모션 및 타격 이펙트 타입을 JobDb 단일 카탈로그에서 조회
	var cat: String = String(actor.category_job)
	if cat.is_empty() and actor.merc_data != null:
		cat = actor.merc_data.category
	var atk_type: String = JobDb.attack_type_for(cat, is_skill)

	actor.play_attack_by_class(target, func():
		target.play_take_damage(final_dmg, is_crit, atk_type)
		if is_crit:
			trigger_screen_shake(7.0, 0.22)
		target.monster_data.hp = target.current_hp
		if target.current_hp <= 0:
			_add_log("☠ %s 처치!" % target.unit_name)
	, is_skill)

	await get_tree().create_timer(0.68).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _finished:
		return
	actor.set_active_turn(false)
	actor.set_turn_consumed(true)

	if target.is_dead:
		_select_default_target()

	_is_busy = false

	if _check_battle_end():
		return

	_run_round_sequence()


## 생존한 아군 유닛 목록을 반환합니다.
func _alive_allies() -> Array:
	var out: Array = []
	for a in _party_units:
		if is_instance_valid(a) and not a.is_dead:
			out.append(a)
	return out


## 아군 전열(FRONT)부터 가장 앞선 생존 열의 유닛 목록을 반환합니다 (베오울프 골드팽 2P 전열 쓸기용).
func _frontmost_alive_ally_row() -> Array:
	for row_id in [Mercenary.Row.FRONT, Mercenary.Row.MID, Mercenary.Row.BACK]:
		var row_units: Array = []
		for a in _party_units:
			if is_instance_valid(a) and not a.is_dead and a.merc_data != null and a.merc_data.row == row_id:
				row_units.append(a)
		if not row_units.is_empty():
			return row_units
	return _alive_allies()


## 현재 생존 중인 적 몬스터 수를 반환합니다 (섀도우 하운드 무리 협공 계산용).
func _alive_monster_count() -> int:
	var cnt := 0
	for m in _monster_units:
		if is_instance_valid(m) and not m.is_dead:
			cnt += 1
	return cnt


## 몬스터 1체의 실효 공격력을 계산합니다 (전쟁 포효 버프 + 섀도우 하운드 무리 협공 반영).
func _effective_monster_attack(mon) -> int:
	var mult: float = 1.0 + mon.atk_buff_ratio
	if mon.monster_id == MonsterDb.ID_SHADOW_HOUND:
		var other_allies: int = maxi(0, _alive_monster_count() - 1)
		mult += float(other_allies) * MonsterDb.HOUND_PACK_ATK_PER_ALLY
	return maxi(1, int(round(float(mon.attack_power) * mult)))


## 펜리르 워치프 고유기: 전쟁 포효 (적 전체 ATK +25%, 버서커 광폭화).
func _cast_warchief_roar(mon) -> void:
	mon.show_status_popup("📯 전쟁 포효! ATK +25%", Color("ff9e3d"))
	mon.play_status_vfx("rage")
	_add_log("📯 %s 의 전쟁 포효! 적 전체 공격력 +25%%, 아이언클로 버서커 광폭화!" % mon.unit_name)
	trigger_screen_shake(5.5, 0.2)
	_trigger_ink_hit_flash(0.14)
	for m in _monster_units:
		if is_instance_valid(m) and not m.is_dead:
			m.add_buff("전쟁 포효", "ATK", MonsterDb.WARCHIEF_ROAR_ATK_BONUS * 100.0, 3)
			if m.monster_id == MonsterDb.ID_IRONCLAW_BERSERKER and not m.is_enraged:
				m.is_enraged = true
				m.show_status_popup("💢 광폭화!", Color("ff4444"))
				m.play_status_vfx("rage")


## 베오울프 골드팽 1P 고유기: 적 전열 중앙(0,1)에 고대 늑대 토템을 소환합니다.
func _summon_ancient_wolf_totem(boss) -> void:
	var scale_mult: float = float(boss.monster_data.get("scale_mult", 1.0))
	var totem_data: Dictionary = MonsterDb.create_instance(
		MonsterDb.ID_ANCIENT_WOLF_TOTEM, MonsterDb.TOTEM_SPAWN_CELL, scale_mult
	)
	_monsters_data.append(totem_data)
	var totem = _spawn_single_monster_unit(totem_data, MonsterDb.TOTEM_SPAWN_CELL)
	totem.modulate.a = 0.0
	create_tween().tween_property(totem, "modulate:a", 1.0, 0.25)
	totem.play_status_vfx("summon")
	boss.show_status_popup("🪵 고대 늑대 토템 소환!", Color("ffd166"))
	_add_log("🪵 %s 이(가) 전열 중앙에 고대 늑대 토템을 소환했다! (토템 생존 중 보스 피해 -30%%)" % boss.unit_name)


## 단일 몬스터가 지정 아군 1명에게 근접 공격을 수행합니다 (출혈 물기 등 부가효과 포함).
func _perform_monster_single_attack(mon, target, atk_mult: float = 1.0, hit_label: String = "맹공") -> void:
	var rng := GameState.rng()
	var eff_atk: int = _effective_monster_attack(mon)
	var eval := _dmg_pipeline.resolve_attack(
		null, target.merc_data, eff_atk, atk_mult, false, 0, rng
	)
	var dmg: int = int(eval.get("damage", 1))
	var prot_buff: float = clampf(target.get_stat_buff("PROT"), 0.0, 60.0)
	if prot_buff > 0.0:
		dmg = maxi(1, int(round(float(dmg) * (1.0 - prot_buff / 100.0))))
	var is_crit: bool = eval.get("is_crit", false)

	_add_log("%s 의 %s! → %s 에게 %d 피해%s" % [
		mon.unit_name, hit_label, target.unit_name, dmg, " (치명타!)" if is_crit else ""
	])

	var apply_bleed_now: bool = (mon.monster_id == MonsterDb.ID_SHADOW_HOUND)
	var bleed_dmg: int = maxi(2, int(round(float(eff_atk) * MonsterDb.HOUND_BLEED_ATK_RATIO)))

	var atk_vfx: String = "claw" if (mon.monster_id == MonsterDb.ID_SHADOW_HOUND or mon.monster_id == MonsterDb.ID_IRONCLAW_BERSERKER) else "slash"
	mon.play_melee_attack(target, func():
		if not is_instance_valid(target):
			return
		target.play_take_damage(dmg, is_crit, atk_vfx)
		target.add_stress(8)
		if apply_bleed_now and not target.is_dead:
			target.apply_bleed(MonsterDb.HOUND_BLEED_TURNS, bleed_dmg)
			_add_log("🩸 %s 이(가) 출혈에 걸렸다! (2턴간 턴당 %d 피해)" % [target.unit_name, bleed_dmg])
		if is_crit:
			trigger_screen_shake(7.0, 0.22)
			_trigger_ink_hit_flash(0.14)
		if target.merc_data != null:
			target.merc_data.hp = target.current_hp
		if target.current_hp <= 0:
			_add_log("☠ %s 쓰러짐!" % target.unit_name)
	)

	await get_tree().create_timer(0.68).timeout


## 베오울프 골드팽 2P 고유기: 아군 전열 전체 쓸기를 실행합니다.
func _perform_goldfang_front_sweep(boss) -> void:
	var targets: Array = _frontmost_alive_ally_row()
	if targets.is_empty():
		return
	var rng := GameState.rng()
	var eff_atk: int = _effective_monster_attack(boss)
	boss.show_status_popup("👑 전열 전체 쓸기!", Color("ff5533"))
	_add_log("👑 %s 의 전열 전체 쓸기! (%d명 대상)" % [boss.unit_name, targets.size()])
	trigger_screen_shake(8.5, 0.28)
	_trigger_ink_hit_flash(0.16)

	var lead = targets[0]
	boss.play_melee_attack(lead, func():
		for t in targets:
			if not is_instance_valid(t) or t.is_dead:
				continue
			var eval := _dmg_pipeline.resolve_attack(
				null, t.merc_data, eff_atk, MonsterDb.GOLDFANG_SWEEP_ATK_MULT, false, 0, rng
			)
			var dmg: int = int(eval.get("damage", 1))
			var prot_buff: float = clampf(t.get_stat_buff("PROT"), 0.0, 60.0)
			if prot_buff > 0.0:
				dmg = maxi(1, int(round(float(dmg) * (1.0 - prot_buff / 100.0))))
			var is_crit: bool = eval.get("is_crit", false)
			t.play_take_damage(dmg, is_crit, "slam")
			t.add_stress(10)
			if t.merc_data != null:
				t.merc_data.hp = t.current_hp
			_add_log("  ↳ %s 에게 %d 피해%s" % [t.unit_name, dmg, " (치명타!)" if is_crit else ""])
			if t.current_hp <= 0:
				_add_log("☠ %s 쓰러짐!" % t.unit_name)
	)
	await get_tree().create_timer(0.75).timeout


## 혼합 속도순 턴제에서 단일 몬스터 1체의 턴을 실행합니다 (수인 5종 고유 행동 패턴 반영).
func _run_single_monster_turn(mon) -> void:
	if not _fsm.go(BattleState.MONSTER_TURN):
		return
	if _finished or not is_instance_valid(mon) or mon.is_dead:
		_is_busy = false
		return

	mon.set_meta("acted", true)
	if not mon.can_attack:
		mon.set_turn_consumed(true)
		_is_busy = false
		return

	var alive_allies := _alive_allies()
	if alive_allies.is_empty():
		_is_busy = false
		return

	mon.set_active_turn(true)
	await get_tree().create_timer(0.18).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _finished or not is_instance_valid(mon):
		return

	# 1) 펜리르 워치프: 1라운드 및 매 3라운드마다 전쟁 포효 발동
	if mon.monster_id == MonsterDb.ID_FENRIR_WARCHIEF and (_round == 1 or (_round - 1) % 3 == 0):
		_cast_warchief_roar(mon)
		await get_tree().create_timer(0.32).timeout
		if not is_instance_valid(self) or not is_inside_tree() or _finished or not is_instance_valid(mon):
			return

	# 2) 베오울프 골드팽: 페이즈 전환 및 1P 토템 소환 / 2P 전열 쓸기
	if mon.monster_id == MonsterDb.ID_GOLDFANG_WOLF_LORD:
		if mon.boss_phase == 1 and float(mon.current_hp) <= float(mon.max_hp) * MonsterDb.GOLDFANG_PHASE2_HP_RATIO:
			mon.boss_phase = 2
			mon.monster_data["phase"] = 2
			mon.show_status_popup("👑 2페이즈 각성!", Color("ffaa22"))
			mon.play_vfx_oneshot("res://assets/sprites/vfx/rage/status/rage/rage.png", Color("7c588c"), Vector2(1.6, 1.6))
			_add_log("👑 %s 이(가) 야성을 해방하며 2페이즈에 돌입했다!" % mon.unit_name)
			set_boss_phase2_atmosphere(true)
			trigger_screen_shake(7.5, 0.25)
			_trigger_ink_hit_flash(0.18)
			await get_tree().create_timer(0.32).timeout
			if not is_instance_valid(self) or not is_inside_tree() or _finished or not is_instance_valid(mon):
				return

		if mon.boss_phase == 1:
			if not _has_alive_totem():
				_summon_ancient_wolf_totem(mon)
				await get_tree().create_timer(0.32).timeout
				if not is_instance_valid(self) or not is_inside_tree() or _finished or not is_instance_valid(mon):
					return
			alive_allies = _alive_allies()
			if not alive_allies.is_empty():
				var t1 = alive_allies[GameState.rng().randi_range(0, alive_allies.size() - 1)]
				await _perform_monster_single_attack(mon, t1, 1.0, "족장의 강타")
		else:
			await _perform_goldfang_front_sweep(mon)
	else:
		# 3) 아이언클로 버서커: HP 50% 이하 시 광폭화 자동 각성 → 2회 공격
		if mon.monster_id == MonsterDb.ID_IRONCLAW_BERSERKER and not mon.is_enraged:
			if float(mon.current_hp) <= float(mon.max_hp) * MonsterDb.BERSERKER_ENRAGE_HP_RATIO:
				mon.is_enraged = true
				mon.monster_data["enraged"] = true
				mon.show_status_popup("💢 광폭화! 2회 공격", Color("ff4444"))
				_add_log("💢 %s 이(가) 피에 굶주려 광폭화했다! (2회 공격)" % mon.unit_name)

		var hit_count: int = 2 if (mon.monster_id == MonsterDb.ID_IRONCLAW_BERSERKER and mon.is_enraged) else 1
		var hit_label: String = "출혈 물기" if mon.monster_id == MonsterDb.ID_SHADOW_HOUND else ("광폭 연격" if hit_count > 1 else "맹공")
		for hit_idx in hit_count:
			alive_allies = _alive_allies()
			if alive_allies.is_empty() or _finished or not is_instance_valid(mon) or mon.is_dead:
				break
			var target = alive_allies[GameState.rng().randi_range(0, alive_allies.size() - 1)]
			await _perform_monster_single_attack(mon, target, 1.0, hit_label)
			if not is_instance_valid(self) or not is_inside_tree() or _finished:
				return
			if _check_battle_end():
				_is_busy = false
				return

	if not is_instance_valid(self) or not is_inside_tree() or _finished:
		return
	if is_instance_valid(mon):
		mon.set_active_turn(false)
		mon.set_turn_consumed(true)
	await get_tree().create_timer(0.12).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _finished:
		return

	_is_busy = false


## 전투 종료 여부를 판정합니다 (승리/전멸).
func _check_battle_end() -> bool:
	if _finished:
		return true

	var alive_party_count := 0
	for u in _party_units:
		if not u.is_dead:
			alive_party_count += 1

	var alive_monster_count := 0
	for u in _monster_units:
		if not u.is_dead:
			alive_monster_count += 1

	var room_title: String = "숨겨진 보스방" if _current_room == BOSS_ROOM_ID else "%d번 방" % _current_room
	_top_bar.set_quest_text("제 %d원정 · %s (%d/9) · 처치: %d / %d" % [_expedition_cycle, room_title, _cleared_count, _monster_units.size() - alive_monster_count, _monster_units.size()])

	if alive_monster_count == 0:
		if _current_room == BOSS_ROOM_ID:
			_add_log("★ 제 %d원정 숨겨진 보스방 정복 완료!" % _expedition_cycle)
			_rooms[BOSS_ROOM_ID]["state"] = RoomState.CLEARED
			_end("clear")
			return true
		_complete_current_room()
		return true

	if alive_party_count == 0:
		_add_log("✝ 파티가 전멸했다...")
		_end("wipe")
		return true

	return false


## 현재 방(일반 방 1~9 또는 10번 숨겨진 보스방)에 맞는 몬스터 무리 생성을 GameState 도메인 규칙에 위임합니다.
func _generate_stage_monsters(stage: int) -> Array[Dictionary]:
	return GameState.generate_stage_monsters(stage, MAX_STAGE)


## 하위 호환 래퍼: 비전투 노드 완료 시 현재 방을 클리어 처리합니다.
func advance_stage_now() -> void:
	_complete_current_room()


## 현재 스테이지에 남아 있는 적 몬스터 노드를 모두 정리한다 (방 클리어/다음 단계 전환 시 반투명 시체 잔존 방지).
func _clear_monster_units() -> void:
	for old_mon in _monster_units:
		if is_instance_valid(old_mon):
			if old_mon.get_parent() == _stage_content:
				_stage_content.remove_child(old_mon)
			old_mon.queue_free()
	_monster_units.clear()
	_selected_target = null


## 현재 방을 클리어 처리하고 상하좌우 인접 방의 안개를 걷습니다. 9/9 달성 시 10번 숨겨진 보스방을 해금합니다.
func _complete_current_room() -> void:
	_auto_play = false
	_is_busy = false
	_clear_pending_action()
	_close_unit_info_popup()
	_clear_monster_units()

	var was_cleared: bool = int(_rooms.get(_current_room, {}).get("state", RoomState.HIDDEN)) == RoomState.CLEARED
	if _rooms.has(_current_room):
		_rooms[_current_room]["state"] = RoomState.CLEARED
	if not was_cleared and _current_room >= 1 and _current_room <= GRID_ROOM_COUNT:
		_cleared_count += 1
		_base_gold += 35 + 15 * _expedition_cycle

	# 상하좌우 인접 미발견 방을 발견됨(Revealed)으로 전환
	for nb in _adjacent_rooms(_current_room):
		if _rooms.has(nb) and int(_rooms[nb]["state"]) == RoomState.HIDDEN:
			_rooms[nb]["state"] = RoomState.REVEALED

	for unit in _party_units:
		if not is_instance_valid(unit):
			continue
		if unit.is_dead:
			# 전사한 아군은 결과 정산용 참조만 유지하고 다음 단계 화면에서는 완전히 숨긴다.
			unit.visible = false
		else:
			unit.set_active_turn(false)
			unit.set_turn_consumed(false)
			unit._update_view()

	# 9/9 전체 방 클리어 시 숨겨진 10번 보스방 해금 + 지진/붉은 균열 연출
	if _cleared_count >= GRID_ROOM_COUNT and not _boss_unlocked:
		_boss_unlocked = true
		_rooms[BOSS_ROOM_ID]["state"] = RoomState.REVEALED
		_trigger_boss_unlock_fx()

	_reset_round_flags()
	_begin_room_select()


## 스킬 커맨드 버튼 활성화/비활성화 처리
func _set_controls_enabled(enabled: bool) -> void:
	_hero_panel.set_skills_enabled(enabled)
	_minimap.set_auto_disabled(not enabled)


## 로그를 추가하고 UI에 표시합니다.
func _add_log(msg: String) -> void:
	_log.append(msg)
	_minimap.refresh_log()


## 아트 바이블 섹션 2.3 잉크 히트플래시: 치명타·보스 패턴 순간 셰이더 ink_flash 로 배경을 짧게 먹색으로 누른다.
## 접근성을 위해 SettingsManager 의 screen_shake 옵션이 꺼져 있으면 발동하지 않는다.
func _trigger_ink_hit_flash(duration: float = 0.14) -> void:
	if not is_inside_tree() or _dungeon_atmosphere == null:
		return
	var sm = get_node_or_null("/root/SettingsManager")
	if sm != null and not sm.gameplay.get("screen_shake", true):
		return
	var mat := _dungeon_atmosphere.material as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("ink_flash", 1.0)
	var tw := create_tween()
	tw.tween_method(func(v: float): mat.set_shader_parameter("ink_flash", v), 1.0, 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## 아트 바이블 섹션 4.3 보스 2페이즈 균열 자색·암자흑 침식 오라를 셰이더로 전환한다.
func set_boss_phase2_atmosphere(active: bool) -> void:
	if _dungeon_atmosphere == null:
		return
	var mat := _dungeon_atmosphere.material as ShaderMaterial
	if mat == null:
		return
	var target: float = 1.0 if active else 0.0
	if is_inside_tree():
		var cur: float = float(mat.get_shader_parameter("boss_phase2"))
		var tw := create_tween()
		tw.tween_method(func(v: float): mat.set_shader_parameter("boss_phase2", v), cur, target, 0.6).set_trans(Tween.TRANS_SINE)
	else:
		mat.set_shader_parameter("boss_phase2", target)


## 크리티컬 타격 시 화면 흔들림(Screen Shake) 효과를 연출합니다.
func trigger_screen_shake(amount: float = 6.0, duration: float = 0.22) -> void:
	if not is_inside_tree() or _stage_content == null:
		return
	var sm = get_node_or_null("/root/SettingsManager")
	if sm != null and not sm.gameplay.get("screen_shake", true):
		return

	var orig_pos := Vector2.ZERO
	var tween := create_tween()
	var steps := 4
	for i in steps:
		var offset := Vector2(randf_range(-amount, amount), randf_range(-amount * 0.6, amount * 0.6))
		tween.tween_property(_stage_content, "position", orig_pos + offset, duration / float(steps * 2))
		tween.tween_property(_stage_content, "position", orig_pos, duration / float(steps * 2))


# ───────────────────────── 탐험 단계: 3×3 미니맵 방 선택 · 이동 · 10번 숨겨진 보스방 ─────────────────────────

## 3×3(9개 방, 중앙 5번 시작방) + 10번 숨겨진 보스방 데이터를 초기화합니다.
func _init_exploration_grid() -> void:
	_rooms.clear()
	_current_room = START_ROOM_ID
	_cleared_count = 1
	_boss_unlocked = false
	var rng := GameState.rng()

	var monster_titles: Array[String] = ["수인 정찰대", "정예 늑대 사냥꾼", "수인 매복", "철갑 곰 투사", "주술사 수비대", "균열 약탈단"]
	var monster_rooms := 0
	for id in range(1, GRID_ROOM_COUNT + 1):
		if id == START_ROOM_ID:
			_rooms[id] = {"id": id, "type": "start", "state": RoomState.CLEARED, "title": "입구"}
		else:
			var rtype := _roll_dest_type(rng)
			if rtype == "monster":
				monster_rooms += 1
			var rtitle: String = monster_titles[id % monster_titles.size()] if rtype == "monster" else (
				"수인 보물상자" if rtype == "treasure" else ("수인 제단" if rtype == "event" else "방랑 상인")
			)
			_rooms[id] = {"id": id, "type": rtype, "state": RoomState.HIDDEN, "title": rtitle}

	# 전투 비중을 보장하기 위해 일반 방 중 최소 5개는 몬스터 방으로 유지한다.
	var candidates: Array[int] = [1, 2, 3, 4, 6, 7, 8, 9]
	while monster_rooms < 5 and not candidates.is_empty():
		var pick: int = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
		if str(_rooms[pick]["type"]) != "monster":
			_rooms[pick]["type"] = "monster"
			_rooms[pick]["title"] = monster_titles[pick % monster_titles.size()]
			monster_rooms += 1

	# 시작 방(5번)은 입장 시 이미 클리어된 방으로 인식 → 상하좌우 인접 방(2, 4, 6, 8) 개방
	for nb in _adjacent_rooms(START_ROOM_ID):
		_rooms[nb]["state"] = RoomState.REVEALED

	# 10번 숨겨진 보스방 (9/9 클리어 시 외곽 상단에 해금)
	var boss_title: String = MonsterDb.stage_boss_name(GameState.expeditions_cleared_this_gen, GameState.is_boss_expedition)
	_rooms[BOSS_ROOM_ID] = {"id": BOSS_ROOM_ID, "type": "boss", "state": RoomState.HIDDEN, "title": boss_title}


## 3×3 그리드에서 지정 방 ID(1~9)의 상하좌우 인접 방 ID 목록을 반환합니다.
func _adjacent_rooms(room_id: int) -> Array[int]:
	var out: Array[int] = []
	if room_id < 1 or room_id > GRID_ROOM_COUNT:
		return out
	var row: int = int((room_id - 1) / 3)
	var col: int = (room_id - 1) % 3
	if row > 0:
		out.append((row - 1) * 3 + col + 1)
	if row < 2:
		out.append((row + 1) * 3 + col + 1)
	if col > 0:
		out.append(row * 3 + (col - 1) + 1)
	if col < 2:
		out.append(row * 3 + (col + 1) + 1)
	return out


## 미니맵 방 선택 대기 상태로 전환하고, 스테이지 상단 안내 및 미니맵 클릭을 활성화합니다.
func _begin_room_select() -> void:
	if _finished:
		return
	_phase = "map"
	_minimap.set_retreat_disabled(false)
	_set_controls_enabled(false)
	var boss_name: String = MonsterDb.stage_boss_name(GameState.expeditions_cleared_this_gen, GameState.is_boss_expedition)
	if _boss_unlocked:
		_top_bar.set_round_text("제 %d원정 · 숨겨진 보스방 해금!" % _expedition_cycle)
		_top_bar.set_quest_text("탐사 9/9 완료 · 미니맵 상단 [☠ 보스: %s] 클릭" % boss_name)
	else:
		_top_bar.set_round_text("제 %d원정 · 탐험 중 (%d / 9)" % [_expedition_cycle, _cleared_count])
		_top_bar.set_quest_text("현재 %d번 방 · 하단 미니맵에서 발견된 방을 클릭해 이동" % _current_room)

	_minimap.refresh_grid(_rooms, _current_room, _boss_unlocked, _cleared_count, _expedition_cycle, _finished, true, boss_name)
	_minimap.set_overlay_visible(true)
	if _explore_banner != null and is_instance_valid(_explore_banner):
		_explore_banner.visible = false

	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead:
			_hero_panel.update_hero(u)
			break


## 스테이지 상단에 짧은 탐험 안내 배너를 표시합니다 (기존 갈림길 풀스크린 오버레이 대체).
func _show_explore_banner(msg: String) -> void:
	if _explore_banner == null or not is_instance_valid(_explore_banner):
		_explore_banner = Label.new()
		_explore_banner.position = Vector2(24, 14)
		_explore_banner.add_theme_font_size_override("font_size", 14)
		_explore_banner.add_theme_color_override("font_color", Color("ffd77a"))
		_explore_banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		_explore_banner.add_theme_constant_override("outline_size", 4)
		_stage_content.add_child(_explore_banner)
	_explore_banner.text = msg
	_explore_banner.visible = true


## 9/9 전체 방 클리어 시 숨겨진 보스방 해금 연출(지진 + 붉은 균열 플래시)을 재생합니다.
func _trigger_boss_unlock_fx() -> void:
	trigger_screen_shake(10.0, 0.45)
	_trigger_ink_hit_flash(0.32)
	set_boss_phase2_atmosphere(true)
	var flash := ColorRect.new()
	flash.set_anchors_preset(PRESET_FULL_RECT)
	flash.color = Color(0.75, 0.08, 0.08, 0.42)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_panel.add_child(flash)
	var tw := create_tween()
	tw.tween_property(flash, "color:a", 0.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(flash.queue_free)
	UiKit.play_ui_sfx(self, "confirm")


## 미니맵에서 발견된 방을 클릭했을 때 해당 방으로 이동을 시작합니다.
func _on_room_selected(room_id: int) -> void:
	if _phase != "map" or _finished or not _rooms.has(room_id):
		return
	if int(_rooms[room_id]["state"]) != RoomState.REVEALED:
		return
	UiKit.play_ui_sfx(self, "confirm")
	_current_room = room_id
	_current_stage = MAX_STAGE if room_id == BOSS_ROOM_ID else (1 if _cleared_count <= 4 else 2)
	if _explore_banner != null and is_instance_valid(_explore_banner):
		_explore_banner.visible = false
	_minimap.set_overlay_visible(false)
	_minimap.refresh_grid(_rooms, _current_room, _boss_unlocked, _cleared_count, _expedition_cycle, _finished, false)
	_start_walk(str(_rooms[room_id]["type"]))


## DEST_WEIGHTS 가중치에 따라 일반 방 목적지 1개를 추첨한다.
func _roll_dest_type(rng: RandomNumberGenerator) -> String:
	var roll: int = rng.randi_range(1, 100)
	var acc: int = 0
	for key: String in ["monster", "event", "treasure", "shop"]:
		acc += int(DEST_WEIGHTS.get(key, 0))
		if roll <= acc:
			return key
	return "monster"


## 이동 연출: 대표 캐릭터(전열 선두)가 우측으로 이동하고 목적지 오브젝트가 점점 가까워진다.
func _start_walk(type: String) -> void:
	_phase = "walk"
	_minimap.set_retreat_disabled(true)
	_torchlight = maxi(5, _torchlight - 4)
	_top_bar.update_torchlight(_torchlight)
	var walk_title: String = MonsterDb.stage_boss_name(GameState.expeditions_cleared_this_gen, GameState.is_boss_expedition) if type == "boss" else str(DEST_NAME[type])
	_add_log("%s 방향으로 통로를 따라 이동한다..." % walk_title)

	# 몬스터/보스는 이동 중에 적을 미리 정해 두어, 복도 끝 실루엣이 실제로 만나는 적과 같게 한다
	var mob_tex: Texture2D = null
	if type == "monster" or type == "boss":
		_monsters_data = _generate_stage_monsters(_current_stage)
		_encounter_ready = true
		var preview_mon: Dictionary = _monsters_data[0] if not _monsters_data.is_empty() else {}
		for md in _monsters_data:
			var r := str(md.get("rank", ""))
			if r == "boss" or r == "miniboss":
				preview_mon = md
				break
		var first_key: String = str(preview_mon.get("id", preview_mon.get("name", "")))
		var first_sprite: String = str(preview_mon.get("sprite", ""))
		mob_tex = UiKit.get_cached_texture(BattleUnitScene.mob_sprite_path(first_key, first_sprite))

	_clear_marker()
	_marker = DungeonEncounterMarker.new()
	_marker.setup(type, mob_tex)
	_stage_content.add_child(_marker)
	_stage_content.move_child(_marker, 1)  # 배경 바로 위, 유닛 아래
	_marker.approach(WALK_SEC)

	var tw := create_tween().set_parallel(true)
	var alive_idx := 0
	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead:
			var dx := 110.0 if alive_idx == 0 else 40.0
			tw.tween_property(u, "position:x", u.base_position.x + dx, WALK_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			alive_idx += 1
	_start_walk_bob()
	await tw.finished
	if _finished:
		return
	_arrive(type)


## 목적지 도착: 종류에 따라 전투 / 보물 / 이벤트 / 상점 처리로 분기한다.
func _arrive(type: String) -> void:
	_phase = "node"
	_stop_walk_bob()
	var back := create_tween().set_parallel(true)
	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead:
			back.tween_property(u, "position", u.base_position, 0.3)
	match type:
		"monster", "boss":
			_clear_marker(0.18)
			_start_battle()
		"treasure":
			var gold := GameState.rng().randi_range(40, 90) + 20 * _current_stage
			_base_gold += gold
			_add_log("★ 보물 상자를 발견했다! +%dG" % gold)
			_finish_node_after(_marker.play_arrival() + 0.5 if _marker != null else 1.2)
		"event":
			if _marker != null:
				_marker.play_arrival()
			_run_event()
			_finish_node_after(1.6)
		"shop":
			_open_shop()


## 마커를 서서히 지운다.
func _clear_marker(fade_sec: float = 0.3) -> void:
	if _marker != null and is_instance_valid(_marker):
		_marker.dismiss(fade_sec)
	_marker = null


## 이동 중 영웅들이 발걸음에 맞춰 위아래로 살짝 흔들리게 한다(유닛마다 박자가 조금씩 다르다).
func _start_walk_bob() -> void:
	_stop_walk_bob()
	for i in _party_units.size():
		var u = _party_units[i]
		if not is_instance_valid(u) or u.is_dead:
			continue
		var step := 0.13 + 0.012 * i
		var bt := create_tween().set_loops()
		bt.tween_property(u, "position:y", u.base_position.y - 4.0, step).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		bt.tween_property(u, "position:y", u.base_position.y, step).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_walk_bobs.append(bt)


## 걸음 흔들림을 멈추고 유닛을 원래 높이로 되돌린다.
func _stop_walk_bob() -> void:
	for bt in _walk_bobs:
		if bt != null and bt.is_valid():
			bt.kill()
	_walk_bobs.clear()
	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead:
			u.position.y = u.base_position.y


## 몬스터/보스 목적지 전투 개시: 기존 턴제 전투 로직 재사용.
func _start_battle() -> void:
	_phase = "battle"
	_round = 0
	_minimap.set_overlay_visible(false)
	_clear_pending_action()
	_close_unit_info_popup()
	if not _encounter_ready:
		_monsters_data = _generate_stage_monsters(_current_stage)
	_encounter_ready = false
	if _bg_canvas != null:
		var is_beastmen_boss := (_current_room == BOSS_ROOM_ID and not GameState.is_boss_expedition)
		_bg_canvas.set_boss_background(is_beastmen_boss)
	_spawn_stage_monsters()
	# 어둠 속 실루엣이 걷히며 적이 모습을 드러내는 느낌으로 서서히 나타난다
	for mu in _monster_units:
		if is_instance_valid(mu):
			mu.modulate.a = 0.0
			create_tween().tween_property(mu, "modulate:a", 1.0, 0.25)
	_reset_round_flags()
	_add_log("몬스터 %d마리와 조우했다!" % _monsters_data.size())
	_start_next_round()


## 비전투 목적지 처리 후 잠시 뒤 다음 갈림길로 진행한다.
func _finish_node_after(sec: float) -> void:
	await get_tree().create_timer(sec).timeout
	if _finished:
		return
	_clear_marker()
	_advance_after_node()


## 비전투 노드 완료: 전투 승리 후와 동일하게 단계 전진(회복 포함) 처리.
func _advance_after_node() -> void:
	advance_stage_now()


## 무작위 이벤트: 60% 샘물(HP 회복·스트레스 완화) / 40% 함정(피해·스트레스).
func _run_event() -> void:
	if GameState.rng().randi_range(1, 100) <= 60:
		_heal_party(0.2)
		for u in _party_units:
			if is_instance_valid(u) and not u.is_dead:
				u.heal_stress(8)
		_add_log("✦ 맑은 샘물을 발견했다. 파티 HP +20%, 스트레스 완화.")
	else:
		for u in _party_units:
			if is_instance_valid(u) and not u.is_dead:
				var dmg := maxi(2, int(round(float(u.max_hp) * 0.08)))
				u.current_hp = maxi(1, u.current_hp - dmg)
				if u.merc_data != null:
					u.merc_data.hp = u.current_hp
				u.add_stress(8)
				u._update_view()
		_add_log("☠ 숨겨진 함정이 발동했다! 파티 피해 및 스트레스 +8.")


## 생존 파티원 HP를 최대 체력 비율만큼 회복한다.
func _heal_party(ratio: float) -> void:
	for u in _party_units:
		if is_instance_valid(u) and not u.is_dead:
			u.current_hp = mini(u.max_hp, u.current_hp + maxi(1, int(round(float(u.max_hp) * ratio))))
			if u.merc_data != null:
				u.merc_data.hp = u.current_hp
			u._update_view()


## 상점: 원정 중 획득한 골드로 치료/성수를 구매하고 '나가기'로 다음 갈림길로 진행한다.
func _open_shop() -> void:
	if _shop_panel != null and is_instance_valid(_shop_panel):
		_shop_panel.queue_free()
	_shop_panel = UiKit.panel(Color(0.07, 0.06, 0.05, 0.94), UiKit.GOLD, 12)
	_shop_panel.position = Vector2(905, 24)
	_shop_panel.custom_minimum_size = Vector2(340, 0)
	_stage_content.add_child(_shop_panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_shop_panel.add_child(v)
	var gold_lbl := UiKit.label("떠돌이 상인 — 보유 %dG" % _base_gold, 14, Color("ffd700"))
	v.add_child(gold_lbl)
	var offers := [
		{"name": "붕대 세트 (파티 HP +25%)", "cost": 40, "kind": "heal"},
		{"name": "성수 (파티 스트레스 -12)", "cost": 30, "kind": "holy"},
	]
	for o in offers:
		var b := UiKit.button("%s — %dG" % [o["name"], o["cost"]], UiKit.GOLD)
		b.disabled = _base_gold < int(o["cost"])
		b.pressed.connect(_shop_buy.bind(str(o["kind"]), int(o["cost"]), str(o["name"])))
		v.add_child(b)
	var leave := UiKit.primary_button("나가기 ▶", UiKit.GREEN)
	leave.pressed.connect(func():
		_shop_panel.queue_free()
		_shop_panel = null
		_clear_marker()
		_advance_after_node())
	v.add_child(leave)


## 상점 구매 처리: 골드를 차감하고 효과(heal/holy)를 적용한 뒤 상점 UI를 갱신한다.
func _shop_buy(kind: String, cost: int, item_name: String) -> void:
	if _base_gold < cost:
		return
	_base_gold -= cost
	if kind == "heal":
		_heal_party(0.25)
	else:
		for u in _party_units:
			if is_instance_valid(u) and not u.is_dead:
				u.heal_stress(12)
	_add_log("🛡 %s 구매 (-%dG)" % [item_name, cost])
	_open_shop()


## 전투 종료 처리 및 결과 씬 전환
func _end(outcome: String) -> void:
	if _finished or not _fsm.go(BattleState.FINISHED):
		return
	_clear_pending_action()
	_close_unit_info_popup()
	_minimap.refresh_grid(_rooms, _current_room, _boss_unlocked, _cleared_count, _expedition_cycle, _finished, false)
	_minimap.set_retreat_disabled(true)
	_set_controls_enabled(false)

	# 최종 결과 정산 직전에 모든 파티 유닛의 생존/사망 HP를 merc_data에 확실히 동기화한다.
	for u in _party_units:
		if is_instance_valid(u) and u.merc_data != null:
			u.merc_data.hp = 0 if u.is_dead else maxi(0, u.current_hp)

	GameState.finalize_expedition(outcome, _base_gold)

	var timer := get_tree().create_timer(1.0)
	timer.timeout.connect(func():
		if is_instance_valid(self) and is_inside_tree():
			UiKit.transition_to_scene(self, GameState.SCENE_RESULT)
	)
