class_name Mercenary
extends Resource

## 용병 한 명. 런타임 엔티티지만 추후 저장 대비 Resource 로 둔다.

enum Status { READY, ON_EXPEDITION, MISSING, DEAD }

## 노숙 등으로 부여되는 용병 상태 디버프 정의 (치료소 처치실과 연동)
const DEBUFF_CHILLED := "chilled"
const DEBUFF_SLEEP_DEPRIVED := "sleep_deprived"
const DEBUFF_INFO: Dictionary = {
	"chilled": {"name": "오한", "desc": "방어력(PROT) -10% · 상태이상 저항 약화"},
	"sleep_deprived": {"name": "수면 부족", "desc": "명중(ACC) -10 · 회피(DODGE) -10"},
}

## 편성 위치값 종류: 전열 / 중열 / 후열 (열마다 최대 ROW_SLOTS 명 배치 가능)
enum Row { FRONT, MID, BACK }
const ROW_NAMES: Array[String] = ["전열", "중열", "후열"]
const ROW_SLOTS: int = 3

@export var merc_name: String = "이름 없음"
@export var category: String = "전사"
@export var job: String = "검사"
@export var grade: String = "일반"
@export var level: int = 1
@export var max_hp: int = 80
@export var attack: int = 10

@export var hp: int = 80
## 던전 편성 위치값 (0=전열, 1=중열, 2=후열). 생성 시 선호 열을 부여하고, 출진 전에 자유롭게 바꿀 수 있다.
@export var row: int = Row.FRONT
@export var formation_slot: int = -1
## 다키스트 던전 스트레스 수치 (0 ~ 100, 100 도달 시 고통/붕괴 상태 진입 위험)
@export var stress: int = 0
## 대장간 강화 무기 레벨 (0 ~ 5)
@export var weapon_level: int = 0
## 대장간 강화 방어구 레벨 (0 ~ 5)
@export var armor_level: int = 0
## 대장간 강화 투구 레벨 (0 ~ 5)
@export var helmet_level: int = 0
## 대장간 강화 장신구/반지 레벨 (0 ~ 5)
@export var ring_level: int = 0
## 상태는 부위별로 독립 보존한다.
## 원본(+1 지급 장비)과 업데이트 신규(+0 지급 장비)의 강화 성장량 차이를 명시적으로 저장한다.
## 구버전의 별도 무기/방어 보너스를 영구 스탯으로 숨기지 않고 장비 기여치로 유지한다.
@export var legacy_gear_curve: bool = false
@export var legacy_gear_overflow: Dictionary = {}

const GEAR_SLOTS := ["weapon", "armor", "helmet", "ring"]
const GEAR_NAMES := {"weapon":"무기", "armor":"갑옷", "helmet":"투구", "ring":"장신구"}
const GEAR_STATES := ["stable", "unstable", "damaged"]
@export var gear_states: Dictionary = {}

func gear_slot(slot: String) -> String:
	return "ring" if slot == "accessory" else slot

func gear_level(slot: String) -> int:
	var key := gear_slot(slot)
	return clampi(int(get(key + "_level")), 0, 5) if key in GEAR_SLOTS else 0

func gear_state(slot: String) -> String:
	return str(gear_states.get(gear_slot(slot), "stable"))

## 표시·전투에 공통으로 쓰는 장비 자체 기여분. 부상·도핑·용병의 고유 능력치를 깎지 않는다.
func gear_stats(slot: String, lv: int = -1, condition: String = "") -> Dictionary:
	var key := gear_slot(slot)
	if lv < 0: lv = gear_level(key)
	if condition.is_empty(): condition = gear_state(key)
	var values: Dictionary = {}
	var paid := clampi(lv,0,5) + int(legacy_gear_overflow.get(key,0))
	if legacy_gear_curve:
		# 원본의 무기 제련 +2 직접 공격 +2/3 별도 피해, 갑옷은 전사/성직자별 방어 성장.
		match key:
			"weapon": values = {"공격력":5+4*paid, "최대 피해 가산":paid}
			"armor":
				var base_prot := 10 if category=="전사" else (5 if category=="성직자" else 0)
				var growth := 3 if category=="전사" else (2 if category=="성직자" else 0)
				values = {"체력":15+8*paid,"방어":base_prot+growth*paid}
			"helmet": values={"체력":10+5*paid}
			"ring": values={"공격력":3+paid}
	else:
		# 신규 용병은 c3 작업대/강화 성장량을 그대로 사용한다.
		match key:
			"weapon": values = {"공격력": 5 + 2 * lv}
			"armor": values = {"체력": 15 + 8 * lv, "방어": 5 + 3 * lv}
			"helmet": values = {"체력": 10 + 5 * lv}
			"ring": values = {"공격력": 3 + lv}
	if condition == "damaged":
		for stat in values:
			values[stat] = roundi(float(values[stat]) * 0.8)
	return values

func set_gear(slot: String, lv: int, condition: String) -> void:
	var key := gear_slot(slot)
	if key not in GEAR_SLOTS or condition not in GEAR_STATES: return
	var before := gear_stats(key)
	set(key + "_level", clampi(lv, 0, 5))
	gear_states[key] = condition
	var after := gear_stats(key)
	attack += int(after.get("공격력", 0)) - int(before.get("공격력", 0))
	max_hp = maxi(1, max_hp + int(after.get("체력", 0)) - int(before.get("체력", 0)))
	hp = clampi(hp, 0, max_hp) # 수리로 현재 HP를 반복 회복할 수 없다.

func stabilize_carried_gear() -> void:
	for key in GEAR_SLOTS:
		if gear_state(key) == "unstable": set_gear(key, gear_level(key), "stable")

# 패널티는 프로토타입 단계에서는 전투 능력치에 영향을 주지 않으며 순수 기록용으로 사용됨
@export var penalties: Array[String] = []
## 노숙 등으로 부여된 전투/저항 디버프 ID 목록 ("chilled", "sleep_deprived")
@export var debuffs: Array[String] = []
## 치료소 회복실 사용 후 출진 불가 잔여 카운터 (원정 1회 성공 시 0, 철수 1회당 -1 → 2회 철수 시 해제)
@export var recovery_lock_retreats: int = 0
## 치료소 과충전/도핑 일회성 버프 ({stat: "atk"|"prot"|"spd"|"hp", delta: 0.1|-0.1, hp_delta: int})
@export var doping_buff: Dictionary = {}
@export var status: int = Status.READY


static func create_random(grade: String, rng: RandomNumberGenerator) -> Mercenary:
	var m := Mercenary.new()
	m.grade = grade
	m.category = JobDb.random_category(rng)
	m.job = JobDb.random_job(rng, m.category)
	m.merc_name = JobDb.random_name(rng)
	# 위치값은 생성 시 랜덤 부여 (저장 데이터에 포함)
	m.row = rng.randi_range(Row.FRONT, Row.BACK)
	var range_lv: Array = JobDb.GRADE_LEVEL.get(grade, [1, 3])
	m.level = rng.randi_range(range_lv[0], range_lv[1])
	var grade_mult := 1.0
	if grade == "정예":
		grade_mult = 1.15
	elif grade == "특수":
		grade_mult = 1.35
	m.max_hp = int((60 + m.level * 12) * grade_mult)
	m.attack = int((6 + m.level * 3) * grade_mult)
	m.hp = m.max_hp
	return m


## 위치값(전열/중열/후열)의 표시 이름을 반환한다.
func row_text() -> String:
	return ROW_NAMES[clampi(row, Row.FRONT, Row.BACK)]


## 치료소 회복실 휴양 중(출진 불가) 여부를 반환한다.
func is_in_recovery() -> bool:
	return recovery_lock_retreats > 0


func is_available() -> bool:
	return status == Status.READY and not is_in_recovery()


func is_alive() -> bool:
	return status != Status.DEAD and status != Status.MISSING and hp > 0


func status_text() -> String:
	match status:
		Status.READY:
			return "회복중(%d철수)" % recovery_lock_retreats if is_in_recovery() else "대기"
		Status.ON_EXPEDITION: return "원정중"
		Status.MISSING: return "실종"
		Status.DEAD: return "사망"
		_: return "?"


## 사망 시 누적되는 영구 스트레스 (기획서 7장).
func permanent_stress_value() -> int:
	if level <= 3:
		return 3
	elif level <= 6:
		return 6
	elif level <= 9:
		return 10
	return 15


## 지정 디버프 ID 보유 여부를 반환한다.
func has_debuff(debuff_id: String) -> bool:
	return debuffs.has(debuff_id)


## 지정 디버프 ID를 중복 없이 부여하고 추가 성공 여부를 반환한다.
func add_debuff(debuff_id: String) -> bool:
	if not DEBUFF_INFO.has(debuff_id) or debuffs.has(debuff_id):
		return false
	debuffs.append(debuff_id)
	return true


## 보유 중인 디버프의 한국어 표시 이름 목록을 반환한다.
func debuff_names() -> Array[String]:
	var names: Array[String] = []
	for d_id in debuffs:
		var info: Dictionary = DEBUFF_INFO.get(d_id, {})
		names.append(str(info.get("name", d_id)))
	return names


## 오한 디버프로 인한 상태이상/스트레스 저항 약화 수치를 반환한다.
func get_stress_resist_penalty() -> int:
	return 10 if has_debuff(DEBUFF_CHILLED) else 0


## 치료소 과충전/도핑 일회성 버프(±10%)를 적용하고 표시 문자열을 반환한다.
func apply_doping(stat: String, delta: float) -> String:
	clear_doping()
	var hp_delta: int = 0
	if stat == "hp":
		hp_delta = int(round(float(max_hp) * delta))
		if hp_delta == 0:
			hp_delta = 1 if delta > 0.0 else -1
		max_hp = maxi(10, max_hp + hp_delta)
		hp = clampi(hp + hp_delta, 1, max_hp)
	doping_buff = {"stat": stat, "delta": delta, "hp_delta": hp_delta}
	return doping_label()


## 일회성 과충전/도핑 버프를 제거하고 체력 변동이 있었다면 원복한다.
func clear_doping() -> void:
	if doping_buff.is_empty():
		return
	var hp_delta: int = int(doping_buff.get("hp_delta", 0))
	if hp_delta != 0:
		max_hp = maxi(10, max_hp - hp_delta)
		hp = clampi(hp, 0, max_hp)
	doping_buff = {}


## 활성 과충전/도핑 버프의 한국어 표시 라벨을 반환한다.
func doping_label() -> String:
	if doping_buff.is_empty():
		return ""
	var stat_names := {"atk": "공격력", "prot": "방어력", "spd": "속도", "hp": "체력"}
	var s: String = str(doping_buff.get("stat", ""))
	var d: float = float(doping_buff.get("delta", 0.0))
	var pct: int = int(round(d * 100.0))
	return "도핑 %s %+d%%" % [str(stat_names.get(s, s)), pct]


## 지정 스탯의 도핑 배율(1.0 + delta)을 반환한다.
func _doping_mult(stat: String) -> float:
	if str(doping_buff.get("stat", "")) == stat:
		return 1.0 + float(doping_buff.get("delta", 0.0))
	return 1.0


## 저장용 딕셔너리로 직렬화한다.
func to_dict() -> Dictionary:
	return {
		"merc_name": merc_name,
		"category": category,
		"job": job,
		"grade": grade,
		"level": level,
		"max_hp": max_hp,
		"attack": attack,
		"hp": hp,
		"row": row,
		"formation_slot":formation_slot,
		"stress": stress,
		"weapon_level": weapon_level,
		"armor_level": armor_level,
		"helmet_level": helmet_level,
		"ring_level": ring_level,
		"forge_version": 2,
		"legacy_gear_curve":legacy_gear_curve,
		"legacy_gear_overflow":legacy_gear_overflow.duplicate(),
		"gear_states": gear_states.duplicate(),
		"penalties": penalties.duplicate(),
		"debuffs": debuffs.duplicate(),
		"recovery_lock_retreats": recovery_lock_retreats,
		"doping_buff": doping_buff.duplicate(true),
		"status": status,
	}


## 딕셔너리 데이터로부터 용병 객체를 복원한다.
static func from_dict(data: Dictionary) -> Mercenary:
	var m := Mercenary.new()
	m.merc_name = data.get("merc_name", "이름 없음")
	m.category = data.get("category", "전사")
	m.job = data.get("job", "검사")
	m.grade = data.get("grade", "일반")
	m.level = int(data.get("level", 1))
	m.max_hp = int(data.get("max_hp", 80))
	m.attack = int(data.get("attack", 10))
	m.hp = int(data.get("hp", m.max_hp))
	# 구버전 저장 데이터엔 위치값이 없으므로 이름 해시로 안정적으로 부여
	m.row = clampi(int(data.get("row", absi(m.merc_name.hash()) % 3)), Row.FRONT, Row.BACK)
	m.formation_slot = clampi(int(data.get("formation_slot", -1)),-1,2)
	m.stress = int(data.get("stress", 0))
	var version:=int(data.get("forge_version",0))
	m.legacy_gear_curve=version==0 or bool(data.get("legacy_gear_curve",false))
	var persisted_overflow = data.get("legacy_gear_overflow",{})
	for key in GEAR_SLOTS:
		if version==0:
			# 원본의 무료 +1은 새 +0이다. 각 유상 횟수를 계수한다(이전엔 상한 미적용).
			var paid:=maxi(0,int(data.get(key+"_level",1))-1)
			m.set(key+"_level",mini(5,paid))
			if paid>5: m.legacy_gear_overflow[key]=paid-5
			if key=="weapon":
				# 원래 attack에는 직접 강화가 이미 포함됐다. 전투용 별도 가산 +2/강만 한 번 더 흡수.
				m.attack+=2*paid
		else:
			m.set(key+"_level",clampi(int(data.get(key+"_level",0)),0,5))
			if m.legacy_gear_curve and persisted_overflow is Dictionary:
				var overflow:=maxi(0,int(persisted_overflow.get(key,0)))
				if overflow>0: m.legacy_gear_overflow[key]=overflow
	var gs = data.get("gear_states",{})
	if gs is Dictionary and version>0:
		for key in GEAR_SLOTS:
			var condition:=str(gs.get(key,"stable"))
			m.gear_states[key]=condition if condition in GEAR_STATES else "stable"
	var pens: Array = data.get("penalties", [])
	m.penalties.clear()
	for p in pens:
		m.penalties.append(str(p))
	var dbs: Array = data.get("debuffs", [])
	m.debuffs.clear()
	for d in dbs:
		var d_str: String = str(d)
		if DEBUFF_INFO.has(d_str) and not m.debuffs.has(d_str):
			m.debuffs.append(d_str)
	m.recovery_lock_retreats = maxi(0, int(data.get("recovery_lock_retreats", 0)))
	var raw_doping = data.get("doping_buff", {})
	m.doping_buff = raw_doping.duplicate(true) if raw_doping is Dictionary else {}
	m.status = int(data.get("status", Status.READY))
	return m


## 다키스트 던전 6대 전투 능력치: 명중률(ACC)을 계산합니다.
func get_acc() -> int:
	var base := 90 + level * 2
	if category == "레인저":
		base += 5
	if has_debuff(DEBUFF_SLEEP_DEPRIVED):
		base -= 10
	return maxi(5, base)


## 다키스트 던전 6대 전투 능력치: 치명타율(CRIT %)을 계산합니다.
func get_crit() -> float:
	var base := 5.0 + float(level) * 1.5
	if category == "레인저":
		base += 3.0
	return base


## 무기 강화를 반영한 용병의 기준 공격력(ATK)을 반환합니다 (파티 전투력 요약 표시용).
func get_atk() -> int:
	return maxi(1, int(round(float(attack) * _doping_mult("atk"))))


## 다키스트 던전 6대 전투 능력치: 최소 피해량(DMG Min)을 계산합니다.
func get_dmg_min() -> int:
	return maxi(1, int(round(float(attack - 2) * _doping_mult("atk"))))


## 다키스트 던전 6대 전투 능력치: 최대 피해량(DMG Max)을 계산합니다.
func get_dmg_max() -> int:
	return maxi(2, int(round(float(attack + 3 + int(gear_stats("weapon").get("최대 피해 가산",0))) * _doping_mult("atk"))))


## 다키스트 던전 6대 전투 능력치: 회피율(DODGE)을 계산합니다.
func get_dodge() -> int:
	var base := 8 + level * 3
	if category == "레인저":
		base += 6
	if has_debuff(DEBUFF_SLEEP_DEPRIVED):
		base -= 10
	return maxi(0, base)


## 다키스트 던전 6대 전투 능력치: 방어력/피해감소율(PROT %)을 계산합니다.
func get_prot() -> int:
	var prot := 0
	if category == "전사":
		prot = 10
	elif category == "성직자":
		prot = 5
	if legacy_gear_curve:
		prot = int(gear_stats("armor").get("방어",0))
	else:
		prot += int(gear_stats("armor").get("방어",5))-5
	if has_debuff(DEBUFF_CHILLED):
		prot -= 10
	if str(doping_buff.get("stat", "")) == "prot":
		prot += 10 if float(doping_buff.get("delta", 0.0)) > 0.0 else -10
	return maxi(0, prot)


## 다키스트 던전 6대 전투 능력치: 턴 속도(SPD)를 계산합니다.
func get_spd() -> int:
	var spd := 4 + level
	if category == "레인저":
		spd += 3
	elif category == "전사":
		spd -= 1
	return maxi(1, int(round(float(spd) * _doping_mult("spd"))))
