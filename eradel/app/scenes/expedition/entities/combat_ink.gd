extends Node2D
## Small, bounded Eradel ink marks. All coordinates are generated locally: one
## transient CanvasItem per cue, no game state, random stream or game callback.
const PAPER := Color("f7eacf")
const SHADOW := Color("1b1722")
var mark := "slash"
var age := 0.0
var life := 0.36
var bold := false
var still := false
var facing := 1.0
var end := Vector2.ZERO

static func reduced(n: Node) -> bool:
	if not n.is_inside_tree():
		return false
	var s := n.get_node_or_null("/root/SettingsManager")
	return s != null and (bool(s.gameplay.get("reduced_motion", false)) or bool(s.gameplay.get("photosensitivity", false)))

func _ready() -> void:
	add_to_group("eradel_motion_clients")

func _sync_motion_preference(value: bool) -> void:
	if not value:return
	still=true
	if mark in ["shaft","bolt","ray","tracer","ready"]:
		hide();queue_free()
	else:queue_redraw()

func _process(delta: float) -> void:
	if not still and reduced(self):
		still = true
		if mark in ["shaft","bolt","ray","tracer"]:
			queue_free()
			return
	age += delta
	if age >= life:
		queue_free()
		return
	var p := age / maxf(life, 0.001)
	modulate.a = 1.0 - smoothstep(0.58, 1.0, p)
	queue_redraw()

static func pigment(k: String) -> Color:
	match k:
		"guard", "block": return Color("90c9df")
		"focus", "lightning", "bolt": return Color("a99aef")
		"heal", "arrow", "shaft": return Color("94deba")
		"holy", "ray", "turn", "summon", "crush": return Color("f4c277")
		"rage", "roar", "sweep", "slam": return Color("f29965")
		"phase":return Color("bc9ce6")
		"ready":return Color("d5b98c")
		"bleed", "wound", "claw": return Color("eb887d")
		"gun", "tracer": return Color("edcd88")
		_: return Color("e8b595")

static func _outline(out: Array, pts: PackedVector2Array, color: Color, width: float) -> void:
	out.append([pts, SHADOW, width + 2.8])
	out.append([pts, color, width])

static func _fill(out: Array, pts: PackedVector2Array, color: Color) -> void:
	out.append([pts, color, 0.0])

static func _ring(out: Array, origin: Vector2, axes: Vector2, a0: float, a1: float, color: Color, width: float) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var a := lerpf(a0, a1, i / 12.0)
		pts.append(origin + Vector2(cos(a), sin(a)) * axes)
	_outline(out, pts, color, width)

static func _star(out: Array, q: Vector2, radius: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		var a := -PI * 0.5 + i * PI * 0.25
		pts.append(q + Vector2(cos(a), sin(a)) * radius * (1.0 if i % 2 == 0 else 0.29))
	_fill(out, pts, color)

## This pure geometry is also used for a headless evidence trace, not a separate mock-up.
func strokes(progress: float) -> Array:
	var out: Array = []
	var p := 0.49 if still else clampf(progress, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - p, 2.0)
	var ink := pigment(mark)
	var rim := ink.lightened(0.36)
	var q := Vector2.ZERO
	match mark:
		"guard", "block":
			var w := 21.0 + e * 5.0
			var pts := PackedVector2Array([Vector2(-w,-24),Vector2(0,-31),Vector2(w,-24),Vector2(w-2,1),Vector2(w*0.65,16),Vector2(0,31),Vector2(-w*0.65,16),Vector2(-w+2,1)])
			_fill(out,pts,Color("293e53e8"));pts.append(pts[0]);_outline(out,pts,ink,2.6)
			_outline(out,PackedVector2Array([Vector2(-14,-5),Vector2(0,10),Vector2(14,-5)]),PAPER,3)
			_outline(out,PackedVector2Array([Vector2(0,13),Vector2(0,20)]),rim,1.8)
		"focus":
			var radius := lerpf(43, 19, e)
			for i in 4:
				var v := Vector2.from_angle(PI * 0.5 * i + PI * 0.25)
				var n := v.orthogonal()
				_outline(out,PackedVector2Array([v*(radius+6)+n*7,v*radius,v*(radius+6)-n*7]),ink,2.5)
			_star(out,q,12+3*e,PAPER);_ring(out,q,Vector2.ONE*13,-1.2,0.6,ink,1.7)
		"heal", "holy":
			var dy := -12.0 * e
			for i in 3:
				var home := [Vector2(0,-1),Vector2(-20,13),Vector2(20,-10)][i] as Vector2
				if mark=="holy": home.y-=6
				var s := 12.0 if i==0 else 5.0
				var c := home + Vector2(0,dy + i*2.0)
				_outline(out,PackedVector2Array([c-Vector2(s,0),c+Vector2(s,0)]),ink if i else PAPER,3.2)
				_outline(out,PackedVector2Array([c-Vector2(0,s),c+Vector2(0,s)]),ink if i else PAPER,3.2)
			if mark=="holy": _ring(out,q,Vector2.ONE*(22+e*8),-2.6,-0.55,ink,2.5)
		"ready":
			# A muted raised-blade arc: preparation, no damage star.
			_ring(out,q,Vector2(17+e*13,22+e*7),-PI*0.8,-PI*0.12,ink,1.8)
		"rage":
			for i in 3:
				var h:=30.0 if i==1 else 18.0
				var x:=(i-1)*15.0
				_fill(out,PackedVector2Array([Vector2(x-7,16),Vector2(x-4,2),Vector2(x+3,-h-e*4),Vector2(x+7,-2),Vector2(x+3,12)]),ink if i!=1 else rim)
		"roar":
			# Audible wave silhouette: three outward-facing, expanding parenthetic ribs.
			for i in 3:
				var r:=22.0+11*i+7*e
				_ring(out,Vector2(0,-2),Vector2(r,r*0.72),-1.18,1.18,ink,2.6-i*.42)
				_ring(out,Vector2(0,-2),Vector2(r,r*0.72),PI-1.18,PI+1.18,ink,2.6-i*.42)
			_fill(out,PackedVector2Array([Vector2(-10,-10),Vector2(0,0),Vector2(-10,10),Vector2(12,0)]),rim)
		"phase":
			# Awakening: broken violet crown rather than roar or ordinary rage.
			var h:=5.0+5.0*e
			var crown:=PackedVector2Array([Vector2(-29,-9),Vector2(-24,-30-h),Vector2(-12,-13),Vector2(0,-39-h),Vector2(12,-13),Vector2(24,-30-h),Vector2(29,-9),Vector2(16,0),Vector2(-16,0),Vector2(-29,-9)])
			_fill(out,crown,Color("362843d6"));_outline(out,crown,rim,2.5)
			_outline(out,PackedVector2Array([Vector2(-7,0),Vector2(-1,9),Vector2(-8,14),Vector2(12,32)]),ink,3.2)
			_star(out,Vector2(0,-12),8,PAPER)
			_ring(out,Vector2(0,16),Vector2(24+e*13,12+e*9),0.2,2.9,ink,2)
		"summon":
			_ring(out,Vector2(0,8),Vector2(31+e*5,8),0,TAU,ink,2)
			for i in 3:
				var x := (i-1)*17.0
				var h := 30.0 if i==1 else 16.0
				_outline(out,PackedVector2Array([Vector2(x,8),Vector2(x,-h*e)]),rim,2.2)
				_star(out,Vector2(x,-h*e-3),5,PAPER)
		"bleed", "wound":
			for i in 3:
				var home := Vector2((i-1)*12.0,([2,-10,1][i] as int)+9.0*e)
				var pts := PackedVector2Array([home-Vector2(0,12),home+Vector2(6,-1),home+Vector2(5,4),home+Vector2(0,8),home+Vector2(-5,4),home+Vector2(-6,-1)])
				_fill(out,pts,ink);_outline(out,PackedVector2Array([home+Vector2(-2,-2),home+Vector2(-2,2)]),rim,1.3)
		"crush","slam","sweep":
			for i in 2:
				var l := 23.0+i*11.0+14.0*e
				_ring(out,Vector2(0,10+i*4),Vector2(l,11+i*3),-PI+0.15,-0.1,ink if i==0 else rim,3.0-i)
			_outline(out,PackedVector2Array([Vector2(-9,-29),Vector2(1,-8),Vector2(-5,-5),Vector2(8,9)]),PAPER,3.8)
		"lightning":
			var pts := PackedVector2Array([Vector2(12,-44),Vector2(-9,-9),Vector2(3,-11),Vector2(-12,25),Vector2(19,-19),Vector2(6,-16)])
			_fill(out,pts,ink)
			_outline(out,PackedVector2Array([Vector2(9,-34),Vector2(-4,-10),Vector2(5,-12)]),PAPER,1.9)
		"arrow","gun":
			var l := 14.0+17.0*e
			_outline(out,PackedVector2Array([Vector2(-l,-3),Vector2(11,0)]),rim,3)
			for i in 3:
				var v := Vector2.from_angle((i-1)*0.58)
				_outline(out,PackedVector2Array([v*(9+5*e),v*l]),ink,2)
			if mark=="gun": _ring(out,q,Vector2.ONE*(9+e*9),0.2,5.6,ink,2)
		"shaft","bolt","ray","tracer":
			var v := end.normalized()
			if v==Vector2.ZERO: v=Vector2.RIGHT
			var n := v.orthogonal()
			var head := end * p
			var tail := head - v * minf(end.length()*p,38 if mark=="shaft" else 58)
			_outline(out,PackedVector2Array([tail,head]),ink,2.8 if mark=="tracer" else 2.1)
			if mark=="shaft":
				_fill(out,PackedVector2Array([head+v*5,head-v*6+n*3,head-v*4,head-v*6-n*3]),PAPER)
				_outline(out,PackedVector2Array([tail-v*2+n*4,tail+v*6,tail-v*2-n*4]),ink,1.8)
			else: _star(out,head,7.0 if mark=="ray" else 4.0,PAPER)
		"turn":
			for i in 3:
				var l := 14.0-i*3.0
				_outline(out,PackedVector2Array([Vector2(-l,-7+i*7),Vector2(0,-13+i*7),Vector2(l,-7+i*7)]),ink if i else PAPER,2)
		_:
			var count := 3 if mark=="claw" else 1
			for i in count:
				var x := (i-(count-1)*0.5)*9.0
				var pts := PackedVector2Array([Vector2(x-28,-26),Vector2(x-9,-13),Vector2(x+18,12),Vector2(x+32,33),Vector2(x+8,13),Vector2(x-13,-8)])
				_fill(out,pts,ink if i!=1 else rim)
				_outline(out,PackedVector2Array([pts[0],pts[1],pts[2],pts[3]]),PAPER,1.25)
	if mark in ["slash","claw","crush","slam","gun","arrow","lightning","holy"] and not still:
		for i in (5 if bold else 3):
			var v:=Vector2.from_angle(0.56+float(i)*2.399)
			var distance:=17.0+26.0*e
			var span:=(8.0 if bold else 5.0)*(1.0-p*0.45)
			var head:=v*distance
			var tail:=head-v*span
			_fill(out,PackedVector2Array([head,tail+v.orthogonal()*1.8,tail-v.orthogonal()*1.8]),rim)
	if bold:
		var l := 29.0+12.0*e
		for i in 6:
			var v := Vector2.from_angle(TAU*i/6.0+0.22)
			_outline(out,PackedVector2Array([v*(l-7),v*(l+3)]),Color("f6d386"),2.5)
	return out

func _draw() -> void:
	draw_set_transform(Vector2.ZERO,0.0,Vector2(facing,1))
	for part in strokes(age/maxf(life,0.001)):
		if part[2] > 0.0:
			draw_polyline(part[0],part[1],part[2],true)
		else:
			draw_colored_polygon(part[0],part[1])
