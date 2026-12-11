// DEAD CITY — garment print (canvas_item). Target: Compatibility renderer,
// entry-level GPUs; four texel fetches and four print samples, no loops, no
// branches. Draws a print image (a logo, a
// skull, lettering: assets/sprites/prints/) on a garment, following the
// garment's shell as it turns and moves.
//
// Print-map sheets (tools/asset-pipeline/gen_characters.py print_coords)
// store, per texel of a clothing shell where a print may go:
//   R, G = x, y in the print image (0..1), B = the shell's shade, A = 0/255.
// Torso maps cover the front of the torso; leg maps the front of both
// thighs (wearer's right thigh in the left half of the image).
//
// The sheets are HD and shown smoothly: the shader decodes the four nearest
// texels itself and blends the results (a filter on coordinates would mix
// texels that are far apart in the print).
shader_type canvas_item;

/** The print image (RGBA; transparent where the garment shows through). */
uniform sampler2D print_tex : source_color, filter_linear, repeat_disable;
/** Same as the palette shader's, so the print is lit like the cloth. */
uniform float shade_gain = 1.3;
/** Shade at which the print shows its own colours unchanged. */
uniform float neutral_shade = 0.95;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

vec4 decode(vec4 t) {
	vec4 p = texture(print_tex, t.rg);
	float shade = t.b * shade_gain / neutral_shade;
	float a = p.a * t.a;
	return vec4(p.rgb * shade * a, a);
}

void fragment() {
	ivec2 size = textureSize(TEXTURE, 0);
	vec2 q = UV * vec2(size) - 0.5;
	vec2 f = fract(q);
	ivec2 i0 = ivec2(floor(q));
	ivec2 hi = size - ivec2(1);
	vec4 a = decode(texelFetch(TEXTURE, clamp(i0, ivec2(0), hi), 0));
	vec4 b = decode(texelFetch(TEXTURE, clamp(i0 + ivec2(1, 0), ivec2(0), hi), 0));
	vec4 c = decode(texelFetch(TEXTURE, clamp(i0 + ivec2(0, 1), ivec2(0), hi), 0));
	vec4 d = decode(texelFetch(TEXTURE, clamp(i0 + ivec2(1, 1), ivec2(0), hi), 0));
	vec4 m = mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
	vec3 col = m.rgb / max(m.a, 1e-4);
	col = mix(col, flash_color.rgb, flash_amount);
	COLOR = vec4(col, m.a) * v_modulate;
}
