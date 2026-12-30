class_name TreatmentPopup
extends BaseBuildingPopup
## 치료소 대형 팝업 (3영역 개편: 좌측 초상화+HP 용병 목록, 중앙 하단 성당치유기도회/과충전·도핑, 우측 회복실/처치실 침대 1→5슬롯).

const MAX_BEDS: int = 5

var _selected_merc: Mercenary = null
## 우측 탭: "recovery"(회복실: HP 회복) / "cure"(처치실: 패널티·디버프 제거)
var _active_tab: String = "recovery"
var _doping_overlay: Control = null
var _doping_picks: Array[Mercenary] = []


## 치료소 3단 고딕 모달 본문을 구성한다.
func populate(vbox: VBoxContainer) -> void:
	var alive_list: Array[Mercenary] = []
	for m in GameState.roster:
		if m.is_alive():
			alive_list.append(m)
	if _selected_merc == null or not (_selected_merc in alive_list):
		_selected_merc = alive_list[0] if not alive_list.is_empty() else null

	var ui := UiKit.three_column_modal(vbox, "용병 목록 (%d명)" % alive_list.size(), "회복실 / 처치실")
	var pv: VBoxContainer = ui["left"]
	var center_col: VBoxContainer = ui["center"]
	var iv: VBoxContainer = ui["right"]

	# 1번 영역(좌측): 용병모집소 스타일의 초상화 + 현재/최대 HP 목록
	pv.add_child(UiKit.merc_roster_list(alive_list, {
		"empty_text": "보유 중인 생존 용병이 없습니다.",
		"empty_color": UiKit.TEXT3,
		"selected_merc": _selected_merc,
		"card_opts_fn": func(m: Mercenary, _idx: int) -> Dictionary:
			var is_sel := (m == _selected_merc)
			var status_tag: String = ""
			var tag_col: Color = UiKit.GREEN
			if m.is_in_recovery():
				status_tag = m.status_text()
				tag_col = UiKit.GOLD
			elif not m.debuffs.is_empty() or not m.penalties.is_empty():
				status_tag = "이상 %d" % (m.debuffs.size() + m.penalties.size())
				tag_col = UiKit.RED
			elif not m.doping_buff.is_empty():
				status_tag = m.doping_label()
				tag_col = UiKit.BLUE
			elif m.hp < m.max_hp:
				status_tag = "부상"
				tag_col = UiKit.GOLD
			else:
				status_tag = "정상"
				tag_col = UiKit.GREEN
			return {
				"selected": is_sel,
				"bg_color": Color("241b16") if is_sel else UiKit.BG3,
				"border_color": UiKit.GOLD if is_sel else (UiKit.RED if m.hp < m.max_hp else UiKit.BORDER),
				"portrait_size": 38,
				"grade_in_title": false,
				"subtitle_mode": "hp_stress",
				"right_chip_text": status_tag,
				"right_chip_color": tag_col,
			},
		"on_click": func(cur_m: Mercenary):
			_selected_merc = cur_m
			desk_beat(_active_tab)
			rebuild(),
	}))

	# 중앙 상단: 치료소 인테리어 일러스트
	center_col.add_child(build_center_interior(310.0))

	# 2번 영역(중앙 하단): 성당 치유 기도회(600G) + 과충전/도핑(100G)
	var cv := UiKit.modal_summary_card(center_col, "🕯 치료소 공용 의식", {"title_size": 12})
	var care_row := HBoxContainer.new()
	care_row.add_theme_constant_override("separation", 10)
	care_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cv.add_child(care_row)

	# 2-A) 성당 치유 기도회 (600G — 전체 용병 개인 스트레스만 감소)
	var pray_box := UiKit.panel(UiKit.BG3, UiKit.BLUE, 6)
	pray_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pv_box := VBoxContainer.new()
	pv_box.add_theme_constant_override("separation", 4)
	pray_box.add_child(pv_box)
	pv_box.add_child(UiKit.title("성당 치유 기도회", 12, UiKit.BLUE.lightened(0.2)))
	var pray_desc := UiKit.label("영지 스트레스가 아닌 전체 용병의\n개인 스트레스만 -%d 감소" % GameState.CATHEDRAL_PRAYER_STRESS_RELIEF, 10, UiKit.TEXT2)
	pray_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv_box.add_child(pray_desc)
	var any_stressed := false
	for m in alive_list:
		if m.stress > 0:
			any_stressed = true
			break
	var btn_pray := UiKit.button("집행 (%dG)" % GameState.CATHEDRAL_PRAYER_COST, UiKit.BLUE)
	btn_pray.disabled = not GameState.can_afford(GameState.CATHEDRAL_PRAYER_COST) or not any_stressed
	btn_pray.pressed.connect(func():
		if GameState.use_cathedral_prayer():
			desk_beat("pray","done")
			notice = "성당 치유 기도회 완료! 전체 용병의 개인 스트레스가 -%d 감소했습니다." % GameState.CATHEDRAL_PRAYER_STRESS_RELIEF
			rebuild()
		else:
			desk_beat("pray","blocked")
			rebuild()
	)
	pv_box.add_child(btn_pray)
	care_row.add_child(pray_box)

	# 2-B) 과충전 / 도핑 (100G, 턴당 1회 제한 — 5명 선택 중 랜덤 1명에게 ±10% 일회성 버프)
	var dope_box := UiKit.panel(UiKit.BG3, UiKit.GOLD, 6)
	dope_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var dv_box := VBoxContainer.new()
	dv_box.add_theme_constant_override("separation", 4)
	dope_box.add_child(dv_box)
	dv_box.add_child(UiKit.title("과충전 / 도핑", 12, UiKit.GOLD.lightened(0.15)))
	var dope_desc := UiKit.label("용병 5명 선택 → 랜덤 1명에게\n공/방/속/체 중 1개 ±10% (다음 원정 한정 · 턴당 1회)", 10, UiKit.TEXT2)
	dope_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv_box.add_child(dope_desc)
	var doping_done := GameState.treatment_doping_used
	var can_dope := (not doping_done) and GameState.can_afford(GameState.OVERCHARGE_DOPING_COST) and alive_list.size() >= GameState.OVERCHARGE_PICK_COUNT
	var dope_btn_text := "금일 집행 완료 (턴당 1회)" if doping_done else ("5명 선택 (%dG)" % GameState.OVERCHARGE_DOPING_COST)
	var btn_dope := UiKit.button(dope_btn_text, UiKit.BORDER if doping_done else UiKit.GOLD)
	btn_dope.disabled = not can_dope
	btn_dope.pressed.connect(func(): desk_beat("dope_up"); _open_doping_picker(vbox, alive_list))
	dv_box.add_child(btn_dope)
	care_row.add_child(dope_box)

	# 3번 영역(우측): 회복실 | 처치실 탭 + 침대 5개 슬롯 (건물 레벨에 따라 1→5 해금)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	iv.add_child(tab_row)

	var btn_tab_rec := UiKit.button("회복실 (HP)", UiKit.GREEN if _active_tab == "recovery" else UiKit.BORDER)
	btn_tab_rec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_tab_rec.pressed.connect(func():
		_active_tab = "recovery"
		desk_beat("recovery")
		rebuild()
	)
	tab_row.add_child(btn_tab_rec)

	var btn_tab_cure := UiKit.button("처치실 (패널티)", UiKit.RED if _active_tab == "cure" else UiKit.BORDER)
	btn_tab_cure.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_tab_cure.pressed.connect(func():
		_active_tab = "cure"
		desk_beat("cure")
		rebuild()
	)
	tab_row.add_child(btn_tab_cure)

	var cap: int = GameState.treatment_bed_capacity()
	var used: int = GameState.treatment_recovery_used if _active_tab == "recovery" else GameState.treatment_cure_used
	var mode_desc: String = (
		"HP 100% 회복 (사용 시 다음 원정 1회 성공 또는 2회 철수까지 출진 불가)" if _active_tab == "recovery"
		else "오한·수면 부족 등 디버프 및 전투 후유증 패널티 일괄 제거"
	)
	var desc_lbl := UiKit.label(mode_desc, 10, UiKit.TEXT2)
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(desc_lbl)
	iv.add_child(UiKit.label("금일 수용 슬롯: %d / %d (치료소 Lv.%d · 최대 5)" % [used, cap, GameState.building_level("치료소")], 11, UiKit.GOLD))

	# 선택 용병 요약
	if _selected_merc != null:
		var sel_info := "선택: %s · HP %d/%d · 스트레스 %d" % [_selected_merc.merc_name, _selected_merc.hp, _selected_merc.max_hp, _selected_merc.stress]
		if not _selected_merc.debuffs.is_empty():
			sel_info += " · [%s]" % ", ".join(_selected_merc.debuff_names())
		if not _selected_merc.penalties.is_empty():
			sel_info += " · 후유증 %d" % _selected_merc.penalties.size()
		var sel_lbl := UiKit.label(sel_info, 11, UiKit.WHITE)
		sel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		iv.add_child(sel_lbl)

	iv.add_child(UiKit.divider())

	# 침대 5개 슬롯 렌더링 (1..cap 해금, cap+1..5 잠금)
	for i in range(MAX_BEDS):
		var bed_num: int = i + 1
		var is_locked: bool = bed_num > cap
		var is_used: bool = bed_num <= used
		var bed_panel := UiKit.panel(
			Color("14110f") if is_locked else (Color("1a221a") if is_used else UiKit.BG3),
			UiKit.BORDER if is_locked else (UiKit.GREEN if is_used else UiKit.GOLD),
			6
		)
		var bh := HBoxContainer.new()
		bh.add_theme_constant_override("separation", 8)
		bed_panel.add_child(bh)

		var bed_title := UiKit.label("침대 #%d" % bed_num, 12, UiKit.TEXT3 if is_locked else UiKit.WHITE)
		bed_title.custom_minimum_size = Vector2(64, 0)
		bh.add_child(bed_title)

		var state_lbl := UiKit.label(
			"잠금 (치료소 Lv.%d 필요)" % bed_num if is_locked
			else ("금일 시술 완료" if is_used else "비어 있음 — 선택 용병 배정 가능"),
			11,
			UiKit.TEXT3 if is_locked else (UiKit.GREEN if is_used else UiKit.TEXT2)
		)
		state_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bh.add_child(state_lbl)

		if not is_locked and not is_used:
			var can_assign := false
			var btn_text := "배정"
			if _selected_merc != null:
				if _active_tab == "recovery":
					can_assign = (_selected_merc.hp < _selected_merc.max_hp) and not _selected_merc.is_in_recovery()
					btn_text = "HP 회복"
				else:
					can_assign = (not _selected_merc.debuffs.is_empty()) or (not _selected_merc.penalties.is_empty())
					btn_text = "패널티 제거"
			var assign_btn := UiKit.button(btn_text, UiKit.GREEN if _active_tab == "recovery" else UiKit.RED)
			assign_btn.disabled = not can_assign
			assign_btn.pressed.connect(func():
				if _selected_merc == null:
					return
				if _active_tab == "recovery":
					if GameState.use_recovery_room(_selected_merc):
						desk_beat("recovery","done")
						notice = "%s HP 완전 회복! (다음 원정 성공 또는 2회 철수까지 출진 불가)" % _selected_merc.merc_name
						rebuild()
					else:
						desk_beat("recovery","blocked")
						rebuild()
				else:
					if GameState.use_cure_room(_selected_merc):
						desk_beat("cure","done")
						notice = "%s의 모든 디버프·패널티를 제거했습니다!" % _selected_merc.merc_name
						rebuild()
					else:
						desk_beat("cure","blocked")
						rebuild()
			)
			bh.add_child(assign_btn)

		iv.add_child(bed_panel)


## 과충전 / 도핑 대상 5명을 선택하는 오버레이 팝업을 표시한다.
func _open_doping_picker(host: Control, alive_list: Array[Mercenary]) -> void:
	if _doping_overlay != null and is_instance_valid(_doping_overlay):
		_doping_overlay.queue_free()
	_doping_picks.clear()

	var overlay := ColorRect.new()
	overlay.color = Color(0.02, 0.02, 0.03, 0.78)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(overlay)
	_doping_overlay = overlay

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var card := UiKit.panel(UiKit.BG2, UiKit.GOLD, 12)
	card.custom_minimum_size = Vector2(520, 440)
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)

	v.add_child(UiKit.title("⚡ 과충전 / 도핑 — 대상 5명 선택 (%dG)" % GameState.OVERCHARGE_DOPING_COST, 15, UiKit.GOLD))
	var count_lbl := UiKit.label("선택 인원: 0 / %d (랜덤 1명에게 공/방/속/체 중 1개 ±10%%)" % GameState.OVERCHARGE_PICK_COUNT, 11, UiKit.TEXT2)
	v.add_child(count_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)

	var list_box := VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 4)
	scroll.add_child(list_box)

	var btn_confirm := UiKit.primary_button("도핑 집행 (%dG)" % GameState.OVERCHARGE_DOPING_COST, UiKit.GOLD)
	btn_confirm.disabled = true

	for m in alive_list:
		var chk := CheckBox.new()
		chk.text = "%s (%s Lv.%d) · HP %d/%d" % [m.merc_name, m.job, m.level, m.hp, m.max_hp]
		var cur_m: Mercenary = m
		chk.toggled.connect(func(on: bool):
			if on:
				if _doping_picks.size() >= GameState.OVERCHARGE_PICK_COUNT:
					chk.set_pressed_no_signal(false)
					return
				if not _doping_picks.has(cur_m):
					_doping_picks.append(cur_m)
			else:
				_doping_picks.erase(cur_m)
			count_lbl.text = "선택 인원: %d / %d (랜덤 1명에게 공/방/속/체 중 1개 ±10%%)" % [_doping_picks.size(), GameState.OVERCHARGE_PICK_COUNT]
			btn_confirm.disabled = (_doping_picks.size() != GameState.OVERCHARGE_PICK_COUNT)
		)
		list_box.add_child(chk)

	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 8)
	v.add_child(foot)

	var btn_cancel := UiKit.button("취소", UiKit.BORDER)
	btn_cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_cancel.pressed.connect(func():
		overlay.queue_free()
		_doping_overlay = null
	)
	foot.add_child(btn_cancel)

	btn_confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_confirm.pressed.connect(func():
		var res := GameState.use_overcharge_doping(_doping_picks)
		overlay.queue_free()
		_doping_overlay = null
		if bool(res.get("ok", false)):
			var positive:=bool(res.get("positive",false))
			desk_beat("dope_up" if positive else "dope_down","done" if positive else "risk")
			var target: Mercenary = res["merc"]
			notice = "⚡ 과충전 결과: %s → [%s] (다음 원정 미출정 또는 종료 시 소멸)" % [target.merc_name, str(res["label"])]
			rebuild()
		else:
			desk_beat("dope_up","blocked")
			rebuild()
	)
	foot.add_child(btn_confirm)
