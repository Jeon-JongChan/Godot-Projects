class_name FloatingText
extends Control
## Pool-aware, frame-capped value. No timer/closure references an attacking unit.
## Lifetime is unchanged by the visual accessibility switch.
const Ink := preload("res://scenes/expedition/entities/combat_ink.gd")
var on_finished: Callable=Callable()
var _label:Label
var _tween:Tween
var _start:=Vector2.ZERO
var _age:=0.0
var _height:=18.0
var _quiet:=false
var _pending:=false
func _init()->void:
	mouse_filter=MOUSE_FILTER_IGNORE
	z_index=60
	_label=Label.new();_label.mouse_filter=MOUSE_FILTER_IGNORE
	_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_outline_color",Color("151219"))
	_label.add_theme_constant_override("outline_size",5)
	add_child(_label)
func _ready()->void:
	add_to_group("eradel_motion_clients")
	set_process(_pending)
func _sync_motion_preference(still:bool)->void:
	if not still or not _pending:return
	_quiet=true;position=_start;scale=Vector2.ONE
func _finish()->void:
	if not _pending:return
	_pending=false;set_process(false)
	var cb:=on_finished
	on_finished=Callable()
	if cb.is_valid():cb.call(self)
	else:queue_free()
func _process(dt:float)->void:
	if not _pending:return
	_age+=dt
	if not _quiet and Ink.reduced(self):_sync_motion_preference(true)
	if not _quiet:
		position=_start-Vector2(0,_height*(1-pow(1-clampf(_age/.39,0,1),3.0)))
	modulate.a=1.0-smoothstep(0.51,0.76,_age)
	if _age>=0.76:_finish()
func popup(text:String,color:Color,start_pos:Vector2,is_crit:bool=false)->void:
	modulate=Color.WHITE;global_position=start_pos;scale=Vector2.ONE
	_start=position;_age=0.0;_height=27.0 if is_crit else 18.0;_quiet=Ink.reduced(self)
	_label.text="치명타  "+text if is_crit else text
	_label.add_theme_font_size_override("font_size",24 if is_crit else 18)
	_label.add_theme_color_override("font_color",Color("ffdc91") if is_crit else color)
	_label.reset_size();_label.position=-_label.size*0.5
	_pending=true;set_process(true)
