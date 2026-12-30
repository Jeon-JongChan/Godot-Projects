shader_type canvas_item;
render_mode unshaded;

// At street level, masonry stays registered with streets and interactive blocks.
// The sky shifts more slowly than the foreground. A mirrored fold, not a clamp,
// supplies pixels at BOTH ends of the 2,500px panorama when the camera reverses.
uniform float camera_x = 0.0;
uniform float plane_lag : hint_range(0.0,0.5) = 0.34;
void fragment() {
	float depth = 1.0 - smoothstep(.13, .54, UV.y);
	float world_u = UV.x * 2.0 - camera_x / 1250.0 * plane_lag * depth;
	float tile_u = 1.0 - abs(mod(world_u, 2.0) - 1.0);
	COLOR = texture(TEXTURE, vec2(tile_u,UV.y));
}

