// DEAD CITY — see-through hole (canvas_item). Target: Compatibility renderer,
// entry-level GPUs; no texture reads beyond the sprite's own, no branches in
// the fragment. A tall prop, tree, roof, fence or outside wall that covers
// the player turns see-through only in a soft oval around the player, so the
// rest of it keeps its look (fading the whole sprite made furniture read as
// ghost panels). The oval is placed in canvas space, so it lines up across
// neighbouring sprites: one shared material serves them all. `sway` repeats
// the vegetation sway (canvas_env_sway.gdshader) so a tree keeps moving.
shader_type canvas_item;

group_uniforms hole;
/** Centre of the oval in canvas coordinates (the player's chest), set every frame. */
uniform vec2 hole_center = vec2(0.0);
/** Half width and half height of the clear oval, logical px. */
uniform vec2 hole_radius = vec2(32.0, 46.0);
/** Width of the soft rim outside the oval, as a fraction of its radius. */
uniform float softness : hint_range(0.01, 1.0) = 0.6;
/** Opacity left inside the oval. */
uniform float min_alpha : hint_range(0.0, 1.0) = 0.25;
group_uniforms;

group_uniforms wind_params;
/** Bend the sprite like canvas_env_sway.gdshader (trees). */
uniform bool sway = false;
uniform float wind : hint_range(0.0, 1.0) = 0.2;
uniform float sway_height_px = 96.0;
uniform float base_amplitude_px = 2.0;
group_uniforms;

varying vec2 canvas_pos;

void vertex() {
	if (sway) {
		float h = clamp(-VERTEX.y / sway_height_px, 0.0, 1.0);
		vec2 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xy;
		float phase = TIME * (1.1 + wind * 1.6) + wp.x * 0.031 + wp.y * 0.017;
		float s = sin(phase) * 0.6 + sin(phase * 2.3 + 1.7) * 0.25;
		VERTEX.x += s * (1.0 + wind * 4.0) * h * h * base_amplitude_px;
	}
	// MODEL_MATRIX takes the sprite's local vertex to canvas space, where the
	// player's position is known.
	canvas_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	// Distance from the centre in units of the oval's radius (1.0 on its edge).
	float d = length((canvas_pos - hole_center) / hole_radius);
	// 1 inside the oval, easing to 0 across the soft rim.
	float open = 1.0 - smoothstep(1.0, 1.0 + softness, d);
	COLOR.a *= mix(1.0, min_alpha, open);
}
