// DEAD CITY — character overlay colouring (canvas_item): hair, beards, hats,
// glasses, masks, scarves, vests, belts, jewellery and backpacks. Target:
// Compatibility renderer, entry-level GPUs; four texel fetches, no loops.
//
// Overlay sheets encode (tools/asset-pipeline/char_overlays.py):
//   R = grey shade, G = sub-part * 32 + 16, B = head-local height code, A
// Sub-parts 0..6 take their colour from sub_colors (alpha < 1 for clear
// lenses and visors); 7 is the outline. Texels higher than clip_height
// (same code as B) are hidden: hair under a hat's band.
//
// Like the body shader, the four nearest texels are decoded and the decoded
// colours blended (sub-part ids cannot be filtered).
shader_type canvas_item;

group_uniforms colours;
/** Colour per sub-part (index 7 = outline). */
uniform vec4 sub_colors[8];
/** Brightness gain applied to the encoded shade. */
uniform float shade_gain = 1.3;
/** Height code (0-1) above which texels are hidden; > 1 hides nothing. */
uniform float clip_height = 2.0;
group_uniforms;

varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

vec4 decode(vec4 t) {
	int sub = clamp(int(floor(t.g * 255.0 / 32.0)), 0, 7);
	vec4 sc = sub_colors[sub];
	float is_outline = step(6.5, float(sub));
	vec3 col = mix(sc.rgb * t.r * shade_gain, sc.rgb, is_outline);
	float a = t.a * sc.a * step(t.b, clip_height);
	return vec4(col * a, a);
}

void fragment() {
	ivec2 size = textureSize(TEXTURE, 0);
	vec2 p = UV * vec2(size) - 0.5;
	vec2 f = fract(p);
	ivec2 i0 = ivec2(floor(p));
	ivec2 hi = size - ivec2(1);
	vec4 a = decode(texelFetch(TEXTURE, clamp(i0, ivec2(0), hi), 0));
	vec4 b = decode(texelFetch(TEXTURE, clamp(i0 + ivec2(1, 0), ivec2(0), hi), 0));
	vec4 c = decode(texelFetch(TEXTURE, clamp(i0 + ivec2(0, 1), ivec2(0), hi), 0));
	vec4 d = decode(texelFetch(TEXTURE, clamp(i0 + ivec2(1, 1), ivec2(0), hi), 0));
	vec4 m = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
	COLOR = vec4(m.rgb / max(m.a, 1e-4), m.a) * v_modulate;
}
