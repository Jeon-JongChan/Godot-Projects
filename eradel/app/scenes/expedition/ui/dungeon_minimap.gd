## 하단 우측 컴팩트 3×3 던전 미니맵 및 중앙 대형 고딕 양피지 탐사 지도 오버레이(A안 + Stage 5 에셋)를 소유하는 UI 헬퍼.
## Word 시안(p.2 그림1·2)의 양피지·쇠사슬·석조 방 일러스트·복도·안개·황금 인장·보스방 해금 비주얼을 제공합니다.
class_name DungeonMinimap
extends RefCounted

signal auto_turn_pressed
signal retreat_pressed
signal room_selected(room_id: int)

const STATE_HIDDEN: int = 0
const STATE_REVEALED: int = 1
const STATE_CLEARED: int = 2

const TEX_PARCHMENT_BG := "res://assets/sprites/ui/map/map_parchment_bg.png"
const TEX_CORRIDOR := "res://assets/sprites/ui/map/map_corridor_stone.png"
const TEX_UNKNOWN := "res://assets/sprites/ui/map/map_room_unknown.png"
const TEX_ROOM_BY_TYPE := {
	"start": "res://assets/sprites/ui/map/map_room_start.png",
	"monster": "res://assets/sprites/ui/map/map_room_combat.png",
	"treasure": "res://assets/sprites/ui/map/map_room_treasure.png",
	"event": "res://assets/sprites/ui/map/map_room_event.png",
	"shop": "res://assets/sprites/ui/map/map_room_shop.png",
	"boss": "res://assets/sprites/ui/map/map_room_boss.png",
}

const TYPE_GLYPH := {
	"start": "⚑",
	"monster": "⚔",
	"treasure": "💰",
	"event": "❗",
	"shop": "🔥",
	"boss": "☠",
}

const TYPE_LABEL := {
	"start": "시작 방",
	"monster": "전투 방",
	"treasure": "보물 방",
	"event": "이벤트 방",
	"shop": "휴식 방",
	"boss": "숨겨진 보스 방",
}

const FOG_SHADER_CODE := """
shader_type canvas_item;
uniform float fog_density : hint_range(0.0, 1.0) = 0.72;
uniform float time_sec = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash(i + vec2(0.0, 0.0)), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}
void fragment() {
	vec2 centered = (UV - vec2(0.5)) * vec2(1.55, 1.85);
	float dist = length(centered);
	float n = noise(UV * 6.0 + vec2(0.15, -0.08)) * 0.5 + noise(UV * 12.0) * 0.5;
	float edge_mask = smoothstep(0.28, 0.92, dist + (n - 0.5) * 0.35);
	float alpha = clamp(edge_mask * fog_density, 0.0, 0.90);
	COLOR = vec4(0.025, 0.022, 0.020, alpha);
}
"""

var _rooms: Dictionary = {}
var _current_room: int = 5
var _boss_unlocked: bool = false
var _cleared_count: int = 1
var _expedition_cycle: int = 1
var _boss_name: String = ""
var _finished: bool = false
var _interactive: bool = false

# 하단 컴팩트 미니맵 참조
var _grid_root: VBoxContainer = null
var _progress_bar: ProgressBar = null
var _progress_label: Label = null
var _btn_auto_turn: Button = null
var _btn_retreat: Button = null
var _btn_toggle_map: Button = null

# 중앙 대형 고딕 탐사 지도 오버레이 참조
var _overlay_root: Control = null
var _overlay_fog_rect: ColorRect = null
var _overlay_title_lbl: Label = null
var _overlay_grid_root: VBoxContainer = null
var _overlay_prog_lbl: Label = null
var _overlay_hint_lbl: Label = null


## 3×3 방 상태·현재 위치·보스방 해금 여부·진행도를 반영해 하단 미니맵과 대형 지도를 모두 갱신합니다.
func refresh_grid(
	rooms: Dictionary,
	current_room: int,
	boss_unlocked: bool,
	cleared_count: int,
	expedition_cycle: int,
	finished: bool,
	interactive: bool,
	boss_name: String = ""
) -> void:
	_rooms = rooms
	_current_room = current_room
	_boss_unlocked = boss_unlocked
	_cleared_count = cleared_count
	_expedition_cycle = expedition_cycle
	_finished = finished
	_interactive = interactive
	if boss_name != "":
		_boss_name = boss_name
	_refresh_minimap()
	_refresh_overlay()


## 하위 호환용: 전투 기록 탭은 기획 개편으로 제거되었습니다.
func refresh_log() -> void:
	pass


## 철수 버튼의 비활성 상태를 설정합니다.
func set_retreat_disabled(value: bool) -> void:
	if _btn_retreat != null:
		_btn_retreat.disabled = value


## 자동 진행 버튼의 비활성 상태를 설정합니다.
func set_auto_disabled(value: bool) -> void:
	if _btn_auto_turn != null:
		_btn_auto_turn.disabled = value


## 대형 탐사 지도 오버레이의 표시 여부를 전환합니다.
func set_overlay_visible(show_map: bool) -> void:
	if _overlay_root != null and is_instance_valid(_overlay_root):
		_overlay_root.visible = show_map
		if show_map:
			_refresh_overlay()


## 대형 탐사 지도 오버레이를 토글합니다.
func toggle_overlay() -> void:
	set_overlay_visible(not is_overlay_visible())


## 현재 대형 탐사 지도 오버레이가 열려 있는지 반환합니다.
func is_overlay_visible() -> bool:
	return _overlay_root != null and is_instance_valid(_overlay_root) and _overlay_root.visible


## 하단 우측 컴팩트 3×3 던전 미니맵 패널(반응형 비율 확장 & 1280px 수납 보장)을 생성합니다.
func build(_max_stage: int = 3, _log_lines: Array[String] = []) -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.0
	p.custom_minimum_size = Vector2(440, 234)
	p.add_theme_stylebox_override("panel", UiKit.style_texture(UiKit.UI_PANEL_GOTHIC, 16, 8, 6))

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_bottom", 2)
	p.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	# 상단 헤더 바 (미니맵 타이틀 + 대형 지도 토글 + 자동 진행 + 철수)
	var header_bar := HBoxContainer.new()
	header_bar.add_theme_constant_override("separation", 5)
	vbox.add_child(header_bar)

	var title := Label.new()
	title.text = "🗺 미니맵"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color("e6c87a"))
	header_bar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_bar.add_child(spacer)

	_btn_toggle_map = UiKit.button("지도 [M]", UiKit.GOLD)
	_btn_toggle_map.custom_minimum_size = Vector2(68, 24)
	_btn_toggle_map.pressed.connect(toggle_overlay)
	header_bar.add_child(_btn_toggle_map)

	_btn_auto_turn = UiKit.button("▶ 자동", UiKit.GREEN)
	_btn_auto_turn.custom_minimum_size = Vector2(66, 24)
	_btn_auto_turn.pressed.connect(func(): auto_turn_pressed.emit())
	header_bar.add_child(_btn_auto_turn)

	_btn_retreat = UiKit.button("철수", UiKit.RED)
	_btn_retreat.custom_minimum_size = Vector2(52, 24)
	_btn_retreat.pressed.connect(func(): retreat_pressed.emit())
	header_bar.add_child(_btn_retreat)

	# 중앙 3×3 + 숨겨진 보스방 영역 (어두운 양피지 텍스처 바탕)
	var content_area := PanelContainer.new()
	content_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_area.clip_contents = true
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color("0c0907")
	c_sb.border_color = Color("473824")
	c_sb.set_border_width_all(1)
	content_area.add_theme_stylebox_override("panel", c_sb)
	vbox.add_child(content_area)

	var mini_bg_tex := UiKit.get_cached_texture(TEX_PARCHMENT_BG)
	if mini_bg_tex != null:
		var mini_bg := TextureRect.new()
		mini_bg.texture = mini_bg_tex
		mini_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mini_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		mini_bg.modulate = Color(0.32, 0.28, 0.24, 0.72)
		mini_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		mini_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content_area.add_child(mini_bg)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	content_area.add_child(center)

	_grid_root = VBoxContainer.new()
	_grid_root.alignment = BoxContainer.ALIGNMENT_CENTER
	_grid_root.add_theme_constant_override("separation", 2)
	center.add_child(_grid_root)

	# 하단 탐사 진행도 바
	var prog_box := HBoxContainer.new()
	prog_box.add_theme_constant_override("separation", 8)
	vbox.add_child(prog_box)

	_progress_label = Label.new()
	_progress_label.text = "탐사 진행도: 1 / 9"
	_progress_label.add_theme_font_size_override("font_size", 11)
	_progress_label.add_theme_color_override("font_color", Color("d4c4a1"))
	prog_box.add_child(_progress_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress_bar.custom_minimum_size = Vector2(0, 12)
	_progress_bar.max_value = 9
	_progress_bar.value = 1
	_progress_bar.show_percentage = false
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color("17130f")
	bg_sb.border_color = Color("3d3324")
	bg_sb.set_border_width_all(1)
	_progress_bar.add_theme_stylebox_override("background", bg_sb)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = Color("c89b3c")
	_progress_bar.add_theme_stylebox_override("fill", fill_sb)
	prog_box.add_child(_progress_bar)

	_refresh_minimap()
	return p


## 중앙 배틀 스테이지 위에 Word 문서 시안(p.2 그림1·2) 수준의 대형 양피지·쇠사슬·석조 탐사 지도 오버레이를 생성합니다.
func build_map_overlay(parent: Control) -> Control:
	var backdrop := ColorRect.new()
	backdrop.name = "DungeonMapOverlay"
	backdrop.color = Color(0.015, 0.012, 0.010, 0.90)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.z_index = 35
	backdrop.visible = false
	parent.add_child(backdrop)
	_overlay_root = backdrop

	# 반응형 중앙 양피지 지도 컨테이너 (전체 스테이지 높이에 맞춰 꽉 차게 표시)
	var outer_margin := MarginContainer.new()
	outer_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	outer_margin.add_theme_constant_override("margin_left", 24)
	outer_margin.add_theme_constant_override("margin_right", 24)
	outer_margin.add_theme_constant_override("margin_top", 6)
	outer_margin.add_theme_constant_override("margin_bottom", 6)
	backdrop.add_child(outer_margin)

	var board := Control.new()
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.clip_contents = true
	outer_margin.add_child(board)

	# 1) 양피지 + 쇠사슬·해골 배경 일러스트
	var bg_tex := UiKit.get_cached_texture(TEX_PARCHMENT_BG)
	if bg_tex != null:
		var parchment := TextureRect.new()
		parchment.texture = bg_tex
		parchment.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		parchment.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		parchment.set_anchors_preset(Control.PRESET_FULL_RECT)
		parchment.mouse_filter = Control.MOUSE_FILTER_IGNORE
		board.add_child(parchment)
	else:
		var fallback := ColorRect.new()
		fallback.color = Color("2a2117")
		fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		board.add_child(fallback)

	# 2) 미탐색 안개(Fog of War) 비네트 셰이더 (탐사 진행도에 따라 점차 걷힘)
	_overlay_fog_rect = ColorRect.new()
	_overlay_fog_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_fog_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = FOG_SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("fog_density", 0.78)
	_overlay_fog_rect.material = mat
	board.add_child(_overlay_fog_rect)

	# 3) 전경 UI 레이어 (상단 바 + 중앙 3×3 석조 카드 그리드 + 하단 석판 진행도 배너)
	var ui_margin := MarginContainer.new()
	ui_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_margin.add_theme_constant_override("margin_left", 28)
	ui_margin.add_theme_constant_override("margin_right", 28)
	ui_margin.add_theme_constant_override("margin_top", 8)
	ui_margin.add_theme_constant_override("margin_bottom", 8)
	board.add_child(ui_margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	ui_margin.add_child(vbox)

	# 상단 타이틀 바
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr)

	var title_bg := PanelContainer.new()
	var tb_sb := StyleBoxFlat.new()
	tb_sb.bg_color = Color(0.06, 0.045, 0.035, 0.82)
	tb_sb.border_color = Color("8c6d3b")
	tb_sb.set_border_width_all(1)
	tb_sb.set_corner_radius_all(4)
	tb_sb.content_margin_left = 10
	tb_sb.content_margin_right = 10
	tb_sb.content_margin_top = 3
	tb_sb.content_margin_bottom = 3
	title_bg.add_theme_stylebox_override("panel", tb_sb)
	hdr.add_child(title_bg)

	_overlay_title_lbl = UiKit.title("던전 탐사 — 어둠의 균열 · 제 1원정", 14, UiKit.GOLD2)
	title_bg.add_child(_overlay_title_lbl)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)

	var close_btn := UiKit.button("전장 보기 [M]", UiKit.GOLD)
	close_btn.custom_minimum_size = Vector2(102, 26)
	close_btn.pressed.connect(func(): set_overlay_visible(false))
	hdr.add_child(close_btn)

	# 중앙 3×3 + 숨겨진 보스방 그리드
	var grid_center := CenterContainer.new()
	grid_center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(grid_center)

	_overlay_grid_root = VBoxContainer.new()
	_overlay_grid_root.alignment = BoxContainer.ALIGNMENT_CENTER
	_overlay_grid_root.add_theme_constant_override("separation", 0)
	grid_center.add_child(_overlay_grid_root)

	# 하단 석판 탐사 진행도 배너 (Word 시안 하단 중앙 석판 스타일)
	var foot_center := CenterContainer.new()
	vbox.add_child(foot_center)

	var plaque := PanelContainer.new()
	plaque.custom_minimum_size = Vector2(460, 42)
	plaque.add_theme_stylebox_override("panel", UiKit.style_texture(UiKit.UI_PANEL_GOTHIC, 14, 16, 4))
	foot_center.add_child(plaque)

	var pv := VBoxContainer.new()
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_theme_constant_override("separation", 0)
	plaque.add_child(pv)

	_overlay_prog_lbl = Label.new()
	_overlay_prog_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_prog_lbl.text = "탐사 진행도: 1 / 9 (시작 방 완료)"
	_overlay_prog_lbl.add_theme_font_size_override("font_size", 13)
	_overlay_prog_lbl.add_theme_color_override("font_color", Color("f2d78a"))
	_overlay_prog_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	_overlay_prog_lbl.add_theme_constant_override("outline_size", 3)
	pv.add_child(_overlay_prog_lbl)

	_overlay_hint_lbl = Label.new()
	_overlay_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_hint_lbl.text = "현재 위치: 시작 방 (입구) · 인접한 방과 복도가 드러나 있습니다."
	_overlay_hint_lbl.add_theme_font_size_override("font_size", 10)
	_overlay_hint_lbl.add_theme_color_override("font_color", Color("cfc3aa"))
	pv.add_child(_overlay_hint_lbl)

	_refresh_overlay()
	return backdrop


## 하단 컴팩트 3×3 방·복도와 숨겨진 10번 보스방 UI를 현재 상태로 다시 그립니다.
func _refresh_minimap() -> void:
	if _grid_root == null:
		return
	for c in _grid_root.get_children():
		_grid_root.remove_child(c)
		c.queue_free()

	if _boss_unlocked and _rooms.has(10):
		var boss_row := HBoxContainer.new()
		boss_row.alignment = BoxContainer.ALIGNMENT_CENTER
		boss_row.add_child(_create_room_cell(10, true))
		_grid_root.add_child(boss_row)

		var boss_link := HBoxContainer.new()
		boss_link.alignment = BoxContainer.ALIGNMENT_CENTER
		var v_cor := ColorRect.new()
		v_cor.custom_minimum_size = Vector2(4, 6)
		v_cor.color = Color("c84a42")
		boss_link.add_child(v_cor)
		_grid_root.add_child(boss_link)

	for r in 3:
		var row_box := HBoxContainer.new()
		row_box.alignment = BoxContainer.ALIGNMENT_CENTER
		row_box.add_theme_constant_override("separation", 2)
		for c in 3:
			var id: int = r * 3 + c + 1
			row_box.add_child(_create_room_cell(id, false))
			if c < 2:
				row_box.add_child(_create_h_corridor(id, id + 1))
		_grid_root.add_child(row_box)

		if r < 2:
			var v_row := HBoxContainer.new()
			v_row.alignment = BoxContainer.ALIGNMENT_CENTER
			v_row.add_theme_constant_override("separation", 2)
			for c in 3:
				var top_id: int = r * 3 + c + 1
				var bot_id: int = (r + 1) * 3 + c + 1
				v_row.add_child(_create_v_corridor(top_id, bot_id))
				if c < 2:
					var gap := Control.new()
					gap.custom_minimum_size = Vector2(16, 7)
					v_row.add_child(gap)
			_grid_root.add_child(v_row)

	if _progress_bar != null:
		_progress_bar.value = clampi(_cleared_count, 0, 9)
	if _progress_label != null:
		if _boss_unlocked:
			_progress_label.text = "제 %d원정 · 9 / 9 보스 해금!" % _expedition_cycle
			_progress_label.add_theme_color_override("font_color", Color("ff6b57"))
		else:
			_progress_label.text = "제 %d원정 · 탐사 %d / 9" % [_expedition_cycle, _cleared_count]
			_progress_label.add_theme_color_override("font_color", Color("d4c4a1"))


## 중앙 대형 양피지 탐사 지도 오버레이의 3×3 일러스트 방 카드·석조 복도·보스방·안개를 갱신합니다.
func _refresh_overlay() -> void:
	if _overlay_grid_root == null:
		return
	for c in _overlay_grid_root.get_children():
		_overlay_grid_root.remove_child(c)
		c.queue_free()

	if _overlay_title_lbl != null:
		_overlay_title_lbl.text = "던전 탐사 — 어둠의 균열 · 제 %d원정" % _expedition_cycle

	# 탐사 진행도에 따라 외곽 검은 안개 농도를 동적으로 완화 (1/9: 짙은 안개 → 9/9: 걷힘)
	if _overlay_fog_rect != null and _overlay_fog_rect.material is ShaderMaterial:
		var ratio: float = clampf(float(_cleared_count) / 9.0, 0.0, 1.0)
		var density: float = 0.22 if _boss_unlocked else lerpf(0.84, 0.28, ratio)
		(_overlay_fog_rect.material as ShaderMaterial).set_shader_parameter("fog_density", density)

	var card_w: int = 196
	var card_h: int = 62 if _boss_unlocked else 78
	var vlink_h: int = 16 if _boss_unlocked else 20

	# 1) 9/9 클리어 시 상단 숨겨진 보스방 일러스트 카드
	if _boss_unlocked and _rooms.has(10):
		var boss_row := HBoxContainer.new()
		boss_row.alignment = BoxContainer.ALIGNMENT_CENTER
		boss_row.add_child(_create_overlay_boss_card())
		_overlay_grid_root.add_child(boss_row)

		var b_link := HBoxContainer.new()
		b_link.alignment = BoxContainer.ALIGNMENT_CENTER
		var b_bar := PanelContainer.new()
		b_bar.custom_minimum_size = Vector2(180, 16)
		var bb_sb := StyleBoxFlat.new()
		bb_sb.bg_color = Color("4a1212")
		bb_sb.border_color = Color("ff594d")
		bb_sb.set_border_width_all(1)
		bb_sb.set_corner_radius_all(3)
		b_bar.add_theme_stylebox_override("panel", bb_sb)
		var b_lbl := Label.new()
		b_lbl.text = "숨겨진 통로 개방! (9/9 클리어)"
		b_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b_lbl.add_theme_font_size_override("font_size", 9)
		b_lbl.add_theme_color_override("font_color", Color("ffd4cc"))
		b_bar.add_child(b_lbl)
		b_link.add_child(b_bar)
		_overlay_grid_root.add_child(b_link)

	# 2) 3×3 석조 일러스트 방 카드 + 석조 복도 팻말
	for r in 3:
		var row_box := HBoxContainer.new()
		row_box.alignment = BoxContainer.ALIGNMENT_CENTER
		row_box.add_theme_constant_override("separation", 0)
		for c in 3:
			var id: int = r * 3 + c + 1
			row_box.add_child(_create_overlay_room_card(id, card_w, card_h))
			if c < 2:
				row_box.add_child(_create_overlay_h_corridor(id, id + 1, card_h))
		_overlay_grid_root.add_child(row_box)

		if r < 2:
			var v_row := HBoxContainer.new()
			v_row.alignment = BoxContainer.ALIGNMENT_CENTER
			v_row.add_theme_constant_override("separation", 0)
			for c in 3:
				var top_id: int = r * 3 + c + 1
				var bot_id: int = (r + 1) * 3 + c + 1
				v_row.add_child(_create_overlay_v_corridor(top_id, bot_id, card_w, vlink_h))
				if c < 2:
					var gap := Control.new()
					gap.custom_minimum_size = Vector2(64, vlink_h)
					v_row.add_child(gap)
			_overlay_grid_root.add_child(v_row)

	# 3) 하단 석판 진행도 및 안내 문구 갱신
	if _overlay_prog_lbl != null:
		if _boss_unlocked:
			_overlay_prog_lbl.text = "탐사 진행도: 9 / 9 (전체 클리어 완료!)"
			_overlay_prog_lbl.add_theme_color_override("font_color", Color("ff806e"))
		elif _cleared_count <= 1:
			_overlay_prog_lbl.text = "탐사 진행도: 1 / 9 (시작 방 완료)"
			_overlay_prog_lbl.add_theme_color_override("font_color", Color("f2d78a"))
		else:
			_overlay_prog_lbl.text = "탐사 진행도: %d / 9" % _cleared_count
			_overlay_prog_lbl.add_theme_color_override("font_color", Color("f2d78a"))
	if _overlay_hint_lbl != null:
		if _boss_unlocked:
			_overlay_hint_lbl.text = "모든 방 클리어 완료 → 상단 숨겨진 보스 방을 클릭해 진입하세요!"
		elif _interactive:
			var cur_title: String = str(_rooms.get(_current_room, {}).get("title", "%d번 방" % _current_room))
			_overlay_hint_lbl.text = "현재 위치: %d번 방 (%s) · 인접한 방과 복도가 드러나 있습니다." % [_current_room, cur_title]
		else:
			_overlay_hint_lbl.text = "전투 진행 중 · 완료 후 인접한 방의 안개가 걷힙니다."


## 대형 지도 상단의 숨겨진 보스방 일러스트 카드를 생성합니다.
func _create_overlay_boss_card() -> Control:
	var data: Dictionary = _rooms.get(10, {})
	var st: int = int(data.get("state", STATE_HIDDEN))
	var is_cleared: bool = (st == STATE_CLEARED)
	var can_enter: bool = _interactive and not _finished and (st == STATE_REVEALED)
	var display_boss: String = _boss_name if _boss_name != "" else str(data.get("title", "균열의 수호자"))

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(246, 56)
	btn.disabled = not can_enter
	btn.clip_contents = true
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_enter else Control.CURSOR_ARROW

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1f0808")
	sb.border_color = Color("ff4444") if not is_cleared else Color("d4a442")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	var hover_sb: StyleBoxFlat = sb.duplicate()
	hover_sb.border_color = Color("ffd700")
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("disabled", sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)

	var boss_tex := UiKit.get_cached_texture(str(TEX_ROOM_BY_TYPE["boss"]))
	if boss_tex != null:
		var tr := TextureRect.new()
		tr.texture = boss_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(tr)

	# 하단 텍스트 가독성용 어두운 밴드
	var band := ColorRect.new()
	band.color = Color(0.05, 0.01, 0.01, 0.72)
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.42
	band.anchor_bottom = 1.0
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(band)

	var tv := VBoxContainer.new()
	tv.anchor_left = 0.0
	tv.anchor_right = 1.0
	tv.anchor_top = 0.42
	tv.anchor_bottom = 1.0
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_theme_constant_override("separation", 0)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(tv)

	var l1 := Label.new()
	l1.text = "[숨겨진 보스 방]"
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l1.add_theme_font_size_override("font_size", 10)
	l1.add_theme_color_override("font_color", Color("ffb3a8"))
	l1.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	l1.add_theme_constant_override("outline_size", 3)
	l1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(l1)

	var l2 := Label.new()
	l2.text = display_boss
	l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l2.add_theme_font_size_override("font_size", 12)
	l2.add_theme_color_override("font_color", Color("ffffff"))
	l2.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	l2.add_theme_constant_override("outline_size", 3)
	l2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(l2)

	if can_enter:
		btn.pressed.connect(func(): room_selected.emit(10))
	return btn


## 대형 지도의 단일 3×3 방 일러스트 카드(안개 숨김 / 미탐색 / 클리어 + 완료 황금 인장 + 현재 위치 배지)를 생성합니다.
func _create_overlay_room_card(room_id: int, card_w: int, card_h: int) -> Control:
	var card_size := Vector2(card_w, card_h)
	var data: Dictionary = _rooms.get(room_id, {})
	var st: int = int(data.get("state", STATE_HIDDEN))

	# 미발견(Hidden): 그림2처럼 어두운 안개 속에 완전히 묻히도록 빈 스페이서만 반환
	if st == STATE_HIDDEN:
		var fog_spacer := Control.new()
		fog_spacer.custom_minimum_size = card_size
		return fog_spacer

	var is_cur: bool = (room_id == _current_room) and not _finished
	var is_cleared: bool = (st == STATE_CLEARED)
	var rtype: String = str(data.get("type", "monster"))
	var rtitle: String = str(data.get("title", TYPE_LABEL.get(rtype, "구역")))
	var can_enter: bool = _interactive and not _finished and (st == STATE_REVEALED)

	var wrapper := Control.new()
	wrapper.custom_minimum_size = card_size

	var btn := Button.new()
	btn.set_anchors_preset(Control.PRESET_FULL_RECT)
	btn.disabled = not can_enter
	btn.clip_contents = true
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_enter else Control.CURSOR_ARROW

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("120e0a")
	sb.border_color = Color("ffd700") if is_cur else (Color("b59048") if is_cleared else (Color("e0a444") if can_enter else Color("4a4035")))
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(3)
	var hover_sb: StyleBoxFlat = sb.duplicate()
	hover_sb.border_color = Color("fff099")
	hover_sb.set_border_width_all(3)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("disabled", sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)
	wrapper.add_child(btn)

	# 방 타입별 전용 석조 일러스트 텍스처
	var tex_path: String = str(TEX_ROOM_BY_TYPE.get(rtype, TEX_ROOM_BY_TYPE["monster"])) if is_cleared else TEX_UNKNOWN
	var room_tex := UiKit.get_cached_texture(tex_path)
	if room_tex != null:
		var tr := TextureRect.new()
		tr.texture = room_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(tr)

	# 미탐색(Revealed) 상단 중앙 대형 '?' 엠블럼
	if not is_cleared:
		var q_lbl := Label.new()
		q_lbl.text = "?"
		q_lbl.anchor_left = 0.0
		q_lbl.anchor_right = 1.0
		q_lbl.anchor_top = 0.02
		q_lbl.anchor_bottom = 0.56
		q_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		q_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		q_lbl.add_theme_font_size_override("font_size", 28 if card_h >= 70 else 22)
		q_lbl.add_theme_color_override("font_color", Color("e6dcc8"))
		q_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		q_lbl.add_theme_constant_override("outline_size", 4)
		q_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(q_lbl)

	# 하단 반투명 어두운 텍스트 밴드 (그림1·2처럼 일러스트 하단에 방 이름·유형 선명하게 표시)
	var band := ColorRect.new()
	band.color = Color(0.03, 0.024, 0.018, 0.74)
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.54
	band.anchor_bottom = 1.0
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(band)

	var tv := VBoxContainer.new()
	tv.anchor_left = 0.0
	tv.anchor_right = 1.0
	tv.anchor_top = 0.54
	tv.anchor_bottom = 1.0
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_theme_constant_override("separation", -1)
	tv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(tv)

	var top_lbl := Label.new()
	top_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top_lbl.text = "[%d. %s]" % [room_id, str(TYPE_LABEL.get(rtype, "구역"))] if is_cleared else "[%d. ???]" % room_id
	top_lbl.add_theme_font_size_override("font_size", 10)
	top_lbl.add_theme_color_override("font_color", Color("ffe699") if is_cur else (Color("e8d29c") if is_cleared else Color("e0d4bc")))
	top_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	top_lbl.add_theme_constant_override("outline_size", 3)
	top_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(top_lbl)

	var sub_lbl := Label.new()
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.text = rtitle if is_cleared else ("미탐색 (진입 가능)" if can_enter else "미탐색 구역")
	sub_lbl.add_theme_font_size_override("font_size", 10)
	sub_lbl.add_theme_color_override("font_color", Color("ffffff") if is_cleared else (Color("ffd066") if can_enter else Color("9e907a")))
	sub_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	sub_lbl.add_theme_constant_override("outline_size", 3)
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tv.add_child(sub_lbl)

	# 우측 오버레이 인장 배지 (현재 위치 황금 배너 + 완료 황금 원형 왁스 인장)
	if is_cur:
		var cur_badge := _create_seal_badge("현재\n위치", Color("664614"), Color("ffd700"), Vector2(34, 28), 4)
		cur_badge.position = Vector2(card_w - 28, -4)
		wrapper.add_child(cur_badge)
	if is_cleared:
		var done_badge := _create_seal_badge("완료", Color("7a5316"), Color("f5cf6b"), Vector2(30, 30), 15)
		done_badge.position = Vector2(card_w - 24, card_h - 32)
		wrapper.add_child(done_badge)

	if can_enter:
		btn.pressed.connect(func(): room_selected.emit(room_id))
	return wrapper


## 방 카드 우측 모서리의 황금 왁스 인장(완료) 또는 황금 배너(현재 위치)를 생성합니다.
func _create_seal_badge(txt: String, bg: Color, border: Color, sz: Vector2, radius: int) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = sz
	p.size = sz
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0, 0, 0, 0.7)
	sb.shadow_size = 3
	p.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.text = txt
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", Color("fff3c4"))
	lbl.add_theme_color_override("font_outline_color", Color(0.18, 0.1, 0.02, 0.95))
	lbl.add_theme_constant_override("outline_size", 2)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(lbl)
	return p


## 대형 지도의 가로 석조 복도 연결 통로를 생성합니다.
func _create_overlay_h_corridor(a: int, b: int, card_h: int) -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(64, card_h)
	var sa: int = int(_rooms.get(a, {}).get("state", STATE_HIDDEN))
	var sb: int = int(_rooms.get(b, {}).get("state", STATE_HIDDEN))
	if sa == STATE_HIDDEN or sb == STATE_HIDDEN:
		return box
	var both_cleared: bool = (sa == STATE_CLEARED and sb == STATE_CLEARED)
	var bridge := PanelContainer.new()
	bridge.custom_minimum_size = Vector2(64, 24)
	bridge.clip_contents = true
	var t_sb := StyleBoxFlat.new()
	t_sb.bg_color = Color("1e1812")
	t_sb.border_color = Color("b08a42") if both_cleared else Color("5c4e3c")
	t_sb.set_border_width_all(1)
	bridge.add_theme_stylebox_override("panel", t_sb)

	var cor_tex := UiKit.get_cached_texture(TEX_CORRIDOR)
	if cor_tex != null:
		var tr := TextureRect.new()
		tr.texture = cor_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.modulate = Color(1.0, 0.95, 0.85, 0.9) if both_cleared else Color(0.65, 0.62, 0.58, 0.85)
		bridge.add_child(tr)

	var lbl := Label.new()
	lbl.text = "복도"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", Color("f2dca2") if both_cleared else Color("c8bca6"))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 3)
	bridge.add_child(lbl)
	box.add_child(bridge)
	return box


## 대형 지도의 세로 석조 복도 연결 통로를 생성합니다.
func _create_overlay_v_corridor(a: int, b: int, card_w: int, link_h: int) -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(card_w, link_h)
	var sa: int = int(_rooms.get(a, {}).get("state", STATE_HIDDEN))
	var sb: int = int(_rooms.get(b, {}).get("state", STATE_HIDDEN))
	if sa == STATE_HIDDEN or sb == STATE_HIDDEN:
		return box
	var both_cleared: bool = (sa == STATE_CLEARED and sb == STATE_CLEARED)
	var bridge := PanelContainer.new()
	bridge.custom_minimum_size = Vector2(54, link_h)
	bridge.clip_contents = true
	var t_sb := StyleBoxFlat.new()
	t_sb.bg_color = Color("1e1812")
	t_sb.border_color = Color("b08a42") if both_cleared else Color("5c4e3c")
	t_sb.set_border_width_all(1)
	bridge.add_theme_stylebox_override("panel", t_sb)

	var cor_tex := UiKit.get_cached_texture(TEX_CORRIDOR)
	if cor_tex != null:
		var tr := TextureRect.new()
		tr.texture = cor_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.modulate = Color(1.0, 0.95, 0.85, 0.9) if both_cleared else Color(0.65, 0.62, 0.58, 0.85)
		bridge.add_child(tr)

	var lbl := Label.new()
	lbl.text = "복도"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 9)
	lbl.add_theme_color_override("font_color", Color("f2dca2") if both_cleared else Color("c8bca6"))
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	lbl.add_theme_constant_override("outline_size", 3)
	bridge.add_child(lbl)
	box.add_child(bridge)
	return box


## 하단 컴팩트 미니맵의 단일 방 셀(일러스트 배경 + 상태 증표)을 생성합니다.
func _create_room_cell(room_id: int, is_boss_room: bool) -> Control:
	var cell_size := Vector2(92, 26) if is_boss_room else Vector2(58, 32)
	var data: Dictionary = _rooms.get(room_id, {})
	var st: int = int(data.get("state", STATE_HIDDEN))

	if st == STATE_HIDDEN:
		var fog := Control.new()
		fog.custom_minimum_size = cell_size
		return fog

	var is_cur: bool = (room_id == _current_room) and not _finished
	var is_cleared: bool = (st == STATE_CLEARED)
	var rtype: String = str(data.get("type", "monster"))
	var glyph: String = str(TYPE_GLYPH.get(rtype, "⚔"))
	var can_enter: bool = _interactive and not _finished and (st == STATE_REVEALED)

	var btn := Button.new()
	btn.custom_minimum_size = cell_size
	btn.disabled = not can_enter
	btn.clip_contents = true
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_enter else Control.CURSOR_ARROW

	var tex_path: String = str(TEX_ROOM_BY_TYPE.get(rtype, TEX_ROOM_BY_TYPE["monster"])) if (is_cleared or is_boss_room) else TEX_UNKNOWN
	var cell_tex := UiKit.get_cached_texture(tex_path)
	if cell_tex != null:
		var tr := TextureRect.new()
		tr.texture = cell_tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.modulate = Color(0.55, 0.50, 0.45, 0.72)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(tr)

	var icon := "?"
	if is_boss_room:
		icon = "☠ 보스" if not is_cleared else "✔ 보스"
	elif is_cur:
		icon = "%s%d★" % [glyph, room_id]
	elif is_cleared:
		icon = "%s%d✔" % [glyph, room_id]
	else:
		icon = "%d ?" % room_id

	btn.text = icon
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	btn.add_theme_constant_override("outline_size", 3)

	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(3)
	if is_boss_room:
		sb.bg_color = Color("3a1212") if not is_cleared else Color("241a12")
		sb.border_color = Color("ff4d4d") if not is_cleared else Color("c8a24a")
		sb.set_border_width_all(2)
		btn.add_theme_color_override("font_color", Color("ffd4cf"))
		btn.add_theme_color_override("font_disabled_color", Color("d4a09a"))
	elif is_cur:
		sb.bg_color = Color("362412")
		sb.border_color = Color("ffd700")
		sb.set_border_width_all(2)
		btn.add_theme_color_override("font_color", Color("ffd700"))
		btn.add_theme_color_override("font_disabled_color", Color("ffd700"))
	elif is_cleared:
		sb.bg_color = Color("1c1812")
		sb.border_color = Color("c8a24a")
		sb.set_border_width_all(1)
		btn.add_theme_color_override("font_color", Color("f0d48a"))
		btn.add_theme_color_override("font_disabled_color", Color("d6b25e"))
	else:
		sb.bg_color = Color("231d16")
		sb.border_color = Color("e09f3e") if can_enter else Color("5c5142")
		sb.set_border_width_all(2 if can_enter else 1)
		btn.add_theme_color_override("font_color", Color("f4e6c8"))
		btn.add_theme_color_override("font_disabled_color", Color("8a7c66"))

	var hover_sb: StyleBoxFlat = sb.duplicate()
	hover_sb.bg_color = sb.bg_color.lightened(0.18)
	hover_sb.border_color = Color("ffd700")
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("disabled", sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)

	if can_enter:
		btn.pressed.connect(func(): room_selected.emit(room_id))
	return btn


## 가로 인접 두 방(a, b) 사이 복도를 그립니다. 두 방 중 하나라도 미발견이면 안개로 숨깁니다.
func _create_h_corridor(a: int, b: int) -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(16, 32)
	var sa: int = int(_rooms.get(a, {}).get("state", STATE_HIDDEN))
	var sb: int = int(_rooms.get(b, {}).get("state", STATE_HIDDEN))
	if sa == STATE_HIDDEN or sb == STATE_HIDDEN:
		return box
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(14, 4)
	bar.color = Color("c8a24a") if (sa == STATE_CLEARED and sb == STATE_CLEARED) else Color("6e5c44")
	box.add_child(bar)
	return box


## 세로 인접 두 방(a, b) 사이 복도를 그립니다. 두 방 중 하나라도 미발견이면 안개로 숨깁니다.
func _create_v_corridor(a: int, b: int) -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(58, 7)
	var sa: int = int(_rooms.get(a, {}).get("state", STATE_HIDDEN))
	var sb: int = int(_rooms.get(b, {}).get("state", STATE_HIDDEN))
	if sa == STATE_HIDDEN or sb == STATE_HIDDEN:
		return box
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(4, 7)
	bar.color = Color("c8a24a") if (sa == STATE_CLEARED and sb == STATE_CLEARED) else Color("6e5c44")
	box.add_child(bar)
	return box
