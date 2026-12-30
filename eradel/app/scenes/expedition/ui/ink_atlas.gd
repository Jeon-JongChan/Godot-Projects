extends Control
## Original survey notation: warm solid masonry, dotted frontiers and a hollow location ring.
## All bounds and hitboxes depend only on *discovered* cells. Hidden wings cannot move the visible map.
signal route_requested(id:int)
const Routes:=preload("res://scripts/core/room_routes.gd")
const GOLD:=Color("f2d096")
const STONE:=Color("998672")
const PALE:=Color("eaddc2")
const MINT:=Color("a6decf")
var rooms:Dictionary={}
var current:int=-1
var boss_open:bool=false
var active:bool=false
var points:Dictionary={}
var edges:Array[Vector2i]=[]
var symbols:Dictionary={}
var node_radius:=7.0
var projected_step:=0.0
var tap_enabled:=false
var hit_radius:=0.0
var _font:=ThemeDB.fallback_font

func _ready()->void:
	name="DiscoveredAtlas"
	mouse_filter=Control.MOUSE_FILTER_STOP
	clip_contents=true
	resized.connect(reproject)
	reproject()

func show_floor(r:Dictionary,at:int,gate:bool,can_move:bool)->void:
	rooms=r;current=at;boss_open=gate;active=can_move
	reproject()

func reproject()->void:
	points.clear();edges.clear();symbols.clear()
	projected_step=0.0;tap_enabled=false;hit_radius=0.0
	var lo:=Vector2i(999,999);var hi:=Vector2i(-999,-999)
	for id:int in rooms:
		var row:Dictionary=rooms[id]
		if int(row.state)==0 or (row.type=="boss" and not boss_open):continue
		var p:=Routes.cell(rooms,id)
		lo=lo.min(p);hi=hi.max(p)
		points[id]=p
		symbols[id]="here" if id==current else (str(row.type) if row.state==2 or row.type=="boss" else "unknown")
	if points.is_empty():queue_redraw();return
	# Zoom to discovered geometry alone. The former fixed 46px cap made the first
	# chambers tiny on a desktop board. A responsive ceiling keeps the known map
	# usable without letting the unseen remainder determine the zoom.
	var pad:=clampf(minf(size.x,size.y)/12.0,17.0,29.0)
	var avail:=Rect2(Vector2.ONE*pad,Vector2(maxf(2,size.x-pad*2),maxf(2,size.y-pad*2)))
	var span:=Vector2(hi-lo)
	var ceiling:=clampf(minf(size.x,size.y)*0.40,44.0,98.0)
	projected_step=minf(ceiling,minf(avail.size.x/maxf(1,span.x),avail.size.y/maxf(1,span.y)))
	var origin:=avail.get_center()-(Vector2(lo)+Vector2(hi))*projected_step*0.5
	node_radius=clampf(projected_step*.235,2.4,19.0)
	# Targets never overlap; when very dense use the same authoritative route-list
	# controls (finger, keyboard, gamepad) rather than guessing a nearby marker.
	tap_enabled=projected_step>=29.0
	hit_radius=minf(projected_step*.43,maxf(12.0,node_radius+5.0))
	for id:int in points:
		points[id]=origin+Vector2(points[id])*projected_step
		for nb:int in Routes.neighbors(rooms,id,boss_open):
			if nb>id and points.has(nb) and (rooms[id].state==2 or rooms[nb].state==2):edges.append(Vector2i(id,nb))
	queue_redraw()

func _draw()->void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("151719"))
	draw_rect(Rect2(Vector2(1,1),size-Vector2(2,2)),Color("604b37"),false,1.0)
	# A fixed border and survey ticks, not a diagram of undiscovered chambers.
	var ink:=Color("765f473f")
	for x in range(14,int(size.x)-9,18):
		draw_line(Vector2(x,5),Vector2(x,8 if x%3 else 10),ink,1)
	for e in edges:
		var a:Vector2=points[e.x];var b:Vector2=points[e.y]
		var settled:bool=rooms[e.x].state==2 and rooms[e.y].state==2
		if settled:
			draw_line(a,b,Color("393330"),6.0,true)
			draw_line(a,b,Color("b39a77"),1.6,true)
		else:draw_dashed_line(a,b,STONE,1.6,4.0,true,true)
	for id:int in points:
		var p:Vector2=points[id]
		var symbol:String=symbols[id]
		var r:=node_radius
		var box:=Rect2(p-Vector2(r,r),Vector2(2*r,2*r))
		if symbol=="here":
			draw_circle(p,r+2,Color("223331"),true,-1.0,true)
			draw_arc(p,r+2,0,TAU,32,MINT,1.8,true)
			draw_colored_polygon(PackedVector2Array([p+Vector2(0,-r*0.74),p+Vector2(r*0.62,r*0.62),p+Vector2(0,r*0.30),p+Vector2(-r*0.62,r*0.62)]),MINT)
		elif symbol=="unknown":
			draw_circle(p,r*0.70,Color("181b1d"),true,-1.0,true)
			draw_arc(p,r*0.70,0,TAU,20,STONE,1.4,true)
			draw_circle(p,1.2,STONE,true,-1.0,true)
		else:
			draw_rect(box,Color("292624"));draw_rect(box,GOLD if symbol!="monster" else STONE,false,1.5)
			var key:String={"treasure":"◇","shop":"＋","event":"✦","boss":"!","start":"•"}.get(symbol,"")
			if key!="" and r>=4.0:draw_string(_font,p+Vector2(-r,roundf(r*0.53)),key,HORIZONTAL_ALIGNMENT_CENTER,2*r,maxi(8,roundi(r*1.6)),Color("ff9b76") if symbol=="boss" else PALE)

func _hit(p:Vector2)->int:
	var best:=-1;var distance:=INF
	for id:int in points:
		var dist:=p.distance_to(points[id])
		if dist<maxf(hit_radius,4.0) and dist<distance:best=id;distance=dist
	return best

func _get_tooltip(at_position:Vector2)->String:
	var id:=_hit(at_position)
	if active and not tap_enabled:return "지도가 촘촘합니다. 인접 통로 목록으로 이동하세요."
	if id<0:return ""
	if id==current:return "현재 위치 · "+(str(rooms[id].title) if rooms[id].state==2 or (boss_open and rooms[id].type=="boss") else "조사 중인 회랑")
	if symbols[id]=="unknown":return "발견한 통로 · 아직 조사하지 않음"
	return str(rooms[id].title)

func _gui_input(event:InputEvent)->void:
	if event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT and event.pressed:
		var id:=_hit(event.position)
		if active and tap_enabled and Routes.can_enter(rooms,current,id,boss_open):
			accept_event();route_requested.emit(id)
