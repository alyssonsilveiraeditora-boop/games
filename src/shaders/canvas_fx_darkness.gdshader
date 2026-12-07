// canvas_fx_darkness.gdshader
// Purpose: full-screen night/darkness and vision overlay for the isometric
// world. Darkens the screen by the ambient darkness, carves out light pools
// (street lamps, fires, muzzle flashes) and the flashlight cone, and dims
// what lies behind the survivor (vision cone). Drawn on a ColorRect in a
// CanvasLayer above the world and below the HUD.
// Author: DEAD CITY code team. Target: Compatibility renderer (GLES3),
// entry-level PCs. Cost: one pass, MAX_LIGHTS iterations, no texture reads.
shader_type canvas_item;

// Must match LightingOverlay.MAX_LIGHTS.
const int MAX_LIGHTS = 24;
// Ground ellipses in this isometric projection are twice as wide as tall.
const vec2 ISO_CORRECT = vec2(1.0, 2.0);

group_uniforms ambient;
uniform vec2 viewport_size = vec2(1280.0, 720.0);
// 0 = full daylight, 1 = pitch black.
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform vec3 night_tint : source_color = vec3(0.02, 0.03, 0.06);

group_uniforms vision;
uniform vec2 player_px = vec2(640.0, 360.0);
// Facing direction in iso-corrected screen space (normalised).
uniform vec2 facing = vec2(0.0, 1.0);
// Cosine of half the vision cone angle.
uniform float cone_cos = -0.2;
// Extra darkness applied outside the vision cone.
uniform float cone_dark : hint_range(0.0, 1.0) = 0.0;
// Radius (px, iso-corrected) around the player that is never cone-darkened.
uniform float near_radius = 90.0;

group_uniforms flashlight;
uniform float flash_on : hint_range(0.0, 1.0) = 0.0;
uniform float flash_range = 420.0;
uniform float flash_cos = 0.82;

group_uniforms lights;
// xy = screen px, z = radius px (iso-corrected), w = intensity 0-1.
uniform vec4 lights[24];
uniform int light_count = 0;

void fragment() {
	vec2 px = UV * viewport_size;
	vec2 rel = (px - player_px) * ISO_CORRECT;
	float dist = length(rel);
	vec2 dir = rel / max(dist, 0.001);

	// Accumulated light 0..1 from point lights.
	float light = 0.0;
	for (int i = 0; i < MAX_LIGHTS; i++) {
		float active = step(float(i) + 0.5, float(light_count));
		vec4 l = lights[i];
		float d = length((px - l.xy) * ISO_CORRECT);
		light += active * l.w * (1.0 - smoothstep(l.z * 0.25, l.z, d));
	}

	// Flashlight cone from the player.
	float in_cone = smoothstep(flash_cos - 0.06, flash_cos + 0.02, dot(dir, facing));
	float in_range = 1.0 - smoothstep(flash_range * 0.55, flash_range, dist);
	light += flash_on * in_cone * in_range;
	// A faint personal light so the player never stands in total black.
	light += 0.35 * (1.0 - smoothstep(20.0, near_radius * 1.4, dist));
	light = clamp(light, 0.0, 1.0);

	float dark = darkness * (1.0 - light);

	// Vision cone: what is behind the survivor is harder to see.
	float facing_term = smoothstep(cone_cos - 0.15, cone_cos + 0.1, dot(dir, facing));
	float outside = (1.0 - facing_term) * smoothstep(near_radius * 0.8, near_radius * 1.6, dist);
	dark = clamp(dark + cone_dark * outside * (1.0 - dark), 0.0, 0.97);

	COLOR = vec4(night_tint, dark);
}
