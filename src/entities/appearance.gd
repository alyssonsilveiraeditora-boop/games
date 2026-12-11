class_name Appearance
extends RefCounted
## Appearance dictionaries for [CharacterSprite]: sex, skin, hair, beard and
## what is worn ("wear", see [Wardrobe]). Provides the character-creation
## palettes, randomised zombie looks (outfits by location: police, medics,
## workers...) and the conversion of looks saved before v0.7.

const SKIN_TONES := [Color("f6d5bc"), Color("f1c7a5"), Color("e0ac86"), Color("c68863"), Color("a5694a"),
	Color("8a5438"), Color("7d4a33"), Color("5a3524")]
const HAIR_COLORS := [Color("1c1714"), Color("3b2a1e"), Color("6b4a2e"), Color("a67c4e"), Color("c9a86a"),
	Color("e0c890"), Color("8c8c86"), Color("d8d4cc"), Color("6a2b1d"), Color("a8442a"), Color("2a3a6a"),
	Color("6a2a5a")]
const UNDERWEAR_COLORS := [Color("d9d6cc"), Color("2b2b2e"), Color("2f3a4a"), Color("7a2f2a")]
## Hair styles zombies are drawn with (a short list keeps texture memory low).
const ZOMBIE_HAIR := ["short", "long", "curly", "buzz", "bald", "messy", "ponytail", "bob", "kinky_short", "side_part"]
const ZOMBIE_BEARDS := ["none", "none", "none", "stubble", "short", "full", "mustache"]
## Everyday clothes of random zombies: wear slot -> garment ids.
const ZOMBIE_CLOTHES := {
	"torso": ["tshirt", "tshirt", "tshirt_print", "longsleeve", "polo", "button_shirt", "flannel", "hoodie",
		"tank_top", "sweater"],
	"legs": ["jeans", "jeans", "pants", "cargo", "sweatpants", "shorts", "bermuda", "leggings"],
	"feet": ["sneakers", "sneakers", "sneakers", "high_tops", "work_boots", "work_boots"],
}
## Outfits used for zombies spawned in specific places: wear slot -> [id, colour set].
const OUTFITS := {
	"police": {"torso": ["uniform_shirt", 0], "legs": ["uniform_pants", 0], "feet": ["work_boots", 2],
		"head": ["cap", 1], "vest": ["vest_ballistic", 3]},
	"doctor": {"torso": ["scrubs_top", 0], "torso_outer": ["lab_coat", 0], "legs": ["scrubs_pants", 0]},
	"nurse": {"torso": ["scrubs_top", 0], "legs": ["scrubs_pants", 0], "feet": ["sneakers", 0]},
	"worker": {"torso": ["tshirt", 9], "legs": ["jeans", 0], "feet": ["work_boots", 0], "head": ["hard_hat", 0],
		"vest": ["vest_hivis", 0]},
	"farmer": {"torso": ["flannel", 2], "legs": ["jeans", 0], "feet": ["work_boots", 4], "head": ["hat_straw", 0]},
	"cook": {"torso": ["tshirt", 0], "legs": ["pants", 0], "head": ["bandana_head", 2]},
	"cashier": {"torso": ["polo", 4], "legs": ["pants", 0]},
	"student": {"torso": ["hoodie", 3], "legs": ["jeans", 0], "feet": ["sneakers", 0]},
	"soldier": {"torso": ["camo_shirt", 0], "legs": ["camo_pants", 0], "feet": ["work_boots", 2],
		"head": ["helmet_tactical", 0], "vest": ["vest_tactical", 0]},
	"firefighter": {"torso": ["tshirt", 3], "torso_outer": ["firefighter_coat", 0], "legs": ["cargo", 0],
		"feet": ["work_boots", 4], "head": ["helmet_fire", 0]},
}
## Keys holding a Color in the runtime form and an html string when saved.
const COLOR_KEYS := ["skin", "hair_color", "beard_color", "underwear", "backpack_color"]


## A plain survivor look (used as the default player appearance).
static func default_survivor(sex: String = "m") -> Dictionary:
	var a := {"sex": sex, "skin": SKIN_TONES[3], "hair": "short" if sex == "m" else "ponytail",
		"hair_color": HAIR_COLORS[1], "beard": "none", "beard_color": HAIR_COLORS[1],
		"underwear": UNDERWEAR_COLORS[0], "wear": {}, "gore": 0.0}
	a["wear"] = profession_wear("unemployed", sex)
	return a


## Starting wear of a profession for [param sex] (wardrobe "professions").
static func profession_wear(prof: String, sex: String) -> Dictionary:
	var p: Dictionary = Data.wardrobe.get("professions", {}).get(prof, {})
	return wear_from_refs(p.get(sex, p.get("m", {})))


## Wear of preset [param id] ("Combinações") for [param sex].
static func preset_wear(id: String, sex: String) -> Dictionary:
	for p in Data.wardrobe.get("presets", []):
		if str(p.get("id", "")) == id:
			return wear_from_refs(p.get(sex, p.get("m", {})))
	return {}


## {slot: {"g": id, "v": colour set}} -> {slot: wear entry}.
static func wear_from_refs(refs: Dictionary) -> Dictionary:
	var out := {}
	for slot in refs.keys():
		var r: Dictionary = refs[slot]
		out[slot] = Wardrobe.entry(str(r.get("g", "")), int(r.get("v", 0)))
	return out


## Desaturates and greys a living skin tone into a dead one.
static func dead_skin(c: Color, rng: RandomNumberGenerator) -> Color:
	var grey := Color(0.52, 0.55, 0.48)
	var out := c.lerp(grey, rng.randf_range(0.45, 0.7))
	out.s *= 0.6
	return out.darkened(rng.randf_range(0.0, 0.2))


static func _dirty(c: Color, rng: RandomNumberGenerator) -> Color:
	return c.lerp(Color(0.25, 0.22, 0.18), rng.randf_range(0.15, 0.45))


static func _dirty_entry(e: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var out := e.duplicate(true)
	var cols: Array = out.get("c", [])
	for i in cols.size():
		if cols[i] is String and cols[i] != "none":
			var c := Color.html(cols[i])
			var d := _dirty(c, rng)
			d.a = c.a
			cols[i] = d.to_html()
	return out


static func _pick(arr: Array, rng: RandomNumberGenerator) -> Variant:
	return arr[rng.randi() % arr.size()]


## Random zombie appearance. [param outfit] optional key of [constant OUTFITS].
static func random_zombie(rng: RandomNumberGenerator, outfit: String = "") -> Dictionary:
	var sex := "f" if rng.randf() < 0.5 else "m"
	var hc: Color = _pick(HAIR_COLORS.slice(0, 8), rng)
	var a := {
		"sex": sex,
		"skin": dead_skin(_pick(SKIN_TONES, rng), rng),
		"hair": _pick(ZOMBIE_HAIR, rng),
		"hair_color": hc.darkened(0.2),
		"beard": _pick(ZOMBIE_BEARDS, rng) if sex == "m" else "none",
		"beard_color": hc.darkened(0.2),
		"underwear": _dirty(_pick(UNDERWEAR_COLORS, rng), rng),
		"gore": rng.randf_range(0.18, 0.62),
		"wear": {},
	}
	var wear := {}
	for slot in ZOMBIE_CLOTHES.keys():
		if slot == "torso" and rng.randf() < 0.08:
			continue   # shirtless
		var gid: String = _pick(ZOMBIE_CLOTHES[slot], rng)
		wear[slot] = Wardrobe.entry(gid, rng.randi() % maxi(Wardrobe.variants(gid).size(), 1))
	if rng.randf() < 0.2:
		var jid: String = _pick(["jacket", "jacket_closed", "denim_jacket", "coat", "puffer"], rng)
		wear["torso_outer"] = Wardrobe.entry(jid, rng.randi() % maxi(Wardrobe.variants(jid).size(), 1))
	if outfit != "" and OUTFITS.has(outfit):
		for slot in OUTFITS[outfit].keys():
			var o: Array = OUTFITS[outfit][slot]
			wear[slot] = Wardrobe.entry(str(o[0]), int(o[1]))
	for slot in wear.keys():
		wear[slot] = _dirty_entry(wear[slot], rng)
	a["wear"] = wear
	return a


## Runtime form of any appearance dictionary: html strings become Colors and
## looks saved before v0.7 (top/bottom/shoes colours, cap, beard flag) are
## converted to "sex" and "wear".
static func normalize(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d.keys():
		var v: Variant = d[k]
		if v is String and k in COLOR_KEYS:
			out[k] = Color.html(v)
		elif v is Dictionary:
			out[k] = (v as Dictionary).duplicate(true)
		else:
			out[k] = v
	if not out.has("sex"):
		out["sex"] = "m"
	if out.get("beard") is bool:
		out["beard"] = "short" if out["beard"] else "none"
	if not out.has("beard_color") and out.has("hair_color"):
		out["beard_color"] = out["hair_color"]
	if not out.has("wear"):
		out["wear"] = _legacy_wear(d)
	for slot in (out["wear"] as Dictionary).keys():
		var e: Variant = out["wear"][slot]
		if e is Dictionary and e.has("g"):
			e["g"] = Wardrobe.resolve(str(e["g"]))
	for k in ["top", "top_style", "bottom", "bottom_style", "shoes", "gloves", "cap", "cap_color"]:
		out.erase(k)
	return out


static func _html(v: Variant, fallback: String) -> String:
	if v is Color:
		return (v as Color).to_html(false)
	if v is String and v != "":
		return v
	return fallback


static func _legacy_wear(d: Dictionary) -> Dictionary:
	var wear := {}
	var top := _html(d.get("top"), "7a7d6a")
	match str(d.get("top_style", "tshirt")):
		"tshirt": wear["torso"] = {"g": "tshirt", "c": [top, "2b2b2e"]}
		"longsleeve": wear["torso"] = {"g": "longsleeve", "c": [top, "2b2b2e"]}
		"jacket": wear["torso_outer"] = {"g": "jacket_closed", "c": [top, "1f1f1f"]}
		"coat": wear["torso_outer"] = {"g": "coat", "c": [top, "1f1f1f"]}
	var bottom := _html(d.get("bottom"), "2c3648")
	wear["legs"] = {"g": "shorts" if str(d.get("bottom_style", "")) == "shorts" else "pants", "c": [bottom, "none"]}
	wear["feet"] = {"g": "sneakers", "c": [_html(d.get("shoes"), "1f1b18"), "d8d4cc"]}
	if d.has("gloves") and d["gloves"] != null:
		wear["hands"] = {"g": "gloves", "c": [_html(d["gloves"], "3a2e28"), "2a221c"]}
	if bool(d.get("cap", false)):
		var cc := _html(d.get("cap_color"), "3a3a3a")
		wear["head"] = {"g": "cap", "c": [cc, cc, "d9d6cc", "8a8a80"]}
	return wear


## Serialisable copy (Colors -> html strings).
static func to_save(a: Dictionary) -> Dictionary:
	var out := {}
	for k in a.keys():
		var v: Variant = a[k]
		if v is Color:
			out[k] = (v as Color).to_html()
		elif v is Dictionary:
			out[k] = (v as Dictionary).duplicate(true)
		else:
			out[k] = v
	return out


## Runtime copy of a saved look (see [method normalize]).
static func from_save(d: Dictionary) -> Dictionary:
	return normalize(d)
