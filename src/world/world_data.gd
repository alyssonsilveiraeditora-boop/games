class_name WorldData
extends RefCounted
## The persistent world: a [constant SIZE] x [constant SIZE]-tile map (about
## 16 km per side) split into [constant SECTOR] x [constant SECTOR]-tile
## sectors. A sector is generated the first time the player comes near it
## (see [SectorGen] and [SectorStreamer]) and is then streamed in and out:
## only sectors around the player are "loaded" and hold tile arrays; every
## other generated sector lives as a compressed record in [member cold].
##
## Tiles are 1x1 m and coordinates are global. Walls, doors, windows and
## fences live on tile EDGES: the north edge of tile (x, y) separates
## (x, y-1) from (x, y); the west edge separates (x-1, y) from (x, y). Edge
## value = material index (bits 0-7, 0 = no edge) | kind << 8.
## [method idx] and [method edge_key] are global, so the dictionaries keyed by
## them (doors, windows, obj_at, ground, decals, fires) hold the entries of
## loaded sectors only; [member buildings] is global and never unloaded.
##
## Reading a tile of an unloaded sector is safe: it reads as solid, roofless
## floor 0, and [method in_bounds] returns false.

const CHUNK := 16
const SECTOR := 64
const SECTOR_SHIFT := 6
const SECTOR_MASK := 63
const SECTOR_TILES := 4096
const SECTORS := 256
const SIZE := 16384
const SIZE_SHIFT := 14
const SIZE_MASK := 16383
## Sector key of the hand-made town placed in the middle of the world
## (it covers 3 x 3 sectors starting here).
const TOWN_SECTOR := Vector2i(127, 127)
const RECORD_VERSION := 1

enum Kind { WALL = 0, WINDOW = 1, DOOR = 2, DOORWAY = 3, FENCE = 4, GATE = 5 }
enum Side { N = 0, W = 1 }
enum Zone { NONE, RESIDENTIAL, COMMERCIAL, INDUSTRIAL, CIVIC, FARM, FOREST, PARK, WATER, ROAD }


## Tile arrays of one loaded sector (4096 tiles, local index (ly << 6) | lx).
class Sector:
	extends RefCounted
	var key: Vector2i
	var floor: PackedInt32Array
	var edge_n: PackedInt32Array
	var edge_w: PackedInt32Array
	var roof: PackedByteArray
	var building: PackedInt32Array
	var zone: PackedByteArray
	var solid: PackedByteArray
	## oid -> true for objects whose origin tile lies in this sector.
	var oids: Dictionary = {}

	func _init(k: Vector2i) -> void:
		key = k
		floor = PackedInt32Array()
		floor.resize(4096)
		edge_n = PackedInt32Array()
		edge_n.resize(4096)
		edge_w = PackedInt32Array()
		edge_w.resize(4096)
		roof = PackedByteArray()
		roof.resize(4096)
		building = PackedInt32Array()
		building.resize(4096)
		zone = PackedByteArray()
		zone.resize(4096)
		solid = PackedByteArray()
		solid.resize(4096)


var w: int = SIZE
var h: int = SIZE
## Vector2i -> [WorldData.Sector] for loaded sectors.
var sectors: Dictionary = {}
## Vector2i -> PackedByteArray: compressed record of a generated sector that
## is not loaded (see [method encode_record]).
var cold: Dictionary = {}
## Vector2i -> record of an unloaded sector not compressed yet (see
## [method compress_pending]); counts as cold everywhere.
var cold_raw: Dictionary = {}
## Vector2i -> true for every sector that has been generated.
var generated: Dictionary = {}
## Vector2i -> PackedByteArray(4096) map fog per sector (1 = seen).
var explored: Dictionary = {}
## Vector2i -> PackedByteArray(4096) map colour class per tile (see [method map_class]).
var map_pixels: Dictionary = {}

var palette_floor: PackedStringArray = PackedStringArray([""])
var palette_wall: PackedStringArray = PackedStringArray([""])
var palette_roof: PackedStringArray = PackedStringArray([""])

## edge_key -> {open, locked, hp, max_hp, barricade, barricade_hp, style, key_id}
var doors: Dictionary = {}
## edge_key -> {state: "closed"|"open"|"broken", barricade, barricade_hp, hp}
var windows: Dictionary = {}
## oid -> object dictionary (see [method add_object])
var objects: Dictionary = {}
## tile index -> Array of oids whose footprint covers the tile
var obj_at: Dictionary = {}
## tile index -> Array of item dictionaries lying on the ground
var ground: Dictionary = {}
## tile index -> Array of [decal_type, variant]
var decals: Dictionary = {}
var corpses: Array = []
## tile index -> {"t": hours of fuel left} (see FireSystem)
var fires: Dictionary = {}
var vehicles: Array = []
## Array of {id, type, rect: [x, y, w, h], alarm: bool, alarm_done: bool, name}
## indexed by id - 1. Global: buildings of unloaded sectors stay listed.
var buildings: Array = []
var next_oid: int = 1
var next_vid: int = 1
var spawn_point := Vector2(10, 10)
## Levels of buildings (see [Levels]): slot -> [code][base building id,
## level][/code], in the order they were first visited.
var pockets: Array = []
## "base_bid:level" -> pocket slot.
var pocket_slot: Dictionary = {}

var _floor_lookup: Dictionary = {}
var _wall_lookup: Dictionary = {}
var _roof_lookup: Dictionary = {}
var _floor_water := PackedByteArray([0])
var _cs: Sector = null
var _csx := -1000000
var _csy := -1000000
var _ex_key := Vector2i(-1, -1)
var _ex_arr := PackedByteArray()


func idx(x: int, y: int) -> int:
	return y * SIZE + x


## Tile coordinates of a global tile index.
static func tile_of(i: int) -> Vector2i:
	return Vector2i(i & SIZE_MASK, i >> SIZE_SHIFT)


## The loaded sector containing tile (x, y), or null.
func sector_at(x: int, y: int) -> Sector:
	var sx := x >> SECTOR_SHIFT
	var sy := y >> SECTOR_SHIFT
	if sx == _csx and sy == _csy:
		return _cs
	_csx = sx
	_csy = sy
	_cs = sectors.get(Vector2i(sx, sy))
	return _cs


static func sector_key(x: int, y: int) -> Vector2i:
	return Vector2i(x >> SECTOR_SHIFT, y >> SECTOR_SHIFT)


static func sector_rect(k: Vector2i) -> Rect2i:
	return Rect2i(k.x * SECTOR, k.y * SECTOR, SECTOR, SECTOR)


func is_sector_loaded(k: Vector2i) -> bool:
	return sectors.has(k)


func _invalidate_cache() -> void:
	_csx = -1000000
	_csy = -1000000
	_cs = null


## True when (x, y) is inside the world AND its sector is loaded.
func in_bounds(x: int, y: int) -> bool:
	return sector_at(x, y) != null


## Unique key for the edge on [param side] of tile (x, y).
func edge_key(side: int, x: int, y: int) -> int:
	return (y * SIZE + x) * 2 + side


func key_to_edge(key: int) -> Vector3i:
	var i := key >> 1
	return Vector3i(i & SIZE_MASK, i >> SIZE_SHIFT, key & 1)


# --- Palettes --------------------------------------------------------------

func _pal(pal: PackedStringArray, lookup: Dictionary, name: String) -> int:
	if lookup.is_empty():
		for i in pal.size():
			lookup[pal[i]] = i
	if lookup.has(name):
		return lookup[name]
	pal.append(name)
	lookup[name] = pal.size() - 1
	return pal.size() - 1


func floor_id(name: String) -> int:
	var id := _pal(palette_floor, _floor_lookup, name)
	if id >= _floor_water.size():
		_sync_water()
	return id


func wall_id(name: String) -> int:
	return _pal(palette_wall, _wall_lookup, name)


func roof_id(name: String) -> int:
	return _pal(palette_roof, _roof_lookup, name)


func _sync_water() -> void:
	_floor_water.resize(palette_floor.size())
	for i in palette_floor.size():
		var n := palette_floor[i]
		# 1 water (blocks, fishable), 2 void around a building level (blocks).
		_floor_water[i] = 1 if n.begins_with("water") else (2 if n == PocketGen.VOID else 0)


# --- Tiles -----------------------------------------------------------------

## Floor palette id at (x, y) (0 when unloaded).
func floor_at(x: int, y: int) -> int:
	var s := sector_at(x, y)
	if s == null:
		return 0
	return s.floor[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]


func floor_name_at(x: int, y: int) -> String:
	return palette_floor[floor_at(x, y)]


## 1 when a solid object covers the tile or its sector is unloaded.
func solid_at(x: int, y: int) -> int:
	var s := sector_at(x, y)
	if s == null:
		return 1
	return s.solid[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]


## Roof palette id at (x, y) (0 = open sky).
func roof_at(x: int, y: int) -> int:
	var s := sector_at(x, y)
	if s == null:
		return 0
	return s.roof[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]


## Sets the roof of a loaded tile by roof name ("" = open sky).
func set_roof(x: int, y: int, name: String) -> void:
	var s := sector_at(x, y)
	if s != null:
		s.roof[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] = 0 if name == "" else roof_id(name)


## Roof name at (x, y) ("" = open sky).
func roof_name_at(x: int, y: int) -> String:
	return palette_roof[roof_at(x, y)]


## Sets the building id of a loaded tile (0 = outside).
func set_building(x: int, y: int, bid: int) -> void:
	var s := sector_at(x, y)
	if s != null:
		s.building[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] = bid


## Adds a building record (global list) and returns its 1-based id. Used for
## structures made at runtime such as the player's own base.
func add_building(type: String, rect: Rect2i, extra: Dictionary = {}) -> int:
	var bid := buildings.size() + 1
	var b := {"id": bid, "type": type, "rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"alarm": false, "alarm_done": false}
	b.merge(extra)
	buildings.append(b)
	return bid


## [enum Zone] at (x, y).
func zone_at(x: int, y: int) -> int:
	var s := sector_at(x, y)
	if s == null:
		return Zone.NONE
	return s.zone[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]


## Building id at a tile (0 = outside any building).
func building_at(x: int, y: int) -> int:
	var s := sector_at(x, y)
	if s == null:
		return 0
	return s.building[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]


## Building record by id, or an empty dictionary.
func building_info(bid: int) -> Dictionary:
	if bid <= 0 or bid > buildings.size():
		return {}
	return buildings[bid - 1]


## True when a character can stand on the tile (loaded, no solid prop, not water).
func walkable(x: int, y: int) -> bool:
	var s := sector_at(x, y)
	if s == null:
		return false
	var l := ((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)
	return s.solid[l] == 0 and _floor_water[s.floor[l]] == 0


func set_floor(x: int, y: int, name: String) -> void:
	var s := sector_at(x, y)
	if s != null:
		s.floor[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] = floor_id(name)


func fill_floor(r: Rect2i, name: String) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			set_floor(x, y, name)


func set_zone(x: int, y: int, z: int) -> void:
	var s := sector_at(x, y)
	if s != null:
		s.zone[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] = z


func fill_zone(r: Rect2i, z: int) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			set_zone(x, y, z)


## True when the floor itself blocks walking: water, or the void around a
## building level above or below the street.
func floor_blocks(x: int, y: int) -> bool:
	var s := sector_at(x, y)
	if s == null:
		return false
	return _floor_water[s.floor[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]] != 0


## True when the tile is walkable water (lakes): blocks walking.
func is_water(x: int, y: int) -> bool:
	var s := sector_at(x, y)
	if s == null:
		return false
	return _floor_water[s.floor[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)]] == 1


# --- Edges -----------------------------------------------------------------

## Sets an edge. [param material] "" clears it.
func set_edge(side: int, x: int, y: int, material: String, kind: int = Kind.WALL) -> void:
	var s := sector_at(x, y)
	if s == null:
		return
	var v := 0
	if material != "":
		v = wall_id(material) | (kind << 8)
	var l := ((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)
	if side == Side.N:
		s.edge_n[l] = v
	else:
		s.edge_w[l] = v
	var k := edge_key(side, x, y)
	if kind != Kind.DOOR and kind != Kind.GATE:
		doors.erase(k)
	if kind != Kind.WINDOW:
		windows.erase(k)


func edge_value(side: int, x: int, y: int) -> int:
	var s := sector_at(x, y)
	if s == null:
		return 0
	var l := ((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)
	return s.edge_n[l] if side == Side.N else s.edge_w[l]


func edge_material(side: int, x: int, y: int) -> String:
	return palette_wall[edge_value(side, x, y) & 0xFF]


func edge_kind(side: int, x: int, y: int) -> int:
	return (edge_value(side, x, y) >> 8) & 0xF


func has_edge(side: int, x: int, y: int) -> bool:
	return (edge_value(side, x, y) & 0xFF) != 0


## Places a door on an edge.
func add_door(side: int, x: int, y: int, material: String, style: String, locked: bool = false, hp: float = 60.0) -> void:
	set_edge(side, x, y, material, Kind.DOOR)
	doors[edge_key(side, x, y)] = {"open": false, "locked": locked, "hp": hp, "max_hp": hp,
		"barricade": 0, "barricade_hp": 0.0, "style": style, "key_id": 0}


## Places a window on an edge.
func add_window(side: int, x: int, y: int, material: String, hp: float = 12.0) -> void:
	set_edge(side, x, y, material, Kind.WINDOW)
	windows[edge_key(side, x, y)] = {"state": "closed", "barricade": 0, "barricade_hp": 0.0, "hp": hp}


## Whether the edge stops a walking character.
func edge_blocks_move(side: int, x: int, y: int) -> bool:
	var v := edge_value(side, x, y)
	if (v & 0xFF) == 0:
		return false
	match (v >> 8) & 0xF:
		Kind.DOORWAY:
			return false
		Kind.DOOR, Kind.GATE:
			var d: Dictionary = doors.get(edge_key(side, x, y), {})
			return not bool(d.get("open", false)) or int(d.get("barricade", 0)) > 0
	return true


## Whether the edge blocks line of sight.
func edge_blocks_sight(side: int, x: int, y: int) -> bool:
	var v := edge_value(side, x, y)
	if (v & 0xFF) == 0:
		return false
	match (v >> 8) & 0xF:
		Kind.WALL:
			return true
		Kind.WINDOW:
			var wi: Dictionary = windows.get(edge_key(side, x, y), {})
			return int(wi.get("barricade", 0)) >= 3
		Kind.DOOR:
			var d: Dictionary = doors.get(edge_key(side, x, y), {})
			return not bool(d.get("open", false)) or int(d.get("barricade", 0)) >= 2
	return false


## Whether a zombie can (eventually) pass the edge by breaking or climbing it.
func edge_zombie_passable(side: int, x: int, y: int) -> bool:
	var v := edge_value(side, x, y)
	if (v & 0xFF) == 0:
		return true
	return ((v >> 8) & 0xF) != Kind.WALL


## Returns [side, x, y] of the edge crossed when stepping orthogonally from
## (x, y) by (dx, dy), or an empty array for diagonal steps.
static func crossing_edge(x: int, y: int, dx: int, dy: int) -> Array:
	if dx == 1 and dy == 0:
		return [Side.W, x + 1, y]
	if dx == -1 and dy == 0:
		return [Side.W, x, y]
	if dx == 0 and dy == 1:
		return [Side.N, x, y + 1]
	if dx == 0 and dy == -1:
		return [Side.N, x, y]
	return []


## True when a character can walk from (x, y) to the orthogonal neighbour.
func can_step(x: int, y: int, dx: int, dy: int) -> bool:
	if not walkable(x + dx, y + dy):
		return false
	var e := crossing_edge(x, y, dx, dy)
	return not edge_blocks_move(e[0], e[1], e[2])


# --- Objects ---------------------------------------------------------------

## Adds a prop/object and indexes its footprint. Returns its oid.
## [param def] keys: type (prop name), x, y, rot, fw, fh, solid, cont (container dict or null), hp, data.
func add_object(def: Dictionary) -> int:
	var oid := next_oid
	next_oid += 1
	var o := def.duplicate(true)
	o["oid"] = oid
	if not o.has("rot"):
		o["rot"] = 0
	if not o.has("fw"):
		o["fw"] = 1
	if not o.has("fh"):
		o["fh"] = 1
	if not o.has("solid"):
		o["solid"] = true
	_insert_object(o)
	return oid


func _insert_object(o: Dictionary) -> void:
	var oid := int(o["oid"])
	objects[oid] = o
	var s := sector_at(int(o["x"]), int(o["y"]))
	if s != null:
		s.oids[oid] = true
	_index_object(o, true)


## Adds or removes [param o]'s footprint from [member obj_at] and the solid
## map; only tiles of loaded sectors (and inside [param clip], when given)
## are touched.
func _index_object(o: Dictionary, add: bool, clip: Rect2i = Rect2i()) -> void:
	var clipped := clip.size.x > 0
	for yy in range(int(o["y"]), int(o["y"]) + int(o["fh"])):
		for xx in range(int(o["x"]), int(o["x"]) + int(o["fw"])):
			if clipped and not clip.has_point(Vector2i(xx, yy)):
				continue
			var s := sector_at(xx, yy)
			if s == null:
				continue
			var i := idx(xx, yy)
			var arr: Array = obj_at.get(i, [])
			if add:
				if not arr.has(o["oid"]):
					arr.append(o["oid"])
				obj_at[i] = arr
			else:
				arr.erase(o["oid"])
				if arr.is_empty():
					obj_at.erase(i)
			_recompute_solid(s, xx, yy)


func _recompute_solid(s: Sector, x: int, y: int) -> void:
	var v := 0
	for oid in obj_at.get(idx(x, y), []):
		if bool(objects[oid].get("solid", true)):
			v = 1
			break
	s.solid[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] = v


func remove_object(oid: int) -> void:
	var o: Dictionary = objects.get(oid, {})
	if o.is_empty():
		return
	_index_object(o, false)
	var s := sector_at(int(o["x"]), int(o["y"]))
	if s != null:
		s.oids.erase(oid)
	objects.erase(oid)


## Moves an existing object (furniture can be relocated by the player).
func move_object(oid: int, nx: int, ny: int, rot: int = -1) -> void:
	var o: Dictionary = objects.get(oid, {})
	if o.is_empty():
		return
	_index_object(o, false)
	var old_s := sector_at(int(o["x"]), int(o["y"]))
	if old_s != null:
		old_s.oids.erase(oid)
	o["x"] = nx
	o["y"] = ny
	if rot >= 0:
		if (rot - int(o["rot"])) % 2 != 0:
			var t: int = o["fw"]
			o["fw"] = o["fh"]
			o["fh"] = t
		o["rot"] = rot
	var new_s := sector_at(nx, ny)
	if new_s != null:
		new_s.oids[oid] = true
	_index_object(o, true)


func objects_at(x: int, y: int) -> Array:
	var out: Array = []
	for oid in obj_at.get(idx(x, y), []):
		out.append(objects[oid])
	return out


func chunk_of(x: int, y: int) -> Vector2i:
	return Vector2i(x >> 4, y >> 4)


func chunks_x() -> int:
	return SIZE / CHUNK


func chunks_y() -> int:
	return SIZE / CHUNK


# --- Map fog, ground items & decals ----------------------------------------

## Marks a disc of radius [param r] tiles around (cx, cy) as explored (map fog).
func mark_explored(cx: int, cy: int, r: int) -> void:
	var r2 := r * r
	for y in range(maxi(cy - r, 0), mini(cy + r + 1, SIZE)):
		for x in range(maxi(cx - r, 0), mini(cx + r + 1, SIZE)):
			if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r2:
				_explored_arr(Vector2i(x >> SECTOR_SHIFT, y >> SECTOR_SHIFT))[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] = 1


func _explored_arr(k: Vector2i) -> PackedByteArray:
	if k != _ex_key:
		if not explored.has(k):
			var a := PackedByteArray()
			a.resize(SECTOR_TILES)
			explored[k] = a
		_ex_key = k
		_ex_arr = explored[k]
	return _ex_arr


func is_explored(x: int, y: int) -> bool:
	var a: Variant = explored.get(Vector2i(x >> SECTOR_SHIFT, y >> SECTOR_SHIFT))
	if a == null:
		return false
	return (a as PackedByteArray)[((y & SECTOR_MASK) << SECTOR_SHIFT) | (x & SECTOR_MASK)] != 0


func ground_items(x: int, y: int) -> Array:
	if not in_bounds(x, y):
		return []
	var i := idx(x, y)
	if not ground.has(i):
		ground[i] = []
	return ground[i]


func drop_item(x: int, y: int, item: Dictionary) -> void:
	ground_items(x, y).append(item)


func cleanup_ground(x: int, y: int) -> void:
	var i := idx(x, y)
	if ground.has(i) and (ground[i] as Array).is_empty():
		ground.erase(i)


func add_decal(x: int, y: int, kind: String, variant: int) -> void:
	if not in_bounds(x, y):
		return
	var i := idx(x, y)
	var arr: Array = decals.get(i, [])
	if arr.size() >= 4:
		arr.pop_front()
	arr.append([kind, variant])
	decals[i] = arr


# --- Map colours -----------------------------------------------------------

## Map colour classes stored per tile in [member map_pixels].
enum MapClass { GRASS, ROAD, SIDEWALK, BUILDING, WALL, WATER, FOREST, DIRT, FIELD, PAVED, SAND }


## Colour class for the world map of a floor/edge/building combination.
func map_class(floor_pal: int, bid: int, edges: int) -> int:
	if bid > 0:
		return MapClass.WALL if edges != 0 else MapClass.BUILDING
	var n := palette_floor[floor_pal]
	if n.begins_with("water"):
		return MapClass.WATER
	if n.begins_with("asphalt") or n.begins_with("parking"):
		return MapClass.ROAD
	if n.begins_with("sidewalk") or n.begins_with("pavers") or n.begins_with("basket") or n.begins_with("cobble") \
			or n.begins_with("mosaic") or n.begins_with("slab") or n.begins_with("hex") or n.begins_with("terracotta"):
		return MapClass.SIDEWALK
	if n.begins_with("forest"):
		return MapClass.FOREST
	if n.begins_with("soil"):
		return MapClass.FIELD
	if n.begins_with("dirt") or n.begins_with("mud") or n.begins_with("gravel") or n.begins_with("clay"):
		return MapClass.DIRT
	if n.begins_with("concrete") or n.begins_with("tile") or n.begins_with("linoleum") or n.begins_with("floor"):
		return MapClass.PAVED
	if n.begins_with("sand"):
		return MapClass.SAND
	return MapClass.GRASS


func _update_map_pixels(s: Sector) -> void:
	var px := PackedByteArray()
	px.resize(SECTOR_TILES)
	var cache := {}
	for l in SECTOR_TILES:
		var b := s.building[l]
		if b > 0:
			px[l] = MapClass.WALL if (s.edge_n[l] != 0 or s.edge_w[l] != 0) else MapClass.BUILDING
			continue
		var f := s.floor[l]
		if not cache.has(f):
			cache[f] = map_class(f, 0, 0)
		px[l] = cache[f]
	map_pixels[s.key] = px


# --- Sector records ----------------------------------------------------------

## Builds the record of loaded sector [param k]: its tiles and every entity
## inside it (objects by origin tile, doors, windows, ground items, decals,
## fires, corpses and vehicles except [param keep_vid]). With [param remove]
## the sector is unloaded as well (fires burn out: nobody tends them while
## the sector sleeps). Zombies are added by the caller.
func extract_sector(k: Vector2i, remove: bool, keep_vid: int = -1) -> Dictionary:
	var s: Sector = sectors.get(k)
	if s == null:
		return {}
	_update_map_pixels(s)
	var x0 := k.x * SECTOR
	var y0 := k.y * SECTOR
	var rect := sector_rect(k)
	var objs: Array = []
	for oid in s.oids.keys():
		objs.append(objects[oid])
	var rd := {}
	var rw := {}
	var rg := {}
	var rdec := {}
	var rf := {}
	for ly in SECTOR:
		var row := (y0 + ly) * SIZE + x0
		for lx in SECTOR:
			var i := row + lx
			var kn := i * 2
			if doors.has(kn):
				rd[kn] = doors[kn]
			if doors.has(kn + 1):
				rd[kn + 1] = doors[kn + 1]
			if windows.has(kn):
				rw[kn] = windows[kn]
			if windows.has(kn + 1):
				rw[kn + 1] = windows[kn + 1]
			if ground.has(i) and not (ground[i] as Array).is_empty():
				rg[i] = ground[i]
			if decals.has(i):
				rdec[i] = decals[i]
			if fires.has(i) and not remove:
				rf[i] = fires[i]
	var rc: Array = []
	var keep_c: Array = []
	for c in corpses:
		if rect.has_point(Vector2i(int(floor(float(c["x"]))), int(floor(float(c["y"]))))):
			rc.append(c)
		else:
			keep_c.append(c)
	var rv: Array = []
	var keep_v: Array = []
	for v in vehicles:
		if int(v.get("vid", 0)) != keep_vid and rect.has_point(Vector2i(int(floor(float(v["x"]))), int(floor(float(v["y"])))) ):
			rv.append(v)
		else:
			keep_v.append(v)
	var rec := {
		"v": RECORD_VERSION, "k": k, "floor": s.floor, "edge_n": s.edge_n, "edge_w": s.edge_w, "roof": s.roof,
		"building": s.building, "zone": s.zone, "objects": objs, "doors": rd, "windows": rw, "ground": rg,
		"decals": rdec, "fires": rf, "corpses": rc, "vehicles": rv,
	}
	if remove:
		for o in objs:
			_index_object(o, false)
			objects.erase(o["oid"])
		for ly in SECTOR:
			var row2 := (y0 + ly) * SIZE + x0
			for lx in SECTOR:
				var i2 := row2 + lx
				obj_at.erase(i2)
				doors.erase(i2 * 2)
				doors.erase(i2 * 2 + 1)
				windows.erase(i2 * 2)
				windows.erase(i2 * 2 + 1)
				ground.erase(i2)
				decals.erase(i2)
				fires.erase(i2)
		corpses = keep_c
		vehicles = keep_v
		sectors.erase(k)
		_invalidate_cache()
	return rec


## Loads a sector record (from [method extract_sector], [method stamp] or
## [method decode_record]) into memory. Returns the new sector.
func insert_sector(rec: Dictionary) -> Sector:
	var k: Vector2i = rec["k"]
	if sectors.has(k):
		return sectors[k]
	var s := Sector.new(k)
	s.floor = rec["floor"]
	s.edge_n = rec["edge_n"]
	s.edge_w = rec["edge_w"]
	s.roof = rec["roof"]
	s.building = rec["building"]
	s.zone = rec["zone"]
	sectors[k] = s
	_invalidate_cache()
	for o in rec.get("objects", []):
		_insert_object(o)
	var dd: Dictionary = rec.get("doors", {})
	doors.merge(dd, true)
	windows.merge(rec.get("windows", {}), true)
	ground.merge(rec.get("ground", {}), true)
	decals.merge(rec.get("decals", {}), true)
	fires.merge(rec.get("fires", {}), true)
	corpses.append_array(rec.get("corpses", []))
	vehicles.append_array(rec.get("vehicles", []))
	# Multi-tile objects of loaded neighbours that reach into this sector.
	var rect := sector_rect(k)
	for dy in [-1, 0, 1]:
		for dx in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var n: Sector = sectors.get(k + Vector2i(dx, dy))
			if n == null:
				continue
			for oid in n.oids.keys():
				var o: Dictionary = objects[oid]
				if int(o["fw"]) <= 1 and int(o["fh"]) <= 1:
					continue
				if rect.intersects(Rect2i(int(o["x"]), int(o["y"]), int(o["fw"]), int(o["fh"]))):
					_index_object(o, true, rect)
	_update_map_pixels(s)
	return s


## Serialises and zstd-compresses a sector record.
static func encode_record(rec: Dictionary) -> PackedByteArray:
	var raw := var_to_bytes(rec)
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out


static func decode_record(data: PackedByteArray) -> Dictionary:
	if data.size() < 4:
		return {}
	var size := data.decode_u32(0)
	var raw := data.slice(4).decompress(size, FileAccess.COMPRESSION_ZSTD)
	var v: Variant = bytes_to_var(raw)
	return v if v is Dictionary else {}


## Unloads sector [param k] into the cold store. [param extra] is merged into
## the record first (zombies, unload time).
## With [param deferred] the record is compressed later by
## [method compress_pending].
func unload_sector(k: Vector2i, extra: Dictionary = {}, keep_vid: int = -1, deferred: bool = false) -> void:
	var rec := extract_sector(k, true, keep_vid)
	if rec.is_empty():
		return
	rec.merge(extra, true)
	if deferred:
		cold_raw[k] = rec
	else:
		cold[k] = encode_record(rec)


## Compresses one deferred record into [member cold]; false when none is left.
func compress_pending() -> bool:
	if cold_raw.is_empty():
		return false
	var k: Vector2i = cold_raw.keys()[0]
	cold[k] = encode_record(cold_raw[k])
	cold_raw.erase(k)
	return true


## True when sector [param k] is generated but not loaded.
func is_cold(k: Vector2i) -> bool:
	return cold.has(k) or cold_raw.has(k)


## Takes sector [param k] out of the cold store as a record (empty if none).
func take_cold(k: Vector2i) -> Dictionary:
	if cold_raw.has(k):
		var raw: Dictionary = cold_raw[k]
		cold_raw.erase(k)
		return raw
	if not cold.has(k):
		return {}
	var rec := decode_record(cold[k])
	cold.erase(k)
	return rec


# --- Stamping generated canvases --------------------------------------------

## Converts a generated [MapCanvas] placed with its top-left at tile
## [param origin] (sector aligned; canvas size a multiple of [constant SECTOR])
## into sector records keyed by sector, allocating world-wide object,
## building and vehicle ids and remapping palettes. The records are not
## loaded: pass them to [method insert_sector] or keep them cold.
## Generated corpses carry a time relative to generation; [param now] (game
## hours) makes it absolute. The canvas is consumed: its objects, corpses and
## vehicles move into the records, so stamp each canvas once.
func stamp(c: MapCanvas, origin: Vector2i, now: float = 0.0) -> Dictionary:
	var fmap := PackedInt32Array()
	for n in c.palette_floor:
		fmap.append(floor_id(n))
	var wmap := PackedInt32Array()
	for n in c.palette_wall:
		wmap.append(wall_id(n))
	var rmap := PackedInt32Array()
	for n in c.palette_roof:
		rmap.append(roof_id(n))
	var bid_off := buildings.size()
	for b in c.buildings:
		var nb: Dictionary = (b as Dictionary).duplicate(true)
		nb["id"] = int(b["id"]) + bid_off
		var r: Array = nb["rect"]
		nb["rect"] = [int(r[0]) + origin.x, int(r[1]) + origin.y, int(r[2]), int(r[3])]
		buildings.append(nb)
	var recs := {}
	var s0 := Vector2i(origin.x >> SECTOR_SHIFT, origin.y >> SECTOR_SHIFT)
	for sy in c.h / SECTOR:
		for sx in c.w / SECTOR:
			var k := s0 + Vector2i(sx, sy)
			var fl := PackedInt32Array()
			fl.resize(SECTOR_TILES)
			var en := PackedInt32Array()
			en.resize(SECTOR_TILES)
			var ew := PackedInt32Array()
			ew.resize(SECTOR_TILES)
			var rf := PackedByteArray()
			rf.resize(SECTOR_TILES)
			var bd := PackedInt32Array()
			bd.resize(SECTOR_TILES)
			var zn := PackedByteArray()
			zn.resize(SECTOR_TILES)
			for ly in SECTOR:
				var crow := (sy * SECTOR + ly) * c.w + sx * SECTOR
				var lrow := ly * SECTOR
				for lx in SECTOR:
					var ci := crow + lx
					var li := lrow + lx
					fl[li] = fmap[c.floor[ci]]
					var e := c.edge_n[ci]
					if e != 0:
						en[li] = wmap[e & 0xFF] | (e & ~0xFF)
					e = c.edge_w[ci]
					if e != 0:
						ew[li] = wmap[e & 0xFF] | (e & ~0xFF)
					rf[li] = rmap[c.roof[ci]]
					var b2 := c.building[ci]
					if b2 > 0:
						bd[li] = b2 + bid_off
					zn[li] = c.zone[ci]
			recs[k] = {"v": RECORD_VERSION, "k": k, "floor": fl, "edge_n": en, "edge_w": ew, "roof": rf,
				"building": bd, "zone": zn, "objects": [], "doors": {}, "windows": {}, "ground": {},
				"decals": {}, "fires": {}, "corpses": [], "vehicles": []}
			generated[k] = true
	var oids: Array = c.objects.keys()
	oids.sort()
	for oid in oids:
		var o: Dictionary = c.objects[oid]
		o["x"] = int(o["x"]) + origin.x
		o["y"] = int(o["y"]) + origin.y
		o["oid"] = next_oid
		next_oid += 1
		var rk := sector_key(int(o["x"]), int(o["y"]))
		if recs.has(rk):
			(recs[rk]["objects"] as Array).append(o)
	for pair in [[c.doors, "doors"], [c.windows, "windows"]]:
		var src: Dictionary = pair[0]
		for ck in src.keys():
			var e3 := c.key_to_edge(ck)
			var gx := e3.x + origin.x
			var gy := e3.y + origin.y
			var rk2 := sector_key(gx, gy)
			if recs.has(rk2):
				(recs[rk2][pair[1]] as Dictionary)[edge_key(e3.z, gx, gy)] = src[ck]
	for pair2 in [[c.ground, "ground"], [c.decals, "decals"], [c.fires, "fires"]]:
		var src2: Dictionary = pair2[0]
		for ci2 in src2.keys():
			var gx2: int = int(ci2) % c.w + origin.x
			var gy2: int = int(ci2) / c.w + origin.y
			var rk3 := sector_key(gx2, gy2)
			if recs.has(rk3):
				(recs[rk3][pair2[1]] as Dictionary)[idx(gx2, gy2)] = src2[ci2]
	for cp in c.corpses:
		cp["x"] = float(cp["x"]) + origin.x
		cp["y"] = float(cp["y"]) + origin.y
		cp["t"] = now + float(cp.get("t", 0.0))
		var rk5 := sector_key(int(floor(float(cp["x"]))), int(floor(float(cp["y"]))))
		if recs.has(rk5):
			(recs[rk5]["corpses"] as Array).append(cp)
	for v in c.vehicles:
		v["x"] = float(v["x"]) + origin.x
		v["y"] = float(v["y"]) + origin.y
		v["vid"] = next_vid
		v["key_id"] = next_vid
		next_vid += 1
		var rk4 := sector_key(int(floor(float(v["x"]))), int(floor(float(v["y"]))))
		if recs.has(rk4):
			(recs[rk4]["vehicles"] as Array).append(v)
	return recs


# --- Serialisation ---------------------------------------------------------

## Whole-world save state: global data, every cold sector and a snapshot of
## the loaded ones. [param extras] maps loaded sector keys to data merged into
## their records (the zombie manager's zombies are saved globally instead).
func to_dict(keep_vid: int = -1) -> Dictionary:
	while compress_pending():
		pass
	var loaded := {}
	for k in sectors.keys():
		var rec := extract_sector(k, false, keep_vid)
		rec["zombies"] = []
		loaded[k] = encode_record(rec)
	return {
		"version": 2, "palette_floor": palette_floor, "palette_wall": palette_wall, "palette_roof": palette_roof,
		"buildings": buildings, "next_oid": next_oid, "next_vid": next_vid, "spawn_point": spawn_point,
		"generated": generated, "explored": explored, "map_pixels": map_pixels, "cold": cold, "loaded": loaded,
		"pockets": pockets,
	}


## Pocket slot of level [param level] of building [param base_bid], given
## one the first time it is asked for. The level itself is generated when
## its sector is first loaded (see [SectorStreamer]).
func pocket_for(base_bid: int, level: int) -> int:
	var k := "%d:%d" % [base_bid, level]
	if pocket_slot.has(k):
		return int(pocket_slot[k])
	var slot := pockets.size()
	pockets.append([base_bid, level])
	pocket_slot[k] = slot
	return slot


## [code][base building id, level][/code] of pocket slot [param slot], or [].
func pocket_info(slot: int) -> Array:
	return pockets[slot] if slot >= 0 and slot < pockets.size() else []


## Level of the building at tile (x, y): 0 on the street (and outdoors),
## 1, 2... upstairs, -1 in a basement.
func level_at(x: int, y: int) -> int:
	if not Levels.is_pocket_tile(x, y):
		return 0
	return int(building_info(building_at(x, y)).get("level", 0))


## Restores a world saved by [method to_dict]: the sectors that were loaded
## at save time are loaded again, the rest stay cold. Returns null for saves
## of the old fixed-size map (v0.1).
static func from_dict(d: Dictionary) -> WorldData:
	if int(d.get("version", 1)) < 2:
		return null
	var wd := WorldData.new()
	wd.palette_floor = d.get("palette_floor", PackedStringArray([""]))
	wd.palette_wall = d.get("palette_wall", PackedStringArray([""]))
	wd.palette_roof = d.get("palette_roof", PackedStringArray([""]))
	wd._sync_water()
	wd.buildings = d.get("buildings", [])
	wd.next_oid = int(d.get("next_oid", 1))
	wd.next_vid = int(d.get("next_vid", 1))
	wd.spawn_point = d.get("spawn_point", Vector2(10, 10))
	wd.generated = d.get("generated", {})
	wd.explored = d.get("explored", {})
	wd.map_pixels = d.get("map_pixels", {})
	wd.cold = d.get("cold", {})
	wd.pockets = d.get("pockets", [])
	for i in wd.pockets.size():
		wd.pocket_slot["%d:%d" % [int(wd.pockets[i][0]), int(wd.pockets[i][1])]] = i
	var loaded: Dictionary = d.get("loaded", {})
	for k in loaded.keys():
		wd.insert_sector(decode_record(loaded[k]))
	return wd
