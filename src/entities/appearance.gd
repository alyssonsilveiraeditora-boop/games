class_name Appearance
extends RefCounted
## Appearance dictionaries for [CharacterSprite]: skin, hair, clothing colours
## and styles. Provides the character-creation palettes and randomised,
## varied zombie looks (outfits by location: police, medics, workers...).

const SKIN_TONES := [Color("f1c7a5"), Color("e0ac86"), Color("c68863"), Color("a5694a"), Color("7d4a33"), Color("5a3524")]
const HAIR_COLORS := [Color("1c1714"), Color("3b2a1e"), Color("6b4a2e"), Color("a67c4e"), Color("c9a86a"), Color("8c8c86"), Color("d8d4cc"), Color("6a2b1d")]
const HAIR_STYLES := ["short", "long", "curly", "buzz", "bald"]
const CLOTH_COLORS := [Color("4a4f3d"), Color("5b4636"), Color("2f3a4a"), Color("6e6a5c"), Color("7a2f2a"), Color("2b2b2e"),
	Color("8a8170"), Color("3d5a5e"), Color("5e5a2e"), Color("9b9a92"), Color("40342e"), Color("6b5d7a")]
const PANTS_COLORS := [Color("2c3648"), Color("3a3a3c"), Color("4b4436"), Color("23262b"), Color("5a5246"), Color("6d6556")]
const SHOE_COLORS := [Color("1f1b18"), Color("3a2e25"), Color("55524c"), Color("6b5b45")]
## Outfits used for zombies spawned in specific places.
const OUTFITS := {
	"police": {"top": Color("2b3448"), "top_style": "longsleeve", "bottom": Color("232833"), "cap": true, "cap_color": Color("1f2433")},
	"doctor": {"top": Color("d7d6cf"), "top_style": "coat", "bottom": Color("8e9aa3")},
	"nurse": {"top": Color("6f9c97"), "top_style": "tshirt", "bottom": Color("6f9c97")},
	"worker": {"top": Color("8a6a2a"), "top_style": "jacket", "bottom": Color("2f3440"), "cap": true, "cap_color": Color("a05a1e")},
	"farmer": {"top": Color("6d4b3a"), "top_style": "longsleeve", "bottom": Color("3a4250"), "cap": true, "cap_color": Color("6b6340")},
	"cook": {"top": Color("dcd8cc"), "top_style": "tshirt", "bottom": Color("2a2a2a")},
	"cashier": {"top": Color("7a2f2a"), "top_style": "tshirt", "bottom": Color("2a2d33")},
	"student": {"top": Color("2f4a6e"), "top_style": "tshirt", "bottom": Color("3a4a5e"), "backpack": true, "backpack_color": Color("6e3b2a")},
	"soldier": {"top": Color("4f553e"), "top_style": "jacket", "bottom": Color("454a36"), "cap": true, "cap_color": Color("3a3e30"),
		"backpack": true, "backpack_color": Color("3e4232")},
}


## A plain survivor look (used as default player appearance).
static func default_survivor() -> Dictionary:
	return {"skin": SKIN_TONES[2], "hair": "short", "hair_color": HAIR_COLORS[1], "beard": false,
		"top": CLOTH_COLORS[0], "top_style": "tshirt", "bottom": PANTS_COLORS[0], "bottom_style": "pants",
		"shoes": SHOE_COLORS[0], "gore": 0.0}


## Desaturates and greys a living skin tone into a dead one.
static func dead_skin(c: Color, rng: RandomNumberGenerator) -> Color:
	var grey := Color(0.52, 0.55, 0.48)
	var out := c.lerp(grey, rng.randf_range(0.45, 0.7))
	out.s *= 0.6
	return out.darkened(rng.randf_range(0.0, 0.2))


static func _dirty(c: Color, rng: RandomNumberGenerator) -> Color:
	return c.lerp(Color(0.25, 0.22, 0.18), rng.randf_range(0.15, 0.45))


## Random zombie appearance. [param outfit] optional key of [constant OUTFITS].
static func random_zombie(rng: RandomNumberGenerator, outfit: String = "") -> Dictionary:
	var a := {
		"skin": dead_skin(SKIN_TONES[rng.randi() % SKIN_TONES.size()], rng),
		"hair": HAIR_STYLES[rng.randi() % HAIR_STYLES.size()],
		"hair_color": HAIR_COLORS[rng.randi() % HAIR_COLORS.size()].darkened(0.2),
		"beard": rng.randf() < 0.2,
		"top": _dirty(CLOTH_COLORS[rng.randi() % CLOTH_COLORS.size()], rng),
		"top_style": ["tshirt", "tshirt", "longsleeve", "jacket", "none"][rng.randi() % 5],
		"bottom": _dirty(PANTS_COLORS[rng.randi() % PANTS_COLORS.size()], rng),
		"bottom_style": "shorts" if rng.randf() < 0.15 else "pants",
		"shoes": SHOE_COLORS[rng.randi() % SHOE_COLORS.size()],
		"gore": rng.randf_range(0.18, 0.62),
	}
	if outfit != "" and OUTFITS.has(outfit):
		for k in OUTFITS[outfit].keys():
			var v: Variant = OUTFITS[outfit][k]
			a[k] = _dirty(v, rng) if v is Color else v
	return a


## Serialisable copy (Colors -> html strings).
static func to_save(a: Dictionary) -> Dictionary:
	var out := {}
	for k in a.keys():
		out[k] = (a[k] as Color).to_html() if a[k] is Color else a[k]
	return out


static func from_save(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d.keys():
		var v: Variant = d[k]
		if v is String and k in ["skin", "hair_color", "top", "bottom", "shoes", "cap_color", "backpack_color", "gloves"]:
			out[k] = Color.html(v)
		else:
			out[k] = v
	return out
