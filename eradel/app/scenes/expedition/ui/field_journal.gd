extends RefCounted
## 방향+발견 기록으로만 안내한다. 내부 방 번호, 미발견 칸 수, 전체 격자 윤곽은 표시하지 않는다.
const UNKNOWN := "res://assets/sprites/ui/map/map_room_unknown.png"
const KNOWN := {"start":"start","monster":"combat","event":"event","treasure":"treasure","shop":"shop","boss":"boss"}
const Routes := preload("res://scripts/core/room_routes.gd")
const PAPER := Color("ead9bb")
const MUTED := Color("bbaf97")
var deck:Control
var header:Label
var hint:Label
const Atlas:=preload("res://scenes/expedition/ui/ink_atlas.gd")
var atlas:Control
var body:BoxContainer
var grid:GridContainer
var _navigator:WeakRef
var close_button:Button

## Minimap already owns the journal; never retain a self-capturing callback in reverse.
func _close_journal() -> void:
	var owner = _navigator.get_ref() if _navigator != null else null
	if is_instance_valid(owner): owner.set_overlay_visible(false)

func _select_route(id:int) -> void:
	var owner = _navigator.get_ref() if _navigator != null else null
	if is_instance_valid(owner): owner.room_selected.emit(id)

func build(parent:Control, navigator:RefCounted) -> Control:
	_navigator=weakref(navigator)
	var overlay:=ColorRect.new()
	overlay.name="DungeonMapOverlay"
	overlay.color=Color("0c0a0cf5")
	overlay.z_index=35
	parent.add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter=Control.MOUSE_FILTER_STOP
	overlay.hide()
	deck=overlay
	var margin:=MarginContainer.new()
	overlay.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for k in ["left","right"]:margin.add_theme_constant_override("margin_"+k,12)
	for k in ["top","bottom"]:margin.add_theme_constant_override("margin_"+k,8)
	var main:=VBoxContainer.new()
	margin.add_child(main)
	var row:=HBoxContainer.new()
	main.add_child(row)
	var lead:=VBoxContainer.new()
	lead.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	row.add_child(lead)
	lead.add_child(UiKit.label("ERADEL    /    FIELD ATLAS",10,UiKit.GOLD2))
	header=UiKit.title("탐사 수첩",19,PAPER)
	header.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	lead.add_child(header)
	var exit:=UiKit.gothic_button("접기 [M]")
	exit.name="CloseJournal"
	close_button=exit
	exit.pressed.connect(_close_journal)
	row.add_child(exit)
	main.add_child(UiKit.divider())
	hint=UiKit.label("",12,MUTED)
	hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	main.add_child(hint)
	body=BoxContainer.new()
	body.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation",10)
	main.add_child(body)
	atlas=Atlas.new()
	atlas.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	atlas.size_flags_stretch_ratio=1.15
	atlas.size_flags_vertical=Control.SIZE_EXPAND_FILL
	body.add_child(atlas)
	atlas.route_requested.connect(_select_route)
	var sc:=ScrollContainer.new()
	sc.name="RouteScroll"
	sc.follow_focus=true
	sc.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	sc.size_flags_vertical=Control.SIZE_EXPAND_FILL
	sc.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	body.add_child(sc)
	grid=GridContainer.new()
	grid.name="AdjacentRoutes"
	grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",8)
	grid.add_theme_constant_override("v_separation",5)
	sc.add_child(grid)
	overlay.resized.connect(_fit)
	_fit()
	return overlay

func _fit()->void:
	if not is_instance_valid(deck):return
	var stacked:bool=deck.size.x<650 and deck.size.y>=360
	body.vertical=stacked
	grid.columns=2 if not stacked and deck.size.x>=1150 else 1
	atlas.custom_minimum_size=Vector2(0,90) if stacked else Vector2(105,80)
	if stacked:atlas.size_flags_stretch_ratio=0.72
	else:atlas.size_flags_stretch_ratio=.88 if deck.size.x<650 else 1.02

func refresh(rooms:Dictionary, pos:int, boss:bool, count:int, active:bool) -> void:
	if grid==null:return
	atlas.show_floor(rooms,pos,boss,active)
	var previous:Control=grid.get_viewport().gui_get_focus_owner() if grid.is_inside_tree() else null
	var previous_name:=str(previous.name) if previous and previous.get_parent()==grid else ""
	for child in grid.get_children():grid.remove_child(child);child.queue_free()
	var here:Dictionary=rooms.get(pos,{})
	var current:=str(here.get("title","입구")) if int(here.get("state",0))==2 or (boss and here.get("type","")=="boss") else "조사 중인 회랑"
	header.text="탐사 수첩   /   "+current
	hint.text="나침반 · 현재   ○ 미탐색   □ 탐사 완료     /     인접 통로를 선택하세요. 재방문 시 매복 12%." if active else "나침반 · 현재   ○ 미탐색   □ 탐사 완료     /     전투 중에는 지도만 열람할 수 있습니다."
	for id:int in Routes.neighbors(rooms,pos,boss):
		var target:int=int(id)
		if not Routes.can_enter(rooms,pos,target,boss): continue
		var tag:="Route_"+str(target)
		if grid.get_node_or_null(tag)!=null:continue
		var room:Dictionary=rooms[target]
		var known:bool=int(room.state)==2 or (room.type=="boss" and boss)
		var kind:=str(room.type)
		var b:=UiKit.gothic_button("")
		b.name=tag
		b.disabled=not active
		b.custom_minimum_size=Vector2(0,53)
		b.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		b.tooltip_text=Routes.bearing(rooms,pos,target)+" · "+(str(room.title) if known else "미탐색")
		grid.add_child(b)
		var h:=HBoxContainer.new()
		h.mouse_filter=Control.MOUSE_FILTER_IGNORE
		b.add_child(h);h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left=9;h.offset_right=-8
		var icon:=UiKit.icon_rect("res://assets/sprites/ui/map/map_room_%s.png" % str(KNOWN.get(kind,"unknown")) if known else UNKNOWN,38)
		h.add_child(icon)
		var col:=VBoxContainer.new()
		col.alignment=BoxContainer.ALIGNMENT_CENTER
		col.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		col.mouse_filter=Control.MOUSE_FILTER_IGNORE
		h.add_child(col)
		col.add_child(UiKit.label(Routes.bearing(rooms,pos,target),11,UiKit.GOLD2))
		var title:=UiKit.label(str(room.title) if known else "미탐색 통로",13,PAPER)
		title.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		col.add_child(title)
		var status:=UiKit.label("봉인문" if kind=="boss" else ("재방문" if known else "탐사"),11,MUTED)
		status.mouse_filter=Control.MOUSE_FILTER_IGNORE
		h.add_child(status)
		for child in h.find_children("*","Control",true,false):child.mouse_filter=Control.MOUSE_FILTER_IGNORE
		b.pressed.connect(_select_route.bind(target))
		if deck.is_visible_in_tree() and active and previous_name==tag:b.grab_focus.call_deferred()
