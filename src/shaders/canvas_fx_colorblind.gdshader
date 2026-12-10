// DEAD CITY — colour-blind mode filter (canvas_item, full screen, drawn last).
// Moves the colour difference a viewer cannot see onto an axis they can:
// protan/deutan move red-green into blue (greens turn teal, reds stay warm),
// tritan moves blue-green into green. Greys never change. The same maths,
// with tests, is in src/systems/color_vision.gd; strengths come from there.
shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
/** 1 protan, 2 deutan, 3 tritan (the rect is hidden when off). */
uniform int mode = 2;
uniform float rg_to_blue = 1.0;
uniform float bg_to_green = 0.5;
uniform float bg_to_blue = 0.3;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	if (mode == 3) {
		float d = c.b - c.g;
		c.g = c.g - bg_to_green * d;
		c.b = c.b + bg_to_blue * d;
	} else {
		c.b = c.b - rg_to_blue * (c.r - c.g);
	}
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
