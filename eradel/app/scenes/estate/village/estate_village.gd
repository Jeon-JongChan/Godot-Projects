class_name EstateVillage
extends RefCounted
## 영지 마을 월드: 지형 캔버스·2.5D 건물 노드·말풍선을 만들고, 건물 선택 시 카메라 줌인 연출을 담당한다.
## 카메라 스크롤 값과 뷰 FSM 은 EstateWorld 가 소유하며, 여기서는 연출 트윈만 걸어준다.

## 소유 영지 월드(트윈 생성과 카메라 상태 접근용)
var estate: EstateWorld
## 파노라마 마을 월드 컨테이너(스크롤·줌 대상)
var world_container: Control
var _terrain_canvas: VillageVisuals.VillageTerrainCanvas
var _buildings_layer: Control
var facility_focus_nodes: Dictionary = {}
var _building_canvases: Array[VillageVisuals.VillageBuildingCanvas] = []
var _floating_bubbles: Array[Control] = []
var _bubble_base_y: Array[float] = []
var _anim_clock: float = 0.0
const Procession = preload("res://scenes/estate/village/procession.gd")
const TerracedSky = preload("res://scenes/estate/village/terraced_sky.gdshader")
var procession: Procession
var _sky_material: ShaderMaterial
var _tick_accum := 0.0
var _last_camera := -1.0
var _last_quiet := false
var _pending_camera_open: Dictionary = {}
const ART_STEP := 1.0/20.0

func quiet_motion() -> bool:
	return bool(SettingsManager.gameplay.get("reduced_motion",false)) or bool(SettingsManager.gameplay.get("photosensitivity",false))

func sync_view() -> void:
	if not is_instance_valid(world_container):return
	var x:=estate._current_scroll_x
	var quiet:=quiet_motion()
	if _sky_material!=null and (not is_equal_approx(_last_camera,x) or _last_quiet!=quiet):
		_sky_material.set_shader_parameter("camera_x",0.0 if quiet else x)
	_last_camera=x
	_last_quiet=quiet
	if is_instance_valid(procession):
		var viewport_rect:=estate.get_viewport_rect()
		var world_clip:=world_container.get_global_transform_with_canvas().affine_inverse()*viewport_rect
		procession.set_view(world_clip,quiet)



## 소유 월드를 받아 둔다.
func _init(p_estate: EstateWorld) -> void:
	estate = p_estate


## 마을 월드 컨테이너·지형·건물 레이어를 생성해 영지 월드에 붙인다.
func build_world() -> void:
	# 1. 파노라마 마을 월드 컨테이너 (2500 x 720)
	world_container = Control.new()
	world_container.custom_minimum_size = Vector2(EstateWorld.WORLD_WIDTH, EstateWorld.WORLD_HEIGHT)
	world_container.size = Vector2(EstateWorld.WORLD_WIDTH, EstateWorld.WORLD_HEIGHT)
	estate.add_child(world_container)

	var backdrop:=TextureRect.new()
	backdrop.name="TerracedPanorama"
	backdrop.texture=UiKit.get_cached_texture("res://assets/sprites/textures/village_estate_bg.png")
	backdrop.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode=TextureRect.STRETCH_SCALE
	backdrop.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	backdrop.mouse_filter=Control.MOUSE_FILTER_IGNORE
	backdrop.size=world_container.size
	_sky_material=ShaderMaterial.new()
	_sky_material.shader=TerracedSky
	backdrop.material=_sky_material
	world_container.add_child(backdrop)

	# 2. 마을 지형/도로/나무/가로등 캔버스
	_terrain_canvas = VillageVisuals.VillageTerrainCanvas.new()
	_terrain_canvas.separate_backdrop = backdrop.texture != null
	_terrain_canvas.building_defs = BuildingDb.DEFS
	_terrain_canvas.size = Vector2(EstateWorld.WORLD_WIDTH, EstateWorld.WORLD_HEIGHT)
	_terrain_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world_container.add_child(_terrain_canvas)

	procession = Procession.new()
	procession.size = world_container.size
	world_container.add_child(procession)
	sync_view()

	# 3. 2.5D 마을 건축물 레이어
	_buildings_layer = Control.new()
	_buildings_layer.size = Vector2(EstateWorld.WORLD_WIDTH, EstateWorld.WORLD_HEIGHT)
	_buildings_layer.mouse_filter = Control.MOUSE_FILTER_PASS
	world_container.add_child(_buildings_layer)
	rebuild()


## [업데이트 메서드] 지형·건물 캔버스 애니메이션과 말풍선 부유 효과를 한 프레임 진행한다.
func tick(delta: float) -> void:
	sync_view()
	if quiet_motion() or estate.get_tree().paused or is_instance_valid(estate._confirm_overlay) or is_instance_valid(estate._homeless_overlay):
		return
	_tick_accum += delta
	if _tick_accum < ART_STEP:return
	delta = _tick_accum
	_tick_accum=0.0
	_anim_clock += delta
	procession.step_seconds(delta)
	if is_instance_valid(_terrain_canvas):
		_terrain_canvas.update_tick(delta)
	for bc in _building_canvases:
		if is_instance_valid(bc) and bc.get_global_rect().grow(16).intersects(estate.get_viewport_rect()):
			bc.update_tick(delta)
	# 건물 머리 위 상태 말풍선 부드러운 상하 부유 애니메이션
	for i in range(_floating_bubbles.size()):
		var b := _floating_bubbles[i]
		if is_instance_valid(b):
			b.position.y = _bubble_base_y[i] + sin(_anim_clock * 3.0 + float(i) * 0.9) * 3.5


# ── 클래시 오브 클랜 스타일 2.5D 마을 건물 배치 생성 ──
func rebuild() -> void:
	var old_focus:=estate.get_viewport().gui_get_focus_owner()
	var old_id:=str(old_focus.get_meta("facility_id","")) if is_instance_valid(old_focus) else ""
	for c in _buildings_layer.get_children():
		_buildings_layer.remove_child(c)
		c.queue_free()
	facility_focus_nodes.clear()
	_building_canvases.clear()
	_floating_bubbles.clear()
	_bubble_base_y.clear()

	for def in BuildingDb.DEFS:
		var node := _create_building_node(def)
		_buildings_layer.add_child(node)
		facility_focus_nodes[str(def.id)]=node
	if estate.keyboard!=null and not old_id.is_empty():estate.keyboard.preserve_rebuild(old_id)


## 각 건물을 텍스트 카드가 아닌 실제 2.5D 건축물 + 상단 부유 말풍선 + 하단 명패 배지로 구성
func _create_building_node(def: Dictionary) -> Control:
	var r: Rect2 = def.rect
	var root := Control.new()
	root.position = r.position
	root.size = r.size
	root.pivot_offset = r.size * 0.5
	root.name="Facility_"+str(def.id)
	root.set_meta("facility_id",str(def.id))
	root.focus_mode=Control.FOCUS_ALL
	root.accessibility_name=str(def.name)+" 시설 열기"
	root.accessibility_description=str(def.tag)+" · Enter 또는 Space"
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	var is_dungeon: bool = (def.id == "dungeon_gate")
	var lv: int = GameState.buildings.get(def.name, 1)

	# 1. 2.5D 건축물 그래픽 캔버스 ([업데이트 메서드] 대상 목록에 등록)
	var art_canvas := VillageVisuals.VillageBuildingCanvas.new()
	art_canvas.def = def
	art_canvas.size = r.size
	art_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(art_canvas)
	_building_canvases.append(art_canvas)

	# 2. 지붕 위 부유하는 액션/상태 말풍선 ([경량화] 공유 StyleBox 캐시 사용)
	var bubble := PanelContainer.new()
	var bubble_col := UiKit.RED if is_dungeon else UiKit.GOLD
	var bubble_sb := UiKit.style(Color(0.09, 0.08, 0.06, 0.92), bubble_col, 14, 1, 10, 3)
	bubble.add_theme_stylebox_override("panel", bubble_sb)
	bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bubble_text := _bubble_text(def)
	var b_lbl := UiKit.label(bubble_text, 11, UiKit.GOLD2 if not is_dungeon else Color("ff8098"))
	b_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bubble.add_child(b_lbl)
	# 2행 상단 상태 스트립(y=48..76)에 최상단 건물 말풍선이 가려지지 않도록 최소 절대 Y=82를 보장한다.
	var base_by: float = maxf(-18.0, 82.0 - r.position.y)
	bubble.position = Vector2((r.size.x - 130) * 0.5, base_by)
	bubble.custom_minimum_size = Vector2(130, 24)
	root.add_child(bubble)
	_floating_bubbles.append(bubble)
	_bubble_base_y.append(base_by)

	# 3. 건물 하단 마을 명패 배지 ([경량화] 공유 StyleBox 캐시 사용)
	var plate := PanelContainer.new()
	var plate_border := UiKit.RED if is_dungeon else UiKit.BORDER2
	var plate_sb := UiKit.style(Color(0.08, 0.07, 0.05, 0.94), plate_border, 8, 2, 10, 3)
	plate.add_theme_stylebox_override("panel", plate_sb)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var ph := HBoxContainer.new()
	ph.alignment = BoxContainer.ALIGNMENT_CENTER
	ph.add_theme_constant_override("separation", 6)
	plate.add_child(ph)

	var name_lbl := UiKit.title(def.name, 14, UiKit.WHITE if not is_dungeon else Color("ff7088"))
	ph.add_child(name_lbl)

	if not is_dungeon:
		var lv_lbl := UiKit.label("Lv.%d" % lv, 12, UiKit.GOLD2)
		ph.add_child(lv_lbl)
	else:
		var danger_lbl := UiKit.label("출진", 11, UiKit.RED)
		ph.add_child(danger_lbl)

	plate.custom_minimum_size = Vector2(156, 28)
	plate.position = Vector2((r.size.x - 156) * 0.5, r.size.y - 24)
	root.add_child(plate)
	# Static, high-contrast keyboard marker: never overlaps label text, never consumes mouse events.
	var outline:=Panel.new()
	outline.name="KeyboardFocusOutline"
	outline.mouse_filter=Control.MOUSE_FILTER_IGNORE
	outline.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outline.add_theme_stylebox_override("panel",UiKit.style(Color.TRANSPARENT,Color("f4ddb0"),5,2,0,0))
	outline.hide()
	root.add_child(outline)
	var badge:=PanelContainer.new()
	badge.name="KeyboardOpenHint"
	badge.mouse_filter=Control.MOUSE_FILTER_IGNORE
	badge.position=Vector2((r.size.x-116)*.5,26)
	badge.custom_minimum_size=Vector2(116,25)
	badge.add_theme_stylebox_override("panel",UiKit.style(Color("17191be9"),Color("e2c28c"),4,2))
	var clue:=UiKit.label("Enter · 열기",11,Color("f5e3bf"))
	clue.mouse_filter=Control.MOUSE_FILTER_IGNORE
	clue.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(clue)
	badge.hide()
	root.add_child(badge)
	root.focus_entered.connect(func():
		outline.show()
		badge.show()
	)
	root.focus_exited.connect(func():
		outline.hide()
		badge.hide()
	)

	# 호버 시 건물 확대 및 황금 아웃라인 하이라이트
	var hover_tw: Tween = null
	root.mouse_entered.connect(func():
		if estate._is_zooming or estate._active_modal != null:
			return
		art_canvas.is_hovered = true
		art_canvas.queue_redraw()
		plate.add_theme_stylebox_override("panel", UiKit.style(Color(0.16, 0.13, 0.08, 0.98), UiKit.GOLD2, 8, 2))
		if hover_tw:
			hover_tw.kill()
		if quiet_motion():
			root.scale=Vector2.ONE
			return
		hover_tw = root.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		hover_tw.tween_property(root, "scale", Vector2(1.07, 1.07), 0.16)
		root.set_meta("hover_tween",hover_tw)
	)
	root.mouse_exited.connect(func():
		art_canvas.is_hovered = false
		art_canvas.queue_redraw()
		plate.add_theme_stylebox_override("panel", plate_sb)
		if hover_tw:
			hover_tw.kill()
		if quiet_motion():
			root.scale=Vector2.ONE
			return
		hover_tw = root.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		hover_tw.tween_property(root, "scale", Vector2.ONE, 0.15)
		root.set_meta("hover_tween",hover_tw)
	)

	# 클릭 시(드래그가 아닐 때) 해당 건물로 카메라 줌인 후 대형 팝업창 오픈
	root.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed:
			if estate._drag_moved_distance <= 8.0:
				estate.keyboard.remember(root,str(def.id))
				zoom_to(def)
	)

	return root


## 건물 지붕 위 말풍선에 표시할 실시간 상태 요약 텍스트 반환
func _bubble_text(def: Dictionary) -> String:
	match def.type:
		"guild":
			return "📜 용병 모집 (%d명)" % GameState.alive_roster_count()
		"lodge":
			return "🛏️ 원정대 (%d/%d)" % [GameState.party.size(), GameState.MAX_PARTY]
		"treatment":
			var inj := GameState.injured_mercs().size()
			return ("⚕️ 부상자 %d명!" % inj) if inj > 0 else ("⚕️ 성공률 %d%%" % GameState.heal_success_rate())
		"manor":
			return "👑 행동력 %d/%d" % [GameState.action_points, GameState.max_action_points]
		"store":
			var disc: int = (int(GameState.buildings.get("잡화점", 1)) - 1) * 10
			return "⚖️ 보급품" + (" (-%d%%)" % disc if disc > 0 else " 상점")
		"warehouse":
			return "📦 마나석 %d개" % GameState.manastone
		"blacksmith":
			return "⚒️ 공격력 +%d" % GameState.blacksmith_attack_bonus()
		"magic":
			return "🔮 활성도 %d%%" % GameState.dungeon_activity
		"training":
			return "🎯 용병 특훈"
		"memorial":
			var unres := GameState.unresolved_relic_count()
			return ("🕯️ 미처리 유품 %d!" % unres) if unres > 0 else ("🏛️ 위령비 (%d위)" % GameState.death_log.size())
		"dungeon":
			return "⚔️ 원정 출진!"
	return def.icon + " " + def.name


# ── 건물 선택 시 부드러운 카메라 줌인(Zoom-in) & 대형 팝업 오픈 ([유한 상태 기계]) ──
func zoom_to(def: Dictionary) -> void:
	if not estate._view_fsm.go(EstateWorld.ViewState.ZOOMING_IN):
		return

	estate._current_open_def = def
	estate.get_popup(def).notice = ""

	var b_rect: Rect2 = def.rect
	var target_center := b_rect.position + b_rect.size * 0.5
	var desired_scroll_x := clampf(target_center.x - estate.get_viewport_rect().size.x * 0.5, 0.0, estate.scroll_limit())
	estate._target_scroll_x = desired_scroll_x

	# 건물 중심을 피벗으로 삼아 마을 화면 자체가 건물 내부로 부드럽게 줌인되는 연출
	world_container.pivot_offset = target_center
	_pending_camera_open=def
	if quiet_motion():
		finish_zoom_in(true)
		return

	estate._camera_tween = estate.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var tw:=estate._camera_tween
	tw.tween_property(estate, "_current_scroll_x", desired_scroll_x, 0.38)
	tw.tween_property(world_container, "position:x", -desired_scroll_x, 0.38)
	tw.tween_property(world_container, "scale", Vector2(1.82, 1.82), 0.38)

	tw.chain().tween_callback(finish_zoom_in.bind(false))


## Motion-only cancellation settles the same logical open; one pending definition is consumed.
func finish_zoom_in(still:bool) -> void:
	if _pending_camera_open.is_empty() or not estate._view_fsm.is_in(EstateWorld.ViewState.ZOOMING_IN):return
	var target:=_pending_camera_open
	_pending_camera_open={}
	estate._current_scroll_x=estate._target_scroll_x
	if still:world_container.scale=Vector2.ONE
	estate._update_scroll_position()
	estate.open_building_popup(target)

func stop_hover_motion() -> void:
	for child in _buildings_layer.get_children():
		if child.has_meta("hover_tween"):
			var t=child.get_meta("hover_tween")
			if t is Tween and t.is_valid():t.kill()
			child.remove_meta("hover_tween")
		child.scale=Vector2.ONE
	for i in range(_floating_bubbles.size()):
		if is_instance_valid(_floating_bubbles[i]):_floating_bubbles[i].position.y=_bubble_base_y[i]

