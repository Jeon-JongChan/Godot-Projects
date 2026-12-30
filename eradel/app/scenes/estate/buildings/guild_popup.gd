class_name GuildPopup
extends BaseBuildingPopup
## 용병모집소 대형 팝업 컨텐츠. 확률 모집(1명/5명)과 턴당 모집 횟수·숙소 정원 제한을 관리한다.


## 우측 본문 영역(3단 고딕 스캐폴드)을 채운다. BaseBuildingPopup.populate 의 건물별 구현.
func populate(vbox: VBoxContainer) -> void:
	var cap: int = GameState.max_roster_capacity()
	var alive_list: Array[Mercenary] = GameState.alive_mercs()
	var ui := UiKit.three_column_modal(vbox, "영지 용병단 (%d / %d명)" % [alive_list.size(), cap], "RECRUITMENT")
	var rv: VBoxContainer = ui["left"]
	var center_col: VBoxContainer = ui["center"]
	var iv: VBoxContainer = ui["right"]

	# 해고 기능은 용병숙소로 이관되었으므로 좌측 로스터는 생존 용병 열람 전용으로 표시한다.
	rv.add_child(UiKit.merc_roster_list(alive_list, {
		"empty_text": "현재 고용된 용병이 없습니다.\n우측에서 확률 모집으로 모험가를 영입하세요.",
		"card_opts_fn": func(_m: Mercenary, _idx: int) -> Dictionary:
			return {
				"bg_color": Color("141116"),
				"grade_in_title": false,
				"subtitle_mode": "job_level",
				"show_hp_bar": true,
			},
	}))

	center_col.add_child(build_center_interior(320.0))

	var sv := UiKit.modal_summary_card(center_col, "📜 확률 모집 등급표 및 수용 현황", {"title_size": 12, "separation": 8})

	# 등급 확률표 3카드 (일반 90% / 정예 8% / 특수 2%)
	var rates_h := HBoxContainer.new()
	rates_h.add_theme_constant_override("separation", 10)
	rates_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sv.add_child(rates_h)

	var rate_specs := [
		{"grade": "일반", "rate": GameState.RECRUIT_RATE_NORMAL, "icon": "🛡️", "desc": "기본 전투원"},
		{"grade": "정예", "rate": GameState.RECRUIT_RATE_ELITE, "icon": "⚔️", "desc": "베테랑 모험가"},
		{"grade": "특수", "rate": GameState.RECRUIT_RATE_SPECIAL, "icon": "👑", "desc": "희귀 전설 전력"},
	]
	for spec in rate_specs:
		var gr: String = spec["grade"]
		var col: Color = JobDb.grade_color(gr)
		var card := UiKit.panel(UiKit.BG3, col.darkened(0.2), 8)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var cv := VBoxContainer.new()
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.add_theme_constant_override("separation", 3)
		card.add_child(cv)
		cv.add_child(UiKit.label(str(spec["icon"]), 18, col))
		cv.add_child(UiKit.title("%s %d%%" % [gr, int(spec["rate"])], 13, col.lightened(0.2)))
		cv.add_child(UiKit.label(str(spec["desc"]), 10, UiKit.TEXT2))
		rates_h.add_child(card)

	var guild_lv: int = GameState.building_level("용병모집소")
	var lodge_lv: int = GameState.building_level("용병숙소")
	var max_turn: int = GameState.max_recruits_per_turn()
	var rem_turn: int = GameState.remaining_recruits_this_turn()
	var bonus_hp: int = GameState.guild_recruit_hp_bonus()

	iv.add_child(UiKit.title("📜 모험가 확률 모집", 15, UiKit.GOLD2))
	iv.add_child(UiKit.label("행동력(AP) 소모 없이 골드와 턴당 모집 횟수로 용병을 영입합니다.", 11, UiKit.TEXT2))

	iv.add_child(UiKit.divider())
	iv.add_child(UiKit.label("FACILITY BONUS:", 11, UiKit.GOLD))
	iv.add_child(UiKit.label("• 용병모집소 Lv.%d: 신규 HP +%d · 턴당 %d명" % [guild_lv, bonus_hp, max_turn], 11, UiKit.GREEN))
	iv.add_child(UiKit.label("• 용병숙소 Lv.%d 최대 정원: %d / %d명" % [lodge_lv, alive_list.size(), cap], 11, UiKit.RED if alive_list.size() >= cap else UiKit.TEXT2))
	if GameState.active_curses.has("curse_ashen_blood"):
		iv.add_child(UiKit.label("• [잿빛 혈흔] 신규 모집 최대 HP -10%", 11, UiKit.RED.lightened(0.2)))

	iv.add_child(UiKit.divider())
	iv.add_child(UiKit.label("STATUS & COST:", 11, UiKit.GOLD))

	var cost_1: int = GameState.recruit_roll_cost(1)
	var cost_5: int = GameState.recruit_roll_cost(5)
	iv.add_child(UiKit.label("• 보유 골드: %d G (1명 %dG / 5명 %dG)" % [GameState.gold, cost_1, cost_5], 12, UiKit.GOLD if GameState.can_afford(cost_1) else UiKit.RED))
	iv.add_child(UiKit.label("• 이번 턴 남은 모집 횟수: %d / %d명" % [rem_turn, max_turn], 12, UiKit.GREEN if rem_turn > 0 else UiKit.RED))

	var brand_pct := GameState.brand_recruit_penalty_pct()
	var morale_pct := GameState.morale_cost_mod_pct()
	if brand_pct != 0.0 or morale_pct != 0.0:
		var cost_parts: PackedStringArray = ["기본 %dG" % int(JobDb.RECRUIT_COST.get("일반", 50))]
		if brand_pct > 0.0:
			cost_parts.append("낙인 +%.0f%%" % brand_pct)
		if morale_pct < 0.0:
			cost_parts.append("민심 고양 %.0f%%" % morale_pct)
		elif morale_pct > 0.0:
			cost_parts.append("민심 붕괴 +%.0f%%" % morale_pct)
		var attr_c := UiKit.label("1명 단가 산출: %s" % " · ".join(cost_parts), 10, UiKit.TEXT2)
		attr_c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		iv.add_child(attr_c)

	var check_1 := GameState.can_recruit_random(1)
	var check_5 := GameState.can_recruit_random(5)

	if not bool(check_1["ok"]):
		var r1 := UiKit.label("⚠ 1명 모집 불가: %s" % str(check_1["reason"]), 11, UiKit.RED.lightened(0.15))
		r1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		iv.add_child(r1)
	elif not bool(check_5["ok"]):
		var r5 := UiKit.label("⚠ 5명 모집 불가: %s" % str(check_5["reason"]), 11, UiKit.GOLD)
		r5.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		iv.add_child(r5)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	iv.add_child(sp)

	var btn_1 := UiKit.gothic_button("📜 1명 모집 (%dG)" % cost_1, UiKit.GOLD if bool(check_1["ok"]) else UiKit.BORDER)
	btn_1.custom_minimum_size = Vector2(0, 42)
	btn_1.disabled = not bool(check_1["ok"])
	btn_1.pressed.connect(func(): _do_recruit(1))
	iv.add_child(btn_1)

	var btn_5 := UiKit.gothic_button("📜 5명 모집 (%dG)" % cost_5, UiKit.BLUE if bool(check_5["ok"]) else UiKit.BORDER)
	btn_5.custom_minimum_size = Vector2(0, 42)
	btn_5.disabled = not bool(check_5["ok"])
	btn_5.pressed.connect(func(): _do_recruit(5))
	iv.add_child(btn_5)


## 지정 인원수만큼 확률 모집을 실행하고 결과 안내 문구와 UI를 갱신한다.
func _do_recruit(count: int) -> void:
	var hired := GameState.recruit_random(count)
	if hired.is_empty():
		var chk := GameState.can_recruit_random(count)
		desk_beat("recruit","blocked")
		notice = "모집 실패: %s" % str(chk.get("reason", "조건 미충족"))
		rebuild()
		return
	if hired.size() == 1:
		var m := hired[0]
		notice = "[%s] %s (%s Lv.%d, HP %d, 공격력 %d) 용병이 합류했습니다!" % [m.grade, m.merc_name, m.job, m.level, m.max_hp, m.attack]
	else:
		var summary_parts: PackedStringArray = []
		for m in hired:
			summary_parts.append("[%s]%s" % [m.grade, m.merc_name])
		notice = "%d명 모집 완료: %s" % [hired.size(), ", ".join(summary_parts)]
	desk_beat("recruit_many" if hired.size()>1 else "recruit","done")
	estate.village.rebuild()
	rebuild()
