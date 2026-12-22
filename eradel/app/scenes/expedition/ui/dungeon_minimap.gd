## 하단 우측 3×3 던전 탐험 미니맵(숨겨진 10번 보스방·진행도 바·자동 진행/철수 버튼 포함)을 소유하는 UI 헬퍼.
## 기존 전투 기록 탭을 제거하고, 플레이어가 발견된 방을 클릭해 이동할 수 있도록 시그널을 전달합니다.
class_name DungeonMinimap
extends RefCounted

signal auto_turn_pressed
signal retreat_pressed
signal room_selected(room_id: int)

const STATE_HIDDEN: int = 0
const STATE_REVEALED: int = 1
const STATE_CLEARED: int = 2

const TYPE_GLYPH := {
	"start": "⚑",
	"monster": "⚔",
	"treasure": "💰",
	"event": "❗",
	"shop": "🏪",
	"boss": "☠",
}

var _rooms: Dictionary = {}
var _current_room: int = 5
var _boss_unlocked: bool = false
var _cleared_count: int = 1
var _expedition_cycle: int = 1
var _finished: bool = false
var _interactive: bool = false

var _grid_root: VBoxContainer = null
var _progress_bar: ProgressBar = null
var _progress_label: Label = null
var _btn_auto_turn: Button = null
var _btn_retreat: Button = null


## 3×3 방 상태·현재 위치·보스방 해금 여부·진행도를 반영해 미니맵을 다시 그립니다.
func refresh_grid(
	rooms: Dictionary,
	current_room: int,
	boss_unlocked: bool,
	cleared_count: int,
	expedition_cycle: int,
	finished: bool,
	interactive: bool
) -> void:
	_rooms = rooms
	_current_room = current_room
	_boss_unlocked = boss_unlocked
	_cleared_count = cleared_count
	_expedition_cycle = expedition_cycle
	_finished = finished
	_interactive = interactive
	_refresh_minimap()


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


## 하단 우측 3×3 던전 미니맵 패널(전투 기록 탭 제거됨)을 생성합니다.
func build(_max_stage: int = 3, _log_lines: Array[String] = []) -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.custom_minimum_size = Vector2(480, 234)
	var p_sb := StyleBoxFlat.new()
	p_sb.bg_color = Color("100e0b")
	p_sb.border_color = Color("3d3324")
	p_sb.set_border_width_all(1)
	p.add_theme_stylebox_override("panel", p_sb)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	p.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	# 상단 헤더 바 (미니맵 타이틀 + 자동 진행 + 철수)
	var header_bar := HBoxContainer.new()
	header_bar.add_theme_constant_override("separation", 6)
	vbox.add_child(header_bar)

	var title := Label.new()
	title.text = "🗺 던전 미니맵 (방 클릭으로 이동)"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color("e6c87a"))
	header_bar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_bar.add_child(spacer)

	_btn_auto_turn = UiKit.button("▶ 자동 진행", UiKit.GREEN)
	_btn_auto_turn.custom_minimum_size = Vector2(92, 24)
	_btn_auto_turn.pressed.connect(func(): auto_turn_pressed.emit())
	header_bar.add_child(_btn_auto_turn)

	_btn_retreat = UiKit.button("철수", UiKit.RED)
	_btn_retreat.custom_minimum_size = Vector2(62, 24)
	_btn_retreat.pressed.connect(func(): retreat_pressed.emit())
	header_bar.add_child(_btn_retreat)

	# 중앙 3×3 + 숨겨진 보스방 영역
	var content_area := PanelContainer.new()
	content_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color("0a0807")
	c_sb.border_color = Color("261f17")
	c_sb.set_border_width_all(1)
	content_area.add_theme_stylebox_override("panel", c_sb)
	vbox.add_child(content_area)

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


## 3×3 방·복도와 숨겨진 10번 보스방 UI를 현재 상태로 다시 그립니다.
func _refresh_minimap() -> void:
	if _grid_root == null:
		return
	for c in _grid_root.get_children():
		_grid_root.remove_child(c)
		c.queue_free()

	# 1) 상단 숨겨진 보스방 (10번 방 — 9/9 클리어 시 해금)
	if _boss_unlocked and _rooms.has(10):
		var boss_row := HBoxContainer.new()
		boss_row.alignment = BoxContainer.ALIGNMENT_CENTER
		boss_row.add_child(_create_room_cell(10, true))
		_grid_root.add_child(boss_row)

		var boss_link := HBoxContainer.new()
		boss_link.alignment = BoxContainer.ALIGNMENT_CENTER
		var v_cor := ColorRect.new()
		v_cor.custom_minimum_size = Vector2(4, 8)
		v_cor.color = Color("c84a42")
		boss_link.add_child(v_cor)
		_grid_root.add_child(boss_link)

	# 2) 3×3 그리드 (행 0: 1-2-3, 행 1: 4-5-6, 행 2: 7-8-9)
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
					gap.custom_minimum_size = Vector2(18, 8)
					v_row.add_child(gap)
			_grid_root.add_child(v_row)

	# 3) 하단 탐사 진행도 바 갱신
	if _progress_bar != null:
		_progress_bar.value = clampi(_cleared_count, 0, 9)
	if _progress_label != null:
		if _boss_unlocked:
			_progress_label.text = "제 %d원정 · 탐사 9 / 9 — 숨겨진 보스방 해금!" % _expedition_cycle
			_progress_label.add_theme_color_override("font_color", Color("ff6b57"))
		else:
			_progress_label.text = "제 %d원정 · 탐사 진행도: %d / 9" % [_expedition_cycle, _cleared_count]
			_progress_label.add_theme_color_override("font_color", Color("d4c4a1"))


## 단일 방 셀(Hidden: 빈 안개, Revealed: 진입 가능 버튼, Cleared: 완료 증표)을 생성합니다.
func _create_room_cell(room_id: int, is_boss_room: bool) -> Control:
	var cell_size := Vector2(88, 28) if is_boss_room else Vector2(54, 34)
	var data: Dictionary = _rooms.get(room_id, {})
	var st: int = int(data.get("state", STATE_HIDDEN))

	if st == STATE_HIDDEN:
		var fog := Control.new()
		fog.custom_minimum_size = cell_size
		return fog

	var is_cur: bool = (room_id == _current_room) and not _finished
	var is_cleared: bool = (st == STATE_CLEARED)
	var rtype: String = str(data.get("type", "monster"))
	var can_enter: bool = _interactive and not _finished and (st == STATE_REVEALED)

	var btn := Button.new()
	btn.custom_minimum_size = cell_size
	btn.disabled = not can_enter
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if can_enter else Control.CURSOR_ARROW

	var icon := "?"
	if is_boss_room:
		icon = "☠ 보스" if not is_cleared else "✔ 보스"
	elif is_cur:
		icon = "⚑%d✔" % room_id if is_cleared else "🔥%d" % room_id
	elif is_cleared:
		icon = "%d ✔" % room_id
	else:
		icon = "%d ?" % room_id
		if rtype == "start":
			icon = str(TYPE_GLYPH["start"])

	btn.text = icon
	btn.add_theme_font_size_override("font_size", 11)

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
		btn.add_theme_color_override("font_color", Color("c8a24a"))
		btn.add_theme_color_override("font_disabled_color", Color("b89344"))
	else:
		# Revealed (진입 가능)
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
	box.custom_minimum_size = Vector2(18, 34)
	var sa: int = int(_rooms.get(a, {}).get("state", STATE_HIDDEN))
	var sb: int = int(_rooms.get(b, {}).get("state", STATE_HIDDEN))
	if sa == STATE_HIDDEN or sb == STATE_HIDDEN:
		return box
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(16, 3)
	bar.color = Color("c8a24a") if (sa == STATE_CLEARED and sb == STATE_CLEARED) else Color("6e5c44")
	box.add_child(bar)
	return box


## 세로 인접 두 방(a, b) 사이 복도를 그립니다. 두 방 중 하나라도 미발견이면 안개로 숨깁니다.
func _create_v_corridor(a: int, b: int) -> Control:
	var box := CenterContainer.new()
	box.custom_minimum_size = Vector2(54, 8)
	var sa: int = int(_rooms.get(a, {}).get("state", STATE_HIDDEN))
	var sb: int = int(_rooms.get(b, {}).get("state", STATE_HIDDEN))
	if sa == STATE_HIDDEN or sb == STATE_HIDDEN:
		return box
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 8)
	bar.color = Color("c8a24a") if (sa == STATE_CLEARED and sb == STATE_CLEARED) else Color("6e5c44")
	box.add_child(bar)
	return box
