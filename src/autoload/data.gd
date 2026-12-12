extends Node
## Data registry: loads every JSON definition file and sprite metadata once,
## exposes typed lookups and localisation helpers.
##
## Usage:
## [codeblock]
## var def := Data.item("canned_beans")
## var label := Data.item_name("canned_beans")
## var txt := Data.t("menu.new_game")
## [/codeblock]

const DATA_DIR := "res://assets/data/"
const SPRITE_DIR := "res://assets/sprites/"

var locale: String = "pt_BR"

var items: Dictionary = {}
var loot_tables: Dictionary = {}
var recipes: Array = []
var recipes_by_id: Dictionary = {}
var professions: Array = []
var professions_by_id: Dictionary = {}
var traits: Array = []
var traits_by_id: Dictionary = {}
var memory_arcs: Array = []
var memory_fragments: Dictionary = {}
var modes: Dictionary = {}
var balance: Dictionary = {}
var buildables: Array = []
var buildables_by_id: Dictionary = {}
var achievements: Array = []
## Item catalog extras (assets/data/catalog.json): places, methods, tag uses.
var catalog: Dictionary = {}
## Safe-zone survivors: trade prices, missions, names and roles (npcs.json).
var npcs: Dictionary = {}
## Upper floors and basements: which building types have them, their rooms
## and where the pocket levels live (levels.json).
var levels: Dictionary = {}
var strings: Dictionary = {}

var floors_meta: Dictionary = {}
var walls_meta: Dictionary = {}
var roofs_meta: Dictionary = {}
var props_meta: Dictionary = {}
var vehicles_meta: Dictionary = {}
var item_icons_meta: Dictionary = {}
var status_icons_meta: Dictionary = {}
var chars_meta: Dictionary = {}
## Clothes, accessories, hair and starting looks (assets/data/wardrobe.json).
var wardrobe: Dictionary = {}
var weapons_meta: Dictionary = {}
var audio_meta: Dictionary = {}
## HD sprite manifest (assets/sprites/hd.json): {"scale": 2, "dirs": [...]}.
## PNGs under those folders hold `scale` texels per logical pixel; every JSON
## rect, anchor and size stays in logical pixels.
var hd_meta: Dictionary = {}

## Names of tags present on at least one item (filled on load).
var item_tags: Dictionary = {}
var load_errors: PackedStringArray = []

var _tex_cache: Dictionary = {}
var _loaded := false


func _ready() -> void:
	load_all()


## Loads (or reloads) every data file. Safe to call multiple times.
func load_all() -> void:
	load_errors.clear()
	items.clear()
	item_tags.clear()
	for it: Dictionary in _family_list("items", "items"):
		items[it["id"]] = it
		for tag in it.get("tags", []):
			item_tags[tag] = true
	loot_tables = _family_loot()
	recipes = _family_list("recipes", "recipes")
	recipes_by_id = _index(recipes)
	professions = _read_json(DATA_DIR + "professions.json").get("professions", [])
	professions_by_id = _index(professions)
	traits = _read_json(DATA_DIR + "traits.json").get("traits", [])
	traits_by_id = _index(traits)
	memory_arcs = _read_json(DATA_DIR + "memories.json").get("arcs", [])
	memory_fragments.clear()
	for arc in memory_arcs:
		for frag in arc.get("fragments", []):
			frag["arc"] = arc["id"]
			memory_fragments[frag["id"]] = frag
	modes = _read_json(DATA_DIR + "modes.json").get("modes", {})
	balance = _family_balance()
	buildables = _family_list("buildables", "buildables")
	buildables_by_id = _index(buildables)
	achievements = _read_json(DATA_DIR + "achievements.json").get("achievements", [])
	catalog = _family_catalog()
	npcs = _read_json(DATA_DIR + "npcs.json")
	levels = _read_json(DATA_DIR + "levels.json")
	wardrobe = _read_json(DATA_DIR + "wardrobe.json")
	strings = {}
	_load_strings("res://assets/i18n/")

	floors_meta = _read_json(SPRITE_DIR + "env/floors.json", true)
	walls_meta = _read_json(SPRITE_DIR + "env/walls.json", true)
	roofs_meta = _read_json(SPRITE_DIR + "env/roofs.json", true)
	props_meta = _read_json(SPRITE_DIR + "env/props.json", true).get("props", {})
	vehicles_meta = _read_json(SPRITE_DIR + "env/vehicles.json", true)
	item_icons_meta = _read_json(SPRITE_DIR + "items/items.json", true)
	status_icons_meta = _read_json(SPRITE_DIR + "ui/status.json", true)
	chars_meta = _read_json(SPRITE_DIR + "characters/characters.json", true)
	weapons_meta = _read_json(SPRITE_DIR + "weapons/weapons.json", true)
	audio_meta = _read_json("res://assets/audio/audio.json", true)
	hd_meta = _read_json(SPRITE_DIR + "hd.json", true)
	_tex_cache.clear()
	_loaded = true


## The files of one data family: [param base].json first, then every
## [param base]_*.json in name order (items_br.json, items_extra.json...).
## Lets several authors own separate files of the same kind without
## editing one shared file; the validator reads the same families.
func family_files(base: String) -> PackedStringArray:
	var out := PackedStringArray([base + ".json"])
	var extra: Array = []
	for f in DirAccess.get_files_at(DATA_DIR):
		if f.begins_with(base + "_") and f.ends_with(".json"):
			extra.append(f)
	extra.sort()
	for f: String in extra:
		out.append(f)
	return out


## Concatenates the [param key] arrays of every file in a family.
func _family_list(base: String, key: String) -> Array:
	var out: Array = []
	for f in family_files(base):
		out.append_array(_read_json(DATA_DIR + f, f != base + ".json").get(key, []))
	return out


## loot.json plus loot_*.json: "tables" adds new tables, "extend" appends
## entries to a table an earlier file defined.
func _family_loot() -> Dictionary:
	var tables: Dictionary = {}
	for f in family_files("loot"):
		merge_loot_doc(tables, _read_json(DATA_DIR + f, f != "loot.json"), f, load_errors)
	return tables


## Adds one loot file to [param tables]: its "tables" must be new, its
## "extend" entries go to the end of tables defined earlier. Problems are
## appended to [param errors] (static so tests can feed it plain data).
static func merge_loot_doc(tables: Dictionary, doc: Dictionary, src: String,
		errors: PackedStringArray) -> void:
	for tid: String in doc.get("tables", {}):
		if tables.has(tid):
			errors.append("%s: loot table '%s' already defined" % [src, tid])
			continue
		tables[tid] = doc["tables"][tid]
	for tid: String in doc.get("extend", {}):
		if not tables.has(tid):
			errors.append("%s: extends unknown loot table '%s'" % [src, tid])
			continue
		var t: Dictionary = tables[tid]
		var entries: Array = t.get("entries", []).duplicate()
		entries.append_array(doc["extend"][tid])
		t["entries"] = entries


## balance.json deep-merged with balance_*.json. Extra files may only add
## keys: a value that is already set is kept and reported.
func _family_balance() -> Dictionary:
	var out: Dictionary = {}
	for f in family_files("balance"):
		merge_new_keys(out, _read_json(DATA_DIR + f, f != "balance.json"), f, load_errors)
	return out


## Deep-merges [param add] into [param into], adding keys only: a value
## that is already set stays and is reported in [param errors].
static func merge_new_keys(into: Dictionary, add: Dictionary, src: String,
		errors: PackedStringArray) -> void:
	for k: String in add:
		if not into.has(k):
			into[k] = add[k]
		elif into[k] is Dictionary and add[k] is Dictionary:
			merge_new_keys(into[k], add[k], src, errors)
		elif k != "_doc":
			errors.append("%s: '%s' is already set" % [src, k])


## catalog.json plus catalog_*.json: new places, "places_extend" (more
## tables for an existing place), methods, extra_sources, tag_uses and
## unused_tables.
func _family_catalog() -> Dictionary:
	var out := _read_json(DATA_DIR + "catalog.json")
	var files := family_files("catalog")
	for i in range(1, files.size()):
		var doc := _read_json(DATA_DIR + files[i], true)
		for key: String in ["places", "methods", "extra_sources", "tag_uses"]:
			var d: Dictionary = out.get(key, {})
			for k: String in doc.get(key, {}):
				if d.has(k):
					load_errors.append("%s: %s '%s' already defined" % [files[i], key, k])
				else:
					d[k] = doc[key][k]
			out[key] = d
		for pid: String in doc.get("places_extend", {}):
			var place: Dictionary = out.get("places", {}).get(pid, {})
			if place.is_empty():
				load_errors.append("%s: extends unknown place '%s'" % [files[i], pid])
				continue
			var tabs: Array = place.get("tables", []).duplicate()
			tabs.append_array(doc["places_extend"][pid])
			place["tables"] = tabs
		var unused: Array = out.get("unused_tables", []).duplicate()
		unused.append_array(doc.get("unused_tables", []))
		out["unused_tables"] = unused
	return out


## Merges every *.json in [param dir] into [member strings] (alphabetical
## order; later files override earlier keys). Lets several authors own
## separate string tables (strings_menu.json, strings_game.json...).
func _load_strings(dir: String) -> void:
	var files: Array = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".json"):
			files.append(f)
	files.sort()
	for f in files:
		var doc := _read_json(dir + str(f))
		for k in doc.keys():
			strings[k] = doc[k]


func _index(arr: Array) -> Dictionary:
	var d := {}
	for e in arr:
		d[e["id"]] = e
	return d


func _read_json(path: String, optional: bool = false) -> Dictionary:
	if not FileAccess.file_exists(path):
		if not optional:
			load_errors.append("missing " + path)
		return {}
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		load_errors.append("invalid json " + path)
		push_error("Data: invalid JSON in " + path)
		return {}
	return parsed


# --- Localisation ----------------------------------------------------------

## Returns the UI string for [param key] in the current locale, formatting
## optional [param args] with String.format ({0}, {1}...).
func t(key: String, args: Array = []) -> String:
	var entry: Variant = strings.get(key)
	var s := key
	if entry is Dictionary:
		s = entry.get(locale, entry.get("en", key))
	if args.size() > 0:
		s = s.format(args)
	return s


## Picks the current-locale text from an i18n dictionary {"en": .., "pt_BR": ..}.
func l(d: Variant) -> String:
	if d is Dictionary:
		return d.get(locale, d.get("en", ""))
	if d is String:
		return d
	return ""


# --- Items -----------------------------------------------------------------

## Item definition dictionary, or an empty dictionary for unknown ids.
func item(id: String) -> Dictionary:
	return items.get(id, {})


func item_name(id: String) -> String:
	var d := item(id)
	if d.is_empty():
		return id
	return l(d.get("name", id))


func item_has_tag(id: String, tag: String) -> bool:
	return tag in item(id).get("tags", [])


func item_weight(id: String) -> float:
	return float(item(id).get("weight", 0.1))


## Balance value lookup with dotted path, e.g. bal("needs.hunger_per_hour", 3.0).
func bal(path: String, default: Variant = 0.0) -> Variant:
	var node: Variant = balance
	for part in path.split("."):
		if node is Dictionary and node.has(part):
			node = node[part]
		else:
			return default
	return node


# --- Textures --------------------------------------------------------------

## Cached texture load. Returns null when the file does not exist.
## An HD texture (see [member hd_meta]) comes back at its logical size: it
## draws exactly where the 1x art did, with [method hd_scale] texels per pixel.
func tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
		var sc := hd_scale(path)
		if t != null and sc > 1:
			t = hd_texture(t, sc)
	_tex_cache[path] = t
	return t


## Texels per logical pixel of the sprite at [param path] (1 = classic art).
func hd_scale(path: String) -> int:
	var sc := int(hd_meta.get("scale", 1))
	if sc <= 1 or not path.begins_with(SPRITE_DIR):
		return 1
	var rel := path.substr(SPRITE_DIR.length())
	for d in hd_meta.get("dirs", []):
		if rel.begins_with(str(d)):
			return sc
	return 1


## [param t] shown at 1/[param sc] of its texel size ([HDTexture]: no copy,
## the import's compression and mipmaps are kept). Returns [param t] when its
## size is not a multiple of [param sc].
static func hd_texture(t: Texture2D, sc: int) -> Texture2D:
	if t.get_width() % sc != 0 or t.get_height() % sc != 0:
		push_warning("HD texture with a size that is not a multiple of %d" % sc)
		return t
	return HDTexture.new(t, sc)


## AtlasTexture for an item icon (32x32) or null.
func item_icon(id: String) -> Texture2D:
	var key := "icon:" + id
	if _tex_cache.has(key):
		return _tex_cache[key]
	var atlas := tex(SPRITE_DIR + "items/items.png")
	var frames: Dictionary = item_icons_meta.get("frames", {})
	var result: Texture2D = null
	if atlas and frames.has(id):
		result = _atlas_frame(atlas, int(frames[id]), item_icons_meta)
	_tex_cache[key] = result
	return result


## Status ids that share another status's icon.
const STATUS_ALIASES := {"anxiety": "stress", "fatigue": "tired"}

## AtlasTexture for a status/HUD icon (24x24) or null.
func status_icon(id: String) -> Texture2D:
	var key := "status:" + id
	if _tex_cache.has(key):
		return _tex_cache[key]
	var atlas := tex(SPRITE_DIR + "ui/status.png")
	var frames: Dictionary = status_icons_meta.get("frames", {})
	var result: Texture2D = null
	var fid := id if frames.has(id) else str(STATUS_ALIASES.get(id, id))
	if atlas and frames.has(fid):
		result = _atlas_frame(atlas, int(frames[fid]), status_icons_meta)
	_tex_cache[key] = result
	return result


func _atlas_frame(atlas: Texture2D, index: int, meta: Dictionary) -> AtlasTexture:
	var fs: Array = meta.get("frame_size", [32, 32])
	var cols := int(meta.get("columns", 16))
	var at := AtlasTexture.new()
	at.atlas = atlas
	at.region = Rect2((index % cols) * fs[0], (index / cols) * fs[1], fs[0], fs[1])
	return at


## Region rect for frame [param index] of a grid atlas described by [param meta].
static func grid_rect(index: int, meta: Dictionary) -> Rect2:
	var fs: Array = meta.get("frame_size", [64, 32])
	var cols := int(meta.get("columns", 8))
	return Rect2((index % cols) * fs[0], (index / cols) * fs[1], fs[0], fs[1])
