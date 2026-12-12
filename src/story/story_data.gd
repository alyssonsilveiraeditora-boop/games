class_name StoryData
extends RefCounted
## Read-only access to the story mode's data files in assets/data/story/:
##
## - story_book.json: chapter order, clues and the endings' epilogue cards.
## - story_cast.json: the named characters (name, look, voice notes).
## - story_map.json: the Vale do Turvo map plan (see [StoryMapGen]): roads,
##   landmark buildings and the named places the chapters point at.
## - story_ch_<id>.json: one chapter script each (see [StoryDirector]).
## - story_talk.json: free conversations with the named characters
##   (see [method StoryLogic.pick_talk]).
##
## Positions are world tiles: the map sits at "origin_sector" of the
## 256 x 256-sector world, so a place [x, y] in sector [sx, sy] is at
## (origin + (sx, sy)) * 64 + (x, y).

const DIR := "res://assets/data/story/"

static var _cache: Dictionary = {}


## Drops the cached files (tests that edit data call this).
static func reload() -> void:
	_cache.clear()


static func _file(name: String) -> Dictionary:
	if not _cache.has(name):
		var path := DIR + name
		var doc: Dictionary = {}
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary:
				doc = parsed
			else:
				push_error("StoryData: invalid JSON in " + path)
		_cache[name] = doc
	return _cache[name]


static func book() -> Dictionary:
	return _file("story_book.json")


static func map_plan() -> Dictionary:
	return _file("story_map.json")


static func cast_all() -> Dictionary:
	return _file("story_cast.json").get("cast", {})


## Definition of cast member [param id] ({} when unknown).
static func cast(id: String) -> Dictionary:
	return cast_all().get(id, {})


## Display name of a cast member, or the text of key [param id] for others
## ("player" is the protagonist's own name, given by [param player_name]).
static func speaker_name(id: String, player_name: String = "") -> String:
	if id == "player":
		return player_name
	var c := cast(id)
	if c.is_empty():
		return Data.t(id) if id != "" else ""
	return Data.t(str(c.get("name", id)))


# --- Chapters ------------------------------------------------------------------

static func chapter_ids() -> Array:
	return book().get("chapters", [])


static func chapter(id: String) -> Dictionary:
	return _file("story_ch_%s.json" % id)


## The chapter after [param id], or "" after the last one.
static func next_chapter(id: String) -> String:
	var ids := chapter_ids()
	var i := ids.find(id)
	if i < 0 or i + 1 >= ids.size():
		return ""
	return str(ids[i + 1])


## Free conversations of cast member [param cast_id] in chapter
## [param chapter_id]: {"entries": [...], "idle": [...]} ({} when none).
static func talk(chapter_id: String, cast_id: String) -> Dictionary:
	var t: Dictionary = _file("story_talk.json").get("talk", {})
	return (t.get(chapter_id, {}) as Dictionary).get(cast_id, {})


static func clue(id: String) -> Dictionary:
	return (book().get("clues", {}) as Dictionary).get(id, {})


# --- Map -----------------------------------------------------------------------

## Top-left sector of the story map in the world.
static func origin_sector() -> Vector2i:
	var o: Array = map_plan().get("origin_sector", [122, 122])
	return Vector2i(int(o[0]), int(o[1]))


## The map's sectors (world sector keys).
static func sector_rect() -> Rect2i:
	var s: Array = map_plan().get("size", [12, 12])
	return Rect2i(origin_sector(), Vector2i(int(s[0]), int(s[1])))


## Whether world sector [param k] is part of the story map.
static func in_map(k: Vector2i) -> bool:
	return sector_rect().has_point(k)


## World tile of tile [param local] inside map sector [param sector] (map coords).
static func tile_of(sector: Array, local: Array) -> Vector2i:
	var o := origin_sector()
	return Vector2i((o.x + int(sector[0])) * WorldData.SECTOR + int(local[0]),
		(o.y + int(sector[1])) * WorldData.SECTOR + int(local[1]))


## Landmark building [param id] with its world rect under "world_rect" ({} when unknown).
static func building(id: String) -> Dictionary:
	var b: Dictionary = (map_plan().get("buildings", {}) as Dictionary).get(id, {})
	if b.is_empty():
		return {}
	var out := b.duplicate(true)
	var r: Array = b["rect"]
	out["world_rect"] = Rect2i(tile_of(b["sector"], [r[0], r[1]]), Vector2i(int(r[2]), int(r[3])))
	return out


## World position (tile units, centre of the tile) of place [param id]: a
## point place, or the centre of a landmark building. Vector2.INF if unknown.
static func place_pos(id: String) -> Vector2:
	var p: Dictionary = (map_plan().get("places", {}) as Dictionary).get(id, {})
	if not p.is_empty():
		return Vector2(tile_of(p["sector"], p["at"])) + Vector2(0.5, 0.5)
	var b := building(id)
	if not b.is_empty():
		var r: Rect2i = b["world_rect"]
		return Vector2(r.position) + Vector2(r.size) * 0.5
	return Vector2.INF


## Area of place [param id] (a building's footprint); no area for points.
static func place_rect(id: String) -> Rect2:
	var b := building(id)
	if b.is_empty():
		return Rect2()
	var r: Rect2i = b["world_rect"]
	return Rect2(r.position, r.size)


## World positions of a named route in the map plan (the trio's drive).
static func route(id: String) -> Array:
	var out: Array = []
	var plan := map_plan()
	# The map stores routes as "<id>_route" (e.g. "trio_route"); chapters
	# name them by the short id ("route:trio:1").
	var key := id if plan.has(id) else id + "_route"
	for p: Dictionary in plan.get(key, []):
		out.append(Vector2(tile_of(p["sector"], p["at"])) + Vector2(0.5, 0.5))
	return out


static func place_ids() -> Array:
	var ids: Array = (map_plan().get("places", {}) as Dictionary).keys()
	ids.append_array((map_plan().get("buildings", {}) as Dictionary).keys())
	return ids
