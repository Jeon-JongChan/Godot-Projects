extends Control
## Thin 2-D puppet over existing room artwork. Feet stay planted; hand, upper body and
## prop have different influence fields. No Node creation per frame or gameplay RNG.
const Company := preload("res://scripts/presentation/facility_company.gd")
const COLS := 7
const ROWS := 9
const SPAN := 1.18
const TICK := 1.0/20.0
var role_id := "guild"
var compact_strip := false
var cue: Dictionary = {}
var puppet := Polygon2D.new()
var caption := Panel.new()
var speaker: Label
var words: Label
var rig_uv := PackedVector2Array()
var weights := PackedVector3Array()
var tint := Color.WHITE
var timeline := 0.0
var age := 10.0
var _pending := 0.0
var _still := false
var _portrait_rect := Rect2()
var _caption_height_estimate := 0.0
var _caption_fit_queued := false
var _role: Array
var _ink := Color("d6d6cb")
var marker: Control

func _ready() -> void:
	name = "FacilityActor"
	process_mode=Node.PROCESS_MODE_PAUSABLE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_role = Company.ROLES[role_id]
	tint = Color(str(_role[2])).lerp(Color("a3a9a9"),.48)
	puppet.name = "ArticulatedPortrait"
	puppet.texture = load("res://assets/sprites/npc/npc_%s.png" % role_id)
	add_child(puppet)
	_rig()
	marker = Control.new()
	marker.name = "WorkMark"
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marker.draw.connect(_draw_mark)
	add_child(marker)
	caption.name = "RoleCaption"
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_stylebox_override("panel",UiKit.style(Color("16191bef"),Color("64655d"),2,1,8,3))
	add_child(caption)
	speaker = UiKit.label("",11,tint.lightened(.25))
	speaker.name = "Speaker"
	words = UiKit.label("",13,Color("e2e2d8"))
	words.name = "Dialogue"
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_theme_constant_override("line_spacing",0)
	speaker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_child(speaker)
	caption.add_child(words)
	words.minimum_size_changed.connect(_queue_caption_fit)
	words.resized.connect(_queue_caption_fit)
	speaker.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	if cue.is_empty(): cue = Company.cue(role_id)
	present(cue)
	timeline = float(Company.ROLES.keys().find(role_id)) * .31
	_still = Company.reduced()
	_layout()
	resized.connect(_layout)
	SettingsManager.settings_changed.connect(_on_settings)
	set_process(not _still)

func _on_settings(category:String) -> void:
	if category=="audio":
		words.visible=bool(SettingsManager.audio.get("subtitles",true))
		_layout()
		return
	if category != "gameplay":return
	_still = Company.reduced()
	if _still: age = SPAN
	set_process(not _still)
	_pose()
	marker.queue_redraw()

func present(data: Dictionary) -> void:
	cue = data.duplicate()
	if not is_instance_valid(words) or not words.is_inside_tree():return
	age = maxf(0.0,float(Time.get_ticks_msec()-int(cue.stamp))/1000.0)
	if Company.reduced(): age = SPAN
	speaker.text = "%s · %s" % [cue.speaker,Company.STATUS[cue.mode]]
	words.text = str(cue.line)
	words.visible=bool(SettingsManager.audio.get("subtitles",true))
	speaker.accessibility_name=speaker.text
	if words.visible:words.accessibility_name=words.text
	else:words.accessibility_name=""
	speaker.add_theme_color_override("font_color",Color("dac2b9") if cue.mode in ["risk","blocked"] else tint.lightened(.22))
	_layout()
	if is_instance_valid(marker): marker.queue_redraw()

func _rig() -> void:
	var pixels := PackedVector2Array()
	var polys: Array[PackedInt32Array] = []
	var hand: Vector2 = _role[3]
	var radius: Vector2 = _role[4]
	for y in range(ROWS+1):
		for x in range(COLS+1):
			var uv:=Vector2(float(x)/COLS,float(y)/ROWS)
			rig_uv.append(uv)
			pixels.append(uv*puppet.texture.get_size())
			var hw:float = exp(-1.7*((uv-hand)/radius).length_squared())
			var chest:float = exp(-2.5*((uv-Vector2(.53,.39))/Vector2(.45,.46)).length_squared()) * (1.0-hw*.55)
			var head:float = exp(-2.3*((uv-Vector2(.53,.16))/Vector2(.22,.23)).length_squared())
			var foot_lock:float=1.0 if uv.y<.82 or uv.x<.26 or uv.x>.76 else 1.0-smoothstep(.82,.95,uv.y)
			weights.append(Vector3(hw,chest,head)*foot_lock)
			if y<ROWS and x<COLS:
				var i:=y*(COLS+1)+x
				var j:=i+COLS+1
				polys.append(PackedInt32Array([i,i+1,j+1]))
				polys.append(PackedInt32Array([i,j+1,j]))
	puppet.uv=pixels
	puppet.polygon=rig_uv
	puppet.polygons=polys

func _layout() -> void:
	if not is_instance_valid(puppet.texture):return
	var h:=minf(size.y*.89,size.x*(.49 if not compact_strip else .27)*puppet.texture.get_height()/float(puppet.texture.get_width()))
	var w:=h*puppet.texture.get_width()/float(puppet.texture.get_height())
	var xf:=size.x*(.72 if compact_strip else (.75 if role_id=="blacksmith" else .706))
	if compact_strip: xf=size.x-9.0-w*.5
	_portrait_rect=Rect2(xf-w*.5,maxf(0.0,size.y-h-3.0),w,h)
	puppet.position=_portrait_rect.position
	var cw:=minf(size.x-16.0, maxf(90.0,size.x*(.69 if compact_strip else .45)))
	if role_id=="blacksmith" and not compact_strip: cw=clampf(size.x*.37,103.0,215.0)
	cw=minf(cw,260.0 if not compact_strip else maxf(260.0,size.x*.69))
	cw=minf(size.x-8.0,maxf(134.0,cw))
	var text_w:=maxf(4.0,cw-16.0)
	var font:=words.get_theme_font("font")
	var word_px:=words.get_theme_font_size("font_size")
	var sh:=ceilf(speaker.get_theme_font("font").get_height(speaker.get_theme_font_size("font_size")))
	var wh:=ceilf(font.get_multiline_string_size(words.text,HORIZONTAL_ALIGNMENT_LEFT,text_w,word_px).y)+3.0 if words.visible else 0.0
	# Shape at intended width, then measure the engine's wrapped Label minimum after deferred update.
	_caption_height_estimate=wh
	speaker.position=Vector2(8,3)
	speaker.size=Vector2(text_w,sh)
	words.position=Vector2(8,3+sh)
	words.size=Vector2(text_w,wh)
	_place_caption(cw,sh+wh+9.0)
	_queue_caption_fit()
	_pose()
	if is_instance_valid(marker):marker.queue_redraw()

func _queue_caption_fit() -> void:
	if _caption_fit_queued or not is_inside_tree():return
	_caption_fit_queued=true
	_fit_caption.call_deferred()

func _place_caption(cw:float,ch:float) -> void:
	if compact_strip and get_parent() is Control:
		get_parent().custom_minimum_size.y=maxf(74.0,ch+9.0)
	caption.size=Vector2(cw,ch)
	var bottom_gap:=49.0 if role_id=="blacksmith" and size.x<480 and not compact_strip else 7.0
	caption.position=Vector2(8,maxf(2.0,size.y-ch-bottom_gap))

func _fit_caption() -> void:
	_caption_fit_queued=false
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(words):return
	# The actual combined minimum includes wrapping, alignment and theme metrics.
	var sh:=maxf(speaker.size.y,speaker.get_combined_minimum_size().y)
	var wh:=0.0
	if words.visible:
		wh=maxf(_caption_height_estimate,words.get_combined_minimum_size().y)
		words.position.y=3.0+sh
		if not is_equal_approx(words.size.y,wh):words.size.y=wh
		wh=maxf(wh,words.size.y)
	_place_caption(caption.size.x,sh+wh+9.0)


func _process(dt: float) -> void:
	_pending+=dt
	if _pending<TICK:return
	timeline+=_pending
	age+=_pending
	_pending=0.0
	_pose()
	if age<SPAN+TICK*2:marker.queue_redraw()

func _gesture(t:float) -> Vector3:
	if _still:return Vector3.ZERO
	var phase:=fposmod(t/float(_role[6]),1.0)
	var stroke:=sin(TAU*phase)
	match role_id:
		"blacksmith","manor","warehouse": stroke=pow(sin(phase*PI),3.0)-.32
		"training","guild": stroke=sin(TAU*phase)*.60+sin(TAU*phase*2.0)*.18
		"lodge","treatment": stroke=(1.0-cos(TAU*phase))*.61-.24
		"memorial","dungeon","store": stroke=sin(TAU*phase-.73)*.94
	var body:=sin(TAU*phase-.58)
	var nod:=sin(TAU*phase-1.01)
	if age<SPAN and cue.mode!="idle":
		var p:=clampf(age/SPAN,0,1)
		var drive:=sin(PI*clampf(p/.62,0,1))
		var settle:=sin(PI*clampf((p-.52)/.48,0,1))
		# Different rhythms: ink stamps, gentle offerings, a quick strike or a deferred shake.
		match str(cue.shape):
			"contract","brick","rivet": drive=pow(drive,2.4);settle*=.62
			"petals","drop","cross","candle": drive=sin(PI*p)*.68;settle*=.55
			"spark","slash": drive=pow(drive,3.0)*1.14;settle*=1.28
			"unstable": drive=sin(p*PI*3.0)*(1.0-p)
			"crack","thorn": drive=pow(drive,.75);settle*=-.55
		match str(cue.mode):
			"inspect": stroke+=.78*drive;nod+=.66*drive
			"blocked": nod-=1.15*drive;body-=.25*drive
			"risk": stroke-=1.0*drive;body-=.71*drive;nod+=.8*settle
			"done": stroke+=1.55*drive-.44*settle;nod+=.7*drive;body+=.50*drive
	return Vector3(stroke,body,nod)

func _pose() -> void:
	if weights.is_empty():return
	var g:=_gesture(timeline)
	var dir:Vector2=_role[5]
	var verts:=PackedVector2Array()
	verts.resize(rig_uv.size())
	for i in rig_uv.size():
		var v:=rig_uv[i]
		var w:=weights[i]
		var shift:=dir*w.x*g.x+Vector2(.004*g.y,-.008*g.y)*w.y+Vector2(-.009*g.z,.007*g.z)*w.z
		verts[i]=(v+shift)*_portrait_rect.size
	puppet.polygon=verts

## Single bounded 1.18s hand-local printer's mark, no particles, page flash, timers or save state.
func _draw_mark() -> void:
	if cue.is_empty() or cue.mode=="idle" or compact_strip and size.y<55:return
	var stable:bool=_still or age>=SPAN
	if not _still and stable:return
	var p:=.54 if _still else clampf(age/SPAN,0.0,1.0)
	var vis:=.78 if _still else sin(PI*p)*.94
	if vis<=.005:return
	var hand:Vector2=_role[3]
	var work:=_portrait_rect.position+_portrait_rect.size*hand
	var side:=1.0 if hand.x>.55 else -1.0
	var radius:=clampf(minf(size.x,size.y)*.075,6.0,24.0)
	var loc:=(work + Vector2(side*radius*.91,-radius*.30)).clamp(Vector2.ONE*(radius+3),size-Vector2.ONE*(radius+3))
	var col:=Color("ccafa6") if cue.mode in ["risk","blocked"] else tint.lightened(.21)
	col.a=vis
	var shape:=str(cue.shape)
	marker.draw_set_transform(loc,0.0,Vector2.ONE*radius)
	# Inspect is a preparatory bracket, never a success symbol.
	if cue.mode=="inspect":
		_path([-1.0,-.3,-1.0,-.82,-.5,-.82],col)
		_path([.5,.82,1.0,.82,1.0,.3],col)
	else:
		for path in _glyph(shape):_path(path,col)
		if cue.mode=="done" and not stable:
			for k in 3:
				var v:=Vector2.from_angle(-2.35+float(k)*.83)
				marker.draw_line(v*(.98+.2*p),v*(1.17+.44*p),Color(col,col.a*.65),.07,true)
	marker.draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

func _path(numbers:Array, col:Color) -> void:
	var pts:=PackedVector2Array()
	for i in range(0,numbers.size()-1,2):pts.append(Vector2(numbers[i],numbers[i+1]))
	if pts.size()>=2:
		marker.draw_polyline(pts,Color(.07,.08,.09,col.a*.98),.22,true)
		marker.draw_polyline(pts,col,.105,true)

static func _glyph(id:String) -> Array:
	match id:
		"stop":return [[-.75,-.72,.75,-.72,.75,.72,-.75,.72,-.75,-.72],[-.53,0,.53,0]]
		"contract","chronicle","chart":return [[-.63,-.8,.33,-.8,.62,-.51,.62,.8,-.63,.8,-.63,-.8],[-.36,-.22,.31,-.22],[-.36,.12,.25,.12],[-.31,.44,.04,.44]]
		"banner","ribbon","road":return [[-.69,.76,-.69,-.77,.68,-.58,.20,-.17,.64,.1,-.69,-.02]]
		"bunk":return [[-.89,.5,-.89,-.30],[-.89,.21,.82,.21,.82,.55],[-.71,-.25,-.22,-.25,-.22,.21]]
		"coins":return [[-.77,-.03,-.49,-.4,.04,-.43,.25,-.06,-.01,.31,-.51,.31,-.77,-.03],[.16,-.49,.52,-.59,.83,-.28,.67,.17,.36,.28],[-.58,.49,-.11,.56,.12,.43]]
		"brick","rivet":return [[-.86,.56,.87,.56,.87,-.1,-.86,-.1,-.86,.56],[-.55,-.14,-.55,-.70,.45,-.70,.45,-.14],[.06,-.07,.06,.52]]
		"halo","ward","lantern":return [[0,-.84,.67,-.43,.67,.43,0,.84,-.67,.43,-.67,-.43,0,-.84],[0,-.42,.32,0,0,.42,-.32,0,0,-.42]]
		"shield":return [[-.7,-.62,0,-.76,.7,-.62,.54,.25,0,.83,-.54,.25,-.7,-.62]]
		"gem","shard","thorn":return [[0,-.9,.59,-.22,.35,.56,0,.86,-.55,.24,-.51,-.34,0,-.9],[.02,-.85,-.18,-.15,.03,.81],[-.48,-.2,-.15,-.14,.57,-.22]]
		"petals","grain":return [[-.54,.78,-.16,.04,-.08,-.61],[0,-.17,.38,-.65,.48,-.22,.16,.12],[-.16,.12,-.61,-.35,-.64,.06,-.32,.38],[.09,-.68,.02,-.90,-.22,-.69]]
		"cross":return [[-.24,-.76,.24,-.76,.24,-.24,.78,-.24,.78,.24,.24,.24,.24,.76,-.24,.76,-.24,.24,-.78,.24,-.78,-.24,-.24,-.24,-.24,-.76]]
		"drop","candle":return [[0,-.92,.34,-.28,.55,.13,.39,.56,.03,.73,-.34,.58,-.54,.22,-.35,-.32,0,-.92]]
		"smoke","steam":return [[-.57,.59,-.73,.14,-.43,-.24,-.51,-.66],[0,.82,-.18,.28,.13,-.17,-.02,-.81],[.48,.56,.34,.2,.62,-.20,.49,-.51]]
		"rising":return [[-.64,.64,.62,-.62],[-.07,-.57,.62,-.62,.57,.05]]
		"falling":return [[-.68,-.63,.61,.60],[-.04,.59,.61,.60,.63,-.06]]
		"slash","spark","tool":return [[-.78,.55,-.29,.12,.43,-.87,.52,-.38,-.06,.23,-.78,.55],[.23,.45,.68,.20],[-.74,-.29,-.49,-.49]]
		"unstable":return [[-.82,-.22,-.49,-.42,-.16,-.12,.18,-.39,.56,-.12,.85,-.30],[-.8,.25,-.42,.06,-.10,.34,.26,.13,.58,.38,.83,.25]]
		"untie":return [[-.79,.38,-.52,-.18,-.18,-.30,-.09,.02,-.48,.32], [.20,-.27,.62,-.42,.82,-.05,.53,.22,.30,.06]]
		"crack":return [[-.71,-.56,-.33,-.7,-.08,-.15,-.41,.08,-.09,.66],[.14,-.70,.42,-.19,.05,.11,.37,.48,.76,.36]]
		_:return [[0,-.77,.72,0,0,.77,-.72,0,0,-.77]]
