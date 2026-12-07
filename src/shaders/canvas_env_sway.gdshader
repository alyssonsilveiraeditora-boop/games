// DEAD CITY — vegetation sway (canvas_item). Target: Compatibility renderer,
// entry-level GPUs; vertex-only, no texture reads. Shears the upper part of a
// sprite with the wind. Sprite-local y = 0 is near the plant base
// (see WorldRenderer._sprite), so height above the base drives the sway weight.
shader_type canvas_item;

group_uniforms wind_params;
/** Wind strength 0..1, set every frame from the weather system. */
uniform float wind : hint_range(0.0, 1.0) = 0.2;
/** Height in pixels at which the sway reaches full weight. */
uniform float sway_height_px = 96.0;
/** Base sway amplitude in pixels at full weight and no wind. */
uniform float base_amplitude_px = 2.0;
group_uniforms;

void vertex() {
	float h = clamp(-VERTEX.y / sway_height_px, 0.0, 1.0);
	// Per-plant phase from its canvas position so neighbours do not sway in sync.
	vec2 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xy;
	float phase = TIME * (1.1 + wind * 1.6) + wp.x * 0.031 + wp.y * 0.017;
	float sway = sin(phase) * 0.6 + sin(phase * 2.3 + 1.7) * 0.25;
	VERTEX.x += sway * (1.0 + wind * 4.0) * h * h * base_amplitude_px;
}
