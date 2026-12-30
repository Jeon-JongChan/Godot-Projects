extends RefCounted
## 한 번의 클릭으로 비용·독립 추첨·장비 결과·저장을 끝낸다. UI/연출이 결과를 결정하지 않는다.

const STATES := {"stable":"안정", "unstable":"불안정", "damaged":"손상"}
const MATERIALS := {"ore":"철광석", "refined":"정련강", "elite":"정예 전리품", "boss":"보스 전리품", "catalyst":"하락 방지 촉매제", "mana":"마나석"}
# 성공, 일반 실패, 대실패, 하락. +0 불안정은 정상 플레이에서 도달하지 않는다.
const TABLE := [
	{"stable":[100,0,0,0], "unstable":[100,0,0,0]},
	{"stable":[75,25,0,0], "unstable":[75,15,10,0]},
	{"stable":[50,40,10,0], "unstable":[50,30,20,1]},
	{"stable":[30,50,20,1], "unstable":[30,30,40,2]},
	{"stable":[15,55,30,2], "unstable":[15,25,60,2]}
]
# 재료 종류는 기획 표, 수량·가격은 이곳의 조정값이다.
const COST := [[70,"ore",3], [150,"ore",6], [300,"refined",2], [500,"elite",1], [800,"boss",1]]

static func quantity(key: String) -> int:
	match key:
		"ore": return GameState.iron_ore
		"mana": return GameState.manastone
		_: return int(GameState.forge_stock.get(key, 0))

static func _debit(key: String, amount: int) -> void:
	match key:
		"ore": GameState.iron_ore -= amount
		"mana": GameState.manastone -= amount
		_: GameState.forge_stock[key] = quantity(key) - amount

static func quote(m: Mercenary, slot: String, protect: bool = false) -> Dictionary:
	if m == null or m.gear_slot(slot) not in Mercenary.GEAR_SLOTS:
		return {}
	slot = m.gear_slot(slot)
	var lv := m.gear_level(slot)
	var state := m.gear_state(slot)
	var maxed := lv >= 5
	var row: Array = TABLE[mini(4,lv)].get(state, [0,0,0,0]) if not maxed else [0,0,0,0]
	var cost: Array = COST[mini(4,lv)]
	var good_catalyst := not maxed and state == "stable" and quantity("catalyst") > 0
	var reason := ""
	if m.status != Mercenary.Status.READY or m not in GameState.roster: reason = "대기 중인 용병만 이용할 수 있습니다."
	elif state == "damaged": reason = "손상된 장비는 먼저 수리하세요."
	elif maxed: reason = "최대 강화에 도달했습니다."
	elif lv + 1 > GameState.building_level("대장간"): reason = "대장간 %d레벨이 필요합니다." % (lv + 1)
	elif protect and not good_catalyst: reason = "지금은 촉매제를 사용할 수 없습니다."
	elif GameState.gold < int(cost[0]) or quantity(str(cost[1])) < int(cost[2]): reason = "골드 또는 재료가 부족합니다."
	return {"slot":slot,"slot_name":Mercenary.GEAR_NAMES[slot],"cur_lv":lv,"next_lv":mini(5,lv+1),"state":state,
		"row":row,"success_rate":int(row[0]),"req_gold":int(cost[0]),"key":str(cost[1]),"units":int(cost[2]),
		"can_forge":reason.is_empty(),"can_protect":good_catalyst,"reason":reason,"current":m.gear_stats(slot),
		"next":m.gear_stats(slot,mini(5,lv+1),"stable")}

## iid d100, 1..100 포함. 단독 테스트는 이 순수 함수를 통해 모든 경계값을 검증한다.
static func outcome(row: Array, die: int) -> String:
	if die <= int(row[0]): return "success"
	if die <= int(row[0]) + int(row[1]): return "failure"
	return "critical"

const SAVE_ERROR: String = "저장에 실패했습니다. 소모품·골드·장비·추첨 상태를 이전 상태로 되돌렸습니다."

## 같은 용병 객체를 복원한다. GameState.from_dict로 로스터 객체를 교체하지 않는다.
## 저장 실패 시 성공 시그널을 발행하거나 새 결과를 연출하지 않는다.
static func _snapshot(m: Mercenary) -> Dictionary:
	var levels: Dictionary = {}
	for slot in Mercenary.GEAR_SLOTS: levels[slot]=m.gear_level(slot)
	return {"gold":GameState.gold,"ore":GameState.iron_ore,"mana":GameState.manastone,
		"stock":GameState.forge_stock.duplicate(),"levels":levels,"states":m.gear_states.duplicate(),
		"attack":m.attack,"max_hp":m.max_hp,"hp":m.hp,
		"rng_seed":GameState.rng().seed,"rng_state":GameState.rng().state}

static func _commit(m: Mercenary, before: Dictionary) -> bool:
	if not GameState.save_game():
		GameState.gold=before.gold
		GameState.iron_ore=before.ore
		GameState.manastone=before.mana
		GameState.forge_stock=before.stock
		for slot in Mercenary.GEAR_SLOTS: m.set(slot+"_level",int(before.levels[slot]))
		m.gear_states=before.states
		m.attack=before.attack
		m.max_hp=before.max_hp
		m.hp=before.hp
		GameState.rng().seed=before.rng_seed
		GameState.rng().state=before.rng_state
		return false
	GameState.resources_changed.emit()
	GameState.roster_changed.emit()
	return true

static func apply(m: Mercenary, slot: String, protect: bool = false) -> Dictionary:
	var q := quote(m,slot,protect)
	if not bool(q.get("can_forge", false)): return {}
	var before:=_snapshot(m)
	GameState.gold -= int(q.req_gold)
	_debit(q.key,q.units)
	if protect: _debit("catalyst",1)
	var result := outcome(q.row,GameState.rng().randi_range(1,100))
	match result:
		"success": m.set_gear(slot,q.next_lv,"stable")
		"failure": m.set_gear(slot,q.cur_lv,"unstable")
		"critical": m.set_gear(slot,int(q.cur_lv) - (0 if protect else int(q.row[3])),"damaged")
	if not _commit(m,before): return {"error":SAVE_ERROR}
	return {"outcome":result, "slot_name":q.slot_name, "new_lv":m.gear_level(slot), "state":m.gear_state(slot)}

static func maintenance(m: Mercenary, slot: String) -> Dictionary:
	if m == null or m.gear_slot(slot) not in Mercenary.GEAR_SLOTS: return {}
	var condition := m.gear_state(slot)
	if condition == "stable": return {}
	var is_repair := condition == "damaged"
	var gold_cost := (75 if is_repair else 45) * (1 + m.gear_level(slot))
	var key := "ore" if is_repair else "mana"
	var units := (2 + m.gear_level(slot)) if is_repair else 1
	return {"name":"수리" if is_repair else "안정화", "gold":gold_cost, "key":key, "units":units,
		"can_pay": m in GameState.roster and m.status == Mercenary.Status.READY and GameState.gold >= gold_cost and quantity(key) >= units}

static func service(m: Mercenary, slot: String) -> bool:
	var q := maintenance(m,slot)
	if not bool(q.get("can_pay", false)): return false
	var before:=_snapshot(m)
	GameState.gold -= int(q.gold)
	_debit(q.key,q.units)
	m.set_gear(slot,m.gear_level(slot),"stable")
	return _commit(m,before)
