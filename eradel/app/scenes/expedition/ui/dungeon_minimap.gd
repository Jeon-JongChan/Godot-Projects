## 현재 위치에 실제 연결된 방향과 발견한 통로만 보여 주는 현장 수첩.
class_name DungeonMinimap
extends RefCounted

signal auto_turn_pressed
signal retreat_pressed
signal room_selected(room_id: int)
signal overlay_visibility_changed(shown: bool)

## Public map-state values also used by existing integrations and off-tree smoke probes.
const STATE_HIDDEN: int = 0
const STATE_REVEALED: int = 1
const STATE_CLEARED: int = 2

const TEX_PARCHMENT_BG := "res://assets/sprites/ui/map/map_parchment_bg.png"
const Journal := preload("res://scenes/expedition/ui/field_journal.gd")
var _journal:=Journal.new()
const Routes := preload("res://scripts/core/room_routes.gd")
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
var _prior_focus: WeakRef



## 발견한 방 상태·현재 위치·보스방 해금 여부·진행도를 반영해 하단 미니맵과 대형 지도를 모두 갱신합니다.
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
		if _overlay_root.visible==show_map:return
		if show_map:
			var focus:Control=_overlay_root.get_viewport().gui_get_focus_owner() if _overlay_root.is_inside_tree() else null
			_prior_focus=weakref(focus) if is_instance_valid(focus) else null
		_overlay_root.visible = show_map
		if show_map:
			_refresh_overlay()
			if _overlay_root.is_inside_tree() and is_instance_valid(_journal.close_button):
				_journal.close_button.grab_focus.call_deferred()
		overlay_visibility_changed.emit(show_map)
		if not show_map and _overlay_root.is_inside_tree():_restore_prior_focus.call_deferred()

func remember_return_focus(target:Control) -> void:
	if is_instance_valid(target):_prior_focus=weakref(target)

func _restore_prior_focus() -> void:
	if is_overlay_visible():return
	var target:Control=_prior_focus.get_ref() as Control if _prior_focus!=null else null
	_prior_focus=null
	if is_instance_valid(target) and not target.is_queued_for_deletion() and target.is_visible_in_tree() and target.focus_mode!=Control.FOCUS_NONE and (not target is BaseButton or not target.disabled):
		target.grab_focus()
	elif is_instance_valid(_btn_toggle_map) and _btn_toggle_map.is_visible_in_tree() and not _btn_toggle_map.disabled:
		_btn_toggle_map.grab_focus()


## 대형 탐사 지도 오버레이를 토글합니다.
func toggle_overlay() -> void:
	set_overlay_visible(not is_overlay_visible())


## 현재 대형 탐사 지도 오버레이가 열려 있는지 반환합니다.
func is_overlay_visible() -> bool:
	return _overlay_root != null and is_instance_valid(_overlay_root) and _overlay_root.visible


## 하단 우측 컴팩트 방향별 통로 패널(반응형 비율 확장 & 1280px 수납 보장)을 생성합니다.
func build(_max_stage: int = 3, _log_lines: Array[String] = []) -> Control:
	var p := PanelContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.0
	p.custom_minimum_size = Vector2(0, 182)
	p.name="RouteDesk"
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
	title.text = "주변 통로"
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

	# 중앙 인접 통로 영역 (어두운 양피지 텍스처 바탕)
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
	_progress_label.text = "탐사 기록"
	_progress_label.add_theme_font_size_override("font_size", 11)
	_progress_label.add_theme_color_override("font_color", Color("d4c4a1"))
	prog_box.add_child(_progress_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_progress_bar.custom_minimum_size = Vector2(0, 12)
	_progress_bar.max_value = 1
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


## 전장 위에 원본 방 일러스트로 방향 수첩을 엽니다.
func build_map_overlay(parent: Control) -> Control:
	_overlay_root=_journal.build(parent,self)
	_overlay_root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	return _overlay_root


## 하단 컴팩트 실제 연결된 방향과 발견·재방문 표시를 현재 상태로 다시 그립니다.
func _refresh_minimap() -> void:
	if _grid_root == null:
		return
	for c in _grid_root.get_children():
		_grid_root.remove_child(c)
		c.queue_free()

	var route_row := HFlowContainer.new()
	route_row.custom_minimum_size.x=176
	route_row.add_theme_constant_override("h_separation",4)
	route_row.add_theme_constant_override("v_separation",4)
	_grid_root.add_child(route_row)
	for id:int in Routes.neighbors(_rooms,_current_room,_boss_unlocked):
		if not Routes.can_enter(_rooms,_current_room,id,_boss_unlocked):continue
		var boss_room:bool=_rooms[id].type=="boss"
		var cell:=_create_room_cell(id,boss_room)
		var bearing:=Routes.bearing(_rooms,_current_room,id)
		cell.text=bearing.left(2)+(" · 보스" if boss_room else (" · 재방문" if int(_rooms[id].state)==STATE_CLEARED else " · 탐사"))
		cell.tooltip_text=bearing+" · "+(str(_rooms[id].title) if int(_rooms[id].state)==STATE_CLEARED or boss_room else "미탐색")
		cell.focus_mode=Control.FOCUS_ALL
		if is_overlay_visible():
			cell.set_meta("atlas_focus_before",Control.FOCUS_ALL)
			cell.focus_mode=Control.FOCUS_NONE
		route_row.add_child(cell)

	var known:=maxi(1,Routes.discovered(_rooms))
	if _progress_bar!=null:
		_progress_bar.max_value=known
		_progress_bar.value=_cleared_count
		_progress_bar.tooltip_text="지금까지 발견한 방 중 탐사를 마친 비율"
	if _progress_label!=null:
		_progress_label.text="제 %d원정 · 탐사 %d / 발견 %d" % [_expedition_cycle,_cleared_count,known]
		if _boss_unlocked:_progress_label.text+=" · 봉인문 개방"
		_progress_label.add_theme_color_override("font_color", Color("ff9e85") if _boss_unlocked else Color("d4c4a1"))


## 현재 위치에서 선택할 수 있는 조사 경로를 갱신합니다.
func _refresh_overlay() -> void:
	_journal.refresh(_rooms,_current_room,_boss_unlocked,_cleared_count,_interactive and not _finished)


## 현재 위치에 인접한 버튼. 숨은 칸은 호출되지 않는다.
func _create_room_cell(room_id:int, is_boss_room:bool) -> Button:
	var tapped:=UiKit.gothic_button("",UiKit.RED if is_boss_room else UiKit.GOLD2)
	tapped.custom_minimum_size=Vector2(80,27)
	tapped.add_theme_font_size_override("font_size",11)
	tapped.disabled=not _interactive or _finished
	tapped.pressed.connect(func():room_selected.emit(room_id))
	return tapped
