extends Control
## Original die-cut glyphs; at most one short, local engraving reveal. No looping idle, particles, overlay or input.
const SHEET: Texture2D = preload("res://assets/sprites/ui/field_signets.svg")
const KEYS := ["map", "walk", "battle", "target", "guard", "focus", "treasure", "event", "shop", "boss", "quiet", "record"]
const METAL := Color("#b99c71")
const DURATION := 0.46
const STEP := 1.0 / 12.0
var kind := "map"
var age := DURATION
var _age_at_draw := DURATION

func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	focus_mode = FOCUS_NONE
	custom_minimum_size = Vector2(40, 40)
	texture_filter = TEXTURE_FILTER_LINEAR
	set_process(false)

func _ready() -> void:
	add_to_group("eradel_motion_clients")
	if UiKit.still_motion:
		_sync_motion_preference(true)
	elif age < DURATION:
		set_process(is_visible_in_tree())

func show_mark(next: String, animate: bool = true) -> void:
	if not KEYS.has(next):
		next = "record"
	if next == kind:
		return
	kind = next
	age = 0.0 if animate and not UiKit.still_motion else DURATION
	_age_at_draw = age
	set_process(age < DURATION and is_visible_in_tree())
	queue_redraw()

func _sync_motion_preference(still: bool) -> void:
	if still:
		age = DURATION
		_age_at_draw = age
		set_process(false)
		queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree() and not is_visible_in_tree():
		_sync_motion_preference(true)

func _process(delta: float) -> void:
	age = minf(age + delta, DURATION)
	if age - _age_at_draw >= STEP or age >= DURATION:
		_age_at_draw = age
		queue_redraw()
	if age >= DURATION:
		set_process(false)

func _draw() -> void:
	var c := (size * 0.5).floor()
	draw_circle(c, 19.0, Color("#242024"))
	draw_arc(c, 18.0, 0.0, TAU, 48, Color("#79654d"), 1.0, true)
	draw_arc(c, 15.5, -2.72, -1.64, 12, Color("#514238"), 1.0, true)
	draw_arc(c, 15.5, 0.41, 1.5, 12, Color("#514238"), 1.0, true)
	var u := smoothstep(0.0, 1.0, _age_at_draw / DURATION)
	draw_arc(c, 18.0, -PI * 0.68, -PI * 0.68 + lerpf(0.12, 1.25, u), 14, METAL, 1.5, true)
	draw_arc(c, 18.0, PI * 0.32, PI * 0.32 + lerpf(0.12, 1.25, u), 14, METAL, 1.5, true)
	var side := 27.0
	draw_texture_rect_region(SHEET, Rect2(c - Vector2.ONE * side * 0.5, Vector2.ONE * side), Rect2(32.0 * KEYS.find(kind), 0, 32, 32))
