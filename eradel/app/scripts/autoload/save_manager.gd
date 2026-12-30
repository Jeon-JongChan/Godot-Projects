extends Node

## 세이브/로드 관리자 — 총 3개의 고정 슬롯을 관리하고 직렬화/역직렬화를 수행한다.
## 기획서 4장(Load 팝업) 및 스케치 기반.

const Checkpoint = preload("res://scripts/core/dungeon_checkpoints.gd")
const MAX_SAVE_SLOTS: int = 3
const SAVE_PATH_FORMAT: String = "user://save_slot_%d.json"

signal slot_saved(slot_index: int)
signal slot_loaded(slot_index: int)
signal slot_deleted(slot_index: int)

## 테스트 또는 외부 주입용 GameState 오버라이드
var game_state_override: Node = null

## 현재 활성화(플레이/저장/로드) 중인 세이브 슬롯 번호 (1~3)
var current_slot_index: int = 1
## A load/new-game transaction must not let GameState signals save to either
## the previous slot or a partly initialized slot. An explicit save commits last.
var _slot_transition: bool = false
var last_recovery_slot: int = 0
var last_recovery_date: String = ""


## 슬롯 번호(1~3)에 해당하는 세이브 파일 경로를 반환한다.
func get_slot_path(slot_index: int) -> String:
	return SAVE_PATH_FORMAT % slot_index


## 특정 슬롯의 파일이 존재하는지 여부를 확인한다.
func has_slot(slot_index: int) -> bool:
	if slot_index < 1 or slot_index > MAX_SAVE_SLOTS:
		return false
	var path := get_slot_path(slot_index)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")


## 특정 슬롯의 메타데이터(이름, 날짜, 일차, 골드 등)를 반환한다.
## 슬롯이 비어있으면 is_empty = true인 딕셔너리를 반환한다.
func get_slot_meta(slot_index: int) -> Dictionary:
	if not has_slot(slot_index):
		return {
			"slot_index": slot_index,
			"is_empty": true,
			"name": "빈 슬롯",
			"saved_at": "",
			"generation_number": 1,
			"day": 0,
			"gold": 0,
			"roster_count": 0,
		}

	var path := get_slot_path(slot_index)
	var data := _read_valid_file(path)
	var recovered := false
	if data.is_empty():
		data = _read_valid_file(path + ".bak")
		recovered = not data.is_empty()
	if data.is_empty():
		return {"slot_index": slot_index, "is_empty": false, "name": "복구할 수 없는 슬롯", "unreadable": true}

	return {
		"slot_index": slot_index,
		"is_empty": false,
		"recovered": recovered,
		"name": str(data.get("name", "이름 없는 영지")),
		"saved_at": str(data.get("saved_at", "")),
		"generation_number": maxi(1, int(data.get("generation_number", 1))),
		"day": int(data.get("day", 1)),
		"gold": int(data.get("gold", 0)),
		"roster_count": int(data.get("roster_count", 0)),
	}


## 빈 슬롯 중 가장 번호가 작은 슬롯(1~3)을 반환한다. 모두 차있으면 -1을 반환한다.
func get_first_empty_slot() -> int:
	for slot in range(1, MAX_SAVE_SLOTS + 1):
		if not has_slot(slot):
			return slot
	return -1


## GameState 인스턴스를 안전하게 조회한다.
func _get_game_state() -> Node:
	if game_state_override != null:
		return game_state_override
	var main_loop = Engine.get_main_loop()
	if main_loop != null and "root" in main_loop and main_loop.root != null:
		return main_loop.root.get_node_or_null("GameState")
	return null


## 완성된 임시 파일만 최종 슬롯으로 교체하여 저장 실패 시 기존 정상 슬롯을 보존한다.
func _replace_json(path: String, json_text: String) -> bool:
	var payload: Variant = JSON.parse_string(json_text)
	if not payload is Dictionary: return false
	return _write_record_path(path, payload)


## 현재 GameState 상태를 지정된 슬롯에 저장한다.
func start_new_slot(slot_index: int, difficulty: String = "normal") -> bool:
	if _slot_transition or slot_index < 1 or slot_index > MAX_SAVE_SLOTS or has_slot(slot_index):
		return false
	var gs = _get_game_state()
	if gs == null:return false
	var previous_slot := current_slot_index
	var old_state: Dictionary = gs.to_dict()
	_slot_transition = true
	gs.new_game(difficulty)
	var success := _commit_slot(slot_index, "영주 #%d" % slot_index)
	if not success:
		current_slot_index = previous_slot
		gs.from_dict(old_state)
	else:
		last_recovery_slot = 0
		last_recovery_date = ""
	_slot_transition = false
	return success


func save_slot(slot_index: int, save_name: String) -> bool:
	if _slot_transition:return false
	_slot_transition = true
	var ok := _commit_slot(slot_index, save_name)
	_slot_transition = false
	return ok


func _commit_slot(slot_index: int, save_name: String) -> bool:
	if slot_index < 1 or slot_index > MAX_SAVE_SLOTS:
		push_warning("save_slot: slot_index out of range: %d" % slot_index)
		return false

	var gs = _get_game_state()
	if gs == null:
		push_warning("save_slot: GameState is null")
		return false

	var trimmed_name := save_name.strip_edges()
	if trimmed_name.is_empty():
		trimmed_name = "영주 #%d" % slot_index
	if trimmed_name.length() > 20:
		trimmed_name = trimmed_name.substr(0, 20)

	var time_dict := Time.get_datetime_dict_from_system()
	var time_str := "%04d-%02d-%02d %02d:%02d" % [
		time_dict.year, time_dict.month, time_dict.day,
		time_dict.hour, time_dict.minute
	]

	var save_payload := {
		"name": trimmed_name,
		"saved_at": time_str,
		"generation_number": int(gs.generation_number) if "generation_number" in gs else 1,
		"day": gs.day,
		"gold": gs.gold,
		"roster_count": gs.roster.size(),
		"game_data": gs.to_dict(),
	}

	var json_str := JSON.stringify(save_payload, "\t")
	if not _replace_json(get_slot_path(slot_index),json_str): return false

	current_slot_index = slot_index
	slot_saved.emit(slot_index)
	return true


## 지정된 슬롯에서 게임 데이터를 불러와 GameState에 복원한다.
func load_slot(slot_index: int) -> bool:
	if _slot_transition or not has_slot(slot_index):
		return false
	var gs = _get_game_state()
	if gs == null:
		return false
	var primary_path := get_slot_path(slot_index)
	var data := _read_valid_file(primary_path)
	var recovered := false
	if data.is_empty():
		data = _read_valid_file(primary_path + ".bak")
		recovered = not data.is_empty()
	if data.is_empty():
		return false

	_slot_transition = true
	# Bind the destination before restore emits any roster/resources/party signals.
	current_slot_index = slot_index
	last_recovery_slot = slot_index if recovered else 0
	last_recovery_date = str(data.get("saved_at","")) if recovered else ""
	gs.from_dict(data["game_data"])
	if recovered:
		print("SAVE_BACKUP_RECOVERY slot=%d (loaded previous verified generation)" % slot_index)
	slot_loaded.emit(slot_index)
	_slot_transition = false
	return true


## 슬롯의 저장 데이터는 그대로 유지하고 이름만 업데이트한다.
func update_slot_name(slot_index: int, new_name: String) -> bool:
	if _slot_transition or not has_slot(slot_index):
		return false

	var trimmed_name := new_name.strip_edges()
	if trimmed_name.is_empty():
		return false
	if trimmed_name.length() > 20:
		trimmed_name = trimmed_name.substr(0, 20)

	var data := _read_record(slot_index)
	if data.is_empty():
		return false
	if str(data.get("name", "")) == trimmed_name:
		return true
	data["name"] = trimmed_name
	if not _write_record(slot_index, data):
		return false

	slot_saved.emit(slot_index)
	return true


## 지정된 슬롯의 세이브 파일을 완전히 삭제한다.
func delete_slot(slot_index: int) -> bool:
	if _slot_transition or not has_slot(slot_index):
		return false

	var path := get_slot_path(slot_index)
	# Delete every generation, otherwise a deliberately deleted slot could come back.
	for suffix in [".tmp", ".bak.tmp", ".corrupt.tmp", ".corrupt", ".bak", ""]:
		var file_path: String = path + suffix
		if FileAccess.file_exists(file_path) and DirAccess.remove_absolute(file_path) != OK:
			return false
	if current_slot_index == slot_index: current_slot_index = 0
	if last_recovery_slot == slot_index:
		last_recovery_slot = 0
		last_recovery_date = ""
	slot_deleted.emit(slot_index)
	return true


## 현재 활성 슬롯에 대해 자동 저장(Auto Save)을 수행한다.
## 슬롯에 기존 이름이 있다면 유지하고, 없다면 기본 영주 이름을 부여한다.
func auto_save() -> bool:
	if _slot_transition or current_slot_index < 1 or current_slot_index > MAX_SAVE_SLOTS:return false
	var target_slot := current_slot_index
	var save_name: String = "영주 #%d" % target_slot
	if has_slot(target_slot):
		var meta := get_slot_meta(target_slot)
		var existing_name: String = str(meta.get("name", "")).strip_edges()
		if not existing_name.is_empty() and existing_name != "빈 슬롯":
			save_name = existing_name
	return save_slot(target_slot, save_name)


## 현재 활성화된 슬롯에 즉시 저장한다 (auto_save의 별칭)
func save_current() -> bool:
	return auto_save()



func _write_record(slot: int, data: Dictionary) -> bool:
	return _write_record_path(get_slot_path(slot), data)

## Only primitive JSON, no object decoding. Never touch the last valid slot until
## the replacement has been written, flushed, closed and read back successfully.
func _read_valid_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parser := JSON.new()
	var error := parser.parse(file.get_as_text())
	file.close()
	if error != OK or not (parser.data is Dictionary):
		return {}
	var data: Dictionary = parser.data
	if not (data.get("game_data") is Dictionary) or not (data["game_data"].get("roster") is Array):
		return {}

	var payload: Dictionary = data.game_data
	for key in ["roster", "party_indices", "death_log", "active_curses", "chronicle_entries", "soul_relics"]:
		if payload.has(key) and not payload[key] is Array: return {}
	for key in ["buildings","return_result","forge_stock"]:
		if payload.has(key) and not payload[key] is Dictionary: return {}
	var encoded := str(payload.get("expedition_v1", ""))
	if not encoded.is_empty():
		var cp: Dictionary = Checkpoint.decode_record(encoded)
		if not Checkpoint.valid_record(cp): return {}
		var refs: Array = payload.get("party_indices", [])
		if refs.is_empty() or refs.size() > 5: return {}
		var visited := {}
		for ref in refs:
			if not (ref is int or ref is float) or int(ref) < 0 or int(ref) >= payload.roster.size() or visited.has(int(ref)): return {}
			if not payload.roster[int(ref)] is Dictionary: return {}
			visited[int(ref)] = true
		if cp.mode != "enter" and cp.party.size() != refs.size(): return {}
	return data


func _read_record(slot: int) -> Dictionary:
	var path := get_slot_path(slot)
	var data := _read_valid_file(path)
	return _read_valid_file(path + ".bak") if data.is_empty() else data


func _write_record_path(path: String, data: Dictionary) -> bool:
	var temp := path + ".tmp"
	var backup := path + ".bak"
	var out := FileAccess.open(temp, FileAccess.WRITE)
	if out == null:
		return false
	out.store_string(JSON.stringify(data))
	out.flush()
	var err := out.get_error()
	out.close()
	if err != OK or _read_valid_file(temp).is_empty():
		return false
	# If the primary is corrupt, keep the known-good backup instead of replacing it.
	if not _read_valid_file(path).is_empty():
		if DirAccess.copy_absolute(path, backup + ".tmp") != OK:
			return false
		if DirAccess.rename_absolute(backup + ".tmp", backup) != OK:
			return false
	elif FileAccess.file_exists(path):
		# Retain the first damaged primary as a diagnostic; never promote it
		# to the verified backup. Keeping it also aids user-driven recovery.
		if not FileAccess.file_exists(path + ".corrupt"):
			if DirAccess.copy_absolute(path, path + ".corrupt.tmp") != OK:
				return false
			if DirAccess.rename_absolute(path + ".corrupt.tmp", path + ".corrupt") != OK:
				return false
	return DirAccess.rename_absolute(temp, path) == OK
