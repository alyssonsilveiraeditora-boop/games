// DEAD CITY — the interact key's target (canvas_item). Target: Compatibility
// renderer, entry-level GPUs; no texture reads beyond the sprite's own. A
// modulate above 1.0 does not brighten a sprite there, so the lit target gets
// a warm light added here instead (adding keeps the art's contrast; mixing
// toward white made it look faded), with a slow pulse that draws the eye. `sway` repeats the vegetation sway
// (canvas_env_sway.gdshader) so a lit bush keeps moving with the wind.
shader_type canvas_item;

group_uniforms highlight;
/** Light added to every colour channel, times the tint. */
uniform float amount : hint_range(0.0, 1.0) = 0.16;
/** Extra light added and taken away by the pulse. */
uniform float pulse : hint_range(0.0, 0.5) = 0.05;
/** Pulses per second. */
uniform float pulse_hz : hint_range(0.0, 4.0) = 0.7;
uniform vec4 tint : source_color = vec4(1.0, 0.86, 0.6, 1.0);
group_uniforms;

group_uniforms wind_params;
/** Bend the sprite like canvas_env_sway.gdshader (lit plants). */
uniform bool sway = false;
uniform float wind : hint_range(0.0, 1.0) = 0.2;
uniform float sway_height_px = 96.0;
uniform float base_amplitude_px = 2.0;
group_uniforms;

void vertex() {
	if (sway) {
		float h = clamp(-VERTEX.y / sway_height_px, 0.0, 1.0);
		vec2 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xy;
		float phase = TIME * (1.1 + wind * 1.6) + wp.x * 0.031 + wp.y * 0.017;
		float s = sin(phase) * 0.6 + sin(phase * 2.3 + 1.7) * 0.25;
		VERTEX.x += s * (1.0 + wind * 4.0) * h * h * base_amplitude_px;
	}
}

void fragment() {
	float a = clamp(amount + pulse * sin(TIME * pulse_hz * TAU), 0.0, 1.0);
	COLOR.rgb = min(COLOR.rgb + tint.rgb * a, vec3(1.0));
}
