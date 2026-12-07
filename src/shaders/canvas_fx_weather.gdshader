// canvas_fx_weather.gdshader
// Purpose: screen-space weather for the isometric view: slanted rain
// streaks (several parallax layers, procedural, no textures), drifting fog
// banks and a lightning flash. Drawn on a full-screen ColorRect above the
// world. Author: DEAD CITY code team. Target: Compatibility renderer,
// entry-level GPUs; cost = RAIN_LAYERS hash evaluations + 2 noise octaves.
shader_type canvas_item;

const int RAIN_LAYERS = 3;
// Streak cell size in pixels (x = spacing, y = length).
const vec2 CELL = vec2(14.0, 46.0);

group_uniforms rain;
uniform vec2 viewport_size = vec2(1280.0, 720.0);
uniform float rain : hint_range(0.0, 1.0) = 0.0;
// Horizontal drift of the drops (wind), pixels per pixel fallen.
uniform float slant = 0.25;
uniform float time_s = 0.0;
uniform vec2 camera_offset = vec2(0.0);
uniform vec4 rain_color : source_color = vec4(0.7, 0.75, 0.85, 0.35);

group_uniforms fog;
uniform float fog : hint_range(0.0, 1.0) = 0.0;
uniform vec4 fog_color : source_color = vec4(0.62, 0.64, 0.66, 1.0);

group_uniforms flash;
uniform float lightning : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 px = UV * viewport_size;
	vec4 col = vec4(0.0);

	// Rain: each layer is a grid of cells; one thin streak per active cell.
	float streaks = 0.0;
	for (int i = 0; i < RAIN_LAYERS; i++) {
		float layer = float(i);
		float speed = 900.0 + layer * 380.0;
		vec2 p = px + camera_offset * (0.4 + layer * 0.3);
		p.x -= p.y * slant;
		p.y -= time_s * speed;
		vec2 cell = floor(p / (CELL * (1.0 + layer * 0.35)));
		vec2 local = fract(p / (CELL * (1.0 + layer * 0.35)));
		float on = step(1.0 - rain * 0.55, hash(cell + layer * 17.0));
		float x_off = hash(cell * 1.7 + 3.0);
		float line = (1.0 - smoothstep(0.0, 0.08, abs(local.x - x_off))) * smoothstep(0.0, 0.5, local.y) * (1.0 - smoothstep(0.7, 1.0, local.y));
		streaks += on * line * (0.55 + 0.25 * layer);
	}
	col = mix(col, rain_color, clamp(streaks, 0.0, 1.0) * rain_color.a * step(0.01, rain));
	// Overall wet darkening.
	col.a = max(col.a, rain * 0.10);

	// Fog: two octaves of drifting value noise.
	vec2 fp = (px + camera_offset) * 0.004 + vec2(time_s * 0.02, time_s * 0.006);
	float n = vnoise(fp) * 0.65 + vnoise(fp * 2.3 + 5.0) * 0.35;
	float fog_a = fog * (0.35 + 0.5 * n);
	col = vec4(mix(col.rgb, fog_color.rgb, fog_a / max(col.a + fog_a, 0.001)), clamp(col.a + fog_a, 0.0, 0.9));

	// Lightning flash.
	col = mix(col, vec4(0.92, 0.94, 1.0, 0.75), lightning);
	COLOR = col;
}
