## 원정 출정 준비 화면 (expedition_prep.gd)
## 던전 입장 전 최대 4인의 탐험 파티를 구성하고, 목표 던전의 활성도 및 예상 난이도를 점검하는 화면.
extends Control

var _root: MarginContainer
var _moving_merc: Mercenary
var _focus_cell:=Vector2i(-1,-1)
var _small:=false
## 5명 미만 편성 출발 시 표시되는 확인 팝업 오버레이
var _confirm_overlay: Control = null


## ESC 입력 시 5명 미만 출발 확인 팝업을 닫는다.
func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_confirm_overlay):
		if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
			get_viewport().set_input_as_handled()
			_close_confirm_popup()


## 화면 진입 시 초기화: 고딕 배경 구성 및 파티/로스터 상태 변경 시그널 구독
func _ready() -> void:
	UiKit.background(self, UiKit.BG)
	UiKit.attach_gothic_atmosphere(self, 0.42, 0.14, 0.0)
	_root = MarginContainer.new()
	_root.set_anchors_preset(PRESET_FULL_RECT)
	add_child(_root)
	_small = get_viewport_rect().size.x<960
	get_viewport().size_changed.connect(func():
		var next:=get_viewport_rect().size.x<960
		if next!=_small: _small=next;_rebuild()
	)
	GameState.party_changed.connect(_rebuild)
	GameState.roster_changed.connect(_rebuild)
	_rebuild()


## UI 전체 재구성: 상단바, 목표 던전 위험도 패널, 좌측 파티 슬롯, 우측 대기 용병 목록, 하단 입장 버튼 생성
func _rebuild() -> void:
	for c in _root.get_children():
		_root.remove_child(c)
		c.queue_free()

	var vbox := VBoxContainer.new()
	if _small:
		var page:=ScrollContainer.new()
		page.name="PreparationScroll"
		page.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		page.follow_focus=true
		_root.add_child(page)
		vbox.size_flags_horizontal=SIZE_EXPAND_FILL
		page.add_child(vbox)
	else:
		_root.add_child(vbox)
	vbox.add_child(UiKit.top_bar("던전 원정 준비", func(): UiKit.transition_to_scene(self, GameState.SCENE_ESTATE)))

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 16)
	margin.size_flags_vertical = SIZE_EXPAND_FILL
	vbox.add_child(margin)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 10)
	margin.add_child(content)

	# 목표 던전 패널 (어둠의 균열 도트 일러스트 썸네일 포함)
	var dungeon_panel := UiKit.panel(UiKit.BG2, UiKit.BORDER2)
	var dh := HBoxContainer.new()
	dh.add_theme_constant_override("separation", 14)
	dungeon_panel.add_child(dh)

	if (not _small or get_viewport_rect().size.x>=650) and ResourceLoader.exists("res://assets/sprites/interiors/dungeon_bg.png"):
		var thumb_frame := UiKit.panel(UiKit.BG, UiKit.BORDER2, 4)
		thumb_frame.add_theme_stylebox_override("panel", UiKit.style(UiKit.BG, UiKit.BORDER2, 4, 1, 2, 2))
		var thumb := TextureRect.new()
		thumb.texture = load("res://assets/sprites/interiors/dungeon_bg.png")
		thumb.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		thumb.custom_minimum_size = Vector2(140, 74)
		thumb_frame.add_child(thumb)
		dh.add_child(thumb_frame)

	var dv := VBoxContainer.new()
	dv.size_flags_horizontal = SIZE_EXPAND_FILL
	dv.alignment = BoxContainer.ALIGNMENT_CENTER
	dv.add_theme_constant_override("separation", 4)
	dh.add_child(dv)
	var exp_cycle: int = (maxi(0, GameState.expeditions_cleared_this_gen) % 3) + 1
	dv.add_child(UiKit.label("목표 던전 — 어둠의 균열 제 %d원정" % exp_cycle, 14, UiKit.WHITE))
	dv.add_child(UiKit.label("탐사하며 길을 개척하세요. 진입하지 않은 구역의 구조와 적은 알 수 없습니다.", 11, UiKit.TEXT3))
	var act_color := UiKit.RED if GameState.dungeon_activity >= 60 else UiKit.GOLD
	var info_h := HFlowContainer.new()
	info_h.add_theme_constant_override("separation", 8)
	info_h.add_child(UiKit.chip("활성도 %d%% · 난이도 %s" % [GameState.dungeon_activity, _difficulty_text()], act_color))
	var party_atk: int = 0
	for pm in GameState.party:
		party_atk += pm.get_atk() + GameState.party_attack_bonus()
	info_h.add_child(UiKit.chip("파티 합산 ATK %d" % party_atk, UiKit.GOLD2))
	if bool(GameState.active_exploit_buff.get("active", false)):
		info_h.add_child(UiKit.chip("⚔ 원정 축복 ATK +%d · CRIT +%.1f%%" % [GameState.exploit_attack_bonus(), GameState.party_crit_bonus()], UiKit.RED.lightened(0.2)))
	dv.add_child(info_h)
	content.add_child(dungeon_panel)

	# 본문 2단: 좌측(현재 파티) + 우측(대기 용병)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	content.add_child(body)

	body.add_child(_build_formation())

	# 하단 푸터: 힌트 문구 및 던전 입장(일반 / 심층 보스) 액션 버튼
	var footer:BoxContainer = VBoxContainer.new() if _small else HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	var hint := UiKit.label(_footer_hint(), 12, UiKit.TEXT2)
	hint.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(hint)

	var boss_unlocked := GameState.can_enter_boss_expedition()
	var btn_boss := UiKit.primary_button("👑 심층 보스 입장 ↗", UiKit.GOLD)
	btn_boss.custom_minimum_size = Vector2(180, 44)
	btn_boss.focus_mode = Control.FOCUS_ALL
	btn_boss.disabled = GameState.party.is_empty() or not boss_unlocked
	btn_boss.tooltip_text = "" if boss_unlocked else "해금 조건: 균열 활성도 30% 이하 또는 10일차 이상"
	btn_boss.pressed.connect(func(): _request_enter(true))
	footer.add_child(btn_boss)

	var enter := UiKit.primary_button("던전 입장 ↗", UiKit.GREEN)
	enter.custom_minimum_size = Vector2(160, 44)
	enter.focus_mode = Control.FOCUS_ALL
	enter.disabled = GameState.party.is_empty()
	enter.pressed.connect(func(): _request_enter(false))
	footer.add_child(enter)
	content.add_child(footer)
	call_deferred("_wire_formation_keys")


## 던전 활성도와 몬스터 티어를 종합하여 난이도 등급(상/중상/중/하) 문자열 계산
func _difficulty_text() -> String:
	var a := GameState.dungeon_activity + GameState.monster_tier * 15
	if a >= 80: return "상"
	if a >= 50: return "중상"
	if a >= 30: return "중"
	return "하"


## 하단 안내 문구 생성: 파티 편성 인원수 및 철수/미회복 핵심 규칙 안내
func _footer_hint() -> String:
	if GameState.party.is_empty():
		return "⚠ 최소 1명의 용병을 파티에 편성하세요. (귀환·철수 시 HP 자동 회복 없음)"
	return "파티 %d명 편성됨 · 철수 시 전리품 50%% 유실 & 스트레스 증가 · 귀환 시 HP 자동 회복 없음" % GameState.party.size()


## 던전 입장 전 편성 보드: 전열/중열/후열 3열 × 열당 3슬롯. 용병은 자신의 위치값 열에만 배치할 수 있다.
func _build_formation() -> Control:
	var panel := UiKit.panel()
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	GameState.normalize_party_formation()
	if _moving_merc not in GameState.party: _moving_merc = null
	var hint := "용병 선택 → 원하는 위치 선택 · 이미 찬 칸은 서로 교대합니다."
	if _moving_merc != null: hint = "%s의 새 위치를 선택하세요. 같은 칸을 누르면 취소합니다." % _moving_merc.merc_name
	v.add_child(UiKit.label("진형 편성 %d/%d  ·  %s" % [GameState.party.size(),GameState.MAX_PARTY,hint],12,UiKit.GOLD2))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 10)
	cols.size_flags_vertical = SIZE_EXPAND_FILL
	v.add_child(cols)
	for r in Mercenary.ROW_NAMES.size():
		cols.add_child(_build_row_column(r))
	return panel


## 한 열(전열/중열/후열) 컬럼: 편성된 용병 슬롯 3칸 + 해당 열 소속 대기 용병 목록
func _build_row_column(row: int) -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	col.add_child(UiKit.label("▍%s" % Mercenary.ROW_NAMES[row], 13, UiKit.GOLD))
	for i in Mercenary.ROW_SLOTS:
		var pos: int = i
		var occupant := GameState.party_cell(row,pos)
		var h := HBoxContainer.new()
		col.add_child(h)
		var label := "%s  ·  %s" % [["상","중","하"][pos],occupant.merc_name if occupant != null else "빈 자리"]
		var b := UiKit.gothic_button(label, UiKit.GOLD2 if occupant != null and occupant == _moving_merc else UiKit.TEXT)
		b.name = "Formation_%d_%d" % [row,pos]
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 39
		b.focus_mode = FOCUS_ALL
		b.tooltip_text = label + (" · 자리를 선택하려면 누르세요" if occupant != null else "")
		b.clip_text = true
		b.disabled = occupant == null and _moving_merc == null
		b.pressed.connect(func():
			_focus_cell=Vector2i(row,pos)
			if _moving_merc == null:
				_moving_merc = occupant
			elif _moving_merc == occupant:
				_moving_merc = null
			else:
				var source := _moving_merc
				_moving_merc = null
				if GameState.move_party_member(source,row,pos): return
			_rebuild()
		)
		h.add_child(b)
		if occupant != null:
			var remove := UiKit.button("−" if _small else "빼기",UiKit.RED)
			remove.tooltip_text=occupant.merc_name+" 편성에서 제외"
			remove.focus_mode = FOCUS_ALL
			remove.pressed.connect(func(): GameState.remove_from_party(occupant))
			h.add_child(remove)
	col.add_child(UiKit.label("대기 용병 (%s)" % Mercenary.ROW_NAMES[row], 11, UiKit.TEXT2))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if _small: scroll.custom_minimum_size.y=135
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)
	var any := false
	for m in GameState.available_mercs():
		if m.row == row:
			any = true
			list.add_child(_slot(m, false))
	# 치료소 회복실 휴양 중인 용병도 비활성 상태로 표시해 사라짐 혼란을 방지한다.
	for rm in GameState.roster:
		if rm.row == row and rm.is_alive() and rm.is_in_recovery() and not GameState.party.has(rm):
			any = true
			list.add_child(_slot(rm, false, true))
	if not any:
		list.add_child(UiKit.label("없음", 11, UiKit.TEXT3))
	return col


## 단일 용병 슬롯 UI 카드 생성: UiKit.merc_card 공용 위젯으로 통합 (회복중/도핑/노숙 디버프 표시 포함)
func _slot(m: Mercenary, in_party: bool, recovering: bool = false) -> Control:
	var tags: Array[String] = []
	if not m.doping_buff.is_empty():
		tags.append(m.doping_label())
	if not m.debuffs.is_empty():
		tags.append("디버프: %s" % ", ".join(m.debuff_names()))
	var right_chip := m.status_text() if recovering else (" · ".join(tags) if not tags.is_empty() else "")
	var chip_col := UiKit.GOLD if recovering else (UiKit.RED if not m.debuffs.is_empty() else UiKit.BLUE)
	return UiKit.merc_card(m, {
		"bg_color": Color("1a1714") if recovering else UiKit.BG3,
		"border_color": UiKit.GOLD.darkened(0.35) if recovering else (UiKit.BORDER2 if in_party else UiKit.BORDER),
		"portrait_size": 44,
		"color_name_by_grade": true,
		"title_size": 13,
		"show_hp_bar": true,
		"hp_color": UiKit.RED,
		"show_penalties": true,
		"right_chip_text": right_chip,
		"right_chip_color": chip_col,
		"action_text": "회복중" if recovering else ("빼기" if in_party else "추가"),
		"action_color": UiKit.BORDER if recovering else (UiKit.RED if in_party else UiKit.GOLD),
		"action_disabled": recovering or (false if in_party else (GameState.party.size() >= GameState.MAX_PARTY)),
		"on_action": func(target: Mercenary):
			if recovering:
				return
			if in_party:
				GameState.remove_from_party(target)
			else:
				GameState.add_to_party(target),
	})


func _wire_formation_keys() -> void:
	var focus_on:Button
	for row in 3:
		for pos in 3:
			var source:=_root.find_child("Formation_%d_%d"%[row,pos],true,false) as Button
			if source==null:continue
			for dir in [[-1,0,"focus_neighbor_left"],[1,0,"focus_neighbor_right"],[0,-1,"focus_neighbor_top"],[0,1,"focus_neighbor_bottom"]]:
				var to:=Vector2i(row,pos)+Vector2i(dir[0],dir[1])
				if to.x<0 or to.x>2 or to.y<0 or to.y>2: continue
				var target:=_root.find_child("Formation_%d_%d"%[to.x,to.y],true,false) as Button
				if target!=null and not target.disabled: source.set(dir[2],source.get_path_to(target))
			if Vector2i(row,pos)==_focus_cell and not source.disabled:focus_on=source
	if focus_on!=null:focus_on.grab_focus()

## 던전 입장 요청: 5명 미만 편성 시 안내 확인 팝업을 띄우고, 5명 편성 완료 시 즉시 출진한다.
func _request_enter(boss_mode: bool) -> void:
	if GameState.party.is_empty():
		return
	if GameState.party.size() < GameState.MAX_PARTY:
		_show_understaffed_confirm(boss_mode)
		return
	_on_enter(boss_mode)


## 편성 인원이 5명 미만일 때 표시하는 출발 확인 팝업 ("인원이 5명 미만입니다. 이대로 출발하시겠습니까?").
func _show_understaffed_confirm(boss_mode: bool) -> void:
	_close_confirm_popup()
	var overlay := Control.new()
	overlay.set_anchors_preset(PRESET_FULL_RECT)
	add_child(overlay)
	_confirm_overlay = overlay

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.68)
	dim.set_anchors_preset(PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and ev.pressed:
			get_viewport().set_input_as_handled()
			_close_confirm_popup()
	)
	overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_PASS
	overlay.add_child(center)

	var card := UiKit.panel(UiKit.BG, UiKit.GOLD, 10)
	card.custom_minimum_size = Vector2(460, 0)
	card.mouse_filter = MOUSE_FILTER_STOP
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	card.add_child(v)

	# 상단 헤더: ⚠ 안내 + [X] 닫기
	var head := HBoxContainer.new()
	var title_lbl := UiKit.title("⚠ 안내", 17, UiKit.GOLD2)
	title_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var btn_x := UiKit.button("✕", UiKit.BORDER2)
	btn_x.custom_minimum_size = Vector2(34, 30)
	btn_x.focus_mode = Control.FOCUS_ALL
	btn_x.pressed.connect(_close_confirm_popup)
	head.add_child(btn_x)
	v.add_child(head)

	v.add_child(UiKit.divider())

	var msg := UiKit.label("인원이 5명 미만입니다. (현재 %d / %d명)\n이대로 출발하시겠습니까?" % [GameState.party.size(), GameState.MAX_PARTY], 15, UiKit.WHITE)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(msg)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 18)
	v.add_child(btn_row)

	var btn_cancel := UiKit.button("취소", UiKit.BORDER2)
	btn_cancel.custom_minimum_size = Vector2(140, 44)
	btn_cancel.focus_mode = Control.FOCUS_ALL
	btn_cancel.pressed.connect(_close_confirm_popup)
	btn_row.add_child(btn_cancel)

	var btn_go := UiKit.primary_button("출발", UiKit.GOLD if boss_mode else UiKit.GREEN)
	btn_go.custom_minimum_size = Vector2(140, 44)
	btn_go.focus_mode = Control.FOCUS_ALL
	btn_go.pressed.connect(func():
		_close_confirm_popup()
		_on_enter(boss_mode)
	)
	btn_row.add_child(btn_go)

	UiKit.animate_modal_in(card)
	btn_cancel.grab_focus()


## 5명 미만 확인 팝업을 닫는다.
func _close_confirm_popup() -> void:
	if is_instance_valid(_confirm_overlay):
		_confirm_overlay.queue_free()
	_confirm_overlay = null


## 던전 입장 실행: GameState.start_expedition() 단일 진입점으로 파티 상태를 전환하고 던전 씬으로 이동한다.
func _on_enter(boss_mode: bool = false) -> void:
	if GameState.start_expedition(boss_mode):
		UiKit.transition_to_scene(self, GameState.SCENE_DUNGEON)
	else:
		var alert := AcceptDialog.new()
		alert.title = "원정에 출발하지 않았습니다"
		alert.dialog_text = "편성과 입장 조건, 저장 공간을 확인한 후 다시 시도하세요. 출전 용병은 영지에 남아 있습니다."
		add_child(alert)
		alert.confirmed.connect(alert.queue_free)
		alert.canceled.connect(alert.queue_free)
		alert.popup_centered()
