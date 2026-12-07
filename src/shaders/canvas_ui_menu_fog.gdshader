// DEAD CITY — front-end fog + vignette overlay (canvas_item).
// Author: ui-programmer agent (DEAD CITY front-end screens), 2026-12.
// Purpose: slow drifting low fog and a dark vignette drawn on a full-screen
// ColorRect above the title/menu background (MenuBackdrop). Two layers of
// procedural value-noise fbm, no texture reads, no data-dependent branches.
// Target: Compatibility renderer (GL ES 3.0 class), entry-level GPUs.
// Budget: 2 layers x OCTAVES (4) value-noise lookups (4 hashes each) per
// pixel, full screen, menus only — never active during gameplay.
// Fallback / low tier: set motion_scale = 0 to freeze the drift (reduced
// motion) or hide the ColorRect entirely.
shader_type canvas_item;

// Octaves of the fbm sum. Constant so the loop has a fixed trip count.
const int OCTAVES = 4;
// Frequency multiplier between octaves (slightly off 2.0 to avoid grid alignment).
const float LACUNARITY = 2.03;
// Amplitude falloff between octaves.
const float GAIN = 0.5;
// Normaliser for the fbm sum: 1 / (1 + 0.5 + 0.25 + 0.125).
const float FBM_NORMALISE = 0.5333;
// Hash constants (Dave Hoskins' "hash without sine", vec2 -> float).
const float HASH_SCALE = 0.1031;
const float HASH_SHIFT = 33.33;
// The far layer is larger (lower frequency) and offset so the layers decorrelate.
const float FAR_LAYER_SCALE = 0.55;
const vec2 FAR_LAYER_OFFSET = vec2(17.3, 5.9);
// Blend weight of the near layer over the far one.
const float NEAR_WEIGHT = 0.6;
// fbm value range mapped to transparent -> opaque fog (softens the edges).
const float FOG_EDGE_LOW = 0.35;
const float FOG_EDGE_HIGH = 0.85;
// Vignette starts at this fraction of vignette_radius.
const float VIGNETTE_INNER = 0.35;
// Guards the un-premultiply division.
const float EPSILON = 0.0001;

group_uniforms fog_look;
/** Fog tint (RGB). Alpha is computed from density and noise. */
uniform vec4 fog_color : source_color = vec4(0.62, 0.60, 0.56, 1.0);
/** Overall fog opacity at full noise and full height mask. */
uniform float density : hint_range(0.0, 1.0) = 0.38;
/** Noise frequency across the screen height (higher = smaller wisps). */
uniform float noise_scale = 3.0;
/** Height (0 = top, 1 = bottom) where fog starts to appear. */
uniform float fog_top : hint_range(0.0, 1.0) = 0.25;
/** Height where fog reaches full density. */
uniform float fog_full : hint_range(0.0, 1.0) = 0.95;
/** Width / height of the rect, set from code on resize so wisps are not stretched. */
uniform float aspect = 1.7778;
group_uniforms;

group_uniforms fog_motion;
/** Near layer drift in noise units per second. */
uniform vec2 drift_near = vec2(0.035, 0.004);
/** Far layer drift in noise units per second (opposite way for parallax). */
uniform vec2 drift_far = vec2(-0.018, 0.002);
/** 1 = normal drift, 0 = frozen (reduced-motion preference). */
uniform float motion_scale : hint_range(0.0, 1.0) = 1.0;
group_uniforms;

group_uniforms vignette;
/** Darkness added at the corners. */
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.55;
/** Distance from the centre (in screen heights) where the vignette is full. */
uniform float vignette_radius = 1.05;
group_uniforms;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * HASH_SCALE);
	p3 += dot(p3, p3.yzx + HASH_SHIFT);
	return fract((p3.x + p3.y) * p3.z);
}

// Value noise with Hermite (smoothstep) interpolation, range 0..1.
float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float sum = 0.0;
	float amp = 1.0;
	for (int i = 0; i < OCTAVES; i++) {
		sum += value_noise(p) * amp;
		p *= LACUNARITY;
		amp *= GAIN;
	}
	return sum * FBM_NORMALISE;
}

void fragment() {
	float t = TIME * motion_scale;
	vec2 p = vec2(UV.x * aspect, UV.y) * noise_scale;
	float near_n = fbm(p + drift_near * t);
	float far_n = fbm(p * FAR_LAYER_SCALE + FAR_LAYER_OFFSET + drift_far * t);
	float n = mix(far_n, near_n, NEAR_WEIGHT);
	// Fog lives low in the frame: fade it in from fog_top down to fog_full.
	float height_mask = smoothstep(fog_top, fog_full, UV.y);
	float fog_a = smoothstep(FOG_EDGE_LOW, FOG_EDGE_HIGH, n) * height_mask * density;
	// Vignette measured in screen heights so it stays round at any aspect.
	vec2 centred = (UV - vec2(0.5)) * vec2(aspect, 1.0);
	float vig = vignette_strength * smoothstep(vignette_radius * VIGNETTE_INNER, vignette_radius, length(centred));
	// Composite black vignette OVER fog, output straight (non-premultiplied) alpha.
	float out_a = fog_a + vig * (1.0 - fog_a);
	vec3 rgb = fog_color.rgb * fog_a * (1.0 - vig) / max(out_a, EPSILON);
	COLOR = vec4(rgb, out_a);
}
