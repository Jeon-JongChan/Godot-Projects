class_name BattleUnit
extends Control

## 다키스트 던전 1 스타일의 턴제 전투 유닛 시각화 및 애니메이션 컴포넌트.
## 아군(용병) 또는 적군(몬스터) 데이터를 바인딩하여 2D 사이드뷰 형태로 표시하며,
## 고딕 스타일 체력바, 10칸 분할 스트레스 핍 게이지, 머리 위 가시관 후광 및 발밑 액티브/타겟 마커를 지원합니다.

const Ink := preload("res://scenes/expedition/entities/combat_ink.gd")
const FloatingTextScene = preload("res://scenes/expedition/entities/floating_text.gd")

# ── [경량화] 공유 효과음 에셋 & [오브젝트 풀] 데미지 텍스트/오디오 풀 참조 ──
static var _sfx_normal_stream: AudioStream = null
static var _sfx_crit_stream: AudioStream = null
static var _sprite_tex_cache: Dictionary = {}
static var _art_anchor_cache: Dictionary = {}
static var _art_pixels_cache: Dictionary = {}
static var _vfx_sheet_cache: Dictionary = {}
static var _grayscale_mat: ShaderMaterial = null


## 앱/테스트 종료 시 정적 텍스처·셰이더·오디오 캐시를 해제해 RID/Resource 누수를 방지한다.
static func clear_caches() -> void:
	_sfx_normal_stream = null
	_sfx_crit_stream = null
	_sprite_tex_cache.clear()
	_art_anchor_cache.clear()
	_art_pixels_cache.clear()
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
# The three presentation layers never own the slot, hitbox, HP label, turn
# marker or target. Pose and idle can overlap without competing for a property.
var _stance_rig: Control
var _pose_rig: Control
var _breath_rig: Control
var _contact_clock: Tween
var _release_clock: Tween
var _motion_settings: Node
var _idle_phase := 0.0
var _profile := Vector4(2.65, 0.6, 0.014, 0.033)
var _gesture := ""
var _age := 0.0
var _span := 0.0
var _contact := 0.0
var _travel := Vector2.ZERO
var _strong := false
var _profile_key := ""
var _active_shift := 0.0
var _aim:=""
var _aim_mark:Node2D
var _joint_mesh: Polygon2D
var _joint_rest := PackedVector2Array()
var _contact_uv:=Vector2(0.5,0.5)
var _head_uv:=Vector2(0.5,0.10)
var _release_uv:=Vector2(0.7,0.48)
var _marker_home:=Vector2(55,10)
var _joint_acc := 0.0
const JOIN_COLS:=6
const JOIN_ROWS:=8


func _init() -> void:
	custom_minimum_size = Vector2(110, 205)
	size = Vector2(110, 205)
	pivot_offset = Vector2(55, 100)
	mouse_filter = MOUSE_FILTER_STOP
	_build_ui()


func _ready() -> void:
	add_to_group("eradel_motion_clients")
	_motion_settings = get_node_or_null("/root/SettingsManager")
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
	_start_idle_motion()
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
	_start_idle_motion()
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
		ft.on_finished = Callable(floating_text_pool,"release")
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	ft.popup(text,color,get_global_transform()*Vector2(55,29),false)


## 대상 유닛에 출혈(DoT) 상태를 부여하거나 남은 턴·피해량을 갱신합니다.
func apply_bleed(turns: int, dmg: int) -> void:
	if is_dead or turns <= 0 or dmg <= 0:
		return
	var next_dmg: int = maxi(bleed_damage, dmg)
	add_buff("출혈", "BLEED", -float(next_dmg), turns)
	play_support_motion("wound")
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
	_visual_root.mouse_filter = MOUSE_FILTER_IGNORE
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

	_stance_rig = _rig(_visual_root, "Stance")
	_pose_rig = _rig(_stance_rig, "Gesture")
	_breath_rig = _rig(_pose_rig, "Breath")

	# 4. 캐릭터 그래픽 노드 (도형 플레이스홀더)
	_unit_shape = Control.new()
	_unit_shape.position = Vector2(0, 20)
	_unit_shape.size = Vector2(110, 140)
	_unit_shape.mouse_filter = MOUSE_FILTER_IGNORE
	_breath_rig.add_child(_unit_shape)

	# 5. 스프라이트 이미지 슬롯 (추후 에셋 교체용)
	_sprite_rect = TextureRect.new()
	_sprite_rect.position = Vector2(10, 20)
	_sprite_rect.size = Vector2(90, 140)
	_sprite_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite_rect.visible = false
	_sprite_rect.mouse_filter = MOUSE_FILTER_IGNORE
	_breath_rig.add_child(_sprite_rect)

	# 6. 머리 위 고딕 가시관 액티브 마커 (Iron Crown / Radiant Spike Halo)
	_build_head_turn_marker()

	# 7. 머리 위 타겟 조준 마커 (Crosshair / Reticle)
	_build_head_target_marker()

	# 8. 하단 다키스트 던전 스타일 상태창 (이름, 체력바, 스트레스 핍)
	_build_status_panel()
	_ignore_decoration_input(_visual_root)


## 발밑에 표시되는 현재 턴 황금빛 룬 후광 원형 링을 생성합니다.
func _ignore_decoration_input(parent:Node)->void:
	for n in parent.get_children():
		if n is Control:n.mouse_filter=MOUSE_FILTER_IGNORE
		_ignore_decoration_input(n)


static func _art_pixels(tex:Texture2D)->Image:
	if tex==null:return null
	var key:=tex.resource_path
	if key.is_empty():key=str(tex.get_instance_id())
	if _art_pixels_cache.has(key):return _art_pixels_cache[key]
	var im:=tex.get_image()
	if im==null or im.is_empty():return null
	if im.is_compressed() and im.decompress()!=OK:return null
	_art_pixels_cache[key]=im
	return im


## Returns the texture pixel seen at a point on the actual current posed mesh.
## A triangle is reconstructed using barycentric coordinates, matching the draw mesh.
func _mesh_pixel_at(local_point:Vector2)->Vector2:
	if not is_instance_valid(_joint_mesh):return Vector2(-1,-1)
	var local:Vector2=_joint_mesh.get_global_transform().affine_inverse()*(get_global_transform()*local_point)
	if not Rect2(Vector2.ZERO,_joint_rest[-1]).grow(14).has_point(local):return Vector2(-1,-1)
	var pts:=_joint_mesh.polygon
	var uv:=_joint_mesh.uv
	for face in _joint_mesh.polygons:
		var a:=pts[face[0]];var b:=pts[face[1]];var c:=pts[face[2]]
		var ab:=b-a;var ac:=c-a;var ap:=local-a
		var det:=ab.cross(ac)
		if absf(det)<0.00001:continue
		var t:=ap.cross(ac)/det;var u:=ab.cross(ap)/det
		if t>=-0.0001 and u>=-0.0001 and t+u<=1.0001:
			return uv[face[0]]*(1.0-t-u)+uv[face[1]]*t+uv[face[2]]*u
	return Vector2(-1,-1)


## 2=actual opaque body, 1=explicit status strip, 0=transparent slot.
## Unit and stage use the same pick test; no random decisions or HP mutations.
func pick_kind(point:Vector2)->int:
	if is_dead or not is_visible_in_tree() or is_queued_for_deletion():return 0
	if is_instance_valid(_joint_mesh):
		var pixel:=_mesh_pixel_at(point)
		var im:=_art_pixels(_joint_mesh.texture)
		if im!=null and pixel.x>=0 and pixel.y>=0 and pixel.x<float(im.get_width()) and pixel.y<float(im.get_height()) and im.get_pixelv(Vector2i(pixel)).a>=0.32:return 2
	elif _sprite_rect.visible and _sprite_rect.texture!=null:
		var sp:=_sprite_rect.get_global_transform().affine_inverse()*(get_global_transform()*point)
		var tex:=_art_pixels(_sprite_rect.texture)
		if tex!=null:
			var dim:=Vector2(tex.get_size())*minf(_sprite_rect.size.x/tex.get_width(),_sprite_rect.size.y/tex.get_height())
			var origin:=(_sprite_rect.size-dim)*0.5
			var uv:Vector2=(sp-origin)/dim
			if uv.x>=0 and uv.x<1 and uv.y>=0 and uv.y<1 and tex.get_pixelv(Vector2i(uv*Vector2(tex.get_size()))).a>=0.32:return 2
	else:
		if Rect2(_unit_shape.position,_unit_shape.size).has_point(point):return 2
	var status:Vector2=_status_box.get_global_transform().affine_inverse()*(get_global_transform()*point)
	if Rect2(Vector2.ZERO,_status_box.size).has_point(status):return 1
	return 0


func _has_point(point:Vector2)->bool:
	return pick_kind(point)>0


func _rig(parent: Control, tag: String) -> Control:
	var c := Control.new()
	c.name = tag
	c.size = Vector2(110,205)
	c.pivot_offset = Vector2(55,166)
	c.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c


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
	var before := current_stress
	current_stress = clamp(current_stress + amount, 0, max_stress)
	var actual := absi(current_stress-before)
	if merc_data != null:
		merc_data.stress = current_stress
	_update_stress_pips()

	# 스트레스 플로팅 텍스트 팝업 (검은색/보라색 텍스트)
	var ft: FloatingText = null
	if floating_text_pool != null:
		ft = floating_text_pool.acquire() as FloatingText
		ft.on_finished = Callable(floating_text_pool,"release")
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	ft.popup("+%d 스트레스" % actual if actual>0 else "스트레스 최대", Color("d154ec"), get_global_transform()*Vector2(55,52),false)


## 아군 유닛의 스트레스를 회복시키고 시각 효과를 연출합니다.
func heal_stress(amount: int) -> void:
	if not is_ally or is_dead:
		return
	var before := current_stress
	current_stress = clamp(current_stress - amount, 0, max_stress)
	var actual := absi(current_stress-before)
	if merc_data != null:
		merc_data.stress = current_stress
	_update_stress_pips()

	# 스트레스 해소 플로팅 텍스트 팝업 (하늘색/청록색 텍스트)
	var ft: FloatingText = null
	if floating_text_pool != null:
		ft = floating_text_pool.acquire() as FloatingText
		ft.on_finished = Callable(floating_text_pool,"release")
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	ft.popup("-%d 스트레스" % actual if actual>0 else "스트레스 없음", Color("4cd9c0"), get_global_transform()*Vector2(55,47),false)


## 타겟 선택 여부를 전환하며 발밑 브래킷 및 머리 위 조준 마커를 제어합니다.
func set_target_selected(selected: bool) -> void:
	is_target_selected = selected and not is_dead
	_head_target_marker.visible = is_target_selected
	_ground_target_bracket.visible = is_target_selected or is_valid_target
	if not is_dead:
		modulate = Color(1.15,1.05,1.03) if is_target_selected else Color.WHITE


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
	var entering := active and not is_active_turn and not is_dead
	is_active_turn = active and not is_dead
	_head_turn_marker.visible = is_active_turn
	_ground_active_aura.visible = is_active_turn
	if entering:
		_emit_ink("turn", _marker_home+Vector2(0,10), 0.32, false, false)


func _calm() -> bool:
	return _motion_settings != null and (bool(_motion_settings.gameplay.get("reduced_motion",false)) or bool(_motion_settings.gameplay.get("photosensitivity",false)))


func _sync_motion_preference(still: bool) -> void:
	if not still: return
	_breath_rig.position=Vector2.ZERO;_breath_rig.rotation=0.0;_breath_rig.scale=Vector2.ONE
	_stance_rig.position=Vector2.ZERO;_active_shift=0.0
	_head_target_marker.scale=Vector2.ONE;_head_turn_marker.position=_marker_home
	_head_target_marker.position=_marker_home
	# Stop contact presentation now; the separate contact clock must finish once.
	if not _gesture.is_empty(): _sample_pose(true)
	else:
		_pose_rig.position=Vector2.ZERO;_pose_rig.rotation=0.0;_pose_rig.scale=Vector2.ONE
	_update_joint_pose(true)


func _start_idle_motion() -> void:
	# Stable phase from role/name/slot. Merely watching a unit consumes no RNG.
	var slot := str(get_meta("grid_origin",Vector2.ZERO))
	var key := (merc_data.category if is_ally and merc_data != null else monster_id) + "|" + unit_name + slot
	_idle_phase = TAU * float(absi(key.hash()) % 251) / 251.0
	_profile_key = merc_data.category if is_ally and merc_data != null else monster_id
	match _profile_key:
		"마법사": _profile = Vector4(2.15,4.6,0.019,0.018)
		"레인저","도적": _profile = Vector4(3.15,0.6,0.030,0.028)
		"성직자": _profile = Vector4(1.70,1.5,0.024,0.022)
		MonsterDb.ID_SHADOW_HOUND: _profile = Vector4(3.85,1.6,0.041,0.048)
		MonsterDb.ID_IRONCLAW_BERSERKER: _profile = Vector4(2.70,0.6,0.021,0.049)
		MonsterDb.ID_FENRIR_WARCHIEF: _profile = Vector4(2.24,0.4,0.025,0.031)
		MonsterDb.ID_GOLDFANG_WOLF_LORD: _profile = Vector4(1.77,0.35,0.019,0.030)
		MonsterDb.ID_ANCIENT_WOLF_TOTEM: _profile = Vector4(1.48,2.15,0.008,0.008)
		_: _profile = Vector4(2.65,0.50,0.014,0.033) if is_ally else Vector4(2.67,1.25,0.025,0.027)
	_profile.x *= 0.96 + float(absi(key.hash()) % 17) * 0.005


## 아군/적군 도트 스프라이트(TextureRect/Sprite2D)를 우선 적용하고, 없을 경우 고딕 실루엣으로 폴백한다.
func _draw_placeholder() -> void:
	for c in _unit_shape.get_children():
		c.queue_free()
	_anim_sprite = null
	_joint_mesh = null
	_anim_frame_count = 0

	var base_color: Color = UiKit.GOLD if is_ally else Color("9a3838")
	if is_ally and merc_data != null:
		base_color = JobDb.category_color(merc_data.category)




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
	# 63 vertices, 96 triangles: a low-cost elastic portrait rig.
	# Top/head, shoulder/tool and trunk masks are separate; planted bottom row.
	var art:=Polygon2D.new()
	art.name="RolePuppet"
	art.texture=tex
	art.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	var target_h:=130.0*maxf(0.5,size_scale)
	var dim:=tex.get_size()*(target_h/maxf(1.0,float(tex.get_height())))
	art.position=Vector2(55.0-dim.x*0.5,146.0-dim.y)
	_joint_rest=PackedVector2Array()
	var tex_uv:=PackedVector2Array()
	var cells:Array[PackedInt32Array]=[]
	for y in JOIN_ROWS+1:
		for x in JOIN_COLS+1:
			var u:=Vector2(float(x)/JOIN_COLS,float(y)/JOIN_ROWS)
			_joint_rest.append(u*dim)
			tex_uv.append(Vector2(1-u.x if flip_h else u.x,u.y)*tex.get_size())
			if y<JOIN_ROWS and x<JOIN_COLS:
				var i:=y*(JOIN_COLS+1)+x
				var k:=i+JOIN_COLS+1
				cells.append(PackedInt32Array([i,i+1,k+1]))
				cells.append(PackedInt32Array([i,k+1,k]))
	art.polygon=_joint_rest;art.uv=tex_uv;art.polygons=cells
	_unit_shape.add_child(art)
	_joint_mesh=art
	_resolve_art_anchors(tex,flip_h)


static func _nearest_opaque(im:Image, aim:Vector2i, bounds:Rect2i)->Vector2:
	var hi:=bounds.end-Vector2i.ONE
	var c:=aim.clamp(bounds.position,hi)
	if im.get_pixelv(c).a>=0.48:return Vector2(c)+Vector2.ONE*0.5
	# Expanding perimeter, bounded by the actual sprite extent. Only once per art.
	for r in range(1,maxi(bounds.size.x,bounds.size.y)+1):
		var best:=Vector2i.ZERO
		var dist:=INF
		for k in range(-r,r+1):
			for q in [c+Vector2i(k,-r),c+Vector2i(k,r),c+Vector2i(-r,k),c+Vector2i(r,k)]:
				if bounds.has_point(q) and im.get_pixelv(q).a>=0.48:
					var d:=Vector2(q-c).length_squared()
					if d<dist:best=q;dist=d
		if dist<INF:return Vector2(best)+Vector2.ONE*0.5
	return Vector2(c)+Vector2.ONE*0.5


func _resolve_art_anchors(tex:Texture2D, flip_h:bool)->void:
	var key:=tex.resource_path
	var found:Dictionary=_art_anchor_cache.get(key,{})
	if found.is_empty():
		var im:=_art_pixels(tex)
		if im==null:return
		var b:=im.get_used_rect()
		if not b.has_area():return
		# Relative to opaque extent, not the square texture's transparent padding.
		# The hound's long body occupies a lower band than a standing hero.
		var torso:=Vector2(b.position)+Vector2(b.size)*Vector2(0.49,0.50)
		var head:=Vector2(b.position)+Vector2(b.size)*Vector2(0.48,0.09)
		var hand:=Vector2(b.position)+Vector2(b.size)*Vector2(0.72 if is_ally else 0.28,0.46)
		var dim:=Vector2(im.get_size())
		found={"body":_nearest_opaque(im,Vector2i(torso),b)/dim,"head":_nearest_opaque(im,Vector2i(head),b)/dim,"hand":_nearest_opaque(im,Vector2i(hand),b)/dim}
		_art_anchor_cache[key]=found
	_contact_uv=found.body;_head_uv=found.head;_release_uv=found.hand
	if flip_h:
		_contact_uv.x=1.0-_contact_uv.x;_head_uv.x=1.0-_head_uv.x;_release_uv.x=1.0-_release_uv.x
	# Markers stay registered to the art's opaque head region, not the top of the slot.
	var head_local:=_unit_shape.position+_joint_mesh.position+_head_uv*_joint_rest[-1]
	_marker_home=Vector2(head_local.x,head_local.y-17.0)
	_head_turn_marker.position=_marker_home;_head_target_marker.position=_marker_home


func _mesh_anchor_world(uv:Vector2)->Vector2:
	if not is_instance_valid(_joint_mesh):return get_global_transform()*Vector2(55,92)
	var cell:Vector2=uv*Vector2(JOIN_COLS,JOIN_ROWS)
	var x:=clampi(int(floor(cell.x)),0,JOIN_COLS-1)
	var y:=clampi(int(floor(cell.y)),0,JOIN_ROWS-1)
	var f:=cell-Vector2(x,y)
	var k:=y*(JOIN_COLS+1)+x
	var q:=_joint_mesh.polygon
	var p0:=q[k];var p1:=q[k+1];var p2:=q[k+JOIN_COLS+1];var p3:=q[k+JOIN_COLS+2]
	# Match the actual two triangles' diagonal in the texture mesh.
	var point:=p0 + (p1-p0)*f.x + (p3-p1)*f.y if f.x>=f.y else p0+(p2-p0)*f.y+(p3-p2)*f.x
	return _joint_mesh.get_global_transform()*point


func contact_world()->Vector2:
	return _mesh_anchor_world(_contact_uv)


func _update_joint_pose(still: bool) -> void:
	if not is_instance_valid(_joint_mesh):return
	if still or is_dead:
		if _joint_mesh.polygon!=_joint_rest:_joint_mesh.polygon=_joint_rest
		return
	var v:=PackedVector2Array();v.resize(_joint_rest.size())
	var dim:=_joint_rest[-1]
	var wave:=sin(_idle_phase+0.7)
	var side:=1.0 if is_ally else -1.0
	var pose:=sin(PI*clampf(_age/maxf(0.001,_span),0.0,1.0)) if not _gesture.is_empty() else 0.0
	for i in _joint_rest.size():
		var u:=_joint_rest[i]/dim
		var planted:=1.0-smoothstep(0.68,0.94,u.y)
		# Profile masks approximate body articulation; exact sprite texture retained.
		var upper:=exp(-4.8*pow(u.y-0.35,2.0))
		var arms:=exp(-4.4*((u-Vector2(0.77 if is_ally else 0.30,0.48))/Vector2(0.42,0.35)).length_squared())
		var flex:=Vector2(side*(wave*_profile.z*dim.x*0.32+pose*3.4*arms),sin(_idle_phase+u.x*1.5)*_profile.w*dim.y*0.21*upper)
		match _profile_key:
			MonsterDb.ID_SHADOW_HOUND: flex.y+=sin(_idle_phase*1.4+u.x*2.0)*2.0*upper;flex.x+=pose*3.2*side*upper
			MonsterDb.ID_ANCIENT_WOLF_TOTEM: flex*=0.18
			"레인저":flex.x-=pose*3.5*arms
			"마법사","성직자":flex.y-=pose*4.6*arms
		v[i]=_joint_rest[i]+flex*planted
	_joint_mesh.polygon=v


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
	if not _breath_rig:
		return
	var still := _calm()
	var side := 1.0 if is_ally else -1.0
	_idle_phase = fmod(_idle_phase + delta * _profile.x * (1.22 if is_enraged else 1.0), TAU)
	var a := sin(_idle_phase)
	var b := sin(_idle_phase + 0.8)
	if still or is_dead:
		_breath_rig.position = Vector2.ZERO
		_breath_rig.rotation = 0.0
		_breath_rig.scale = Vector2.ONE
	else:
		_breath_rig.position = Vector2(b*_profile.z*49.0*side, -_profile.y*(a+1.0)*0.5)
		_breath_rig.rotation = _profile.z*b*side
		_breath_rig.scale = Vector2(1.0-_profile.w*a*0.38,1.0+_profile.w*a)
		if _anim_sprite != null and is_instance_valid(_anim_sprite) and _anim_frame_count > 0:
			_anim_acc += delta * _anim_fps
			_anim_sprite.frame = int(_anim_acc) % _anim_frame_count
	_joint_acc+=delta
	if _joint_acc>=0.05:
		_joint_acc=fmod(_joint_acc,0.05)
		_update_joint_pose(still)
	_active_shift = 0.0 if still else move_toward(_active_shift, (10.0 * side if is_active_turn else 0.0), delta * 70.0)
	_stance_rig.position.x = _active_shift
	_head_turn_marker.position = _marker_home + Vector2(0, 0.0 if still or not is_active_turn else -2.0*b)
	_head_target_marker.scale = Vector2.ONE if still or not is_target_selected else Vector2.ONE*(1.0+0.037*b)
	if not _gesture.is_empty():
		_age += delta
		_sample_pose(still)
		if _age >= _span:
			_gesture = ""
			if not is_dead:
				_pose_rig.position = Vector2.ZERO
				_pose_rig.rotation = 0.0
				_pose_rig.scale = Vector2.ONE
			_pose_rig.modulate = Color.WHITE if not is_dead else Color("69636c")
	elif not is_dead:
		var aim_weight:=1.0 if not _aim.is_empty() and not still else 0.0
		var art_side:=1.0 if is_ally else -1.0
		var stance:=Vector2(-art_side*3,2)*aim_weight
		if _profile_key in ["마법사","성직자"]:stance=Vector2(0,-3)*aim_weight
		elif _profile_key=="레인저":stance=Vector2(-art_side*4,-1)*aim_weight
		_pose_rig.position=stance
		_pose_rig.rotation=-art_side*0.040*aim_weight
		_pose_rig.scale=Vector2(1.0+aim_weight*0.012,1.0-aim_weight*0.025)


func preview_aim(action:String)->void:
	if _aim==action:return
	_aim=action
	if is_instance_valid(_aim_mark):_aim_mark.hide();_aim_mark.queue_free()
	_aim_mark=null
	if is_dead or action.is_empty() or not is_inside_tree():return
	# A readiness arc on the active hero, separate from any target-hit mark.
	if not _calm():_aim_mark=_emit_ink("ready",Vector2(75 if is_ally else 35,116),0.45,action=="skill",true)


func _pose(kind: String, span: float, contact: float = 0.0, travel: Vector2 = Vector2.ZERO, strong: bool = false) -> void:
	_gesture = kind
	_span = span
	_contact = contact
	_age = 0.0
	_travel = travel
	_strong = strong
	_sample_pose(_calm())


func _sample_pose(still: bool) -> void:
	var f := clampf(_age/maxf(_span,0.001),0.0,1.0)
	var side := 1.0 if is_ally else -1.0
	var offset := Vector2.ZERO
	var tilt := 0.0
	var squash := 0.0
	var tint := Color.WHITE
	var bell := sin(PI*f)
	if not still:
		match _gesture:
			"slash","crush","claw","slam":
				var wind := _contact * 0.46
				var back := Vector2(-side*(17.0 if _strong else 10.0),4.0)
				if _age < wind:
					var k := smoothstep(0.0,wind,_age)
					offset = back*k;tilt = -0.10*k*side;squash = -0.045*k
				elif _age <= _contact:
					var k := pow(clampf((_age-wind)/maxf(_contact-wind,0.001),0.0,1.0),2.5)
					offset=back.lerp(_travel,k);tilt=lerpf(-0.10,0.15,k)*side;squash=lerpf(-0.045,0.04,k)
					if _gesture=="slam": offset.y-=15.0*sin(k*PI);tilt=lerpf(-0.19,0.25,k)*side;squash-=0.055*k
					elif _gesture=="claw":offset.y-=4.0*sin(k*PI);tilt*=1.35
				else:
					var k := smoothstep(_contact+0.035,_span,_age)
					offset = _travel*(1.0-k);tilt = 0.15*(1.0-k)*side;squash = 0.04*(1.0-k)
			"lightning","holy":
				offset = Vector2(0,-13.0*bell);tilt = -0.077*bell*side;squash = 0.045*bell
			"arrow","gun":
				var draw := sin(PI*clampf(_age/maxf(_contact,0.01),0,1)*0.5) if _age<=_contact else 1.0-smoothstep(_contact,_span,_age)
				offset = Vector2(-side*(8 if _gesture=="arrow" else 13)*draw,1.5*draw)
				tilt = -0.095*draw*side;squash = -0.028*draw
			"guard":
				offset = Vector2(-4*side*bell,4*bell);tilt=-0.095*side*bell;squash=-0.065*bell
			"focus","summon":
				offset = Vector2(0,-7*bell);tilt=-0.07*side*bell;squash=0.062*bell
			"roar":
				offset=Vector2(-side*7*bell,4*bell);tilt=-0.20*side*bell;squash=0.12*bell
			"phase":
				offset=Vector2(0,-13*bell);tilt=0.0;squash=0.13*bell
			"rage":
				offset=Vector2(side*5*bell,2*bell);tilt=0.12*side*bell;squash=-0.07*bell
			"hit":
				var recoil := sin(PI*pow(f,0.62))*(1.0-f)
				offset = Vector2(-side*(24.0 if _strong else 13.0)*recoil,-2.0*recoil)
				tilt=-side*0.105*recoil;squash=-0.04*recoil
			"fall":
				tilt=-0.27*side*smoothstep(0,1,f);offset=Vector2(0,7*f);squash=-0.055*f
	if _gesture=="hit":
		tint=Color.WHITE.lerp(Color("edb39e"),(0.20 if still else 0.62)*(1.0-f))
	elif _gesture=="fall":
		tint=Color.WHITE.lerp(Color("69636c"),f)
	_pose_rig.position=offset
	_pose_rig.rotation=tilt
	_pose_rig.scale=Vector2(1.0-squash*0.45,1.0+squash)
	_pose_rig.modulate=tint


func _emit_ink(kind: String, at: Vector2, seconds: float, strong: bool=false, on_body: bool=true) -> Node2D:
	if not is_inside_tree(): return null
	var fx := Ink.new()
	fx.name="Ink_"+kind
	fx.mark=kind;fx.life=seconds;fx.bold=strong;fx.still=_calm()
	fx.facing=1.0 if is_ally else -1.0
	fx.z_index=5
	if on_body: _pose_rig.add_child(fx)
	else: _visual_root.add_child(fx)
	fx.position=at
	return fx


func play_support_motion(kind: String) -> void:
	if not is_inside_tree() or is_dead: return
	var x := 55.0
	if kind=="guard" or kind=="block": x += 32.0*(1.0 if is_ally else -1.0)
	var y := 87.0 if kind not in ["heal","wound"] else 53.0
	_emit_ink(kind,Vector2(x,y),0.46 if kind!="turn" else 0.28)
	if kind in ["guard","focus","summon","roar","phase","rage"]: _pose(kind,0.42)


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
	var kind := "claw" if monster_id in [MonsterDb.ID_SHADOW_HOUND,MonsterDb.ID_IRONCLAW_BERSERKER] else "slash"
	_attack(target_unit,on_impact,kind,false)


func play_monster_pattern(target: BattleUnit, kind: String, on_impact: Callable) -> void:
	_attack(target,on_impact,kind,kind in ["slam","crush"])


func play_mage_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	_attack(target_unit,on_impact,"holy" if _profile_key=="성직자" else "lightning",false)


func play_gun_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	_attack(target_unit,on_impact,"gun",false)


func play_arrow_attack(target_unit: BattleUnit, on_impact: Callable = Callable()) -> void:
	_attack(target_unit,on_impact,"arrow",false)


func play_attack_by_class(target_unit: BattleUnit, on_impact: Callable = Callable(), is_skill: bool=false) -> void:
	if not is_ally:
		play_melee_attack(target_unit,on_impact)
		return
	var cat := merc_data.category if merc_data!=null else "전사"
	_attack(target_unit,on_impact,JobDb.attack_type_for(cat,is_skill),is_skill)


## These clocks preserve the old animation contact boundaries: melee .30,
## spell .40, gun .10, arrow .16 windup + .16 travel. No visual ever deals
## damage. Bound to this unit, the contact clock is canceled on checkpoint exit.
func _attack(target_unit: BattleUnit, impact: Callable, kind: String, heavy: bool) -> void:
	if not is_inside_tree() or not is_instance_valid(target_unit):
		return
	var t := 0.30
	match kind:
		"lightning","holy": t=0.40
		"gun": t=0.10
		"arrow": t=0.32
	var side := 1.0 if is_ally else -1.0
	var local_inv:=get_global_transform().affine_inverse()
	var dest:=local_inv*target_unit.contact_world()
	var from:=local_inv*contact_world()
	# Turn-based reach remains unchanged; cap the *visual* step to avoid crossing
	# 500+ px in seven frames from a back formation slot.
	var reach:Vector2=(dest-from-Vector2(side*42.0,0)).limit_length(76.0 if heavy else 61.0)
	_pose(kind,minf(0.65,t+0.26),t,reach,heavy)
	if kind in ["slash","crush","claw","slam"] and not _calm():
		_emit_ink("ready",Vector2(55.0+side*24,119),t,heavy)

	if kind in ["holy","lightning","arrow","gun"]:
		_emit_ink("focus" if kind in ["holy","lightning"] else "turn",Vector2(55+side*20.0,83),t,heavy)
		var release := 0.04 if kind=="gun" else t-0.16
		_release_clock=create_tween()
		_release_clock.tween_interval(release)
		_release_clock.tween_callback(_projectile.bind(target_unit,kind,t-release,heavy))
	_contact_clock=create_tween()
	_contact_clock.tween_interval(t)
	_contact_clock.tween_callback(func():
		if not is_queued_for_deletion() and is_instance_valid(target_unit) and not target_unit.is_queued_for_deletion() and impact.is_valid():
			impact.call()
	)


func _projectile(target: BattleUnit, kind: String, seconds: float, heavy: bool) -> void:
	if _calm() or not is_instance_valid(target) or not is_inside_tree(): return
	var host := get_parent() as CanvasItem
	if host==null: return
	var fx:=Ink.new()
	fx.mark={"lightning":"bolt","holy":"ray","arrow":"shaft","gun":"tracer"}.get(kind,"shaft")
	fx.name="Ink_"+fx.mark
	fx.life=seconds;fx.bold=false;fx.z_index=10
	var start:=_mesh_anchor_world(_release_uv)
	var finish:=target.contact_world()
	var inv := host.get_global_transform().affine_inverse()
	host.add_child(fx);fx.position=inv*start;fx.end=(inv*finish)-fx.position


func cancel_pending_choreography() -> void:
	for clock in [_contact_clock,_release_clock]:
		if clock!=null and clock.is_valid(): clock.kill()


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
		ft.on_finished = Callable(floating_text_pool,"release")
	else:
		ft = FloatingTextScene.new()
		get_parent().add_child(ft)
	var txt := "-%d" % dmg
	var col := Color("ffc7ad") if not is_crit else Color("ffde91")
	ft.popup(txt,col,get_global_transform()*Vector2(55,6),is_crit)

	if not is_dead:
		_pose("hit",0.33 if is_crit else 0.25,0.0,Vector2.ZERO,is_crit)
	if is_ally and get_stat_buff("PROT")>0.0 and atk_type!="bleed":
		_emit_ink("block",Vector2(78,114),0.28,false,false)


## 유닛 중앙에 1회성 pixelfx 도트 이펙트 시트를 재생합니다 (포효, 광폭화, 토템 소환 등).
func play_vfx_oneshot(sheet_path: String, tint: Color = Color.WHITE, sc: Vector2 = Vector2(1.15, 1.15)) -> void:
	if _calm() or not is_inside_tree() or sheet_path.is_empty():
		return
	UiKit.spawn_pixelfx_oneshot(self, sheet_path, Vector2(size.x * 0.5, size.y * 0.48), sc, tint)


## 다키스트 던전 시그니처: 공격 타입(베기/번개/총/화살/발톱/출혈/강타)에 맞는 pixelfx 도트 애니메이션 시트를 재생합니다.
func _spawn_hit_effect(is_crit: bool, atk_type: String = "slash") -> void:
	# One impact, emitted only after the real committed hit.
	var kind := atk_type
	if kind=="magic": kind="lightning"
	if kind=="ranged": kind="arrow"
	var local:=_breath_rig.get_global_transform().affine_inverse()*contact_world()
	var fx:=_emit_ink(kind,Vector2.ZERO,0.42 if is_crit else 0.34,is_crit,true)
	if fx!=null:
		fx.reparent(_breath_rig,false)
		fx.position=local
		# The target-side mark faces the incoming side, remains attached during recoil.


func play_status_vfx(vfx_kind: String) -> void:
	play_support_motion(vfx_kind)


## 하위 호환
func _spawn_hit_slash_effect(is_crit: bool) -> void:
	_spawn_hit_effect(is_crit, "slash")


## 타격 효과음을 재생합니다. (크리티컬 / 일반)
func _play_hit_sound(is_crit: bool) -> void:
	if not is_inside_tree() or DisplayServer.get_name() == "headless":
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
	player.pitch_scale = 1.02 if is_crit else 1.0
	player.volume_db = 2.0 if is_crit else 0.0
	player.play()
	if sfx_pool == null and not player.finished.is_connected(player.queue_free):
		player.finished.connect(player.queue_free)


## 유닛 사망 시 연출을 실행합니다.
func _on_death() -> void:
	is_dead=true
	is_active_turn=false
	is_valid_target=false
	is_target_selected=false
	_head_target_marker.hide();_head_turn_marker.hide()
	_ground_active_aura.hide();_ground_target_bracket.hide()
	if _status_box: _status_box.modulate=Color("a5a0a7")
	_pose("fall",0.38)


func play_defend_effect() -> void:
	play_support_motion("guard")


## 마우스 클릭 시 시그널 전달 (좌클릭: 선택/정보, 우클릭: 정보창 팝업)
func _gui_input(event: InputEvent) -> void:
	if is_dead:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			accept_event();clicked.emit(self)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			accept_event();info_requested.emit(self)
