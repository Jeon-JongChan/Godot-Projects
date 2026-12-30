extends RefCounted
## One keyboard traversal for the live village. Mouse hitboxes and business commands are unchanged.
var estate: EstateWorld
var _origin_id := ""
var _entry_focus := false
var _dock_hidden: WeakRef

func _init(world:EstateWorld) -> void:
	estate=world

func focus_scope() -> Control:
	for c in [estate._confirm_overlay,estate._homeless_overlay,estate._active_modal]:
		if is_instance_valid(c) and not c.is_queued_for_deletion() and c.is_visible_in_tree():return c
	return null

func _eligible(c:Control)->bool:
	return is_instance_valid(c) and not c.is_queued_for_deletion() and c.is_visible_in_tree() and c.focus_mode==Control.FOCUS_ALL and not (c is BaseButton and c.disabled)

func _collect(node:Node,out:Array[Control])->void:
	if not is_instance_valid(node) or node.is_queued_for_deletion():return
	if node is Control:
		if not node.is_visible_in_tree():return
		if _eligible(node) and not node in out:out.append(node)
	for c in node.get_children():_collect(c,out)

func building_node(id:String)->Control:
	return estate.village.facility_focus_nodes.get(id) if estate.village!=null else null

func browsing_order()->Array[Control]:
	var order:Array[Control]=[]
	for d in BuildingDb.DEFS:
		var b:=building_node(str(d.id))
		if _eligible(b):order.append(b)
	# Put the dedicated route to the preparation desk immediately after the map landmarks.
	for id in ["EmbarkButton","PanLeft","PanRight","RosterToggle"]:
		var b:Control=estate._hud_layer.find_child(id,true,false)
		if _eligible(b):order.append(b)
	_collect(estate._hud_layer,order)
	return order

func tab(reverse:bool)->void:
	var scope:=focus_scope()
	var order:Array[Control]=[]
	if scope:_collect(scope,order)
	else:order=browsing_order()
	if order.is_empty():return
	var owner:=estate.get_viewport().gui_get_focus_owner()
	var at:=order.find(owner)
	var i:=posmod(at+( -1 if reverse else 1),order.size()) if at>=0 else (order.size()-1 if reverse else 0)
	_select(order[i],true)

func activate_focused_building()->bool:
	var owner:=estate.get_viewport().gui_get_focus_owner()
	if not _eligible(owner) or not owner.has_meta("facility_id"):return false
	var def:=BuildingDb.by_name_or_alias(str(owner.get_meta("facility_id")))
	if def.is_empty():return false
	remember(owner,str(def.id))
	estate.village.zoom_to(def)
	return true

func remember(origin:Control, fallback:String)->void:
	_origin_id=fallback
	if is_instance_valid(origin):
		_origin_id=str(origin.get_meta("facility_id")) if origin.has_meta("facility_id") else str(origin.name)
	_entry_focus=true
	restore_dock()

func _select(c:Control,explicit:bool)->void:
	if not _eligible(c):return
	c.grab_focus()
	if c.has_meta("facility_id") and focus_scope()==null:
		reveal(c)
	elif focus_scope()==null and explicit:
		restore_dock()

func restore_dock()->void:
	if _dock_hidden:
		var dock=_dock_hidden.get_ref()
		if is_instance_valid(dock) and not dock.is_queued_for_deletion():dock.show()
	_dock_hidden=null

func reveal(c:Control)->void:
	var id:=str(c.get_meta("facility_id",""))
	var def:=BuildingDb.by_name_or_alias(id)
	if def.is_empty():return
	var rect:Rect2=def.rect
	var client:=estate.get_viewport_rect().size
	var safe_left:=minf(48.0,client.x*.12)
	var safe_right:=maxf(safe_left+1.0,client.x-safe_left)
	var safe_bottom:=maxf(88.0,client.y-93.0)
	var dock=estate._roster_dock_panel
	restore_dock()
	if is_instance_valid(dock) and dock.visible:
		var dock_rect:Rect2=dock.get_global_rect()
		var deck_right:=maxf(safe_left+1.0,dock_rect.position.x-10.0)
		var scroll_with_dock:=clampf(rect.get_center().x-(safe_left+deck_right)*.5,0.0,estate.scroll_limit())
		# At the far east edge or on a narrow window there is no way to display a full
		# landmark and its name behind a 264px roster. Temporarily reveal the street;
		# do not mutate the user's expanded/collapsed preference.
		if rect.size.x+12.0>deck_right-safe_left or rect.end.x-scroll_with_dock>deck_right+1.0:
			dock.hide()
			_dock_hidden=weakref(dock)
		else:
			safe_right=minf(safe_right,deck_right)
	var dest:=estate._current_scroll_x
	if rect.position.x-dest<safe_left or rect.end.x-dest>safe_right:
		dest=clampf(rect.get_center().x-(safe_left+safe_right)*.5,0.0,estate.scroll_limit())
	# A short logical window can clip the lower rows even if x is correct.
	# Vertical camera offset is limited to existing town artwork, never free overscroll.
	var vy:float=-estate.village.world_container.position.y
	if rect.position.y-vy<80.0 or rect.end.y-vy>safe_bottom:
		vy=clampf(rect.get_center().y-(80.0+safe_bottom)*.5,0.0,maxf(0.0,EstateWorld.WORLD_HEIGHT-client.y))
	estate.village.world_container.position.y=-vy
	estate._current_scroll_x=dest
	estate._target_scroll_x=dest
	estate._update_scroll_position()

func complete_open()->void:
	if not _entry_focus:return
	restore_dock()
	focus_modal_default()

func focus_modal_default()->void:
	var scope:=focus_scope()
	if scope==null:return
	var owner:=estate.get_viewport().gui_get_focus_owner()
	if _eligible(owner) and (owner==scope or scope.is_ancestor_of(owner)):return
	var order:Array[Control]=[]
	_collect(scope,order)
	# Prefer the cancel/return control, not an expensive operation.
	for c in order:
		if c is Button and ("복귀" in c.text or "취소" in c.text or "닫기" in c.text or "돌아" in c.text or "Close" in str(c.name)):
			_select(c,false)
			return
	if not order.is_empty():_select(order[0],false)

func enforce_modal_scope()->void:
	if _entry_focus and focus_scope()!=null:focus_modal_default()

func return_origin()->void:
	if not _entry_focus:return
	var id:=_origin_id
	_entry_focus=false
	_origin_id=""
	restore_dock()
	var owner:=building_node(id)
	if not _eligible(owner) and is_instance_valid(estate._hud_layer):
		owner=estate._hud_layer.find_child(id,true,false)
	if _eligible(owner):_select(owner,true)

func preserve_rebuild(id:String)->void:
	if id.is_empty() or focus_scope()!=null or estate._is_zooming:return
	var n:=building_node(id)
	if _eligible(n):_select(n,true)
