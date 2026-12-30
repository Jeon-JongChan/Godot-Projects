class_name BlacksmithPopup
extends BaseBuildingPopup
## 독립된 장비 명세를 받는 반응형 작업대. 전투·경제는 ForgeRules에서 먼저 확정된다.

const Forge := preload("res://scripts/core/forge_rules.gd")
const SEAL := "res://assets/sprites/ui/forge_seal.svg"
const GILT := Color("eac186")
const INK := Color("141214")
const RULE := Color("514138")
const PAPER := Color("f3e9d6")
const MUTED := Color("c1b4a3")
const PRESENT := Color("9bdfac")
const POSSIBLE := Color("ffa39b")
const STATE_MARKS := {"stable":"정상 장비", "unstable":"촉매제 잠김", "damaged":"능력치 −20% · 수리 필요"}
const STATE_COLORS := {"stable":PRESENT, "unstable":GILT, "damaged":POSSIBLE}
const ICONS := {"weapon":"weapon","armor":"armor","helmet":"helmet","ring":"ring"}
const ORDINALS := ["I","II","III","IV","V"]
var _selected_forge_merc: Mercenary
var _selected_forge_slot := "weapon"
var _protect := false
var _intake_width := 1280.0
var _intake_height := 720.0
var _layout_class := 0
var _resize_pending := false

func _layout_for(size:Vector2) -> int:
	return 2 if size.x<640 else (1 if size.x<930 or size.y<620 else 0)

func _state_icon(state:String,extent:int=26) -> TextureRect:
	var symbol:=UiKit.icon_rect("res://assets/sprites/ui/forge_state_%s.svg"%state,extent)
	symbol.name="StatusSymbol_"+state
	symbol.tooltip_text=Forge.STATES[state]+" · "+STATE_MARKS[state]
	symbol.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return symbol

func _focus_named(root:Control,n:String) -> void:
	if not is_instance_valid(root) or root!=estate._active_modal:return
	var target:=root.find_child(n,true,false) if not n.is_empty() else null
	if not target or (target is BaseButton and target.disabled) or not target.is_visible_in_tree():target=root.find_child("Slot_"+_selected_forge_slot,true,false)
	if target is Control:
		target.grab_focus()
		var sc:=root.find_child("CompactScroll",true,false) as ScrollContainer
		if sc and sc.is_ancestor_of(target):sc.ensure_control_visible(target)


func _text(s: String, px: int = 14, color: Color = PAPER, wrap: bool = false) -> Label:
	var l := UiKit.label(s,px,color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

func _box(bg: Color = INK, edge: Color = RULE, pad_h: int = 11, pad_v: int = 8) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel",UiKit.style(bg,edge,3,1,pad_h,pad_v))
	return p

func _v(sep: int) -> VBoxContainer:
	var c := VBoxContainer.new()
	c.add_theme_constant_override("separation",sep)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c

func _h(sep: int = 8) -> HBoxContainer:
	var c := HBoxContainer.new()
	c.add_theme_constant_override("separation",sep)
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c

func _button(s: String, accent: Color = GILT) -> Button:
	var b := UiKit.gothic_button(s,accent)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("focus",UiKit.style(Color.TRANSPARENT,GILT,2,2,0,0))
	return b

func _fill(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func open() -> void:
	_start_visit()
	estate._view_fsm.go(EstateWorld.ViewState.MODAL_OPEN)
	var focus_name:=""
	var keep_odds:=false
	if is_instance_valid(estate._active_modal) and estate._active_modal.has_meta("forge_workshop"):
		var old:Control=estate._active_modal
		keep_odds=is_instance_valid(estate._confirm_overlay) and estate._confirm_overlay.name=="ForgeOdds"
		var focused:=old.get_viewport().gui_get_focus_owner()
		if focused and old.is_ancestor_of(focused):focus_name=str(focused.name)
		if keep_odds:estate._close_confirm_modal()
	if is_instance_valid(estate._active_modal):
		estate._active_modal.hide()
		estate._active_modal.get_parent().remove_child(estate._active_modal)
		estate._active_modal.queue_free()
	estate._current_open_def = def
	var root := Control.new()
	root.name = "ForgeWorkshop"
	root.set_meta("forge_workshop",true)
	var layer: Node = estate._modal_layer if estate._modal_layer != null else estate._hud_layer
	layer.add_child(root)
	estate._active_modal = root
	_fill(root)
	var vs:=estate.get_viewport_rect().size
	_intake_width=vs.x
	_intake_height=vs.y
	_layout_class=_layout_for(vs)
	var veil := ColorRect.new()
	veil.color = Color("090709ed")
	root.add_child(veil)
	_fill(veil)
	var gutter := MarginContainer.new()
	root.add_child(gutter)
	_fill(gutter)
	var gap := 8 if _layout_class==2 else (12 if _layout_class==1 else 24)
	for side in ["left","right","top","bottom"]:
		gutter.add_theme_constant_override("margin_" + side,gap)
	var frame := _box(Color("181516"),Color("8a6745"),14,12)
	frame.name = "WorkshopFrame"
	gutter.add_child(frame)
	var body := _v(10)
	frame.add_child(body)
	populate(body)
	if keep_odds:
		_show_odds.call_deferred()
	elif not focus_name.is_empty():
		_focus_named.call_deferred(root,focus_name)
	root.resized.connect(func():
		if not is_instance_valid(root) or root != estate._active_modal or root.is_queued_for_deletion(): return
		var now:=estate.get_viewport_rect().size
		if _layout_for(now)!=_layout_class and not _resize_pending:
			_resize_pending=true
			_resize_rebuild.call_deferred(root)
	)

func _resize_rebuild(root:Control) -> void:
	_resize_pending=false
	if not is_instance_valid(root) or root!=estate._active_modal:return
	if _layout_for(estate.get_viewport_rect().size)!=_layout_class:rebuild()

func populate(body: VBoxContainer) -> void:
	var available: Array[Mercenary] = []
	for m in GameState.roster:
		if m.status == Mercenary.Status.READY: available.append(m)
	if _selected_forge_merc not in available:
		_selected_forge_merc = available.front() if not available.is_empty() else null
		_protect = false
	var m := _selected_forge_merc
	var compact := _layout_class>0
	var head := _h(10)
	body.add_child(head)
	head.add_child(UiKit.icon_rect(SEAL,46 if not compact else 34))
	var brand := _v(0)
	head.add_child(brand)
	brand.add_child(_text("ERADEL    /    ARMOURY",10,GILT))
	brand.add_child(_text("대장간",24,PAPER))
	if not compact:
		head.add_child(UiKit.icon_chip("res://assets/sprites/ui/icon_gold.png","%s 골드" % GameState.gold,GILT))
		head.add_child(UiKit.icon_chip("res://assets/sprites/ui/icon_ore.png","철광석 %d" % GameState.iron_ore,MUTED))
	var leave := _button("영지로")
	leave.name = "ReturnToEstate"
	leave.pressed.connect(estate._zoom_out_and_return)
	head.add_child(leave)
	body.add_child(UiKit.divider(RULE))
	var surface: BoxContainer
	if compact:
		var scroll := ScrollContainer.new()
		scroll.name = "CompactScroll"
		scroll.follow_focus=true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(scroll)
		surface = _v(10)
		scroll.add_child(surface)
	else:
		surface = _h(12)
		surface.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(surface)
	_build_roster(surface,available,compact)
	if m == null:
		surface.add_child(desk_strip())
		surface.add_child(_text("원정에서 돌아와 대기 중인 용병을 선택하세요.",15,MUTED,true))
		return
	var q := Forge.quote(m,_selected_forge_slot,_protect)
	if not bool(q.get("can_protect",false)):
		_protect = false
		q = Forge.quote(m,_selected_forge_slot)
	var center := _v(8)
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	surface.add_child(center)
	_build_anvil(center,m,q,compact)
	_build_slots(center,m)
	_build_detail(surface,m,q,compact)

func _select(m: Mercenary, slot: String) -> void:
	_selected_forge_merc = m
	_selected_forge_slot = slot
	desk_beat("gear_"+slot)
	_protect = false
	notice = ""
	rebuild()

func _build_roster(parent: Control, mercs: Array[Mercenary], compact: bool) -> void:
	if compact:
		var select := OptionButton.new()
		select.name = "RosterPicker"
		select.custom_minimum_size.y = 36
		for i in mercs.size():
			select.add_item("%s   ·   %s  Lv.%d" % [mercs[i].merc_name,mercs[i].job,mercs[i].level])
			if mercs[i] == _selected_forge_merc: select.select(i)
		select.item_selected.connect(func(i: int): _select(mercs[i],"weapon"))
		parent.add_child(select)
		return
	var panel := _box()
	panel.name = "RosterPanel"
	panel.custom_minimum_size.x = clampf(_intake_width*0.17,155,235)
	parent.add_child(panel)
	var rail := _v(9)
	panel.add_child(rail)
	rail.add_child(_text("01   /   ROSTER",10,GILT))
	rail.add_child(_text("용병 명부   %02d" % mercs.size(),18,PAPER))
	rail.add_child(UiKit.divider(RULE))
	rail.add_child(UiKit.merc_roster_list(mercs,{
		"empty_text":"대기 중인 용병이 없습니다.","selected_merc":_selected_forge_merc,
		"card_opts":{"portrait_size":38,"grade_in_title":false,"subtitle_mode":"level_job","show_hp_bar":true},
		"on_click":func(target:Mercenary): _select(target,"weapon")
	}))

func _build_anvil(parent: VBoxContainer,m: Mercenary,q: Dictionary,compact: bool) -> void:
	var top := _h(6)
	parent.add_child(top)
	var legend := _text("02   /   WORKBENCH",10,GILT)
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(legend)
	top.add_child(_text("시설   %s / V" % ORDINALS[clampi(GameState.building_level("대장간"),1,5)-1],11,MUTED))
	var room := Control.new()
	room.name = "ForgeScene"
	room.clip_contents = true
	room.custom_minimum_size.y = 235 if _layout_class==2 else (270 if compact else 180)
	room.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(room)
	var picture := VillageVisuals.BlacksmithInteriorCanvas.new()
	picture.name = "SmithInterior"
	room.add_child(picture)
	_fill(picture)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	estate._active_blacksmith_canvas = picture
	_attach_actor(picture)
	var over := MarginContainer.new()
	room.add_child(over)
	over.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	for side in ["left","right","top"]: over.add_theme_constant_override("margin_"+side,8)
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cards := _h(8)
	over.add_child(cards)
	_preview_card(cards,"현재",int(q.cur_lv),q.current,PRESENT)
	var arrow := _text("›",24,GILT)
	cards.add_child(arrow)
	if int(q.cur_lv) < 5: _preview_card(cards,"성공 시",int(q.next_lv),q.next,POSSIBLE,q.current)
	else: _preview_card(cards,"최대 강화",int(q.cur_lv),q.current,POSSIBLE)
	var hotspot := Button.new()
	hotspot.name = "AnvilHotspot"
	hotspot.flat = true
	hotspot.focus_mode = Control.FOCUS_ALL
	hotspot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	hotspot.tooltip_text = "모루: 전체 강화 확률표"
	hotspot.add_theme_stylebox_override("hover",UiKit.style(Color("231b1544"),GILT,3,1,0,0))
	hotspot.add_theme_stylebox_override("focus",UiKit.style(Color.TRANSPARENT,GILT,3,2,0,0))
	room.add_child(hotspot)
	hotspot.anchor_left = 0.39
	hotspot.anchor_right = 0.59
	hotspot.anchor_top = 0.60
	hotspot.anchor_bottom = 0.84
	hotspot.pressed.connect(_inspect_odds)
	var tag := _button("모루 · 확률표")
	tag.name = "OddsButton"
	room.add_child(tag)
	tag.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	tag.offset_left = -66
	tag.offset_right = 66
	tag.offset_top = -44
	tag.offset_bottom = -6
	tag.pressed.connect(_inspect_odds)
	tag.tooltip_text = hotspot.tooltip_text

func _preview_card(parent: Control,caption: String,lv: int,stats: Dictionary,ink: Color,before: Dictionary = {}) -> void:
	var p := _box(Color("101012e5"),ink,9,6)
	p.name = "CurrentPreview" if caption == "현재" else "SuccessPreview"
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(p)
	var col := _v(1)
	p.add_child(col)
	col.add_child(_text(caption + "   /   +" + str(lv),15,ink))
	var chunks := PackedStringArray()
	for key in stats:
		var delta := int(stats[key])-int(before.get(key,stats[key]))
		chunks.append(("%s  %d" % [key,stats[key]]) + (" (+%d)" % delta if delta>0 else ""))
	col.add_child(_text("  ·  ".join(chunks),13,ink,true))

func _build_slots(parent: VBoxContainer,m: Mercenary) -> void:
	var row:=GridContainer.new()
	row.columns=2 if _layout_class==2 else 4
	row.add_theme_constant_override("h_separation",5);row.add_theme_constant_override("v_separation",5)
	row.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	for slot in Mercenary.GEAR_SLOTS:
		var s: String = slot
		var chosen := s == _selected_forge_slot
		var b := _button("%s +%d\n%s" % [Mercenary.GEAR_NAMES[s],m.gear_level(s),Forge.STATES[m.gear_state(s)]],GILT if chosen else MUTED)
		b.name = "Slot_" + s
		b.add_theme_stylebox_override("normal",UiKit.style(Color("37291d") if chosen else INK,GILT if chosen else RULE,3,2 if chosen else 1,3,4))
		b.expand_icon = true
		b.icon = load("res://assets/sprites/ui/icon_%s.png" % ICONS[s])
		b.add_theme_constant_override("icon_max_width",32)
		b.custom_minimum_size = Vector2(0,53)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "%s · %s · %s" % [Mercenary.GEAR_NAMES[s],Forge.STATES[m.gear_state(s)],STATE_MARKS[m.gear_state(s)]]
		b.pressed.connect(func(): _select(m,s))
		row.add_child(b)

func _build_detail(parent: Control,m: Mercenary,q: Dictionary,compact: bool) -> void:
	var panel := _box()
	panel.name = "OrderPanel"
	if not compact: panel.custom_minimum_size.x = clampf(_intake_width*0.235,240,330)
	parent.add_child(panel)
	var shell := _v(7)
	panel.add_child(shell)
	shell.add_child(_text("03   /   FORGE ORDER",10,GILT))
	var lead := _h()
	shell.add_child(lead)
	lead.add_child(_text("%s  +%d" % [q.slot_name,q.cur_lv],20,PAPER,true))
	var badge := _box(Color("232021"),STATE_COLORS[q.state],6,2)
	badge.name="StatusBadge"
	var mark:=_h(5)
	badge.add_child(mark)
	mark.add_child(_state_icon(q.state))
	var lines:=_v(1)
	mark.add_child(lines)
	lines.add_child(_text(Forge.STATES[q.state],14,STATE_COLORS[q.state]))
	lines.add_child(_text(STATE_MARKS[q.state],11,PAPER,true))
	shell.add_child(badge)
	shell.add_child(UiKit.divider(RULE))
	var list := _v(7)
	if compact:
		shell.add_child(list)
	else:
		var scroll := ScrollContainer.new()
		scroll.name = "OrderScroll"
		scroll.follow_focus=true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		shell.add_child(scroll)
		scroll.add_child(list)
	var maxed := int(q.cur_lv) >= 5
	var damaged: bool = str(q.state) == "damaged"
	if not maxed and not damaged:
		list.add_child(_text("이번 시도  ·  성공 확률",12,MUTED))
		list.add_child(_text("%d%%" % q.success_rate,31,PRESENT))
		list.add_child(UiKit.progress(int(q.success_rate),100,PRESENT,5))
		list.add_child(_text("일반 실패 %d%%    ·    대실패 %d%%" % [q.row[1],q.row[2]],12,MUTED,true))
		list.add_child(UiKit.divider(RULE))
		list.add_child(_text("소모품",13,GILT))
		list.add_child(_text("골드 %d / %d\n%s %d / %d" % [q.req_gold,GameState.gold,Forge.MATERIALS[q.key],q.units,Forge.quantity(q.key)],13,PAPER,true))
		var catalyst := CheckButton.new()
		catalyst.name = "CatalystToggle"
		catalyst.text = "하락 방지 촉매제  ×%d" % Forge.quantity("catalyst")
		catalyst.button_pressed = _protect
		catalyst.disabled = not bool(q.can_protect)
		catalyst.tooltip_text = "하락만 차단하며 대실패 손상은 남습니다."
		catalyst.toggled.connect(func(on: bool): _protect = on; desk_beat("protect" if on else "gear"); rebuild())
		list.add_child(catalyst)
		var risk := "대실패 없음"
		if int(q.row[2]) > 0:
			var loss := 0 if _protect else int(q.row[3])
			risk = "대실패 시 +%d로 하락 · 손상" % maxi(0,int(q.cur_lv)-loss) if loss > 0 else "대실패 시 단계 유지 · 손상"
		list.add_child(_text(risk,13,POSSIBLE,true))
	if q.state == "unstable": list.add_child(_text("성공 또는 던전 클리어 시 안정으로 복귀합니다. 불안정 상태에는 촉매제를 쓸 수 없습니다.",12,GILT,true))
	if damaged: list.add_child(_text("손상: 이 장비 능력치 −20%. 수리하면 안정 상태와 정상 능력치를 회복합니다.",13,POSSIBLE,true))
	var upkeep := Forge.maintenance(m,_selected_forge_slot)
	if not upkeep.is_empty():
		var line := "%s  ·  %d골드 + %s %d" % [upkeep.name,upkeep.gold,Forge.MATERIALS[upkeep.key],upkeep.units]
		var restore := _button(line,PRESENT)
		restore.name = "ServiceButton"
		restore.add_theme_font_size_override("font_size",12)
		restore.disabled = not bool(upkeep.can_pay)
		var selected_slot:=_selected_forge_slot
		restore.pressed.connect(func():
			if restore.disabled: return
			restore.disabled=true
			if Forge.service(m,selected_slot):
				desk_beat("repair" if upkeep.name=="수리" else "stabilize","done")
				notice="%s 완료 · 안정 상태" % upkeep.name
			else:
				desk_beat("gear","blocked")
				notice=Forge.SAVE_ERROR if bool(Forge.maintenance(m,selected_slot).get("can_pay",false)) else "정비 조건을 다시 확인하세요. 비용은 차감되지 않았습니다."
			_protect=false
			rebuild()
		)
		list.add_child(restore)
	if not str(q.reason).is_empty(): list.add_child(_text(q.reason,12,GILT,true))
	if not notice.is_empty(): shell.add_child(_text(notice,13,GILT,true))
	var forge_btn := _button("장비 강화",GILT)
	forge_btn.name = "ForgeAction"
	forge_btn.custom_minimum_size.y = 42
	forge_btn.disabled = not bool(q.can_forge)
	var selected_slot:=_selected_forge_slot
	forge_btn.pressed.connect(func():
		if forge_btn.disabled: return
		forge_btn.disabled = true
		var r := Forge.apply(m,selected_slot,_protect)
		if r.has("error"):
			desk_beat("gear","blocked")
			notice=str(r.error)
		elif not r.is_empty():
			desk_beat({"success":"strike_good","failure":"strike_bad","critical":"strike_break"}[r.outcome],"done" if r.outcome=="success" else "risk")
			notice = "%s · %s +%d (%s)" % [{"success":"강화 성공","failure":"일반 실패","critical":"대실패"}[r.outcome],r.slot_name,r.new_lv,Forge.STATES[r.state]]
		else:
			desk_beat("gear","blocked")
			notice="강화 조건을 다시 확인하세요. 비용은 차감되지 않았습니다."
		_protect = false
		rebuild()
	)
	shell.add_child(forge_btn)
	list.add_child(_text("재료·촉매제는 던전 클리어로 보급됩니다.\n소모량 / 보유량 순으로 표시합니다.",11,MUTED,true))

func _inspect_odds() -> void:
	desk_beat("odds")
	_show_odds()

func _show_odds() -> void:
	estate._close_confirm_modal()
	var overlay := ColorRect.new()
	overlay.name = "ForgeOdds"
	overlay.color = Color("09090bf0")
	estate._active_modal.add_child(overlay)
	estate._confirm_overlay = overlay
	_fill(overlay)
	overlay.gui_input.connect(func(ev:InputEvent):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT: _dismiss_odds()
	)
	var mid := CenterContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_PASS
	overlay.add_child(mid)
	_fill(mid)
	var card := _box(Color("19171a"),GILT,14,12)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	mid.add_child(card)
	var vp := estate.get_viewport_rect().size
	card.custom_minimum_size = Vector2(minf(610,vp.x-32),minf(475,vp.y-32))
	overlay.resized.connect(func():
		if is_instance_valid(card):
			var size:=estate.get_viewport_rect().size
			card.custom_minimum_size=Vector2(minf(610,size.x-32),minf(475,size.y-32))
	)
	var layout := _v(6)
	card.add_child(layout)
	layout.add_child(_text("ARMOURY    /    ODDS LEDGER",10,GILT))
	layout.add_child(_text("모루의 강화 확률표",22,PAPER))
	layout.add_child(_text("각 시도는 독립 판정입니다. 촉매제는 하락만 방지합니다.",12,MUTED,true))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus=true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	var ledger := _v(2)
	scroll.add_child(ledger)
	_odds_row(ledger,["구간","상태","성공","실패","대실패","하락"],GILT)
	for i in range(5):
		for status in ["stable","unstable"]:
			if i == 0 and status == "unstable": continue
			var row: Array = Forge.TABLE[i][status]
			var drop: String = "−%d" % row[3] if row[3] > 0 else "없음"
			_odds_row(ledger,["+%d→%d" % [i,i+1],Forge.STATES[status],"%d%%" % row[0],"%d%%" % row[1],"%d%%" % row[2],drop],PAPER if status == "stable" else GILT)
		ledger.add_child(UiKit.divider(RULE))
	var close := _button("확률표 닫기")
	close.name = "CloseOdds"
	close.pressed.connect(_dismiss_odds)
	layout.add_child(close)
	close.grab_focus()

func _dismiss_odds() -> void:
	estate._close_confirm_modal()
	if is_instance_valid(estate._active_modal):_focus_named.call_deferred(estate._active_modal,"AnvilHotspot")

func _odds_row(ledger: Control,cells: Array,color:Color) -> void:
	var row := _h(1)
	ledger.add_child(row)
	for val in cells:
		var l := _text(str(val),12,color,true)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
