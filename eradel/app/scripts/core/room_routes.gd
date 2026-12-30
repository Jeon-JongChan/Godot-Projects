extends RefCounted
## Run-local topology: room ids are opaque. Only direction vectors and recorded exits have meaning.
## Legacy Update 2 checkpoints intentionally carry no cell/exits; retain their original 9+1 layout.
const DIRS := [Vector2i.UP,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT]
const MONSTERS := ["녹슨 도개교","가시 초소","그을음 경계실","짐승의 묵영지","부서진 수문","무너진 초병실"]
const TREASURES := ["밀랍 봉인고","달빛 유물실","붉은 보물함"]
const SHOPS := ["등잔 장수의 쉼터","지하 교역소","종소리 노점"]
const EVENTS := ["맹세의 제단","눈먼 샘","메아리 기도실"]
const STARTS := ["청동 입구","횃불 전초실","새벽의 계단"]
const MAX_ROOMS := 16

static func _pick(rng:RandomNumberGenerator, values:Array):
	return values[rng.randi_range(0,values.size()-1)]

static func _mix(rng:RandomNumberGenerator, arr:Array) -> void:
	for i in range(arr.size()-1,0,-1):
		var j:=rng.randi_range(0,i)
		var item=arr[i];arr[i]=arr[j];arr[j]=item

static func _touch(cells:Dictionary, p:Vector2i) -> Array[int]:
	var out:Array[int]=[]
	for d:Vector2i in DIRS:
		if cells.has(p+d):out.append(int(cells[p+d]))
	return out

static func _add(rooms:Dictionary,cells:Dictionary,p:Vector2i,neighbors:Array) -> void:
	var id:=rooms.size()+1
	var links:Array[int]=[]
	for peer in neighbors:
		links.append(int(peer));rooms[peer].exits.append(id)
	rooms[id]={"id":id,"cell":p,"exits":links,"state":0,"type":"monster","title":""}
	cells[p]=id

## A branching lattice, not a cut-out full grid. Three initial arms guarantee three leaves. New rooms
## extend one frontier at a time. Optional short loops join *interior* rooms, never consuming a leaf.
static func generate(layout_seed:int,boss_title:String) -> Dictionary:
	var rng:=RandomNumberGenerator.new();rng.seed=layout_seed
	var rooms:Dictionary={};var cells:Dictionary={}
	var goal:=rng.randi_range(10,15)
	var arms:=DIRS.duplicate();_mix(rng,arms)
	_add(rooms,cells,Vector2i.ZERO,[])
	for i in 3:_add(rooms,cells,arms[i],[1])
	while rooms.size()<goal:
		var slots:Array=[];var seen:Dictionary={}
		for id:int in rooms:
			for d:Vector2i in DIRS:
				var p:Vector2i=rooms[id].cell+d
				if cells.has(p) or seen.has(p):continue
				seen[p]=true
				if _touch(cells,p).size()!=1:continue
				slots.append(p)
				if rooms[id].exits.size()==1:slots.append(p)
		var p:Vector2i=_pick(rng,slots)
		_add(rooms,cells,p,_touch(cells,p))
	if rng.randi_range(0,99)<42:
		var loops:Array=[];var seen:Dictionary={}
		for cell:Vector2i in cells:
			for dir:Vector2i in DIRS:
				var p:=cell+dir
				if cells.has(p) or seen.has(p):continue
				seen[p]=true
				var nb:=_touch(cells,p)
				if nb.size()==2 and rooms[nb[0]].exits.size()>1 and rooms[nb[1]].exits.size()>1:loops.append(p)
		if not loops.is_empty():
			var p:Vector2i=_pick(rng,loops)
			_add(rooms,cells,p,_touch(cells,p))
	var leaves:Array=[];var interiors:Array=[]
	for id:int in rooms:
		if rooms[id].exits.size()==1:leaves.append(id)
		else:interiors.append(id)
	var start:int=_pick(rng,interiors)
	_mix(rng,leaves)
	var distances:=distance_map(rooms,start)
	var boss:=int(leaves[0])
	for id:int in leaves:
		if int(distances[id])>int(distances[boss]):boss=id
	leaves.erase(boss)
	var treasure:int=leaves.pop_back()
	var shop:int=leaves.pop_back()
	var others:Array=[]
	for id:int in rooms:
		if id not in [start,boss,treasure,shop]:others.append(id)
	_mix(rng,others)
	var event:int=others.pop_back()
	for id:int in rooms:
		var k:="monster";var t:=str(_pick(rng,MONSTERS))
		if id==start:k="start";t=str(_pick(rng,STARTS));rooms[id].state=2
		elif id==boss:k="boss";t=boss_title
		elif id==treasure:k="treasure";t=str(_pick(rng,TREASURES))
		elif id==shop:k="shop";t=str(_pick(rng,SHOPS))
		elif id==event:k="event";t=str(_pick(rng,EVENTS))
		rooms[id].type=k;rooms[id].title=t
	for id:int in rooms[start].exits:
		if id!=boss:rooms[id].state=1
	return rooms

static func role(rooms:Dictionary,kind:String) -> int:
	for id in rooms:
		if rooms[id].get("type","")==kind:return int(id)
	return -1

static func cell(rooms:Dictionary,id:int) -> Vector2i:
	if rooms.has(id) and rooms[id].has("cell"):return rooms[id].cell
	if id==10:return Vector2i(1,-1)
	return Vector2i((id-1)%3,floori((id-1)/3.0))

## Public legacy adapter; read only for records whose version predates explicit passages.
static func linked(a:int,b:int,boss_open:bool) -> bool:
	if a==b or a<1 or b<1 or a>10 or b>10:return false
	if a==10 or b==10:return boss_open and ((a==2 and b==10) or (a==10 and b==2))
	var delta:=cell({},a)-cell({},b)
	return absi(delta.x)+absi(delta.y)==1

static func neighbors(rooms:Dictionary,id:int,boss_open:bool) -> Array[int]:
	var out:Array[int]=[]
	if not rooms.has(id):return out
	var origin:=cell(rooms,id)
	var cardinal:Dictionary={}
	for peer in rooms[id].get("exits",rooms.keys()):
		if not rooms.has(peer):continue
		if rooms[id].has("exits"):
			if not boss_open and (rooms[id].type=="boss" or rooms[peer].type=="boss"):continue
		elif not linked(id,int(peer),boss_open):continue
		cardinal[cell(rooms,int(peer))-origin]=int(peer)
	for dir:Vector2i in DIRS:
		if cardinal.has(dir):out.append(int(cardinal[dir]))
	return out

static func can_enter(rooms:Dictionary,from:int,destination:int,boss_open:bool) -> bool:
	return from!=destination and rooms.has(destination) and int(rooms[destination].get("state",0))>0 and destination in neighbors(rooms,from,boss_open)

static func bearing(rooms:Dictionary,a:int,b:int) -> String:
	var d:=cell(rooms,b)-cell(rooms,a)
	var dir:String={Vector2i.UP:"북쪽",Vector2i.RIGHT:"동쪽",Vector2i.DOWN:"남쪽",Vector2i.LEFT:"서쪽"}.get(d,"앞쪽")
	var stair:bool=rooms.get(a,{}).get("type")=="boss" or rooms.get(b,{}).get("type")=="boss"
	return dir+(" 계단" if stair else " 회랑")

static func discovered(rooms:Dictionary) -> int:
	var n:=0
	for r in rooms.values():
		if int(r.state)>0 and r.type!="boss":n+=1
	return n

static func distance_map(rooms:Dictionary,origin:int) -> Dictionary:
	if not rooms.has(origin):return {}
	var distances:Dictionary={};distances[origin]=0
	var queue:Array[int]=[origin];var i:=0
	while i<queue.size():
		var id:=queue[i];i+=1
		for neighbor:int in neighbors(rooms,id,true):
			if not distances.has(neighbor):
				distances[neighbor]=int(distances[id])+1
				queue.append(neighbor)
	return distances

## Validate bounded explicit topology before entering a loaded scene. Never guess or reroll saved edges.
static func valid_graph(rooms:Dictionary) -> bool:
	if rooms.size()<10 or rooms.size()>MAX_ROOMS:return false
	var cells:Dictionary={};var roles:Dictionary={}
	for key in rooms:
		if not key is int or key<=0 or key>65535 or not rooms[key] is Dictionary:return false
		var r:Dictionary=rooms[key]
		if r.get("id")!=key or not r.get("cell") is Vector2i or not r.get("exits") is Array:return false
		if r.get("type") not in ["start","boss","monster","shop","treasure","event"] or not r.get("title") is String or not r.get("state") is int or r.state not in [0,1,2]:return false
		var p:Vector2i=r.cell
		if absi(p.x)>MAX_ROOMS or absi(p.y)>MAX_ROOMS or cells.has(p) or r.exits.is_empty() or r.exits.size()>4:return false
		cells[p]=true
		roles[r.type]=int(roles.get(r.type,0))+1
	for mandatory in ["start","boss","treasure","shop","event"]:
		if int(roles.get(mandatory,0))!=1:return false
	for id:int in rooms:
		var found:Dictionary={};var p:Vector2i=rooms[id].cell
		for nb in rooms[id].exits:
			if not nb is int or not rooms.has(nb) or nb==id or found.has(nb) or id not in rooms[nb].exits:return false
			found[nb]=true
			var delta:Vector2i=rooms[nb].cell-p
			if absi(delta.x)+absi(delta.y)!=1:return false
	var start:=role(rooms,"start");var boss:=role(rooms,"boss")
	return int(rooms[start].state)==2 and rooms[boss].exits.size()==1 and distance_map(rooms,start).size()==rooms.size()
