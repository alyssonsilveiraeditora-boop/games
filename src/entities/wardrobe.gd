class_name Wardrobe
extends RefCounted
## Clothes, accessories, hair and beards (assets/data/wardrobe.json), and
## the pure functions that turn a look into what [CharacterSprite] draws:
## the body shader's clothing layers and the list of coloured overlays.
##
## A look's "wear" maps a slot to {"g": id, "c": [html colours]}:
## garments (torso, torso_outer, legs, feet, hands) paint the body sheet
## and, when they have a "shell", a clothing shell sheet that gives them
## volume (hood, puffer, wide trousers, trainers; see [method shells]),
## accessories (head, eyes, face, ears, neck, necklace, vest, belt) are
## overlay sheets, decals (arm_upper, arm_lower) are painted on a part.

## Number of part ids (body 0-11 and shell parts 12-15, see the palette shader).
const PARTS := 16
## Part ids (docs/game/asset-contract.md §3.2).
const P_HEAD := 1
const P_FACE := 2
const P_TORSO := 3
const P_HIPS := 7
const P_OUTLINE := 11
## Shell draw order over the body, back to front ("feet_over": boots worn over the trousers).
## "print_<key>" draws that garment's print image (see [method shells]).
const SHELL_ORDER: Array[String] = ["feet", "legs", "print_legs", "feet_over", "torso", "print_torso",
	"torso_outer", "print_torso_outer"]
## Folder of garment print images (a garment's "print" names one).
const PRINT_DIR := "res://assets/sprites/prints/"
## Overlay draw order, back to front, over the body.
const OVERLAY_ORDER: Array[String] = ["belt", "vest", "print_vest", "necklace", "neck", "back", "ears", "beard", "face",
	"hair", "eyes", "head"]
## Overlays drawn on the torso use one sheet per sex.
const TORSO_SLOTS: Array[String] = ["belt", "vest", "print_vest", "necklace", "neck", "back"]
## Garment slots in the order they are painted (later ones win a layer).
const GARMENT_SLOTS: Array[String] = ["torso", "legs", "feet", "hands", "torso_outer"]
## Accessory and decal slots shown on the creation screen.
const ACCESSORY_SLOTS: Array[String] = ["head", "eyes", "face", "ears", "neck", "necklace", "vest", "belt"]
const DECAL_SLOTS: Array[String] = ["arm_upper", "arm_lower"]
## Equipment slots whose item replaces the cosmetic look of a wear slot.
const ITEM_SLOTS: Array[String] = ["torso", "torso_outer", "legs", "feet", "hands", "head", "eyes", "face",
	"ears", "neck", "necklace", "vest", "belt"]

const UNDERWEAR := Color("d9d6cc")
const OUTLINE := Color(0.05, 0.045, 0.04)
## Extra colours a look passes to the palette shader (pattern_colors).
const PATTERN_COLORS := 4
## Cover patterns that use them: 15 dots, 16 patchwork (v0.9 carnival).
const EXTRA_COLOR_PATTERNS: Array[int] = [15, 16]
## Bra band on the female torso when no top is worn (torso v range).
const BRA_V := Vector2(10, 13)
## Grey mixed into hair colour for shaved/faded sub-part 1.
const FADE_MIX := 0.55


static func _w() -> Dictionary:
	return Data.wardrobe


## The definition of garment, accessory or decal [param id] (empty if none).
static func def(id: String) -> Dictionary:
	var w := _w()
	id = resolve(id)
	for sec in ["garments", "accessories", "decals"]:
		var d: Dictionary = w.get(sec, {})
		if d.has(id):
			return d[id]
	return {}


## The id that now stands for [param id]: pieces that were cut (old shoe
## models) map to the one that replaced them, so old saves and items still
## show and wear something. Ids that were not cut come back unchanged.
static func resolve(id: String) -> String:
	return str(_w().get("replaced", {}).get(id, id))


## Colour choices offered for [param slot] on the creation screen:
## {"main": [html], "second": [html]}, or empty when the slot uses its
## garments' own colour sets.
static func palette(slot: String) -> Dictionary:
	return _w().get("palettes", {}).get(slot, {})


## "garment", "accessory" or "decal" for a wear slot ("" if unknown).
static func slot_kind(slot: String) -> String:
	return str(_w().get("slots", {}).get(slot, ""))


## Ids that can be worn in [param slot], in data order: what the creation
## screen offers. Pieces marked "found_only" (the v0.9 carnival costumes)
## are left out unless [param include_found] - they are worn by zombies and
## found in the world, not picked for a new survivor.
static func choices(slot: String, include_found: bool = false) -> Array:
	var kind := slot_kind(slot)
	var sec := str({"garment": "garments", "accessory": "accessories", "decal": "decals"}.get(kind, ""))
	var out := []
	var d: Dictionary = _w().get(sec, {})
	for id in d.keys():
		if str(d[id].get("slot", "")) != slot:
			continue
		if bool(d[id].get("found_only", false)) and not include_found:
			continue
		out.append(id)
	return out


## Colour sets of [param id]: garments [c1, c2], accessories [main, second,
## detail, metal], decals [c].
static func variants(id: String) -> Array:
	var d := def(id)
	if d.has("variants"):
		return d["variants"]
	var cols: Array = d.get("colors", [])
	if d.has("part"):
		var out := []
		for c in cols:
			out.append([c])
		return out
	return cols


## Looks (garment or accessory ids) a found [param item_id] may have: the
## pieces drawn for that item. Empty for items with no designed looks.
static func finds(item_id: String) -> Array:
	return _w().get("finds", {}).get(item_id, [])


## Display name of an item instance's designed look ("" if it has none).
static func look_name(item: Dictionary) -> String:
	var lk: Variant = item.get("look")
	if not lk is Dictionary:
		return ""
	var d := def(str((lk as Dictionary).get("g", "")))
	return Data.l(d["name"]) if d.has("name") else ""


## A wear entry for [param id] in colour set [param v].
static func entry(id: String, v: int = 0) -> Dictionary:
	id = resolve(id)
	var vs := variants(id)
	if vs.is_empty():
		return {"g": id, "c": []}
	return {"g": id, "c": (vs[clampi(v, 0, vs.size() - 1)] as Array).duplicate()}


## Hair style ids ("bald" has no sheet).
static func hair_styles() -> Array:
	return (_w().get("hair", []) as Array).map(func(h: Dictionary) -> String: return str(h["id"]))


## Beard style ids ("none" has no sheet).
static func beard_styles() -> Array:
	return (_w().get("beards", []) as Array).map(func(h: Dictionary) -> String: return str(h["id"]))


## Localised name of a hair or beard style.
static func style_name(kind: String, id: String) -> String:
	for h in _w().get(kind, []):
		if str(h["id"]) == id:
			return Data.l(h.get("name", id))
	return id


## Overlay sheet base name of a hair style ("" for bald).
static func hair_overlay(style: String) -> String:
	return "" if style in ["", "bald", "none"] else "hair_" + style


## Overlay sheet base name of a beard style ("" for none).
static func beard_overlay(style: String) -> String:
	if style in ["", "none"]:
		return ""
	return "beard" if style == "short" else "beard_" + style


## Wear entry for an equipped item: its own look if it has one, else the
## wardrobe's item map with the item's tint as the main colour. Returns
## {"slot": wear slot, "e": entry} or an empty dictionary.
static func item_look(item: Dictionary, equip_slot: String) -> Dictionary:
	if item.is_empty():
		return {}
	var id := str(item.get("id", ""))
	var m: Dictionary = _w().get("items", {}).get(id, {})
	if m.is_empty():
		return {}
	var gid := str(m.get("g", m.get("a", "")))
	var slot := str(def(gid).get("slot", equip_slot))
	if item.has("look") and item["look"] is Dictionary and str(item["look"].get("g", "")) != "":
		var lg := str(item["look"]["g"])
		return {"slot": str(def(lg).get("slot", slot)), "e": (item["look"] as Dictionary).duplicate(true)}
	var e := entry(gid, int(m.get("v", 0)))
	var tint: Variant = Data.item(id).get("clothing", {}).get("tint")
	if m.has("g") and not m.has("v") and tint is String and not (e["c"] as Array).is_empty():
		e["c"][0] = tint
	return {"slot": slot, "e": e}


static func _col(v: Variant, fallback: Color = Color.BLACK) -> Color:
	if v is Color:
		return v
	if v is String:
		if v == "none":
			return Color(0, 0, 0, 0)
		return Color.html(v)
	return fallback


## Body shader parameters for a look: bare colours per part, the inner and
## outer clothing layers and the decals. Pure: depends only on [param app]
## and the wardrobe data.
static func body_params(app: Dictionary) -> Dictionary:
	var skin := _col(app.get("skin"), Color(0.8, 0.62, 0.5))
	var bare := PackedColorArray()
	bare.resize(PARTS)
	bare.fill(skin)
	bare[0] = Color.BLACK
	bare[P_FACE] = skin.darkened(0.6)
	bare[P_HIPS] = _col(app.get("underwear"), UNDERWEAR)
	bare[P_OUTLINE] = OUTLINE
	var p := {"part_colors": bare}
	for k in ["inner_color", "inner_color2", "outer_color", "outer_color2", "decal_color"]:
		var a := PackedColorArray()
		a.resize(PARTS)
		a.fill(Color(0, 0, 0, 0))
		p[k] = a
	for k in ["inner_pattern", "outer_pattern", "decal_rect"]:
		var v := PackedVector4Array()
		v.resize(PARTS)
		v.fill(Vector4(0, 0, -1, 0))
		p[k] = v
	var extra := PackedColorArray()
	extra.resize(PATTERN_COLORS)
	extra.fill(Color(0, 0, 0, 0))
	p["pattern_colors"] = extra
	var wear: Dictionary = app.get("wear", {})
	if str(app.get("sex", "m")) == "f" and not wear.has("torso"):
		p["inner_color"][P_TORSO] = bare[P_HIPS]
		p["inner_pattern"][P_TORSO] = Vector4(0, BRA_V.x, BRA_V.y, 0)
	for slot in GARMENT_SLOTS:
		if not wear.has(slot):
			continue
		var e: Dictionary = wear[slot]
		var g := def(str(e.get("g", "")))
		if g.is_empty() or not g.has("cover"):
			continue
		var cols := _garment_colors(e.get("c", []))
		var force_outer := slot == "torso_outer"
		if _uses_extra_colors(g):
			p["pattern_colors"] = _extra_colors(e.get("c", []))
		for cv: Array in g["cover"]:
			var part := int(cv[0])
			var outer := force_outer or (cv.size() > 5 and int(cv[5]) == 1)
			var a := cols[int(cv[6]) if cv.size() > 6 else 0]
			var b := cols[int(cv[7]) if cv.size() > 7 else 1]
			a.a = 1.0
			var pre := "outer_" if outer else "inner_"
			p[pre + "color"][part] = a
			p[pre + "color2"][part] = b
			p[pre + "pattern"][part] = Vector4(float(cv[3]) if cv.size() > 3 else 0.0, float(cv[1]), float(cv[2]),
				float(cv[4]) if cv.size() > 4 else 0.0)
		# prints: [part, [|u - 8| from, to, v from, to], colour index] on this layer
		for pr: Array in g.get("prints", []):
			var pc := cols[int(pr[2]) if pr.size() > 2 else 1]
			pc.a = 5.0 if force_outer else 4.0
			p["decal_color"][int(pr[0])] = pc
			var rr: Array = pr[1]
			p["decal_rect"][int(pr[0])] = Vector4(rr[0], rr[1], rr[2], rr[3])
	for slot in DECAL_SLOTS:
		if not wear.has(slot):
			continue
		var e2: Dictionary = wear[slot]
		var d := def(str(e2.get("g", "")))
		if d.is_empty():
			continue
		var part2 := int(d.get("part", 0))
		var cols2: Array = e2.get("c", [])
		var dc := _col(cols2[0] if cols2.size() > 0 else null, Color.BLACK)
		dc.a = 1.0
		if bool(d.get("skin", false)):
			dc.a = 3.0 if bool(d.get("ink", false)) else 2.0
		p["decal_color"][part2] = dc
		var r: Array = d.get("rect", [0, 8, 0, 15])
		p["decal_rect"][part2] = Vector4(r[0], r[1], r[2], r[3])
	return p


## True when garment [param g] draws dots or patchwork, the patterns that
## use the look's extra colours.
static func _uses_extra_colors(g: Dictionary) -> bool:
	for cv: Array in g.get("cover", []):
		if cv.size() > 3 and int(cv[3]) in EXTRA_COLOR_PATTERNS:
			return true
	return false


## The extra colours (garment colours 2, 3, 4...) for the dots and patchwork
## patterns; missing ones are transparent (the shader then uses colour 2).
static func _extra_colors(cols: Array) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(PATTERN_COLORS)
	out.fill(Color(0, 0, 0, 0))
	for i in PATTERN_COLORS:
		if i + 2 < cols.size():
			var c := _col(cols[i + 2], Color(0, 0, 0, 0))
			c.a = 1.0
			out[i] = c
	return out


## Colours 0..5 of a garment (missing ones derived from the first).
static func _garment_colors(cols: Array) -> Array[Color]:
	var out: Array[Color] = []
	var c1 := _col(cols[0] if cols.size() > 0 else null, Color.GRAY)
	for i in 6:
		if i < cols.size():
			out.append(_col(cols[i], c1))
		else:
			out.append(c1.darkened(0.3) if i == 1 else c1)
	return out


## The clothing shells a look shows, back to front: each is {"key":
## Wardrobe.SHELL_ORDER key, "slot": wear slot, and either a shell
## ({"sheet", "layer"}) or a print drawn over it ({"sheet": print map sheet,
## "print": print image path}). A shell is: "sheet": sheet base name (+ "_f" for the female body), "layer": 1
## inner / 2 outer (palette shader shell_layer)}. Pure.
static func shells(app: Dictionary) -> Array:
	var wear: Dictionary = app.get("wear", {})
	var female := str(app.get("sex", "m")) == "f"
	var by_key := {}
	for slot in GARMENT_SLOTS:
		if not wear.has(slot):
			continue
		var g := def(str((wear[slot] as Dictionary).get("g", "")))
		var sh := str(g.get("shell", ""))
		if sh == "":
			continue
		var key := slot
		if slot == "feet" and bool(g.get("over_legs", false)):
			key = "feet_over"
		var sfx := "_f" if female else ""
		by_key[key] = {"key": key, "slot": slot, "sheet": "shell_" + sh + sfx,
			"layer": 2 if slot == "torso_outer" else 1}
		var pid := str(g.get("print", ""))
		if pid != "" and slot in ["torso", "torso_outer", "legs"]:
			by_key["print_" + slot] = {"key": "print_" + slot, "slot": slot, "sheet": "print_" + sh + sfx,
				"print": PRINT_DIR + pid + ".png"}
	var out := []
	for k in SHELL_ORDER:
		if by_key.has(k):
			out.append(by_key[k])
	return out


## The overlays a look shows, back to front: each is {"layer": slot name,
## "sheet": sheet base name (with "_f" for torso overlays of the female
## body), "colors": PackedColorArray(8) for the overlay shader, "clip":
## hair clip height code (2.0 = none)}. Pure.
static func overlays(app: Dictionary) -> Array:
	var wear: Dictionary = app.get("wear", {})
	var female := str(app.get("sex", "m")) == "f"
	var by_layer := {}
	var hair_clip := 2.0
	var hide_beard := false
	for slot in ACCESSORY_SLOTS:
		if not wear.has(slot):
			continue
		var e: Dictionary = wear[slot]
		var d := def(str(e.get("g", "")))
		if d.is_empty() or not d.has("overlay"):
			continue
		by_layer[slot] = {"base": str(d["overlay"]), "colors": _sub_colors(e.get("c", []))}
		if str(d.get("print", "")) != "" and OVERLAY_ORDER.has("print_" + slot):
			by_layer["print_" + slot] = {"base": "print_" + str(d["overlay"]), "colors": PackedColorArray(),
				"print": PRINT_DIR + str(d["print"]) + ".png"}
		if d.has("hair_clip"):
			hair_clip = minf(hair_clip, float(d["hair_clip"]))
		hide_beard = hide_beard or bool(d.get("hide_beard", false))
	var hair_c := _col(app.get("hair_color"), Color(0.2, 0.15, 0.1))
	var skin := _col(app.get("skin"), Color(0.8, 0.62, 0.5))
	var hb := hair_overlay(str(app.get("hair", "short")))
	if hb != "" and hair_clip > 0.0:
		by_layer["hair"] = {"base": hb, "colors": _hair_colors(hair_c, skin), "clip": hair_clip}
	var bb := beard_overlay(_beard_style(app))
	if bb != "" and not hide_beard:
		by_layer["beard"] = {"base": bb, "colors": _hair_colors(_col(app.get("beard_color"), hair_c), skin)}
	if bool(app.get("backpack", false)):
		var bc := _col(app.get("backpack_color"), Color(0.3, 0.32, 0.25))
		by_layer["back"] = {"base": "backpack", "colors": _sub_colors([bc, bc.darkened(0.35), bc, Color("6b6b66")])}
	var out := []
	for layer in OVERLAY_ORDER:
		if not by_layer.has(layer):
			continue
		var o: Dictionary = by_layer[layer]
		var sheet := str(o["base"])
		if female and layer in TORSO_SLOTS:
			sheet += "_f"
		var entry_o := {"layer": layer, "sheet": sheet, "colors": o["colors"], "clip": float(o.get("clip", 2.0))}
		if o.has("print"):
			entry_o["print"] = o["print"]
		out.append(entry_o)
	return out


static func _beard_style(app: Dictionary) -> String:
	var b: Variant = app.get("beard", "none")
	if b is bool:
		return "short" if b else "none"
	return str(b)


static func _sub_colors(cols: Array) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(8)
	var main := _col(cols[0] if cols.size() > 0 else null, Color.GRAY)
	for i in 7:
		out[i] = _col(cols[i], main) if i < cols.size() else main
	out[7] = OUTLINE
	return out


static func _hair_colors(c: Color, skin: Color) -> PackedColorArray:
	# sub 0 hair, 1 shaved/faded (hair over skin), 2 ties and beads
	return _sub_colors([c, c.lerp(skin, FADE_MIX), Color("8a7a5a")])
