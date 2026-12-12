class_name Appearance
extends RefCounted
## Appearance dictionaries for [CharacterSprite]: sex, skin, hair, beard and
## what is worn ("wear", see [Wardrobe]). Provides the character-creation
## palettes, randomised zombie looks (outfits by location: police, medics,
## workers... and the carnival costumes, [method carnival_outfit]) and the
## conversion of looks saved before v0.7.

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
	# Carnaval costumes (v0.9), the dead of the carnival zones - see
	# carnival_outfit(). They follow the user's reference sheets (A / B
	# carnival zombies); colour set -1 = a random set of that piece.
	# Bloco revellers in an abadá (the most common); trousers and shoes stay random.
	"carnaval_abada": {"torso": ["carnaval_abada", -1]},
	"carnaval_abada_regata": {"torso": ["carnaval_abada_regata", -1]},
	"carnaval_abada_colar": {"torso": ["carnaval_abada", -1], "necklace": ["carnaval_colar_havaiano", -1]},
	"carnaval_abada_mascara": {"torso": ["carnaval_abada_regata", -1], "eyes": ["carnaval_mascara", -1]},
	# passistas: A 1 (purple crest, tank, jeans, yellow high-tops), A 2 (orange
	# crest, turquoise sequins), A 3 (pink fan with a crown), B 2 (yellow fan, gold
	# boots), B 1 (rainbow crest, skull paint, white boots), and the red
	# passista with the feathered back piece
	"carnaval_passista_roxo": {"head": ["carnaval_esplendor", 0], "torso": ["tank_top", 0], "legs": ["jeans", 2],
		"feet": ["carnaval_tenis", 0]},
	"carnaval_passista_laranja": {"head": ["carnaval_esplendor", 1], "torso": ["carnaval_top_paete", 6],
		"legs": ["carnaval_tanga_paete", 6], "feet": ["carnaval_sandalia", 0]},
	"carnaval_passista_rosa": {"head": ["carnaval_esplendor_leque", 0], "torso": ["carnaval_top_paete", 1],
		"legs": ["carnaval_tanga_paete", 1], "feet": ["carnaval_sandalia", 0]},
	"carnaval_passista_amarelo": {"head": ["carnaval_esplendor_leque", 1], "torso": ["carnaval_top_paete", 0],
		"legs": ["carnaval_tanga_paete", 0], "feet": ["carnaval_botas", 1]},
	"carnaval_passista_arco_iris": {"head": ["carnaval_esplendor", 2], "face": ["carnaval_maquiagem", 1],
		"torso": ["tank_top", 0], "legs": ["carnaval_tanga_paete", 5], "feet": ["carnaval_botas", 0]},
	"carnaval_passista_vermelho": {"head": ["carnaval_esplendor", 3], "neck": ["carnaval_costeiro", 0],
		"torso": ["carnaval_top_paete", 2], "legs": ["carnaval_tanga_paete", 2], "feet": ["carnaval_botas", 1]},
	# B 3: yellow straw boater, red and white striped shirt, light trousers, brown shoes
	"carnaval_malandro": {"head": ["carnaval_panama", 0], "torso": ["carnaval_camisa_listrada", 0],
		"legs": ["pants", 3], "feet": ["sneakers", 10]},
	# A 4: polka-dot suit, red hair, white face; B 4: patchwork suit, orange wig, ruff
	"carnaval_palhaco": {"head": ["carnaval_peruca", 0], "face": ["carnaval_maquiagem", 0],
		"torso": ["carnaval_palhaco_blusa", 0], "legs": ["carnaval_palhaco_calca", 0], "feet": ["sneakers", 1]},
	"carnaval_palhaco_retalhos": {"head": ["carnaval_peruca", 1], "face": ["carnaval_maquiagem", 0],
		"neck": ["carnaval_gola_palhaco", 0], "torso": ["carnaval_retalhos_blusa", 0],
		"legs": ["carnaval_retalhos_calca", 0], "feet": ["sneakers", 18]},
	# A 6: tricorn, white shirt, jeans, brown boots; and the striped one with an eye patch
	"carnaval_pirata": {"head": ["carnaval_tricornio", 0], "torso": ["longsleeve", 0], "legs": ["jeans", 0],
		"feet": ["work_boots", 1]},
	"carnaval_pirata_listrado": {"head": ["carnaval_tricornio", 0], "eyes": ["carnaval_tapa_olho", 0],
		"torso": ["carnaval_camisa_listrada", 1], "legs": ["pants", 0], "feet": ["work_boots", 2]},
	# A 7: red feather crest, white shirt with a gold belt, striped bloomers, dark boots
	"carnaval_pena_vermelha": {"head": ["carnaval_penacho", 0], "torso": ["carnaval_tunica", 1],
		"legs": ["carnaval_bombacha", 0], "feet": ["carnaval_botas", 2]},
	# A 5: gold crown, red cape, cream tunic with teal sleeves, teal breeches, brown boots
	"carnaval_rei_momo": {"head": ["carnaval_coroa", 0], "neck": ["carnaval_capa", 0],
		"torso": ["carnaval_tunica", 0], "legs": ["carnaval_calca_momo", 0], "feet": ["work_boots", 1]},
}
## Carnival costumes drawn on one body only (the others fit both).
const OUTFIT_SEX := {
	"carnaval_passista_roxo": "m", "carnaval_passista_laranja": "f", "carnaval_passista_rosa": "f",
	"carnaval_passista_amarelo": "f", "carnaval_passista_vermelho": "f", "carnaval_malandro": "m",
	"carnaval_rei_momo": "m",
}
## Prefix of the carnival costume keys of [constant OUTFITS].
const CARNIVAL_PREFIX := "carnaval_"
## Balance keys (balance_carnaval.json) of the costume weights and their grime.
## Outfit prefix of a story character turned zombie ("cast:lauro").
const CAST_PREFIX := "cast:"
const CARNIVAL_WEIGHTS_KEY := "carnaval_fantasias.outfit_weights"
const CARNIVAL_DIRT_KEY := "carnaval_fantasias.dirt"
## Balance key of the blood on a carnival zombie ([min, max] gore), so the
## costumes still read under it.
const CARNIVAL_GORE_KEY := "carnaval_fantasias.gore"
## Grime mixed into the clothes of ordinary zombies ([min, max] share of brown).
const DIRT := Vector2(0.15, 0.45)
## Blood on a random zombie ([min, max] gore amount).
const GORE := Vector2(0.18, 0.62)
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


static func _dirty(c: Color, rng: RandomNumberGenerator, dirt: Vector2 = DIRT) -> Color:
	return c.lerp(Color(0.25, 0.22, 0.18), rng.randf_range(dirt.x, dirt.y))


static func _dirty_entry(e: Dictionary, rng: RandomNumberGenerator, dirt: Vector2 = DIRT) -> Dictionary:
	var out := e.duplicate(true)
	var cols: Array = out.get("c", [])
	for i in cols.size():
		if cols[i] is String and cols[i] != "none":
			var c := Color.html(cols[i])
			var d := _dirty(c, rng, dirt)
			d.a = c.a
			cols[i] = d.to_html()
	return out


static func _pick(arr: Array, rng: RandomNumberGenerator) -> Variant:
	return arr[rng.randi() % arr.size()]


## Random zombie appearance. [param outfit] optional key of [constant OUTFITS],
## or "cast:<id>" for a story character in their own clothes (see
## [method cast_zombie]). With [param living] the same kind of person alive:
## living skin, clean clothes, no blood (the story mode's crowds and the cured).
static func random_zombie(rng: RandomNumberGenerator, outfit: String = "", living: bool = false) -> Dictionary:
	if outfit.begins_with(CAST_PREFIX):
		return cast_zombie(rng, outfit.substr(CAST_PREFIX.length()), living)
	var sex := "f" if rng.randf() < 0.5 else "m"
	var hc: Color = _pick(HAIR_COLORS.slice(0, 8), rng)
	var skin: Color = _pick(SKIN_TONES, rng)
	var a := {
		"sex": sex,
		"skin": skin if living else dead_skin(skin, rng),
		"hair": _pick(ZOMBIE_HAIR, rng),
		"hair_color": hc if living else hc.darkened(0.2),
		"beard": _pick(ZOMBIE_BEARDS, rng) if sex == "m" else "none",
		"beard_color": hc if living else hc.darkened(0.2),
		"underwear": _pick(UNDERWEAR_COLORS, rng) if living else _dirty(_pick(UNDERWEAR_COLORS, rng), rng),
		"gore": 0.0 if living else rng.randf_range(GORE.x, GORE.y),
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
	var dirt := DIRT
	if is_carnival(outfit):
		_carnival_wear(a, wear, outfit, rng)
		dirt = carnival_dirt()
		var g := carnival_gore()
		if not living:
			a["gore"] = lerpf(g.x, g.y, inverse_lerp(GORE.x, GORE.y, float(a["gore"])))
	elif outfit != "" and OUTFITS.has(outfit):
		for slot in OUTFITS[outfit].keys():
			var o: Array = OUTFITS[outfit][slot]
			wear[slot] = Wardrobe.entry(str(o[0]), int(o[1]))
	if not living:
		for slot in wear.keys():
			wear[slot] = _dirty_entry(wear[slot], rng, dirt)
	a["wear"] = wear
	return a


## Story character [param id] (story_cast.json) as a zombie: their own look
## with dead skin, darker hair, blood and dirt; with [param living] the look
## unchanged. Lets a named person who turns keep their face and clothes.
static func cast_zombie(rng: RandomNumberGenerator, id: String, living: bool = false) -> Dictionary:
	var a := StoryCast.cast_look(StoryData.cast(id))
	if living:
		return a
	a["skin"] = dead_skin(a["skin"], rng)
	a["hair_color"] = (a["hair_color"] as Color).darkened(0.2)
	a["beard_color"] = (a["beard_color"] as Color).darkened(0.2)
	a["underwear"] = _dirty(a["underwear"], rng)
	a["gore"] = maxf(float(a.get("gore", 0.0)), rng.randf_range(GORE.x, GORE.y))
	var wear: Dictionary = a["wear"]
	for slot: String in wear.keys():
		wear[slot] = _dirty_entry(wear[slot], rng, DIRT)
	return a


## True when [param outfit] is a carnival costume key of [constant OUTFITS].
static func is_carnival(outfit: String) -> bool:
	return outfit.begins_with(CARNIVAL_PREFIX) and OUTFITS.has(outfit)


## The costume weights (balance "carnaval_fantasias.outfit_weights"): outfit
## key -> relative weight, in data order, keys that are not carnival
## outfits left out.
static func carnival_weights() -> Dictionary:
	var out := {}
	var w: Variant = Data.bal(CARNIVAL_WEIGHTS_KEY, {})
	if w is Dictionary:
		for k: String in (w as Dictionary).keys():
			if is_carnival(k) and float(w[k]) > 0.0:
				out[k] = float(w[k])
	return out


## A carnival costume (a key of [constant OUTFITS], see [method
## carnival_weights]) for a zombie spawned in a carnival zone: the abadá of
## the street blocos is the most common, Rei Momo rare. One draw from
## [param rng], so the same seed always gives the same costume. Pass the
## result to [method random_zombie].
static func carnival_outfit(rng: RandomNumberGenerator) -> String:
	var weights := carnival_weights()
	var total := 0.0
	for k: String in weights:
		total += float(weights[k])
	var r := rng.randf() * total
	if total <= 0.0:
		return "carnaval_abada"
	var last := ""
	for k: String in weights:
		last = k
		r -= float(weights[k])
		if r < 0.0:
			return k
	return last


## Grime of a carnival zombie's clothes (balance "carnaval_fantasias.dirt"):
## less than everyday clothes, so the costumes stay bright.
static func carnival_dirt() -> Vector2:
	var d: Variant = Data.bal(CARNIVAL_DIRT_KEY, [])
	if d is Array and (d as Array).size() == 2:
		return Vector2(float(d[0]), float(d[1]))
	return DIRT


## Blood on a carnival zombie (balance "carnaval_fantasias.gore"): less
## than on other zombies, so the costumes still read. Same draw, rescaled.
static func carnival_gore() -> Vector2:
	var d: Variant = Data.bal(CARNIVAL_GORE_KEY, [])
	if d is Array and (d as Array).size() == 2:
		return Vector2(float(d[0]), float(d[1]))
	return GORE


## Dresses [param wear] in carnival costume [param outfit]: its pieces
## replace the random ones (colour set -1 = a random set), no jacket goes
## over a costume, and costumes drawn on one body ([constant OUTFIT_SEX])
## set the sex.
static func _carnival_wear(a: Dictionary, wear: Dictionary, outfit: String, rng: RandomNumberGenerator) -> void:
	var sex := str(OUTFIT_SEX.get(outfit, ""))
	if sex != "":
		a["sex"] = sex
		if sex == "f":
			a["beard"] = "none"
	wear.erase("torso_outer")
	for slot: String in OUTFITS[outfit].keys():
		var o: Array = OUTFITS[outfit][slot]
		var gid := str(o[0])
		var v := int(o[1])
		if v < 0:
			v = rng.randi() % maxi(Wardrobe.variants(gid).size(), 1)
		wear[slot] = Wardrobe.entry(gid, v)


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
