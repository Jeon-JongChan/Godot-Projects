extends ColorRect
## Static tint still conveys low light and the boss phase; the shader masks even already-running flash tweens.
func _ready() -> void:
	add_to_group("eradel_motion_clients")
	_sync_motion_preference(UiKit.still_motion)

func _sync_motion_preference(still: bool) -> void:
	if material is ShaderMaterial:
		(material as ShaderMaterial).set_shader_parameter("still_motion", still)
