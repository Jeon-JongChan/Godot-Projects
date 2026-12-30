extends RefCounted
## 논리적 행동 경계 저장. 게임 오브젝트/트윈은 넣지 않으며 숫자·배열·벡터·사전만 저장한다.
const Routes := preload("res://scripts/core/room_routes.gd")
const UNIT_FIELDS := ["max_hp","current_hp","current_stress","attack_power","base_spd","bleed_turns","bleed_damage","atk_buff_ratio","is_enraged","boss_phase","is_dead","can_attack"]
static func unit_id(d,u) -> int:
	if not is_instance_valid(u): return -1
	var ally:int=d._party_units.find(u)
	if ally >= 0: return ally
	var foe:int=d._monster_units.find(u)
	return 100+foe if foe>=0 else -1

static func unit_for(d,id:int):
	if id>=100 and id-100<d._monster_units.size(): return d._monster_units[id-100]
	if id>=0 and id<d._party_units.size(): return d._party_units[id]
	return null

static func pack_units(units:Array) -> Array:
	var out:Array=[]
	for u in units:
		var s:Dictionary={"buffs":u.active_buffs.duplicate(true),"acted":bool(u.get_meta("acted",false)),
			"initiative":int(u.get_meta("initiative",0)),"speed":int(u.get_meta("eff_spd",0))}
		for key in UNIT_FIELDS:s[key]=u.get(key)
		out.append(s)
	return out

static func unpack_units(units:Array,data:Array) -> void:
	for i in mini(units.size(),data.size()):
		var u=units[i]
		var s:Dictionary=data[i]
		for key in UNIT_FIELDS:
			if s.has(key):u.set(key,s[key])
		u.active_buffs.assign(s.get("buffs",[]))
		u.set_meta("acted",s.get("acted",false))
		u.set_meta("initiative",s.get("initiative",0))
		u.set_meta("eff_spd",s.get("speed",0))
		u.set_active_turn(false)
		u.set_turn_consumed(bool(s.get("acted",false)))
		if u.merc_data!=null:
			u.merc_data.hp=u.current_hp
			u.merc_data.stress=u.current_stress
		u.visible=not u.is_dead
		u._update_view()

static func save(d,mode:String,intent:Dictionary={},write_disk:bool=true) -> void:
	var gs = d.get_node("/root/GameState")
	if d._restoring or d._finished or gs.party.is_empty():return
	var monsters:Array=[]
	if d._phase == "battle":
		for foe in d._monster_units:monsters.append(foe.monster_data.duplicate(true))
	elif d._phase == "walk": monsters=d._monsters_data.duplicate(true)
	var queue:Array=[]
	for actor in d._turn_queue:queue.append(unit_id(d,actor))
	gs.dungeon_resume={"v":d._layout_version,"mode":mode,"phase":d._phase,"room":d._current_room,"rooms":d._rooms.duplicate(true),
		"cycle":d._expedition_cycle,"stage":d._current_stage,"cleared":d._cleared_count,"boss":d._boss_unlocked,"gold":d._base_gold,
		"round":d._round,"torch":d._torchlight,"log":d._log.duplicate(),"rng_state":gs.rng().state,
		"party":pack_units(d._party_units),"foes":pack_units(d._monster_units),"mons":monsters,"queue":queue,"actor":unit_id(d,d._current_actor),
		"target":unit_id(d,d._selected_target),"pending":d._pending_action,"auto":d._auto_play,"intent":intent.duplicate(true),
		"map_open":d._minimap.is_overlay_visible(),"enemy_ref":d._enemy_ref,"enemy_steps":d._enemy_steps.duplicate(),
		"rng_seed":gs.rng().seed}
	if d._layout_version==2:gs.dungeon_resume["layout_seed"]=d._layout_seed
	if write_disk and not gs.save_game():
		d._show_explore_banner("자동 저장 실패 · 저장 공간을 확인하고 일시정지 메뉴에서 다시 저장하세요.")

static func restore(d,c:Dictionary) -> bool:
	var gs = d.get_node("/root/GameState")
	if not valid_record(c) or c.get("mode") == "enter":return false
	d._restoring=true
	d._phase=str(c.phase)
	d._rooms=c.rooms.duplicate(true)
	d._layout_version=int(c.v)
	d._layout_seed=int(c.get("layout_seed",0))
	d._boss_id=Routes.role(d._rooms,"boss")
	d._current_room=int(c.room);d._expedition_cycle=int(c.cycle);d._current_stage=int(c.stage)
	d._cleared_count=int(c.cleared);d._boss_unlocked=bool(c.boss);d._base_gold=int(c.gold)
	d._round=int(c.round);d._torchlight=int(c.torch);d._log.assign(c.log)
	d._monsters_data.assign(c.mons)
	d._spawn_units()
	if c.phase == "battle":
		d._bg_canvas.set_boss_background(d._current_room == d._boss_id and not gs.is_boss_expedition)
		for row in c.foes:
			if int(row.get("boss_phase",1)) == 2:
				d.set_boss_phase2_atmosphere(true)
				break
	unpack_units(d._party_units,c.party)
	unpack_units(d._monster_units,c.foes)
	d._turn_queue.clear()
	for id in c.queue:
		var actor=unit_for(d,int(id))
		if actor!=null:d._turn_queue.append(actor)
	d._auto_play=bool(c.auto)
	d._current_actor=unit_for(d,int(c.actor))
	var target = unit_for(d,int(c.target))
	if is_instance_valid(target) and not target.is_dead:
		d._set_target(target)
	else:
		d._select_default_target()
	d._top_bar.update_torchlight(d._torchlight)
	d._minimap.refresh_grid(d._rooms,d._current_room,d._boss_unlocked,d._cleared_count,d._expedition_cycle,false,false)
	d._minimap.set_overlay_visible(false)
	d._top_bar.set_round_text("제 %d원정 · 탐사 %d곳 · %d라운드" % [d._expedition_cycle,d._cleared_count,d._round])
	if c.has("rng_seed"): gs.rng().seed=int(c.rng_seed)
	gs.rng().state=int(c.rng_state)
	d._restoring=false
	# Safe battle input/sequence boundaries can reopen the saved read-only atlas.
	# Mid-contact attack/enemy records must execute their already-committed action
	# rather than letting a newly opened UI suppress/replay it.
	if c.phase=="battle" and c.mode in ["input","sequence"] and bool(c.get("map_open",false)):
		d._minimap.set_overlay_visible(true)
	match str(c.mode):
		"map":
			d._begin_room_select(bool(c.get("map_open",true)))
		"walk":
			d._clear_monster_units()
			d._encounter_ready=not c.mons.is_empty()
			d._arrive(str(c.intent.kind))
		"node_done":d._complete_current_room()
		"shop":d._open_shop()
		"input","attack":
			d._fsm.go(d.BattleState.ALLY_TURN)
			if is_instance_valid(d._current_actor):
				d._current_actor.set_active_turn(true)
				d._hero_panel.update_hero(d._current_actor)
				d._set_controls_enabled(not d._auto_play)
				if str(c.mode)=="attack":
					d._execute_ally_attack(float(c.intent.mult),bool(c.intent.skill))
				elif c.pending in ["attack","skill"]:
					var chosen:=1 if c.pending=="skill" else 0
					d._enter_target_select(c.pending,chosen)
					if d._minimap.is_overlay_visible():
						d._minimap.remember_return_focus(d._hero_panel._skill_buttons[chosen])
				elif d._auto_play: d._execute_ally_attack()
			else:d._run_round_sequence()
		"enemy":
			d._enemy_ref = int(c.enemy_ref)
			d._enemy_steps.assign(c.enemy_steps)
			d._resume_enemy_turn()
		"sequence":d._run_round_sequence()
		_:d._begin_room_select()
	return true


static func decode_record(encoded: String) -> Dictionary:
	if encoded.is_empty() or encoded.length() > 4194304 or encoded.length() % 4 != 0:
		return {}
	for c in encoded:
		if not (c.is_subsequence_of("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")):
			return {}
	var bytes := Marshalls.base64_to_raw(encoded)
	if bytes.size() < 8 or (bytes.decode_u32(0) & 0xffff) != TYPE_DICTIONARY:
		return {}
	var decoded: Variant = bytes_to_var(bytes)
	return decoded if decoded is Dictionary else {}


static func valid_record(c: Variant) -> bool:
	if not c is Dictionary or not c.get("v",0) is int or int(c.get("v",0)) not in [1,2]:
		return false
	if c.get("mode","") == "enter": return c.v==1 and c.size()==2
	for key in ["mode","phase","room","rooms","cycle","stage","cleared","boss","gold","round","torch","log","rng_state","party","foes","mons","queue","actor","target","pending","auto","intent"]:
		if not c.has(key): return false
	for key in ["log","party","foes","mons","queue"]:
		if not c[key] is Array: return false
	for key in ["room","cycle","stage","cleared","gold","round","torch","rng_state","actor","target"]:
		if not c[key] is int: return false
	for key in ["boss","auto"]:
		if not c[key] is bool: return false
	for item in c.log:
		if not item is String:return false
	if not c.intent is Dictionary or not c.rooms is Dictionary or c.party.is_empty() or c.party.size() > 5:
		return false
	if c.v==2:
		if not c.get("layout_seed") is int or not Routes.valid_graph(c.rooms):return false
		if not c.rooms.has(c.room) or c.rooms[c.room].state==0:return false
		var cleared:=0
		for r:Dictionary in c.rooms.values():
			if r.type=="boss":
				if bool(c.boss)!=(r.state>0):return false
			elif r.state==2:cleared+=1
		if int(c.cleared)!=cleared:return false
	else:
		if c.rooms.size()!=10:return false
		for id in range(1,11):
			if not c.rooms.has(id) or not c.rooms[id] is Dictionary:return false
			var r:Dictionary=c.rooms[id]
			if r.has("cell") or r.has("exits") or not r.has("type") or not r.has("state") or r.state not in [0,1,2]:return false
		if c.rooms[5].type!="start" or c.rooms[10].type!="boss":return false
	if not c.rooms.has(c.room): return false
	if not c.mode is String or not c.phase is String:return false
	var current:Dictionary=c.rooms[c.room]
	var room_state:int=int(current.get("state",0))
	var room_kind:String=str(current.get("type",""))
	if room_state==0 or room_kind not in ["start","boss","monster","shop","event","treasure"]:return false
	if room_kind=="boss" and (not c.boss or room_state!=1):return false
	for group in [c.party,c.foes]:
		for u in group:
			if not u is Dictionary: return false
			for field in UNIT_FIELDS:
				if not u.has(field): return false
			for field in ["buffs","acted","initiative","speed"]:
				if not u.has(field): return false
			for field in ["is_enraged","is_dead","can_attack","acted"]:
				if not u[field] is bool:return false
			for field in ["max_hp","current_hp","current_stress","attack_power","base_spd","bleed_turns","bleed_damage","boss_phase","initiative","speed"]:
				if not u[field] is int:return false
			if not (u.atk_buff_ratio is float or u.atk_buff_ratio is int):return false
			if u.current_hp < 0 or u.max_hp < 1 or u.current_hp > u.max_hp:return false
			if not u.buffs is Array: return false
			for buff in u.buffs:
				if not buff is Dictionary or not buff.get("name") is String or not buff.get("stat") is String or not buff.get("turns") is int or not (buff.get("value") is float or buff.get("value") is int): return false
	for mon in c.mons:
		if not mon is Dictionary: return false
		if mon.has("grid_cell") and not mon.grid_cell is Vector2i: return false
		if mon.has("size_cells") and not mon.size_cells is Vector2i: return false
	match str(c.mode):
		"map": return c.phase == "map" and room_state==2 and room_kind!="boss"
		"walk":
			if c.phase!="walk" or not c.intent.get("kind") is String:return false
			var intent_kind:String=c.intent.kind
			# First entry must resolve the selected room, not an invented merchant or reward.
			# Cleared rooms (including start/shop) allow only a quiet passage or an ambush.
			if room_state==2:return intent_kind in ["quiet","monster"] and room_kind!="boss"
			return room_kind!="start" and intent_kind==room_kind
		"shop":return c.phase=="node" and room_state==1 and room_kind=="shop"
		"node_done":return c.phase=="node" and room_state==1 and room_kind in ["treasure","event"]
	if c.mode not in ["sequence","input","attack","enemy"] or c.phase != "battle" or c.mons.is_empty() or c.foes.size() != c.mons.size():
		return false
	# A cleared corridor can be ambushed, but no first-visit event/shop becomes a battle.
	if room_state==1 and room_kind not in ["monster","boss"]:return false
	for id in c.queue:
		if not id is int or not ((id >= 0 and id < c.party.size()) or (id >= 100 and id - 100 < c.foes.size())): return false
	if c.mode in ["input","attack"] and (c.actor < 0 or c.actor >= c.party.size()): return false
	if c.mode == "attack" and (c.target < 100 or c.target - 100 >= c.foes.size() or not c.intent.has("mult") or not c.intent.has("skill")): return false
	if c.mode == "enemy":
		if not c.get("enemy_ref") is int or c.enemy_ref < 100 or c.enemy_ref - 100 >= c.foes.size():return false
		if not c.get("enemy_steps") is Array or c.enemy_steps.is_empty():return false
		for step in c.enemy_steps:
			if step not in ["roar","phase2","summon","rage","sweep","hit","double","bite","chieftain"]: return false
	return true
