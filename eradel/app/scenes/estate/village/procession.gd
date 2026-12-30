extends Control
## The dusk shift. A single, mouse-transparent canvas for six local residents.
## Routes run along actual painted streets; paused bodies stop walking. No game RNG.
const SHEET := preload("res://assets/sprites/town_life/procession.svg")
const CELL := Vector2(56,64)
const FOOT := Vector2(28,55)
const NAMES := ["심부름꾼","등지기","짐꾼","약초꾼","서기관","수레상"]
const ROUTES := [
	[Vector2(88,388),Vector2(185,388),Vector2(315,316),Vector2(462,316),Vector2(595,316)],
	[Vector2(451,272),Vector2(550,267),Vector2(690,265),Vector2(833,263)],
	[Vector2(464,545),Vector2(657,545),Vector2(870,545),Vector2(1003,545)],
	[Vector2(1009,544),Vector2(1215,544),Vector2(1430,544),Vector2(1552,544)],
	[Vector2(1003,317),Vector2(1141,359),Vector2(1292,402),Vector2(1415,317)],
	[Vector2(1710,317),Vector2(1853,412),Vector2(2038,412),Vector2(2171,412)]
]
const SPEED := [40.0,23.0,27.0,33.0,30.0,19.0]
const HOLD := [1.8,2.5,2.0,2.8,1.6,3.2]
const START := [6.2,8.4,9.1,4.6,4.4,8.6]
const CLOTH := [Color("786766"),Color("716a75"),Color("948d81"),Color("6b7f7e")]
const LINES := [[Vector2(58,391),Vector2(135,389)],[Vector2(583,275),Vector2(645,274)],
	[Vector2(1148,534),Vector2(1227,535)],[Vector2(1682,314),Vector2(1748,312)],[Vector2(1930,420),Vector2(2014,420)]]
var clock_s := 0.0
var draws_requested := 0
var _travel: Array[PackedFloat32Array] = []
var _window := Rect2(0,0,1280,720)
var _quiet := false

func _init() -> void:
	name = "DuskProcession"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	for road in ROUTES:
		var cum := PackedFloat32Array([0.0])
		for j in range(1,road.size()):
			var a:Vector2=road[j-1]
			var b:Vector2=road[j]
			cum.append(cum[-1]+a.distance_to(b))
		_travel.append(cum)

## One simulation step from the village owner, not six independent processing nodes.
func set_view(viewport_world:Rect2, quiet:bool) -> void:
	if _window!=viewport_world or _quiet!=quiet:
		_window=viewport_world
		_quiet=quiet
		queue_redraw()

func step_seconds(dt:float) -> void:
	if _quiet or dt<=0.0:return
	clock_s += dt
	draws_requested += 1
	queue_redraw()

func route_sample(who:int,t:float) -> Dictionary:
	var lengths:=_travel[who]
	var total:float=lengths[-1]
	var cruise:float=total/SPEED[who]
	var dwell:float=HOLD[who]
	var offset:=fposmod(t+START[who],2.0*(cruise+dwell))
	var returning:=offset>=cruise+dwell
	var leg:=offset-(cruise+dwell) if returning else offset
	var moving:=leg<cruise
	var dist:=minf(leg,cruise)*float(SPEED[who])
	if returning:dist=total-dist
	var seg:=1
	while seg<lengths.size()-1 and dist>lengths[seg]:seg+=1
	var a:Vector2=ROUTES[who][seg-1]
	var b:Vector2=ROUTES[who][seg]
	var unit:=clampf((dist-lengths[seg-1])/(lengths[seg]-lengths[seg-1]),0.0,1.0)
	var foot:=a.lerp(b,unit)
	var facing:float=signf(b.x-a.x)*(-1.0 if returning else 1.0)
	var frame:=posmod(floori(dist/(4.0+who*.13)),8) if moving else 0
	return {"who":who,"foot":foot,"facing":facing,"frame":frame,"moving":moving,"scale":lerpf(.61,.91,clampf((foot.y-245.0)/310.0,0.0,1.0))}

func visible_poses(at:float, clip:Rect2) -> Array[Dictionary]:
	var poses:Array[Dictionary]=[]
	var inset:=clip.grow(58)
	for i in ROUTES.size():
		var pose:=route_sample(i,at)
		if inset.has_point(pose.foot):poses.append(pose)
	poses.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return a.foot.y < b.foot.y)
	return poses

func _draw() -> void:
	var rt:=clock_s
	var extent:=_window.grow(85)
	# Roofline first, bridges of cloth and their stakes in street space, then people by feet.
	_draw_swifts(rt,extent)
	for i in LINES.size():
		var a:Vector2=LINES[i][0]
		var b:Vector2=LINES[i][1]
		if b.x<extent.position.x or a.x>extent.end.x:continue
		_draw_drying_line(a,b,i,rt)
	for pose in visible_poses(rt,_window):
		_draw_resident(pose)
	_draw_dust(rt,extent)

func _draw_resident(s:Dictionary) -> void:
	var foot:Vector2=s.foot
	var sc:float=s.scale
	var dir:float=s.facing
	# The center of the ellipse stays under the feet even on backward passes.
	draw_set_transform(foot+Vector2(0,1),0,Vector2(sc,sc*.26))
	draw_circle(Vector2.ZERO,13,Color("160e16",.65))
	draw_circle(Vector2(1,0),8,Color("160e16",.37))
	draw_set_transform(foot,0,Vector2(sc*dir,sc))
	if s.who==1:
		draw_circle(Vector2(15,-31),9,Color("ffcc77",.11))
		draw_circle(Vector2(15,-31),6,Color("ffc97a",.16))
	draw_texture_rect_region(SHEET,Rect2(-FOOT,CELL),Rect2(Vector2(s.frame,s.who)*CELL,CELL))
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

func _draw_drying_line(a:Vector2,b:Vector2,id:int,t:float) -> void:
	var h:float=27.0 if id==1 else 32.0
	var start:=a-Vector2(0,h)
	var end:=b-Vector2(0,h+2)
	for anchor in [a,b]:
		draw_line(anchor,anchor-Vector2(0,h+4),Color("2c2025"),3,true)
		draw_line(anchor+Vector2(-.5,-1),anchor+Vector2(-.5,-h-2),Color("877f73"),1,true)
	var prev:=start
	for j in range(1,10):
		var k:=j/9.0
		var pin:=start.lerp(end,k)+Vector2(0,4.5*sin(k*PI))
		draw_line(prev,pin,Color("988f84"),1,true)
		if j%2==1 and j<9:
			var sway:=sin(t*1.85+id*.72+j*.64)*2.3
			var tip:=pin+Vector2(sway+1,7+.7*sin(t*1.8+j))
			draw_colored_polygon(PackedVector2Array([pin-Vector2(3.7,0),pin+Vector2(3.7,0),tip+Vector2(3,0),tip+Vector2(1,-1.8),tip+Vector2(-2.4,.6)]),CLOTH[(id+j/2)%CLOTH.size()])
			draw_line(pin-Vector2(3.7,0),tip,Color("b4ada1",.5),.8,true)
		prev=pin

func _draw_swifts(t:float,extent:Rect2) -> void:
	for flock in 3:
		var at:=fposmod(t*(10.0+flock*1.7)+275.0+flock*800.0,2600.0)-50.0
		for j in 3:
			var p:=Vector2(at+j*14.0,126.0+flock*7.0+absf(j-1.0)*5.0+2*sin(t*.7+flock))
			if not extent.has_point(p):continue
			var wing:=sin(t*3.5+flock*.9+j*1.3)
			draw_polyline(PackedVector2Array([p+Vector2(-4.8,wing*2.8-1.4),p+Vector2(-1,-1.6),p,p+Vector2(2,-1.4),p+Vector2(4.1,wing*2.0-1.5)]),Color("312932",.85),1.35,true)

func _draw_dust(t:float,extent:Rect2)->void:
	for i in 14:
		var spread:=fposmod(t*5.2+i*193.67,2540.0)-20.0
		var cycle:=fposmod(t*.11+i*.317,1.0)
		var p:=Vector2(spread,372.0+sin(i*2.2)*91.0-15.0*cycle)
		if extent.has_point(p):
			draw_circle(p,.9+.35*sin(i*4.7),Color("b8b5ac",.22*sin(PI*cycle)))

