// DEAD CITY — character palette swap (canvas_item). Target: Compatibility
// renderer, entry-level GPUs; one texture sample, no branches/loops.
// Body sheets encode R = shade, G = part_id * 16 + 8, B = gore noise
// (docs/game/asset-contract.md §3.2). Each part id maps to a slot colour,
// so one sheet serves every survivor and zombie appearance.
shader_type canvas_item;

group_uniforms palette;
/** Colour per part id (0 unused, 1 skin ... 10 feet, 11 outline). */
uniform vec4 part_colors[12];
/** Brightness gain applied to the encoded shade so mid-tones read well. */
uniform float shade_gain = 1.3;
group_uniforms;

group_uniforms gore;
/** 0 = clean, 1 = soaked. Pixels whose noise (B) is below this get blood. */
uniform float gore_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 blood_color : source_color = vec4(0.32, 0.03, 0.03, 1.0);
/** Extra flat tint (hit flash, frost...) mixed by tint_amount. */
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
group_uniforms;

// Vertex colour (modulate) captured before the texture is multiplied in.
varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

void fragment() {
	vec4 t = texture(TEXTURE, UV);
	// Part id from the G channel: (id * 16 + 8) / 255.
	int part = clamp(int(floor(t.g * 255.0 / 16.0)), 0, 11);
	float shade = t.r * shade_gain;
	vec3 col = part_colors[part].rgb * shade;
	// Outline (part 11) never receives blood.
	float not_outline = 1.0 - step(10.5, float(part));
	float blood = step(t.b, gore_amount) * not_outline;
	col = mix(col, blood_color.rgb * (0.55 + 0.5 * shade), blood);
	col = mix(col, flash_color.rgb, flash_amount);
	COLOR = vec4(col, t.a) * v_modulate;
}
