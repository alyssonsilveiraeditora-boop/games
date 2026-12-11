// DEAD CITY — wall cutaway (canvas_item). Target: Compatibility renderer,
// entry-level GPUs; one texture sample, no branches.
// A wall standing between the camera and the player inside the player's
// building is cut down to a low stub along its base line (with a lit cut
// top) instead of turning into a translucent sheet over the room.
// Walls come from the grid atlas walls.png (walls.json "frame_size" and
// "anchor"), so a fragment's place inside its frame follows from UV alone:
// one shared material serves every wall sprite.
shader_type canvas_item;

group_uniforms atlas;
/** Logical frame size of walls.png (walls.json "frame_size"). */
uniform vec2 frame_size = vec2(80.0, 112.0);
/** The wall's base corner inside a frame (walls.json "anchor"). */
uniform vec2 anchor = vec2(40.0, 92.0);
/** Texels per logical pixel of walls.png (assets/sprites/hd.json "scale"). */
uniform float hd_scale = 2.0;
group_uniforms;

group_uniforms cut;
/** Height of the stub left standing above the base line, logical px. */
uniform float stub_height = 10.0;
/** Width of the lit band along the cut, logical px. */
uniform float cap_width = 1.5;
/** Colour of the cut top (its alpha is how strongly it covers the wall). */
uniform vec4 cap_color : source_color = vec4(0.66, 0.63, 0.58, 0.85);
group_uniforms;

void fragment() {
	// Logical px of this fragment in the atlas, then relative to the frame's
	// base corner.
	vec2 px = UV * vec2(textureSize(TEXTURE, 0)) / hd_scale;
	vec2 rel = mod(px, frame_size) - anchor;
	// The base line runs from the corner down 1 px per 2 px to one side
	// (y = |x| / 2), so the height above it is |x| / 2 - y.
	float above = abs(rel.x) * 0.5 - rel.y;
	float keep = step(above, stub_height);
	float cap = step(stub_height - cap_width, above) * keep;
	// COLOR arrives as texture * modulate.
	COLOR.rgb = mix(COLOR.rgb, cap_color.rgb, cap * cap_color.a);
	COLOR.a *= keep;
}
