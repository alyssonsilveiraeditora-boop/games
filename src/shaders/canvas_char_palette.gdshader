// DEAD CITY — character palette and clothing (canvas_item). Target:
// Compatibility renderer, entry-level GPUs; four texel fetches, no loops.
//
// Body sheets encode (docs/game/asset-contract.md §3.2, v0.7):
//   R = shade, G = part_id * 16 + u, B = v * 16 + n, A = 0/255
// where u (0..15) runs around the part (8 = front, 4/12 = sides, 0 = back),
// v (0..15) runs along it and n is dirt/gore noise fixed to the surface.
//
// Every part has a bare colour (skin, underwear) and two clothing layers
// (inner: shirt, trousers, shoes, gloves; outer: jacket, coat, boot shaft)
// plus a decal (patch, armband, watch, tattoo). A layer covers the part
// between two v values and is drawn with a pattern (inner_pattern.x):
//   0 solid · 1 plaid · 2 camo · 3 stripes (w = width) · 4 reflective bands
//   (w = first band v) · 5 open front (w = half width; colour2.a = 0 shows
//   the layer below) · 6 side stripe (w = width) · 7 sole (v <= w gets
//   colour2) · 8 chest print · 9 cuff (v >= w gets colour2) · 10 pocket
//   · 11 yoke · 12 kangaroo pocket · 13 colour block · 14 placket
//   · 15 dots (v0.9: polka dots, sequins; w = rows apart) · 16 patchwork
// Dots and patchwork also use pattern_colors (the look's extra colours).
// So one sheet serves every outfit of every survivor and zombie.
//
// Clothing shells (v0.7.1, tools/asset-pipeline/char_shells.py) give a
// garment its own volume: a hoodie with its hood on the back, a puffer, wide
// cargo trousers, chunky trainers. A shell sheet is encoded like the body and
// drawn by a second sprite with shell_layer = 1 (inner) or 2 (outer): every
// texel takes that layer's colour and pattern, and texels outside the
// layer's v range are transparent (a T-shirt hides the long sleeves). Shell
// outline texels carry the part (G low nibble) and v (B high nibble) of the
// shell texel they border, and hide with it. Extra shell parts: 12 hood,
// 13 coat tails, 14 collar, 15 cargo pockets.
//
// The sheets are HD (2 texels per logical pixel) and shown smoothly. Part ids
// cannot be filtered (a blend of two ids is a third, wrong id), so the shader
// decodes the four nearest texels itself and blends the decoded colours —
// a bilinear filter done after the palette lookup.
shader_type canvas_item;

/** Number of part ids (0 unused, 1 head ... 10 feet, 11 outline, 12-15 shell parts). */
const int PARTS = 16;
/** Tattoo ink: a skin decal with a = 3 shows only where the noise is below this. */
const float TATTOO_NOISE = 6.5;
/** Part id of the outline ring. */
const float OUTLINE_PART = 11.0;
/** Front of a part on the around-part axis u. */
const float FRONT_U = 8.0;

group_uniforms palette;
/** Bare colour per part id (skin, underwear, bare feet). */
uniform vec4 part_colors[16];
/** Brightness gain applied to the encoded shade so mid-tones read well. */
uniform float shade_gain = 1.3;
/** 0 = body sheet; 1 / 2 = a clothing shell painted with the inner / outer layer. */
uniform float shell_layer = 0.0;
group_uniforms;

group_uniforms clothing;
/** Inner layer per part: colour (a = 1 when worn). */
uniform vec4 inner_color[16];
/** Inner layer second colour (pattern lines, soles, cuffs). */
uniform vec4 inner_color2[16];
/** Inner layer (pattern, v from, v to, pattern parameter). */
uniform vec4 inner_pattern[16];
/** Outer layer per part, same layout as the inner one. */
uniform vec4 outer_color[16];
uniform vec4 outer_color2[16];
uniform vec4 outer_pattern[16];
/** Extra colours of the look for the dots (15) and patchwork (16)
 * patterns (v0.9 carnival costumes); a = 0 falls back to colour 2. */
uniform vec4 pattern_colors[4];
/** Decal colour per part: a = 1 drawn over clothes, a = 2 on bare skin,
 * a = 3 on bare skin as an ink pattern (tattoo), a = 4 printed on the inner
 * layer, a = 5 printed on the outer layer. */
uniform vec4 decal_color[16];
/** Decal rect: (|u - 8| from, to, v from, to). */
uniform vec4 decal_rect[16];
group_uniforms;

group_uniforms gore;
/** 0 = clean, 1 = soaked. Pixels whose noise is below this get blood. */
uniform float gore_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 blood_color : source_color = vec4(0.32, 0.03, 0.03, 1.0);
/** Extra flat tint (hit flash, frost...) mixed by flash_amount. */
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
group_uniforms;

// Vertex colour (modulate) captured before the texture is multiplied in.
varying vec4 v_modulate;

void vertex() {
	v_modulate = COLOR;
}

// 1 when lo <= x <= hi for integer-valued x.
float in_range(float x, float lo, float hi) {
	return step(lo - 0.5, x) * step(x, hi + 0.5);
}

// Chest print (pattern 8) style w: 0 centre block, 1 small mark on the left
// chest, 2 wide lettering, 3 oval badge, 4 skull, 5 letter U, 6 cross,
// 7 big script over the chest.
float chest_print(float w, float u, float du, float v) {
	float st = floor(w + 0.5);
	float k = in_range(st, 0.0, 0.0) * step(du, 1.5) * in_range(v, 8.0, 11.0);
	k += in_range(st, 1.0, 1.0) * in_range(u, 6.0, 6.0) * in_range(v, 11.0, 12.0);
	float letters = 1.0 - step(mod(u * 3.0 + v * 5.0, 4.0), 0.6);
	k += in_range(st, 2.0, 2.0) * in_range(du, 0.0, 2.0) * in_range(v, 9.0, 11.0) * letters;
	float oval = in_range(du, 0.0, 2.0) * in_range(v, 9.0, 11.0) * (1.0 - in_range(du, 0.0, 1.0) * in_range(v, 10.0, 10.0));
	k += in_range(st, 3.0, 3.0) * oval;
	float skull = in_range(du, 0.0, 1.0) * in_range(v, 7.0, 11.0) * (1.0 - in_range(du, 1.0, 1.0) * in_range(v, 9.0, 9.0));
	k += in_range(st, 4.0, 4.0) * skull;
	float uu = in_range(du, 0.0, 2.0) * in_range(v, 7.0, 11.0) * (1.0 - in_range(du, 0.0, 1.0) * in_range(v, 8.0, 11.0));
	k += in_range(st, 5.0, 5.0) * uu;
	float cross = max(step(du, 0.5) * in_range(v, 8.0, 11.0), in_range(du, 0.0, 1.0) * in_range(v, 9.0, 10.0));
	k += in_range(st, 6.0, 6.0) * cross;
	float script = in_range(du, 0.0, 3.0) * in_range(v, 8.0, 12.0) * (1.0 - step(mod(u * 2.0 + v * 3.0, 3.0), 0.8));
	k += in_range(st, 7.0, 7.0) * script;
	return min(k, 1.0);
}

// Pattern colour (rgb) and coverage (a: 0 lets the layer below show).
vec4 pattern(vec4 c1, vec4 c2, vec4 p, float u, float v, float n) {
	float mode = p.x;
	float w = p.w;
	float du = abs(u - FRONT_U);
	// Mix factor toward colour 2 for each mode; only one mode is active.
	// plaid: lines every 4 steps both ways, darker where they cross
	float lu = step(mod(u, 4.0), 0.5);
	float lv = step(mod(v, 4.0), 0.5);
	float k = in_range(mode, 1.0, 1.0) * (0.55 * max(lu, lv) + 0.45 * lu * lv);
	// camo: blotches from the surface noise
	float camo = in_range(mode, 2.0, 2.0);
	k += camo * step(n, 5.5);
	k += in_range(mode, 3.0, 3.0) * step(mod(v, 2.0 * max(w, 1.0)), max(w, 1.0) - 0.5);
	k += in_range(mode, 4.0, 4.0) * min(in_range(v, w, w + 1.0) + in_range(v, w + 5.0, w + 6.0), 1.0);
	float strip = in_range(mode, 5.0, 5.0) * step(du, w);
	k += strip;
	// side stripes: w = 1 one stripe on each side, w = 2 two thin stripes
	k += in_range(mode, 6.0, 6.0) * mix(step(abs(du - 4.0), 0.6),
		in_range(du, 3.0, 3.0) + in_range(du, 5.0, 5.0), step(1.5, w));
	k += in_range(mode, 7.0, 7.0) * step(v, w);
	k += in_range(mode, 8.0, 8.0) * chest_print(w, u, du, v);
	k += in_range(mode, 9.0, 9.0) * step(w - 0.5, v);
	k += in_range(mode, 10.0, 10.0) * step(abs(du - 4.0), 1.2) * in_range(v, w, w + 4.0);
	// 11 yoke: colour 2 above a chevron (w = v at the sides)
	k += in_range(mode, 11.0, 11.0) * step(w + 0.5 - 0.45 * min(du, 4.0), v);
	// 12 kangaroo pocket seam (front, v 2..6) in colour 2
	float pk = in_range(du, 0.0, 3.0) * in_range(v, 2.0, 6.0);
	float pin = in_range(du, 0.0, 2.0) * in_range(v, 3.0, 5.0);
	k += in_range(mode, 12.0, 12.0) * (pk - pin);
	// 13 colour block: lower half colour 1, upper colour 2, split at v = w, plus a seam line
	k += in_range(mode, 13.0, 13.0) * step(w - 0.5, v);
	// 14 front placket: a thin line down the front in colour 2 (zip, buttons)
	k += in_range(mode, 14.0, 14.0) * step(du, 0.5) * step(v, w + 0.5);
	// 15 dots: one every 4 steps around and w steps along, rows offset by
	// half; w >= 4 polka dots two steps wide and tall, smaller w sequins of
	// one step. The dot colour cycles colour 2 and pattern_colors 0..2.
	float dots = in_range(mode, 15.0, 15.0);
	float pv = max(w, 2.0);
	float big = step(3.5, pv);
	float drow = floor(v / pv);
	float dsh = mod(drow, 2.0) * 2.0;
	k += dots * step(mod(u + dsh, 4.0), 0.5 + big) * step(mod(v, pv), 0.5 + big);
	float dci = mod(floor((u + dsh) / 4.0) + drow * 3.0, 4.0);
	// 16 patchwork: blocks 4 around by 4 along (rows offset by 2) in colour 1,
	// colour 2 or pattern_colors 0..2
	float pwork = in_range(mode, 16.0, 16.0);
	float prow = floor(v / 4.0);
	float pci = mod(floor((u + mod(prow, 2.0) * 2.0) / 4.0) * 3.0 + prow * 5.0, 6.0);
	k += pwork * step(1.5, pci);
	// which extra colour replaces colour 2 (0 = none)
	float xi = dots * dci + pwork * max(pci - 2.0, 0.0);
	vec4 xc = pattern_colors[int(clamp(xi - 1.0, 0.0, 3.0))];
	vec3 c2x = mix(c2.rgb, xc.rgb, step(0.5, xi) * step(0.5, xc.a));
	vec3 col = mix(c1.rgb, c2x, clamp(k, 0.0, 1.0));
	// darker third camo tone where the noise is high
	col = mix(col, col * 0.72, camo * step(10.5, n));
	return vec4(col, 1.0 - strip * (1.0 - c2.a));
}

// One shell texel -> premultiplied colour (see the header).
vec4 decode_shell(vec4 t) {
	float g = floor(t.g * 255.0 + 0.5);
	float bb = floor(t.b * 255.0 + 0.5);
	float pf = floor(g / 16.0);
	float lo = g - pf * 16.0;
	float outline = step(OUTLINE_PART - 0.5, pf) * step(pf, OUTLINE_PART + 0.5);
	int part = clamp(int(mix(pf, lo, outline)), 0, PARTS - 1);
	float u = mix(lo, FRONT_U, outline);
	float v = floor(bb / 16.0);
	float n = bb - v * 16.0;
	float outer = step(1.5, shell_layer);
	vec4 c1 = mix(inner_color[part], outer_color[part], outer);
	vec4 c2 = mix(inner_color2[part], outer_color2[part], outer);
	vec4 pp = mix(inner_pattern[part], outer_pattern[part], outer);
	vec4 pc = pattern(c1, c2, pp, u, v, n);
	float cover = c1.a * pc.a * in_range(v, pp.y, pp.z) * t.a;
	vec3 col = pc.rgb;
	vec4 dc = decal_color[part];
	vec4 dr = decal_rect[part];
	float in_decal = in_range(abs(u - FRONT_U), dr.x, dr.y) * in_range(v, dr.z, dr.w);
	float print_here = in_range(dc.a, 1.0, 1.0) + in_range(dc.a, 4.0, 4.0) * (1.0 - outer)
		+ in_range(dc.a, 5.0, 5.0) * outer;
	col = mix(col, dc.rgb, in_decal * min(print_here, 1.0));
	float shade = t.r * shade_gain;
	col *= shade;
	float blood = step(n / 15.0 + 0.02, gore_amount) * (1.0 - outline);
	col = mix(col, blood_color.rgb * (0.55 + 0.5 * shade), blood);
	col = mix(col, part_colors[11].rgb, outline);
	return vec4(col * cover, cover);
}

// One encoded texel -> premultiplied colour.
vec4 decode(vec4 t) {
	if (shell_layer > 0.5) {
		return decode_shell(t);
	}
	float g = floor(t.g * 255.0 + 0.5);
	float bb = floor(t.b * 255.0 + 0.5);
	float pf = floor(g / 16.0);
	int part = clamp(int(pf), 0, PARTS - 1);
	float u = g - pf * 16.0;
	float v = floor(bb / 16.0);
	float n = bb - v * 16.0;
	float shade = t.r * shade_gain;

	vec3 col = part_colors[part].rgb;
	vec4 dc = decal_color[part];
	vec4 dr = decal_rect[part];
	float in_decal = in_range(abs(u - FRONT_U), dr.x, dr.y) * in_range(v, dr.z, dr.w);
	float decal_skin = step(1.5, dc.a);
	// ink pattern: a = 3 draws the decal only where the surface noise is low
	float ink = mix(1.0, step(n, TATTOO_NOISE), step(2.5, dc.a));
	// a decal under the clothes (tattoo) marks the bare part
	col = mix(col, dc.rgb, in_decal * decal_skin * ink);

	vec4 ip = inner_pattern[part];
	vec4 ic = inner_color[part];
	vec4 pi = pattern(ic, inner_color2[part], ip, u, v, n);
	col = mix(col, pi.rgb, ic.a * pi.a * in_range(v, ip.y, ip.z));

	vec4 op = outer_pattern[part];
	vec4 oc = outer_color[part];
	vec4 po = pattern(oc, outer_color2[part], op, u, v, n);
	col = mix(col, po.rgb, oc.a * po.a * in_range(v, op.y, op.z));

	float over = in_range(dc.a, 1.0, 1.0);
	// a print on the inner layer shows unless the outer layer covers it there
	float print_in = in_range(dc.a, 4.0, 4.0) * ic.a * in_range(v, ip.y, ip.z)
		* (1.0 - oc.a * po.a * in_range(v, op.y, op.z));
	float print_out = in_range(dc.a, 5.0, 5.0) * oc.a * in_range(v, op.y, op.z);
	col = mix(col, dc.rgb, in_decal * min(over + print_in + print_out, 1.0));
	col *= shade;

	// Outline never receives blood.
	float not_outline = 1.0 - step(OUTLINE_PART - 0.5, pf);
	float blood = step(n / 15.0 + 0.02, gore_amount) * not_outline;
	col = mix(col, blood_color.rgb * (0.55 + 0.5 * shade), blood);
	return vec4(col * t.a, t.a);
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
	vec3 col = m.rgb / max(m.a, 1e-4);
	col = mix(col, flash_color.rgb, flash_amount);
	COLOR = vec4(col, m.a) * v_modulate;
}
