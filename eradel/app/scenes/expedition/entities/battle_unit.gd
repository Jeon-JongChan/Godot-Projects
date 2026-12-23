class_name BattleUnit
extends Control

## 다키스트 던전 1 스타일의 턴제 전투 유닛 시각화 및 애니메이션 컴포넌트.
## 아군(용병) 또는 적군(몬스터) 데이터를 바인딩하여 2D 사이드뷰 형태로 표시하며,
## 고딕 스타일 체력바, 10칸 분할 스트레스 핍 게이지, 머리 위 가시관 후광 및 발밑 액티브/타겟 마커를 지원합니다.

const FloatingTextScene = preload("res://scenes/expedition/entities/floating_text.gd")

# ── [경량화] 공유 효과음 에셋 & [오브젝트 풀] 데미지 텍스트/오디오 풀 참조 ──
static var _sfx_normal_stream: AudioStream = null
static var _sfx_crit_stream: AudioStream = null
static var _sprite_tex_cache: Dictionary = {}
static var _vfx_sheet_cache: Dictionary = {}
static var _grayscale_mat: ShaderMaterial = null


## 앱/테스트 종료 시 정적 텍스처·셰이더·오디오 캐시를 해제해 RID/Resource 누수를 방지한다.
static func clear_caches() -> void:
	_sfx_normal_stream = null
	_sfx_crit_stream = null
	_sprite_tex_cache.clear()
	_vfx_sheet_cache.clear()
	_grayscale_mat = null
var floating_text_pool: ObjectPool = null
var sfx_pool: ObjectPool = null
var _anim_sprite: Sprite2D = null
var _anim_frame_count: int = 0
var _anim_fps: float = 24.0
var _anim_acc: float = 0.0

signal clicked(unit: BattleUnit)
signal info_requested(unit: BattleUnit)

# ── 유닛 기본 데이터 ──
var is_ally: bool = true
var merc_data: Mercenary = null
var monster_data: Dictionary = {}
var monster_id: String = ""
var grid_cell: Vector2i = Vector2i.ZERO
var visual_scale: float = 1.0
var can_attack: bool = true
var unit_name: String = ""
var max_hp: int = 100
var current_hp: int = 100
var current_stress: int = 0
var max_stress: int = 100
var attack_power: int = 10
var base_spd: int = 5
var category_job: String = ""

# ── 전투 상태이상 / 라운드 단위 버프·디버프 / 보스 패턴 상태 ──
## 각 항목: {"name": String, "stat": String, "value": float, "turns": int}
var active_buffs: Array[Dictionary] = []
var bleed_turns: int = 0
var bleed_damage: int = 0
var atk_buff_ratio: float = 0.0
var is_enraged: bool = false
var boss_phase: int = 1

# ── 전투 및 턴 상태 변수 ──
var is_dead: bool = false
var is_active_turn: bool = false
var is_target_selected: bool = false
var is_valid_target: bool = false
var has_acted_round: bool = false
var base_position: Vector2 = Vector2.ZERO

# ── 시각적 노드 참조 ──
var _visual_root: Control
var _shadow: Polygon2D
var _ground_active_aura: Node2D
var _ground_target_bracket: Node2D
var _unit_shape: Control
var _sprite_rect: TextureRect

# ── 고딕 상태 표시창 (체력바, 스트레스 핍) ──
var _status_box: VBoxContainer
var _name_label: Label
var _hp_bar: ProgressBar
var _hp_frame: PanelContainer
var _hp_label: Label
var _stress_box: HBoxContainer
var _stress_pips: Array[Panel] = []

# ── 다키스트 던전 머리 위 후광 및 조준 마커 ──
var _head_turn_marker: Node2D
var _head_target_marker: Node2D
var _turn_halo_tween: Tween
var _target_halo_tween: Tween
var _idle_tween: Tween


func _init() -> void:
	custom_minimum_size = Vector2(110, 205)
	size = Vector2(110, 205)
	pivot_offset = Vector2(55, 100)
	mouse_filter = MOUSE_FILTER_PASS
	_build_ui()


func _ready() -> void:
	_start_idle_motion()


## 유닛을 아군(Mercenary) 데이터로 초기화합니다.
func setup_as_mercenary(m: Mercenary) -> void:
	is_ally = true
	merc_data = m
	unit_name = m.merc_name
	max_hp = m.max_hp
	current_hp = m.hp
	current_stress = m.stress
	attack_power = m.attack
	base_spd = m.get_spd()
	category_job = "%s · %s" % [m.category, m.job]
	active_buffs.clear()
	has_acted_round = false
	_sync_buff_fields()
	_update_view()


## 유닛을 적 몬스터(Dictionary) 데이터로 초기화합니다.
func setup_as_monster(mon: Dictionary) -> void:
	is_ally = false
	monster_data = mon
	monster_id = str(mon.get("id", ""))
	grid_cell = mon.get("grid_cell", Vector2i.ZERO)
	visual_scale = float(mon.get("visual_scale", 1.0))
	can_attack = bool(mon.get("can_attack", true))
	is_enraged = bool(mon.get("enraged", false))
	boss_phase = int(mon.get("phase", 1))
	active_buffs.clear()
	has_acted_round = false
	atk_buff_ratio = 0.0
	unit_name = mon.get("name", "몬스터")
	max_hp = mon.get("max_hp", 50)
	current_hp = mon.get("hp", 50)
	current_stress = 0
	attack_power = mon.get("attack", 10)
	base_spd = int(mon.get("speed", _default_monster_spd(monster_id)))
	category_job = str(mon.get("role", "어둠의 권속"))
	if _shadow != null and visual_scale > 1.1:
		_shadow.scale = Vector2(minf(1.85, visual_scale * 0.95), minf(1.4, visual_scale * 0.8))
		_shadow.position = Vector2(55.0 * (1.0 - _shadow.scale.x), 158.0 * (1.0 - _shadow.scale.y))
	_sync_buff_fields()
	_update_view()


## 몬스터 ID별 기본 속도(SPD)를 반환합니다.
static func _default_monster_spd(m_id: String) -> int:
	match m_id:
		MonsterDb.ID_SHADOW_HOUND:
			return 8
		MonsterDb.ID_GOLDFANG_WOLF_LORD:
			return 7
		MonsterDb.ID_FENRIR_WARCHIEF:
			return 6
		MonsterDb.ID_ANCIENT_WOLF_TOTEM:
			return 1
		_:
			return 5


## 버프/디버프를 즉시 적용합니다. 동일 이름 효과가 있으면 지속 라운드를 갱신합니다.
func add_buff(buff_name: String, stat: String, value: float, turns: int) -> void:
	if is_dead or turns <= 0:
		return
	for b in active_buffs:
		if str(b.get("name", "")) == buff_name and str(b.get("stat", "")) == stat:
			b["value"] = value
			b["turns"] = maxi(int(b.get("turns", 0)), turns)
			_sync_buff_fields()
			_update_view()
			return
	active_buffs.append({
		"name": buff_name,
		"stat": stat,
		"value": value,
		"turns": turns,
	})
	_sync_buff_fields()
	_update_view()


## 지정 스탯("ATK", "PROT", "SPD", "CRIT", "BLEED" 등)에 적용 중인 버프/디버프 합계를 반환합니다.
func get_stat_buff(stat: String) -> float:
	var total: float = 0.0
	for b in active_buffs:
		if str(b.get("stat", "")) == stat:
			total += float(b.get("value", 0.0))
	return total


## 버프/디버프가 반영된 현재 실효 속도(SPD)를 반환합니다.
func get_effective_spd() -> int:
	var spd_base: int = merc_data.get_spd() if (is_ally and merc_data != null) else base_spd
	return maxi(1, spd_base + int(round(get_stat_buff("SPD"))))


## 라운드 종료 시 모든 버프/디버프 지속 라운드를 1 감소시키고 만료된 항목을 제거합니다.
func tick_round_buffs() -> Array[String]:
	var expired: Array[String] = []
	var remaining: Array[Dictionary] = []
	for b in active_buffs:
		var next_turns: int = int(b.get("turns", 0)) - 1
		if next_turns > 0:
			b["turns"] = next_turns
			remaining.append(b)
		else:
			expired.append(str(b.get("name", "")))
	active_buffs = remaining
	_sync_buff_fields()
	_update_view()
	return expired


## active_buffs 목록을 기존 전투 필드(atk_buff_ratio, bleed_turns, bleed_damage)와 동기화합니다.
func _sync_buff_fields() -> void:
	var atk_pct: float = 0.0
	var b_turns: int = 0
	var b_dmg: int = 0
	for b in active_buffs:
		var st: String = str(b.get("stat", ""))
		if st == "ATK":
			atk_pct += float(b.get("value", 0.0)) / 100.0
		elif st == "BLEED":
			b_turns = maxi(b_turns, int(b.get("turns", 0)))
			b_dmg = maxi(b_dmg, absi(int(round(float(b.get("value", 0.0))))))
	atk_buff_ratio = atk_pct
	bleed_turns = b_turns
	bleed_damage = b_dmg


## 유닛 머리 위에 상태 변화(광폭화, 포효, 출혈, 토템 보호 등) 플로팅 텍스트를 띄웁니다.
func show_status_popup(text: String, color: Color) -> void:
	if not is_inside_tree():
		return
	var ft: FloatingText = null
	if floating_text_pool != null:
		ft = floating_text_pool.acquire() as FloatingText
		ft.on_finished = func(n: Node): floating_text_pool.release(n)
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	ft.popup(text, color, global_position + Vector2(size.x * 0.5, 8.0), false)


## 대상 유닛에 출혈(DoT) 상태를 부여하거나 남은 턴·피해량을 갱신합니다.
func apply_bleed(turns: int, dmg: int) -> void:
	if is_dead or turns <= 0 or dmg <= 0:
		return
	var next_dmg: int = maxi(bleed_damage, dmg)
	add_buff("출혈", "BLEED", -float(next_dmg), turns)
	show_status_popup("🩸 출혈 (%d라운드)" % bleed_turns, Color("d93838"))


## 라운드 시작 시 출혈 지속 피해를 1회 정산하고 실제 입힌 피해량을 반환합니다.
## 지속시간 감소는 라운드 종료 시 tick_round_buffs()에서 일괄 처리합니다.
func tick_bleed() -> int:
	if is_dead or bleed_turns <= 0 or bleed_damage <= 0:
		return 0
	var dmg: int = bleed_damage
	play_take_damage(dmg, false, "bleed")
	if is_ally and merc_data != null:
		merc_data.hp = current_hp
	return dmg


## 외부에서 전달받은 커스텀 텍스처(스프라이트)를 적용합니다.
func set_sprite_texture(tex: Texture2D) -> void:
	if _sprite_rect:
		_sprite_rect.texture = tex
		_sprite_rect.visible = tex != null
		if _unit_shape:
			_unit_shape.visible = tex == null


## 유닛의 UI 노드 트리와 고딕 시각 컴포넌트들을 빌드합니다.
func _build_ui() -> void:
	for c in get_children():
		c.queue_free()

	_visual_root = Control.new()
	_visual_root.set_anchors_preset(PRESET_FULL_RECT)
	_visual_root.mouse_filter = MOUSE_FILTER_PASS
	add_child(_visual_root)

	# 1. 발밑 그림자 (타원형 다크 섀도우)
	_shadow = Polygon2D.new()
	_shadow.color = Color(0, 0, 0, 0.65)
	var shadow_points := PackedVector2Array()
	var cx := 55.0
	var cy := 158.0
	for i in 16:
		var rad := i * (PI * 2.0 / 16.0)
		shadow_points.append(Vector2(cx + cos(rad) * 40.0, cy + sin(rad) * 14.0))
	_shadow.polygon = shadow_points
	_visual_root.add_child(_shadow)

	# 2. 발밑 액티브 턴 후광 링 (Ground Active Aura)
	_build_ground_active_aura()

	# 3. 발밑 타겟 선택 브래킷 (Ground Target Bracket `[   ]`)
	_build_ground_target_bracket()

	# 4. 캐릭터 그래픽 노드 (도형 플레이스홀더)
	_unit_shape = Control.new()
	_unit_shape.position = Vector2(0, 20)
	_unit_shape.size = Vector2(110, 140)
	_unit_shape.mouse_filter = MOUSE_FILTER_PASS
	_visual_root.add_child(_unit_shape)

	# 5. 스프라이트 이미지 슬롯 (추후 에셋 교체용)
	_sprite_rect = TextureRect.new()
	_sprite_rect.position = Vector2(10, 20)
	_sprite_rect.size = Vector2(90, 140)
	_sprite_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite_rect.visible = false
	_visual_root.add_child(_sprite_rect)

	# 6. 머리 위 고딕 가시관 액티브 마커 (Iron Crown / Radiant Spike Halo)
	_build_head_turn_marker()

	# 7. 머리 위 타겟 조준 마커 (Crosshair / Reticle)
	_build_head_target_marker()

	# 8. 하단 다키스트 던전 스타일 상태창 (이름, 체력바, 스트레스 핍)
	_build_status_panel()


## 발밑에 표시되는 현재 턴 황금빛 룬 후광 원형 링을 생성합니다.
func _build_ground_active_aura() -> void:
	_ground_active_aura = Node2D.new()
	_ground_active_aura.visible = false
	_ground_active_aura.position = Vector2(55, 158)
	_visual_root.add_child(_ground_active_aura)

	# 외부 룬 원형
	var outer_ring := Line2D.new()
	outer_ring.width = 2.0
	outer_ring.default_color = Color("d4af37") # 황금빛
	var ring_pts := PackedVector2Array()
	for i in 25:
		var rad := i * (PI * 2.0 / 24.0)
		ring_pts.append(Vector2(cos(rad) * 44.0, sin(rad) * 15.0))
	outer_ring.points = ring_pts
	_ground_active_aura.add_child(outer_ring)

	# 내부 은은한 글로우 채움
	var inner_fill := Polygon2D.new()
	inner_fill.color = Color(0.83, 0.68, 0.21, 0.18)
	var fill_pts := PackedVector2Array()
	for i in 16:
		var rad := i * (PI * 2.0 / 16.0)
		fill_pts.append(Vector2(cos(rad) * 40.0, sin(rad) * 13.0))
	inner_fill.polygon = fill_pts
	_ground_active_aura.add_child(inner_fill)

	# 4방향 고딕 황금 가시 눈금
	for deg: float in [0.0, 90.0, 180.0, 270.0]:
		var rad: float = deg_to_rad(deg)
		var tick := Line2D.new()
		tick.width = 2.0
		tick.default_color = Color("fff0a0")
		var p1 := Vector2(cos(rad) * 36.0, sin(rad) * 12.0)
		var p2 := Vector2(cos(rad) * 48.0, sin(rad) * 17.0)
		tick.points = PackedVector2Array([p1, p2])
		_ground_active_aura.add_child(tick)


## 다키스트 던전 특유의 발밑 타겟 괄호 브래킷 `[   ]` 마커를 생성합니다.
func _build_ground_target_bracket() -> void:
	_ground_target_bracket = Node2D.new()
	_ground_target_bracket.visible = false
	_ground_target_bracket.position = Vector2(55, 158)
	_visual_root.add_child(_ground_target_bracket)

	var bracket_color := Color("ff3333") # 타겟 붉은색

	# 좌측 괄호 `[`
	var left_bracket := Line2D.new()
	left_bracket.width = 2.5
	left_bracket.default_color = bracket_color
	left_bracket.points = PackedVector2Array([
		Vector2(-35, -8), Vector2(-46, -8), Vector2(-46, 8), Vector2(-35, 8)
	])
	_ground_target_bracket.add_child(left_bracket)

	# 우측 괄호 `]`
	var right_bracket := Line2D.new()
	right_bracket.width = 2.5
	right_bracket.default_color = bracket_color
	right_bracket.points = PackedVector2Array([
		Vector2(35, -8), Vector2(46, -8), Vector2(46, 8), Vector2(35, 8)
	])
	_ground_target_bracket.add_child(right_bracket)


## 머리 위에 위치하는 다키스트 던전 시그니처 가시관/햇살 룬 엠블럼을 생성합니다.
func _build_head_turn_marker() -> void:
	_head_turn_marker = Node2D.new()
	_head_turn_marker.position = Vector2(55, 12)
	_head_turn_marker.visible = false
	_visual_root.add_child(_head_turn_marker)

	# 1) 중앙 철제 링
	var ring := Line2D.new()
	ring.width = 2.2
	ring.default_color = Color("f5cf47") # 밝은 황금색
	var ring_pts := PackedVector2Array()
	for i in 17:
		var rad := i * (PI * 2.0 / 16.0)
		ring_pts.append(Vector2(cos(rad) * 11.0, sin(rad) * 11.0))
	ring.points = ring_pts
	_head_turn_marker.add_child(ring)

	# 2) 7방향 방사형 고딕 가시 스파이크 (Darkest Dungeon Iron Crown 형태)
	var angles: Array[float] = [-135.0, -90.0, -45.0, 0.0, 45.0, 90.0, 135.0, 180.0]
	for a in angles:
		var rad := deg_to_rad(a)
		var spike := Line2D.new()
		spike.width = 2.0
		spike.default_color = Color("fff5a6")
		var p1 := Vector2(cos(rad) * 11.0, sin(rad) * 11.0)
		var p2 := Vector2(cos(rad) * 18.0, sin(rad) * 18.0)
		spike.points = PackedVector2Array([p1, p2])
		_head_turn_marker.add_child(spike)

	# 3) 중앙 고딕 다이아몬드 코어
	var core := Polygon2D.new()
	core.color = Color("ffea75")
	core.polygon = PackedVector2Array([
		Vector2(0, -5), Vector2(4, 0), Vector2(0, 5), Vector2(-4, 0)
	])
	_head_turn_marker.add_child(core)


## 머리 위에 위치하는 타겟 조준용 고딕 크로스헤어 마커를 생성합니다.
func _build_head_target_marker() -> void:
	_head_target_marker = Node2D.new()
	_head_target_marker.position = Vector2(55, 12)
	_head_target_marker.visible = false
	_visual_root.add_child(_head_target_marker)

	# 날카로운 붉은색 역삼각형 및 크로스헤어
	var tri := Polygon2D.new()
	tri.color = Color("ff2e2e")
	tri.polygon = PackedVector2Array([
		Vector2(-9, -8), Vector2(9, -8), Vector2(0, 6)
	])
	_head_target_marker.add_child(tri)

	# 크로스 십자 가시선
	var cross_v := Line2D.new()
	cross_v.width = 1.8
	cross_v.default_color = Color("ffffff")
	cross_v.points = PackedVector2Array([Vector2(0, -14), Vector2(0, 10)])
	_head_target_marker.add_child(cross_v)

	var cross_h := Line2D.new()
	cross_h.width = 1.8
	cross_h.default_color = Color("ffffff")
	cross_h.points = PackedVector2Array([Vector2(-12, -4), Vector2(12, -4)])
	_head_target_marker.add_child(cross_h)


## 하단 다키스트 던전 스타일 상태창 (이름, 체력바, 스트레스 핍)을 구축합니다.
func _build_status_panel() -> void:
	_status_box = VBoxContainer.new()
	_status_box.position = Vector2(0, 166)
	_status_box.size = Vector2(110, 36)
	_status_box.add_theme_constant_override("separation", 2)
	_status_box.mouse_filter = MOUSE_FILTER_IGNORE
	_visual_root.add_child(_status_box)

	# 1. 캐릭터 이름 라벨 (아트 바이블 UX 가독성 기준: 11px + 2px 먹선 외곽선)
	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 11)
	_name_label.add_theme_color_override("font_color", UiKit.WHITE)
	_name_label.add_theme_color_override("font_outline_color", Color("0c0a09"))
	_name_label.add_theme_constant_override("outline_size", 2)
	_status_box.add_child(_name_label)

	# 2. 다키스트 던전 스타일 체력바 (다크 철제 외곽 프레임 + 핏빛 그라데이션)
	_hp_frame = PanelContainer.new()
	_hp_frame.custom_minimum_size = Vector2(106, 9)
	_hp_frame.size_flags_horizontal = SIZE_SHRINK_CENTER
	_hp_frame.mouse_filter = MOUSE_FILTER_IGNORE

	var frame_sb := StyleBoxFlat.new()
	frame_sb.bg_color = Color("0d0b09") # 암흑 바탕
	frame_sb.border_color = Color("383025") # 고딕 흑철/황동 테두리
	frame_sb.set_border_width_all(1)
	frame_sb.set_corner_radius_all(1)
	_hp_frame.add_theme_stylebox_override("panel", frame_sb)
	_status_box.add_child(_hp_frame)

	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(104, 7)
	_hp_bar.size_flags_horizontal = SIZE_EXPAND_FILL
	_hp_bar.size_flags_vertical = SIZE_EXPAND_FILL
	_hp_bar.show_percentage = false
	_hp_bar.mouse_filter = MOUSE_FILTER_IGNORE

	var hp_bg := StyleBoxFlat.new()
	hp_bg.bg_color = Color("150909") # 핏빛 음영 배경
	_hp_bar.add_theme_stylebox_override("background", hp_bg)
	_hp_frame.add_child(_hp_bar)

	# 체력바 위/아래 HP 수치 라벨 (아트 바이블 UX 가독성 기준: 10px + 2px 먹선 외곽선)
	_hp_label = Label.new()
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.add_theme_font_size_override("font_size", 10)
	_hp_label.add_theme_color_override("font_color", UiKit.TEXT)
	_hp_label.add_theme_color_override("font_outline_color", Color("0c0a09"))
	_hp_label.add_theme_constant_override("outline_size", 2)
	_status_box.add_child(_hp_label)

	# 3. 10칸 분할 스트레스 핍 (Stress Pips 게이지: 아군 전용)
	_stress_box = HBoxContainer.new()
	_stress_box.custom_minimum_size = Vector2(106, 6)
	_stress_box.size_flags_horizontal = SIZE_SHRINK_CENTER
	_stress_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_stress_box.add_theme_constant_override("separation", 2)
	_stress_box.mouse_filter = MOUSE_FILTER_IGNORE
	_status_box.add_child(_stress_box)

	_stress_pips.clear()
	for i in 10:
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2(8, 5)
		pip.mouse_filter = MOUSE_FILTER_IGNORE
		_stress_box.add_child(pip)
		_stress_pips.append(pip)


## 10칸 분할 스트레스 핍의 시각 상태를 갱신합니다. (UiKit.style 캐시 재사용으로 StyleBoxFlat 할당 방지)
func _update_stress_pips() -> void:
	if not is_ally:
		_stress_box.visible = false
		return

	_stress_box.visible = true
	var filled_pips := clampi(int(current_stress / 10), 0, 10)
	var fill_sb: StyleBoxFlat
	if current_stress >= 100:
		fill_sb = UiKit.style(Color("ff2b2b"), Color("ffffff"), 1, 1, 0, 0)
	elif current_stress >= 70:
		fill_sb = UiKit.style(Color("f5a623"), Color("ffd280"), 1, 1, 0, 0)
	else:
		fill_sb = UiKit.style(Color("ede8d8"), Color("ffffff"), 1, 1, 0, 0)
	var empty_sb := UiKit.style(Color("141210"), Color("2c2620"), 1, 1, 0, 0)

	for i in 10:
		var pip: Panel = _stress_pips[i]
		pip.add_theme_stylebox_override("panel", fill_sb if i < filled_pips else empty_sb)


## 현재 체력, 스트레스, 상태에 맞춰 UI를 갱신합니다 (외형은 최초 1회만 구축해 피격 시 노드 재생성 폭풍 차단).
func _update_view() -> void:
	var badge := ""
	if bleed_turns > 0:
		badge += " 🩸%d" % bleed_turns
	var buff_cnt: int = 0
	for b in active_buffs:
		if str(b.get("stat", "")) != "BLEED":
			buff_cnt += 1
	if buff_cnt > 0:
		badge += " ✦%d" % buff_cnt
	if is_enraged:
		badge += " 💢"
	_name_label.text = unit_name
	_hp_label.text = "%d / %d%s" % [current_hp, max_hp, badge]
	_hp_bar.max_value = maxi(max_hp, 1)
	_hp_bar.value = clampi(current_hp, 0, max_hp)

	var hp_ratio := float(current_hp) / float(maxi(max_hp, 1))
	if is_ally:
		var fill_col: Color
		if hp_ratio > 0.6:
			fill_col = UiKit.GREEN
		elif hp_ratio > 0.3:
			fill_col = UiKit.GOLD
		else:
			fill_col = UiKit.RED
		_hp_bar.add_theme_stylebox_override("fill", UiKit.style(fill_col, Color.TRANSPARENT, 1, 0, 0, 0))
	else:
		# 적 체력바는 사선 해칭 텍스처로 아군 실선 바와 이중 부호화(색맹 안전성)
		if ResourceLoader.exists(UiKit.UI_HP_HATCH):
			_hp_bar.add_theme_stylebox_override("fill", UiKit.style_texture(UiKit.UI_HP_HATCH, 0, 0, 0))
		else:
			_hp_bar.add_theme_stylebox_override("fill", UiKit.style(UiKit.RED, Color.TRANSPARENT, 1, 0, 0, 0))

	_update_stress_pips()

	if current_hp <= 0 and not is_dead:
		_on_death()

	if _unit_shape.get_child_count() == 0:
		_draw_placeholder()


## 아군 유닛의 스트레스를 증가시키고 시각 효과를 연출합니다.
func add_stress(amount: int) -> void:
	if not is_ally or is_dead:
		return
	current_stress = clamp(current_stress + amount, 0, max_stress)
	if merc_data != null:
		merc_data.stress = current_stress
	_update_stress_pips()

	# 스트레스 플로팅 텍스트 팝업 (검은색/보라색 텍스트)
	var ft: FloatingText = null
	if floating_text_pool != null:
		ft = floating_text_pool.acquire() as FloatingText
		ft.on_finished = func(n: Node): floating_text_pool.release(n)
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	ft.popup("+%d 스트레스" % amount, Color("d154ec"), global_position + Vector2(size.x * 0.5, 0), false)


## 아군 유닛의 스트레스를 회복시키고 시각 효과를 연출합니다.
func heal_stress(amount: int) -> void:
	if not is_ally or is_dead:
		return
	current_stress = clamp(current_stress - amount, 0, max_stress)
	if merc_data != null:
		merc_data.stress = current_stress
	_update_stress_pips()

	# 스트레스 해소 플로팅 텍스트 팝업 (하늘색/청록색 텍스트)
	var ft: FloatingText = null
	if floating_text_pool != null:
		ft = floating_text_pool.acquire() as FloatingText
		ft.on_finished = func(n: Node): floating_text_pool.release(n)
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	ft.popup("-%d 스트레스" % amount, Color("4cd9c0"), global_position + Vector2(size.x * 0.5, 0), false)


## 타겟 선택 여부를 전환하며 발밑 브래킷 및 머리 위 조준 마커를 제어합니다.
func set_target_selected(selected: bool) -> void:
	is_target_selected = selected
	_head_target_marker.visible = selected
	_ground_target_bracket.visible = selected or is_valid_target

	if _target_halo_tween and _target_halo_tween.is_valid():
		_target_halo_tween.kill()

	if selected:
		modulate = Color(1.2, 1.08, 1.08)
		# 조준 마커 펄스 애니메이션
		_target_halo_tween = create_tween().set_loops()
		_target_halo_tween.tween_property(_head_target_marker, "scale", Vector2(1.15, 1.15), 0.35).set_trans(Tween.TRANS_SINE)
		_target_halo_tween.tween_property(_head_target_marker, "scale", Vector2(0.95, 0.95), 0.35).set_trans(Tween.TRANS_SINE)
	else:
		_head_target_marker.scale = Vector2(1.0, 1.0)
		if is_dead:
			modulate = Color(0.4, 0.4, 0.4, 0.5)
		elif is_valid_target:
			modulate = Color(1.18, 1.12, 0.95)
		else:
			modulate = Color.WHITE


## 3단계 대상 선택 시 유효 타겟 하이라이트 상태를 전환합니다.
func set_valid_target(valid: bool) -> void:
	is_valid_target = valid and not is_dead
	_ground_target_bracket.visible = is_target_selected or is_valid_target
	if is_dead:
		return
	if is_valid_target:
		modulate = Color(1.22, 1.12, 0.92) if not is_target_selected else Color(1.28, 1.1, 1.05)
	elif not is_target_selected:
		modulate = Color.WHITE


## 턴 소비 완료 시 흑백(Grayscale), 미소비 시 컬러로 스프라이트 표시를 전환합니다.
func set_turn_consumed(consumed: bool) -> void:
	has_acted_round = consumed
	var mat: ShaderMaterial = _get_grayscale_material() if (consumed and not is_dead) else null
	if _sprite_rect != null:
		_sprite_rect.material = mat
	if _unit_shape != null:
		for child in _unit_shape.get_children():
			if child is CanvasItem:
				(child as CanvasItem).material = mat


## 흑백 전환용 공유 CanvasItem 셰이더 머티리얼을 지연 생성해 반환합니다.
static func _get_grayscale_material() -> ShaderMaterial:
	if _grayscale_mat == null:
		var sh := Shader.new()
		sh.code = """
shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV) * COLOR;
	float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(vec3(g * 0.78), c.a);
}
"""
		_grayscale_mat = ShaderMaterial.new()
		_grayscale_mat.shader = sh
	return _grayscale_mat


## 현재 턴 활성화 상태(한 발 전진, 머리 위 가시관 후광, 발밑 황금 룬 링)를 제어합니다.
func set_active_turn(active: bool) -> void:
	is_active_turn = active
	_head_turn_marker.visible = active
	_ground_active_aura.visible = active

	if _turn_halo_tween and _turn_halo_tween.is_valid():
		_turn_halo_tween.kill()

	if active:
		# 가시관 상하 부유 및 맥동 애니메이션
		_turn_halo_tween = create_tween().set_loops()
		_turn_halo_tween.tween_property(_head_turn_marker, "position:y", 6.0, 0.5).set_trans(Tween.TRANS_SINE)
		_turn_halo_tween.tween_property(_head_turn_marker, "position:y", 12.0, 0.5).set_trans(Tween.TRANS_SINE)
	else:
		_head_turn_marker.position.y = 12.0

	var target_x: float = base_position.x + (24.0 if is_ally else -24.0)
	var final_x: float = target_x if active else base_position.x

	if is_inside_tree():
		var tween := create_tween()
		tween.tween_property(self, "position:x", final_x, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		position.x = final_x


## 유닛의 대기 호흡 모션 (유닛별 랜덤 위상 및 주기 편차로 자연스러운 호흡 연출)을 시작합니다.
func _start_idle_motion() -> void:
	if not is_inside_tree() or is_dead:
		return
	if _idle_tween and _idle_tween.is_valid():
		_idle_tween.kill()
	var dur: float = randf_range(1.10, 1.38)
	var phase_delay: float = randf_range(0.0, 0.85)
	_idle_tween = create_tween()
	_idle_tween.tween_interval(phase_delay)
	_idle_tween.tween_callback(func():
		if not is_instance_valid(self) or not is_inside_tree() or is_dead:
			return
		_idle_tween = create_tween().set_loops()
		_idle_tween.tween_property(_visual_root, "scale", Vector2(1.01, 0.965), dur).set_trans(Tween.TRANS_SINE)
		_idle_tween.tween_property(_visual_root, "scale", Vector2(1.0, 1.0), dur).set_trans(Tween.TRANS_SINE)
	)


## 아군/적군 도트 스프라이트(TextureRect/Sprite2D)를 우선 적용하고, 없을 경우 고딕 실루엣으로 폴백한다.
func _draw_placeholder() -> void:
	for c in _unit_shape.get_children():
		c.queue_free()
	_anim_sprite = null
	_anim_frame_count = 0

	var base_color: Color = UiKit.GOLD if is_ally else Color("9a3838")
	if is_ally and merc_data != null:
		base_color = JobDb.category_color(merc_data.category)

	# 1) 베이스 플랫폼 (발밑 그림자 타원)
	var base_ring := Polygon2D.new()
	base_ring.color = Color(0, 0, 0, 0.45)
	base_ring.polygon = PackedVector2Array([
		Vector2(25, 138), Vector2(85, 138), Vector2(92, 145),
		Vector2(85, 151), Vector2(25, 151), Vector2(18, 145)
	])
	_unit_shape.add_child(base_ring)

	if is_ally:
		var cat := merc_data.category if merc_data != null else "전사"
		var p := str(JobDb.visual_spec(cat).get("hero_sprite", ""))
		var tex := UiKit.get_cached_texture(p)
		if tex != null:
			_attach_crisp_sprite(tex, false)
			return
		_draw_ally_silhouette(base_color)
	else:
		# 수인 전용 스프라이트 우선 적용, 미등록 몬스터는 기존 4종으로 폴백
		var sprite_override := str(monster_data.get("sprite", ""))
		var key := monster_id if not monster_id.is_empty() else unit_name
		var m_tex := _get_cached_tex(mob_sprite_path(key, sprite_override))
		if m_tex != null:
			_attach_crisp_sprite(m_tex, false, visual_scale)
			return
		_draw_monster_silhouette(base_color)


## 몬스터 ID·이름·명시 경로를 기준으로 전용 스프라이트 경로를 반환한다.
static func mob_sprite_path(mob_name_or_id: String, sprite_override: String = "") -> String:
	if not sprite_override.is_empty() and ResourceLoader.exists(sprite_override):
		return sprite_override
	var db_path := MonsterDb.sprite_path_for(mob_name_or_id)
	if not db_path.is_empty() and ResourceLoader.exists(db_path):
		return db_path
	if mob_name_or_id.contains("섀도우 하운드"):
		return MonsterDb.sprite_path_for(MonsterDb.ID_SHADOW_HOUND)
	if mob_name_or_id.contains("아이언클로 버서커"):
		return MonsterDb.sprite_path_for(MonsterDb.ID_IRONCLAW_BERSERKER)
	if mob_name_or_id.contains("펜리르 워치프"):
		return MonsterDb.sprite_path_for(MonsterDb.ID_FENRIR_WARCHIEF)
	if mob_name_or_id.contains("베오울프 골드팽"):
		return MonsterDb.sprite_path_for(MonsterDb.ID_GOLDFANG_WOLF_LORD)
	if mob_name_or_id.contains("고대 늑대 토템"):
		return MonsterDb.sprite_path_for(MonsterDb.ID_ANCIENT_WOLF_TOTEM)
	var mob_keys := ["mob_skeleton", "mob_cultist", "mob_eldritch", "mob_wraith"]
	return "res://assets/sprites/characters/%s.png" % mob_keys[absi(mob_name_or_id.hash()) % mob_keys.size()]


func _get_cached_tex(path: String) -> Texture2D:
	if _sprite_tex_cache.has(path):
		return _sprite_tex_cache[path]
	var tex: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_sprite_tex_cache[path] = tex
	return tex


func _attach_crisp_sprite(tex: Texture2D, flip_h: bool = false, size_scale: float = 1.0) -> void:
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sp.flip_h = flip_h
	# 유닛 표준 발 위치 (55, 146) 정렬 및 크기 배율(1.0x / 1.3x / 1.8x) 반영
	var target_h := 130.0 * maxf(0.5, size_scale)
	var sc := target_h / maxf(1.0, float(tex.get_height()))
	sp.scale = Vector2(sc, sc)
	sp.position = Vector2(55.0, 146.0 - float(tex.get_height()) * sc * 0.5)
	_unit_shape.add_child(sp)


func _attach_animated_sheet(tex: Texture2D, frame_cnt: int, flip_h: bool = false, scale_mult: float = 1.0) -> void:
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sp.hframes = frame_cnt
	sp.frame = 0
	sp.flip_h = flip_h
	var fh := float(tex.get_height())
	var sc := (105.0 * scale_mult) / maxf(1.0, fh)
	sp.scale = Vector2(sc, sc)
	sp.position = Vector2(55.0, 146.0 - fh * sc * 0.5)
	_unit_shape.add_child(sp)
	_anim_sprite = sp
	_anim_frame_count = frame_cnt
	set_process(true)


func _process(delta: float) -> void:
	if _anim_sprite != null and is_instance_valid(_anim_sprite) and _anim_frame_count > 0:
		_anim_acc += delta * _anim_fps
		_anim_sprite.frame = int(_anim_acc) % _anim_frame_count


## 아군 고딕 실루엣 드로잉 (다키스트 던전 1 스타일: 짙은 블랙 섀도우, 가려진 눈, 고대비 잉크 펜화)
func _draw_ally_silhouette(accent: Color) -> void:
	var cat := merc_data.category if merc_data != null else "전사"

	# 1. 망토 / 코트 (휘날리는 짙은 고딕 실루엣)
	var cloak := Polygon2D.new()
	cloak.color = Color("141116")
	cloak.polygon = PackedVector2Array([
		Vector2(32, 42), Vector2(78, 42), Vector2(88, 132), Vector2(65, 126), Vector2(20, 132)
	])
	_unit_shape.add_child(cloak)

	# 망토 주름 라인
	var cloak_line := Line2D.new()
	cloak_line.width = 2.0
	cloak_line.default_color = Color("08060a")
	cloak_line.points = PackedVector2Array([Vector2(36, 50), Vector2(28, 120)])
	_unit_shape.add_child(cloak_line)

	# 2. 갑옷 / 흉갑 및 가죽 서콧
	var armor := Polygon2D.new()
	armor.color = Color("2e2a34") if cat == "전사" else Color("221820")
	armor.polygon = PackedVector2Array([
		Vector2(36, 46), Vector2(74, 46), Vector2(70, 96), Vector2(40, 96)
	])
	_unit_shape.add_child(armor)

	# 견갑 (어깨 아머)
	for side: float in [-1.0, 1.0]:
		var pauldron := Polygon2D.new()
		pauldron.color = Color("44404e")
		var px: float = 55.0 + side * 22.0
		pauldron.polygon = PackedVector2Array([
			Vector2(px - 10, 42), Vector2(px + 10, 42), Vector2(px + 8, 62), Vector2(px - 8, 62)
		])
		_unit_shape.add_child(pauldron)

	# 3. 직업별 다키스트 던전 시그니처 페이스 & 헤드기어 (눈이 섀도우에 완전히 가려짐!)
	match cat:
		"전사":
			# 성전사: 풀페이스 철제 헬름, 검은색 T자형 바이저 슬릿
			var helm := Polygon2D.new()
			helm.color = Color("4a505e")
			helm.polygon = PackedVector2Array([
				Vector2(42, 18), Vector2(68, 18), Vector2(70, 44), Vector2(55, 52), Vector2(40, 44)
			])
			_unit_shape.add_child(helm)
			# T자 슬릿 섀도우
			var slit := Line2D.new()
			slit.width = 3.5
			slit.default_color = Color("060608")
			slit.points = PackedVector2Array([Vector2(46, 32), Vector2(64, 32)])
			_unit_shape.add_child(slit)
			var slit_v := Line2D.new()
			slit_v.width = 3.5
			slit_v.default_color = Color("060608")
			slit_v.points = PackedVector2Array([Vector2(55, 32), Vector2(55, 48)])
			_unit_shape.add_child(slit_v)

		"마법사", "성직자":
			# 사제/마법사: 깊은 로브 후드, 챙 그늘에 가려진 칠흑의 얼굴, 금빛 십자가
			var hood := Polygon2D.new()
			hood.color = Color("28182a")
			hood.polygon = PackedVector2Array([
				Vector2(55, 10), Vector2(74, 46), Vector2(36, 46)
			])
			_unit_shape.add_child(hood)
			# 후드 내부 칠흑 섀도우
			var shadow_face := Polygon2D.new()
			shadow_face.color = Color("08050a")
			shadow_face.polygon = PackedVector2Array([
				Vector2(55, 20), Vector2(68, 44), Vector2(42, 44)
			])
			_unit_shape.add_child(shadow_face)

		"레인저", "도적":
			# 도굴꾼/현상금 사냥꾼: 챙 넓은 모자, 복면, 날카로운 실루엣
			var hat := Polygon2D.new()
			hat.color = Color("221814")
			hat.polygon = PackedVector2Array([
				Vector2(30, 26), Vector2(80, 22), Vector2(68, 12), Vector2(42, 14)
			])
			_unit_shape.add_child(hat)
			var mask := Polygon2D.new()
			mask.color = Color("14100c")
			mask.polygon = PackedVector2Array([
				Vector2(44, 32), Vector2(66, 32), Vector2(55, 48)
			])
			_unit_shape.add_child(mask)

		_:
			var head_default := Polygon2D.new()
			head_default.color = Color("38323a")
			head_default.polygon = PackedVector2Array([
				Vector2(44, 20), Vector2(66, 20), Vector2(68, 46), Vector2(42, 46)
			])
			_unit_shape.add_child(head_default)

	# 4. 직업별 다키스트 던전 상징 무기 드로잉 (은빛 날, 피 묻은 엣지, 묵직한 메이스)
	match cat:
		"전사":
			# 거대한 흑철 그레이트소드 (양손 대검)
			var sword_blade := Polygon2D.new()
			sword_blade.color = Color("c8d0da")
			sword_blade.polygon = PackedVector2Array([
				Vector2(78, 14), Vector2(86, 14), Vector2(84, 115), Vector2(80, 115)
			])
			_unit_shape.add_child(sword_blade)
			# 칼날 중앙 핏빛/하이라이트 엣지
			var sword_line := Line2D.new()
			sword_line.width = 1.5
			sword_line.default_color = Color("ffffff")
			sword_line.points = PackedVector2Array([Vector2(82, 14), Vector2(82, 115)])
			_unit_shape.add_child(sword_line)
			# 코등이
			var cross := Line2D.new()
			cross.width = 4.5
			cross.default_color = Color("d4af37")
			cross.points = PackedVector2Array([Vector2(72, 86), Vector2(92, 86)])
			_unit_shape.add_child(cross)

		"마법사":
			# 비전 지팡이와 이글거리는 룬 구체
			var staff := Line2D.new()
			staff.width = 4.0
			staff.default_color = Color("3c2418")
			staff.points = PackedVector2Array([Vector2(82, 18), Vector2(82, 125)])
			_unit_shape.add_child(staff)
			var rune_orb := Polygon2D.new()
			rune_orb.color = Color("b844ff")
			rune_orb.polygon = PackedVector2Array([
				Vector2(82, 10), Vector2(89, 17), Vector2(82, 24), Vector2(75, 17)
			])
			_unit_shape.add_child(rune_orb)

		"성직자":
			# 성스러운 철제 플랜지 메이스 (Mace)
			var mace_handle := Line2D.new()
			mace_handle.width = 3.5
			mace_handle.default_color = Color("443022")
			mace_handle.points = PackedVector2Array([Vector2(80, 40), Vector2(80, 110)])
			_unit_shape.add_child(mace_handle)
			var mace_head := Polygon2D.new()
			mace_head.color = Color("8c94a4")
			mace_head.polygon = PackedVector2Array([
				Vector2(74, 30), Vector2(86, 30), Vector2(88, 52), Vector2(72, 52)
			])
			_unit_shape.add_child(mace_head)

		"레인저", "도적":
			# 도굴용 피켈 곡괭이 / 쇠뇌 활
			var bow := Line2D.new()
			bow.width = 3.0
			bow.default_color = Color("5c3c24")
			bow.points = PackedVector2Array([
				Vector2(26, 30), Vector2(16, 75), Vector2(26, 120)
			])
			_unit_shape.add_child(bow)


## 적 몬스터 실루엣 드로잉 (다키스트 던전 스타일: 해골, 촉수 괴수, 깊은 블랙 섀도우)
func _draw_monster_silhouette(accent: Color) -> void:
	# 1. 흉측한 괴수 몸통 실루엣
	var body := Polygon2D.new()
	body.color = Color("181014")
	body.polygon = PackedVector2Array([
		Vector2(55, 24), Vector2(88, 55), Vector2(84, 132), Vector2(26, 132), Vector2(22, 55)
	])
	_unit_shape.add_child(body)

	# 2. 늑골/해골 뼈마디 음영
	for row in range(4):
		var rib := Line2D.new()
		rib.width = 2.5
		rib.default_color = Color("382e36")
		var ry := 65.0 + row * 14.0
		rib.points = PackedVector2Array([Vector2(42, ry), Vector2(55, ry - 3), Vector2(68, ry)])
		_unit_shape.add_child(rib)

	# 3. 뒤틀린 가시 뿔 및 촉수
	var horns := Polygon2D.new()
	horns.color = Color("3a121a")
	horns.polygon = PackedVector2Array([
		Vector2(38, 35), Vector2(16, 8), Vector2(30, 30),
		Vector2(72, 35), Vector2(94, 8), Vector2(80, 30)
	])
	_unit_shape.add_child(horns)

	# 4. 안광이 없는 텅 빈 핏빛 눈빛 (기괴한 붉은 광채)
	var eye_l := Polygon2D.new()
	eye_l.color = Color("ff1828")
	eye_l.polygon = PackedVector2Array([Vector2(44, 42), Vector2(49, 44), Vector2(45, 48)])
	_unit_shape.add_child(eye_l)

	var eye_r := Polygon2D.new()
	eye_r.color = Color("ff1828")
	eye_r.polygon = PackedVector2Array([Vector2(66, 42), Vector2(61, 44), Vector2(65, 48)])
	_unit_shape.add_child(eye_r)

	# 5. 괴수의 핏빛 발톱/부러진 칼
	var claw := Line2D.new()
	claw.width = 3.0
	claw.default_color = Color("721820")
	claw.points = PackedVector2Array([Vector2(20, 85), Vector2(10, 115), Vector2(14, 125)])
	_unit_shape.add_child(claw)


## 1. 전사: 근접 돌진 대검 베기 애니메이션을 재생합니다.
func play_melee_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	var start_pos := position
	var dir := 1.0 if is_ally else -1.0
	var rush_target := target_unit.position - Vector2(dir * 70.0, 0)

	var tween := create_tween()
	tween.tween_property(self, "position:x", start_pos.x - dir * 16.0, 0.12).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(self, "position", rush_target, 0.18).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	if on_impact.is_valid():
		tween.tween_callback(on_impact)
	tween.tween_interval(0.12)
	tween.tween_property(self, "position", start_pos, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## 2. 마법사: 비전 마력 영창 및 하늘에서 내리꽂히는 번개(Lightning) 공격을 재생합니다.
func play_mage_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	var start_pos := position
	var tween := create_tween()
	# 공중 부유 및 신비로운 보랏빛/청백색 마력 오라 펄스
	modulate = Color(1.6, 1.2, 2.2)
	tween.tween_property(self, "position:y", start_pos.y - 20.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(self, "scale", Vector2(1.18, 1.18), 0.18)
	tween.tween_callback(func():
		modulate = Color(2.0, 2.0, 2.5) # 섬광 방출
		if on_impact.is_valid():
			on_impact.call()
	)
	tween.tween_interval(0.18)
	tween.tween_property(self, "position:y", start_pos.y, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, "scale", Vector2.ONE, 0.25)
	tween.parallel().tween_property(self, "modulate", Color.WHITE, 0.25)


## 3. 총술사: 화약 권총/소총 사격 반동 킥백 및 머즐 플래시(Gun Shot)를 재생합니다.
func play_gun_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	var start_pos := position
	var dir := 1.0 if is_ally else -1.0
	var tween := create_tween()
	# 총구 조준 살짝 숙임
	tween.tween_property(self, "position:x", start_pos.x + dir * 6.0, 0.1)
	tween.tween_callback(func():
		# 총구 위치 머즐 플래시 pixelfx 스폰
		_spawn_muzzle_flash()
		if on_impact.is_valid():
			on_impact.call()
	)
	# 강렬한 반동 킥백 (뒤로 밀림)
	tween.tween_property(self, "position:x", start_pos.x - dir * 18.0, 0.08).set_trans(Tween.TRANS_EXPO)
	tween.tween_interval(0.14)
	tween.tween_property(self, "position:x", start_pos.x, 0.22).set_trans(Tween.TRANS_SINE)


## 4. 궁수: 석궁/활 시위 당김 및 화살(Arrow) 고속 사격을 재생합니다.
func play_arrow_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	var start_pos := position
	var dir := 1.0 if is_ally else -1.0
	var tween := create_tween()
	# 시위 당김 예비동작 (호흡 멈춤)
	tween.tween_property(self, "scale", Vector2(0.92, 1.06), 0.16)
	tween.tween_callback(func():
		_spawn_flying_arrow(target_unit, on_impact)
	)
	# 시위 튕김 반동
	tween.tween_property(self, "scale", Vector2(1.08, 0.94), 0.08)
	tween.tween_property(self, "scale", Vector2.ONE, 0.18)


## 총구 머즐플래시 pixelfx 이펙트 스폰
func _spawn_muzzle_flash() -> void:
	if not is_inside_tree():
		return
	var pos := Vector2(85, 95) if is_ally else Vector2(25, 95)
	var sp := UiKit.spawn_pixelfx_oneshot(self, "res://assets/sprites/vfx/muzzle_pistol/projectiles/muzzle-pistol/muzzle-pistol.png", pos, Vector2(1.3, 1.3))
	if sp != null:
		sp.flip_h = not is_ally


## 날아가는 화살 pixelfx 투사체 스폰
func _spawn_flying_arrow(target_unit: BattleUnit, on_impact: Callable) -> void:
	if not is_inside_tree() or target_unit == null or not target_unit.is_inside_tree():
		if on_impact.is_valid(): on_impact.call()
		return
	var a_tex := _get_cached_tex("res://assets/sprites/vfx/arrow/projectiles/arrow/arrow.png")
	var p_start := global_position + Vector2(75 if is_ally else 35, 95)
	var p_end := target_unit.global_position + Vector2(target_unit.size.x * 0.5, 95)
	if a_tex != null:
		var sp := Sprite2D.new()
		sp.texture = a_tex
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sp.hframes = 18
		sp.frame = 0
		sp.global_position = p_start
		sp.flip_h = not is_ally
		sp.scale = Vector2(1.2, 1.2)
		var host_parent: Node = get_parent() if get_parent() != null else get_tree().root
		host_parent.add_child(sp)
		var tw := sp.create_tween()
		tw.tween_property(sp, "global_position", p_end, 0.16).set_trans(Tween.TRANS_LINEAR)
		tw.parallel().tween_property(sp, "frame", 17, 0.16)
		tw.tween_callback(func():
			if is_instance_valid(sp):
				sp.queue_free()
			if is_instance_valid(self) and on_impact.is_valid():
				on_impact.call()
		)
	else:
		if on_impact.is_valid(): on_impact.call()


## 직업군 및 카테고리에 맞는 전용 공격 모션 자동 라우팅
func play_attack_by_class(target_unit: BattleUnit, on_impact: Callable = Callable(), is_skill: bool = false) -> void:
	if not is_ally:
		play_melee_attack(target_unit, on_impact)
		return
	var cat := merc_data.category if merc_data != null else "전사"
	match cat:
		"마법사":
			play_mage_attack(target_unit, on_impact)
		"레인저", "도적":
			# 스킬 공격이거나 총술사 계열이면 총 사격, 일반 사격이면 화살 사격
			if is_skill:
				play_gun_attack(target_unit, on_impact)
			else:
				play_arrow_attack(target_unit, on_impact)
		"성직자":
			play_mage_attack(target_unit, on_impact)
		_:
			play_melee_attack(target_unit, on_impact)


## 원거리/마법 공격 애니메이션을 재생합니다. (하위 호환)
func play_ranged_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	play_attack_by_class(target_unit, on_impact, true)


## 피격 애니메이션(다키스트 던전 1 스타일: 직업별 번개/총/화살/베기 이펙트, 혈흔 파티클, 넉백, CRIT 플래시)을 재생합니다.
func play_take_damage(dmg: int, is_crit: bool = false, atk_type: String = "slash") -> void:
	current_hp = max(0, current_hp - dmg)
	_update_view()

	_play_hit_sound(is_crit)
	_spawn_hit_effect(is_crit, atk_type)

	var ft: FloatingText = null
	if floating_text_pool != null:
		ft = floating_text_pool.acquire() as FloatingText
		ft.on_finished = func(n: Node): floating_text_pool.release(n)
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	var txt := "-%d" % dmg
	if is_crit:
		txt = "CRIT!  -%d" % dmg
	var col := Color("ff2b2b") if not is_crit else Color("ff0033")
	ft.popup(txt, col, global_position + Vector2(size.x * 0.5, 10), is_crit)

	var dir := -1.0 if is_ally else 1.0
	var original_x := position.x
	var knockback_dist: float = (38.0 if is_crit else 18.0) * dir
	var hit_tween := create_tween()

	# 순간 백색 히트 섬광(0.05s) + 크리티컬 짧은 정지감(hit-stop) → 크림슨 넉백 복귀
	modulate = Color(2.2, 2.0, 2.0, 1.0)
	hit_tween.tween_interval(0.05 if is_crit else 0.03)
	hit_tween.tween_property(self, "modulate", Color("ff2222") if is_crit else Color("ff7777"), 0.03)
	hit_tween.parallel().tween_property(self, "position:x", original_x + knockback_dist, 0.06)
	hit_tween.tween_property(self, "position:x", original_x - knockback_dist * 0.5, 0.06)
	if is_crit:
		hit_tween.tween_property(self, "position:x", original_x + knockback_dist * 0.25, 0.05)
	hit_tween.tween_property(self, "position:x", original_x, 0.09)
	hit_tween.tween_property(self, "modulate", Color.WHITE if not is_dead else Color(0.28, 0.26, 0.26, 0.35), 0.15)


## 유닛 중앙에 1회성 pixelfx 도트 이펙트 시트를 재생합니다 (포효, 광폭화, 토템 소환 등).
func play_vfx_oneshot(sheet_path: String, tint: Color = Color.WHITE, sc: Vector2 = Vector2(1.15, 1.15)) -> void:
	if not is_inside_tree() or sheet_path.is_empty():
		return
	UiKit.spawn_pixelfx_oneshot(self, sheet_path, Vector2(size.x * 0.5, size.y * 0.48), sc, tint)


## 다키스트 던전 시그니처: 공격 타입(베기/번개/총/화살/발톱/출혈/강타)에 맞는 pixelfx 도트 애니메이션 시트를 재생합니다.
func _spawn_hit_effect(is_crit: bool, atk_type: String = "slash") -> void:
	var effect_holder := Node2D.new()
	effect_holder.position = Vector2(size.x * 0.5, size.y * 0.45)
	add_child(effect_holder)

	var sheet_path := ""
	var anim_dur := 0.38
	var sp_scale := Vector2(1.2, 1.2)
	var sp_mod := Color.WHITE

	match atk_type:
		"bleed":
			sheet_path = "res://assets/sprites/vfx/bleeding/status/bleeding/bleeding.png"
			anim_dur = 0.45
			sp_scale = Vector2(1.35, 1.35)
			sp_mod = UiKit.RED.lightened(0.15)
		"claw":
			sheet_path = "res://assets/sprites/vfx/claw_swipe/melee/claw-swipe/claw-swipe.png"
			anim_dur = 0.38
			sp_scale = Vector2(1.25, 1.25)
			sp_mod = Color("e2c06d") if is_crit else Color("d95b4e")
		"slam":
			sheet_path = "res://assets/sprites/vfx/ground_slam/impacts/ground-slam/ground-slam.png"
			anim_dur = 0.52
			sp_scale = Vector2(1.0, 1.0)
			sp_mod = Color("e2c06d")
		"lightning", "magic", "holy":
			# 마법사/성직자 시전 타격: lightning-strike 또는 zap-hit
			sheet_path = "res://assets/sprites/vfx/lightning_strike/lightning/lightning-strike/lightning-strike.png" if is_crit else "res://assets/sprites/vfx/lightning_zap/lightning/zap-hit/zap-hit.png"
			anim_dur = 0.55 if is_crit else 0.32
			sp_scale = Vector2(1.1, 1.1)
			sp_mod = Color("ffe6a8") if atk_type == "holy" else Color("cce8ff")
			effect_holder.position.y = size.y * 0.38
		"gun":
			# 총술사 총: bullet-impact
			sheet_path = "res://assets/sprites/vfx/bullet_impact/impacts/bullet-impact/bullet-impact.png"
			anim_dur = 0.30
			sp_scale = Vector2(1.3, 1.3)
			sp_mod = Color("ffe088")
		"arrow", "ranged":
			# 궁수 화살: 관통 타격
			sheet_path = "res://assets/sprites/vfx/sword_slash/melee/sword-slash/sword-slash.png"
			anim_dur = 0.25
			sp_mod = Color("70e8a0")
		"claw":
			# 수인 발톱/물기 타격: claw-swipe
			sheet_path = "res://assets/sprites/vfx/claw_swipe/melee/claw-swipe/claw-swipe.png"
			anim_dur = 0.40
			sp_scale = Vector2(1.15, 1.15)
			sp_mod = Color("e85848")
		"bleed":
			# 출혈 지속 피해 틱: bleeding
			sheet_path = "res://assets/sprites/vfx/bleeding/status/bleeding/bleeding.png"
			anim_dur = 0.45
			sp_scale = Vector2(1.4, 1.4)
			sp_mod = Color("d93838")
		"slam":
			# 베오울프 골드팽 2P 전열 전체 쓸기: ground-slam
			sheet_path = "res://assets/sprites/vfx/ground_slam/impacts/ground-slam/ground-slam.png"
			anim_dur = 0.55
			sp_scale = Vector2(0.85, 0.85)
			sp_mod = Color("f0b848")
		_:
			# 전사 베기/강타: double-slash / sword-slash
			var heavy := is_crit or atk_type == "crush"
			sheet_path = "res://assets/sprites/vfx/double_slash/melee/double-slash/double-slash.png" if heavy else "res://assets/sprites/vfx/sword_slash/melee/sword-slash/sword-slash.png"
			anim_dur = 0.42
			sp_mod = Color(1.0, 0.85, 0.35) if heavy else Color(1.0, 0.3, 0.3)

	if sheet_path != "":
		UiKit.spawn_pixelfx_oneshot(effect_holder, sheet_path, Vector2.ZERO, sp_scale, sp_mod)

	var slash_line := Line2D.new()
	slash_line.width = 6.0 if is_crit else 3.5
	slash_line.default_color = Color("e8b848") if is_crit else Color("c83434")
	slash_line.points = PackedVector2Array([Vector2(-32, -42), Vector2(32, 42)])
	effect_holder.add_child(slash_line)
	if is_crit:
		var cross_line := Line2D.new()
		cross_line.width = 4.0
		cross_line.default_color = Color("f0d890")
		cross_line.points = PackedVector2Array([Vector2(30, -36), Vector2(-30, 36)])
		effect_holder.add_child(cross_line)

	# 혈흔 파편 (단일 병렬 Tween으로 통합)
	var blood_tw: Tween = create_tween().set_parallel(true) if is_inside_tree() else null
	for i in range(12 if is_crit else 6):
		var drop := Polygon2D.new()
		drop.color = Color("ff1122") if (i % 2 == 0) else Color("b80818")
		var ang := randf_range(-PI, PI)
		var spd := randf_range(20.0, 60.0)
		var target_offset := Vector2(cos(ang), sin(ang)) * spd
		drop.polygon = PackedVector2Array([Vector2(-2, -2), Vector2(2, -2), Vector2(2, 2), Vector2(-2, 2)])
		effect_holder.add_child(drop)
		if blood_tw != null:
			blood_tw.tween_property(drop, "position", target_offset, 0.22).set_trans(Tween.TRANS_QUAD)
			blood_tw.tween_property(drop, "modulate:a", 0.0, 0.22)

	if is_inside_tree():
		var cleanup_tw := create_tween()
		cleanup_tw.tween_interval(anim_dur)
		cleanup_tw.tween_property(effect_holder, "modulate:a", 0.0, 0.10)
		cleanup_tw.tween_callback(effect_holder.queue_free)


## 수인 고유 상태(광폭화·전쟁 포효·토템 소환) 전용 pixelfx 원샷 이펙트를 유닛 위치에 재생한다.
func play_status_vfx(vfx_kind: String) -> void:
	if not is_inside_tree():
		return
	var path := ""
	var sc := Vector2(1.25, 1.25)
	var mod := Color.WHITE
	match vfx_kind:
		"rage":
			path = "res://assets/sprites/vfx/rage/status/rage/rage.png"
			mod = Color("ff7840")
		"summon":
			path = "res://assets/sprites/vfx/summon_rise/spawn/summon-rise/summon-rise.png"
			sc = Vector2(0.85, 0.85)
			mod = Color("e2c06d")
	if not path.is_empty():
		UiKit.spawn_pixelfx_oneshot(self, path, Vector2(size.x * 0.5, size.y * 0.62), sc, mod)


## 하위 호환
func _spawn_hit_slash_effect(is_crit: bool) -> void:
	_spawn_hit_effect(is_crit, "slash")


## 타격 효과음을 재생합니다. (크리티컬 / 일반)
func _play_hit_sound(is_crit: bool) -> void:
	if not is_inside_tree():
		return

	if _sfx_normal_stream == null and ResourceLoader.exists("res://assets/audio/hit_normal.wav"):
		_sfx_normal_stream = load("res://assets/audio/hit_normal.wav")
	if _sfx_crit_stream == null and ResourceLoader.exists("res://assets/audio/hit_crit.wav"):
		_sfx_crit_stream = load("res://assets/audio/hit_crit.wav")

	var stream: AudioStream = _sfx_crit_stream if is_crit else _sfx_normal_stream
	if stream == null:
		return

	var player: AudioStreamPlayer = null
	if sfx_pool != null:
		player = sfx_pool.acquire() as AudioStreamPlayer
	else:
		player = AudioStreamPlayer.new()
		get_tree().root.add_child(player)
	player.stream = stream
	player.pitch_scale = randf_range(0.96, 1.04) if not is_crit else randf_range(0.98, 1.02)
	player.volume_db = 2.0 if is_crit else 0.0
	player.play()
	if sfx_pool == null and not player.finished.is_connected(player.queue_free):
		player.finished.connect(player.queue_free)


## 유닛 사망 시 연출을 실행합니다.
func _on_death() -> void:
	is_dead = true
	if _head_target_marker:
		_head_target_marker.visible = false
	if _head_turn_marker:
		_head_turn_marker.visible = false
	if _ground_active_aura:
		_ground_active_aura.visible = false
	if _ground_target_bracket:
		_ground_target_bracket.visible = false
	if _idle_tween and _idle_tween.is_valid():
		_idle_tween.kill()
	if _turn_halo_tween and _turn_halo_tween.is_valid():
		_turn_halo_tween.kill()
	if _target_halo_tween and _target_halo_tween.is_valid():
		_target_halo_tween.kill()

	if is_inside_tree():
		var death_tween := create_tween().set_parallel(true)
		death_tween.tween_property(self, "rotation_degrees", -22.0 if is_ally else 22.0, 0.38).set_trans(Tween.TRANS_QUAD)
		death_tween.tween_property(self, "position:y", position.y + 14.0, 0.38).set_trans(Tween.TRANS_QUAD)
		death_tween.tween_property(self, "modulate", Color(0.28, 0.26, 0.26, 0.35), 0.38)
	else:
		rotation_degrees = -22.0 if is_ally else 22.0
		modulate = Color(0.28, 0.26, 0.26, 0.35)


## 방어 태세 시 절제된 금속성 스틸/골드 펄스 연출을 재생한다.
func play_defend_effect() -> void:
	if not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_property(self, "modulate", Color(1.15, 1.2, 1.35), 0.14)
	tw.tween_property(self, "position:x", base_position.x - 6.0, 0.10)
	tw.tween_property(self, "position:x", base_position.x, 0.14)
	tw.parallel().tween_property(self, "modulate", Color.WHITE, 0.18)


## 마우스 클릭 시 시그널 전달 (좌클릭: 선택/정보, 우클릭: 정보창 팝업)
func _gui_input(event: InputEvent) -> void:
	if is_dead:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit(self)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			info_requested.emit(self)
