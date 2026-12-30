class_name LodgePopup
extends BaseBuildingPopup
## 용병숙소 대형 팝업 컨텐츠. 원정 파티 편성, 숙소 정원 관리, 용병 해고(이관)를 담당한다.

## 우측 로스터 패널 활성 탭 ("party": 파티 편성 / "dismiss": 용병 해고)
var _right_tab: String = "party"


## 외부(노숙 경고 팝업 등)에서 특정 탭을 지정해 열 수 있도록 한다.
func select_tab(tab_id: String) -> void:
	_right_tab = tab_id if tab_id == "dismiss" else "party"


## 우측 본문 영역(3단 고딕 스캐폴드)을 채운다. BaseBuildingPopup.populate 의 건물별 구현.
func populate(vbox: VBoxContainer) -> void:
	var cap: int = GameState.max_roster_capacity()
	var alive_count: int = GameState.alive_roster_count()
	var over_cap: bool = alive_count > cap
	var right_title: String = "용병 로스터 (%d / %d명)" % [alive_count, cap]
	var ui := UiKit.three_column_modal(vbox, "원정 파티 (%d / %d)" % [GameState.party.size(), GameState.MAX_PARTY], right_title, {"right_separation": 8})
	var pv: VBoxContainer = ui["left"]
	var center_col: VBoxContainer = ui["center"]
	var rv: VBoxContainer = ui["right"]

	# 던전 입장 전 화면과 동일한 진형 규칙(열당 3명)을 숙소에서도 미리 보여주는 열별 인원 요약
	var row_parts: PackedStringArray = []
	for r in Mercenary.ROW_NAMES.size():
		row_parts.append("%s %d/%d" % [Mercenary.ROW_NAMES[r], GameState.party_row_count(r), Mercenary.ROW_SLOTS])
	pv.add_child(UiKit.label("진형: " + "  ·  ".join(row_parts), 11, UiKit.GOLD2))

	pv.add_child(UiKit.merc_roster_list(GameState.party, {
		"empty_text": "원정 파티가 비어 있습니다.\n우측 대기 로스터에서 용병을 편성하세요.",
		"card_opts_fn": func(m: Mercenary, _idx: int) -> Dictionary:
			return {
				"border_color": UiKit.BORDER2,
				"portrait_size": 36,
				"title_prefix": "[%s] " % Mercenary.ROW_NAMES[m.row],
				"color_name_by_grade": true,
				"action_text": "제외",
				"action_color": UiKit.RED,
				"action_min_size": Vector2(44, 28),
				"on_action": func(target: Mercenary):
					var was_member:=target in GameState.party
					GameState.remove_from_party(target)
					desk_beat("party_remove","done" if was_member and target not in GameState.party else "blocked")
					rebuild(),
			},
	}))

	center_col.add_child(build_center_interior(290.0))

	var feast_cmd: EstateCommand = EstateCommand.catalog("lodge")[0]
	var fv := UiKit.modal_summary_card(center_col, "🍲 숙소 수용 및 안식", {"separation": 6})
	var lodge_lv: int = GameState.building_level("용병숙소")
	var cap_txt := "• 용병숙소 Lv.%d 최대 수용: %d명 (현재 %d명)" % [lodge_lv, cap, alive_count]
	if over_cap:
		cap_txt += " ⚠ 정원 초과 +%d명!" % GameState.homeless_excess_count()
	fv.add_child(UiKit.label(cap_txt, 11, UiKit.RED if over_cap else UiKit.GOLD2))
	fv.add_child(UiKit.label("• 대기 중인 모든 용병의 체력을 100%% 완치하고 휴식을 취합니다. (%s)" % feast_cmd.cost_text(), 11, UiKit.TEXT2))
	fv.add_child(UiKit.label("• 해고 수당: 레벨이 높을수록 골드 비용 감소 · Lv.4 이상 마나석 소모", 10, UiKit.TEXT2))

	var btn_feast := UiKit.gothic_button("🍲 숙소 특식 배급 및 전원 완치", UiKit.GREEN)
	btn_feast.custom_minimum_size = Vector2(0, 36)
	btn_feast.disabled = not feast_cmd.can_execute() or alive_count == 0
	btn_feast.pressed.connect(func(): run_command(feast_cmd))
	fv.add_child(btn_feast)

	# 우측 상단 탭 전환 바 ([파티 편성] | [용병 해고])
	var tab_h := HBoxContainer.new()
	tab_h.add_theme_constant_override("separation", 6)
	rv.add_child(tab_h)

	var btn_tab_party := UiKit.button("파티 편성", UiKit.GOLD if _right_tab == "party" else UiKit.BORDER2)
	btn_tab_party.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_tab_party.custom_minimum_size = Vector2(0, 30)
	btn_tab_party.pressed.connect(func():
		_right_tab = "party"
		desk_beat("party_add")
		rebuild()
	)
	tab_h.add_child(btn_tab_party)

	var btn_tab_dismiss := UiKit.button("용병 해고", UiKit.RED if _right_tab == "dismiss" else UiKit.BORDER2)
	btn_tab_dismiss.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_tab_dismiss.custom_minimum_size = Vector2(0, 30)
	btn_tab_dismiss.pressed.connect(func():
		_right_tab = "dismiss"
		desk_beat("dismiss")
		rebuild()
	)
	tab_h.add_child(btn_tab_dismiss)

	if _right_tab == "dismiss":
		_populate_dismiss_list(rv)
	else:
		_populate_party_standby_list(rv)


## 우측 패널에 파티 편성 가능한 대기 용병 목록을 채운다.
func _populate_party_standby_list(rv: VBoxContainer) -> void:
	var available_mercs := GameState.available_mercs()
	rv.add_child(UiKit.merc_roster_list(available_mercs, {
		"empty_text": "대기 중인 다른 용병이 없습니다.",
		# 용병은 자신의 열에만 편성 가능하므로 열 이름을 표시하고, 해당 열이 가득 차면 버튼을 비활성화한다
		"card_opts_fn": func(m: Mercenary, _idx: int) -> Dictionary:
			var row_full := GameState.party.size() >= GameState.MAX_PARTY
			var debuff_tag := (" [디버프: %s]" % ", ".join(m.debuff_names())) if not m.debuffs.is_empty() else ""
			return {
				"portrait_size": 38,
				"color_name_by_grade": true,
				"title_prefix": "[%s] " % Mercenary.ROW_NAMES[m.row],
				"subtitle_color": UiKit.RED.lightened(0.2) if not m.debuffs.is_empty() else UiKit.TEXT2,
				"show_penalties": not m.penalties.is_empty(),
				"action_text": "파티 가득" if row_full else "편성",
				"action_color": UiKit.GOLD,
				"action_disabled": GameState.party.size() >= GameState.MAX_PARTY or row_full,
				"action_min_size": Vector2(50, 32),
				"right_chip_text": debuff_tag.strip_edges(),
				"on_action": func(target: Mercenary):
					var added:=GameState.add_to_party(target)
					desk_beat("party_add","done" if added else "blocked")
					rebuild(),
			},
	}))


## 우측 패널에 용병숙소 이관 용병 해고 목록을 채운다.
func _populate_dismiss_list(rv: VBoxContainer) -> void:
	var ready_mercs: Array[Mercenary] = []
	for m in GameState.roster:
		if m.status == Mercenary.Status.READY:
			ready_mercs.append(m)

	rv.add_child(UiKit.merc_roster_list(ready_mercs, {
		"empty_text": "해고할 수 있는 대기 용병이 없습니다.",
		"card_opts_fn": func(m: Mercenary, _idx: int) -> Dictionary:
			var c := GameState.dismiss_cost(m)
			var cg: int = int(c["gold"])
			var cm: int = int(c["mana"])
			var can_pay := GameState.can_afford(cg, cm)
			var btn_txt := "해고 %dG%s" % [cg, "·💎%d" % cm if cm > 0 else ""]
			return {
				"portrait_size": 36,
				"color_name_by_grade": true,
				"subtitle_mode": "job_level",
				"show_penalties": not m.penalties.is_empty(),
				"action_text": btn_txt,
				"action_color": UiKit.RED if can_pay else UiKit.BORDER,
				"action_disabled": not can_pay,
				"action_min_size": Vector2(96, 30),
				"on_action": func(target: Mercenary): _open_dismiss_confirm(target),
			},
	}))


## 용병 해고 확인 모달을 열어 레벨별 수당·마나석 비용·부상 유기 민심 하락을 안내한다.
func _open_dismiss_confirm(target: Mercenary) -> void:
	var c := GameState.dismiss_cost(target)
	var cg: int = int(c["gold"])
	var cm: int = int(c["mana"])
	var has_pen := target.penalties.size() > 0
	var m_loss := (8 if GameState.brand_stacks >= 3 else 3) if has_pen else 0

	var warn_body := "대상: [%s] %s (%s Lv.%d)\n" % [target.grade, target.merc_name, target.job, target.level]
	warn_body += "• 해고 수당(골드): %d G (레벨이 높을수록 감소)\n" % cg
	if cm > 0:
		warn_body += "• 고레벨 마나석 비용: 💎 %d (Lv.%d)\n" % [cm, target.level]
	if has_pen:
		if GameState.brand_stacks >= 3:
			warn_body += "• 부상 용병 유기: 민심 -8 (기본 -3 + 불신의 낙인 -5)\n• 예상 민심: %d%% → %d%%" % [GameState.morale, maxi(0, GameState.morale - m_loss)]
		else:
			warn_body += "• 부상 용병 유기: 민심 -3\n• 예상 민심: %d%% → %d%%" % [GameState.morale, maxi(0, GameState.morale - m_loss)]
	else:
		warn_body += "• 건강한 용병 해고: 민심 변동 없음"

	estate.open_confirm_modal("용병 해고 확인", warn_body, "해고 확정", UiKit.RED, func():
		if GameState.dismiss_merc(target):
			desk_beat("dismiss","done")
			var cost_tag := "%dG%s" % [cg, " + 마나석 %d" % cm if cm > 0 else ""]
			notice = "[%s] %s 용병을 해고했습니다. (비용: %s%s)" % [
				target.grade, target.merc_name, cost_tag,
				" / 부상 유기 민심 -%d" % m_loss if m_loss > 0 else ""
			]
			estate.village.rebuild()
			rebuild()
		else:
			desk_beat("dismiss","blocked")
			rebuild()
	)
