class_name MapCanvas
extends RefCounted
## A dense, fixed-size map used while GENERATING terrain and buildings
## ([WorldGen], [SectorGen], [BuildingGen] write into it). Once generated it
## is stamped into the streamed [WorldData] with [method WorldData.stamp],
## which remaps its palettes and ids into world space. The enums mirror
## [enum WorldData.Kind], [enum WorldData.Side] and [enum WorldData.Zone].
##
## Tiles are 1x1 m. Walls, doors, windows and fences live on tile EDGES:
## the north edge of tile (x, y) separates (x, y-1) from (x, y); the west edge
## separates (x-1, y) from (x, y). Edge value = material index (bits 0-7,
## 0 = no edge) | kind << 8. Doors/windows keep extra state in dictionaries
## keyed by [method edge_key].

const CHUNK := 16

enum Kind { WALL = 0, WINDOW = 1, DOOR = 2, DOORWAY = 3, FENCE = 4, GATE = 5 }
enum Side { N = 0, W = 1 }
enum Zone { NONE, RESIDENTIAL, COMMERCIAL, INDUSTRIAL, CIVIC, FARM, FOREST, PARK, WATER, ROAD }

var w: int = 0
var h: int = 0
var floor: PackedInt32Array
var edge_n: PackedInt32Array
var edge_w: PackedInt32Array
var roof: PackedByteArray
var building: PackedInt32Array
var zone: PackedByteArray
var solid: PackedByteArray
var explored: PackedByteArray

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
var buildings: Array = []
var next_oid: int = 1
var spawn_point := Vector2(10, 10)

var _floor_lookup: Dictionary = {}
var _wall_lookup: Dictionary = {}
var _roof_lookup: Dictionary = {}


## Allocates an empty map of [param width] x [param height] tiles.
func setup(width: int, height: int) -> void:
	w = width
	h = height
	var n := w * h
	floor = PackedInt32Array()
	floor.resize(n)
	edge_n = PackedInt32Array()
	edge_n.resize(n)
	edge_w = PackedInt32Array()
	edge_w.resize(n)
	roof = PackedByteArray()
	roof.resize(n)
	building = PackedInt32Array()
	building.resize(n)
	zone = PackedByteArray()
	zone.resize(n)
	solid = PackedByteArray()
	solid.resize(n)
	explored = PackedByteArray()
	explored.resize(n)


func idx(x: int, y: int) -> int:
	return y * w + x


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < w and y < h


## Unique key for the edge on [param side] of tile (x, y).
func edge_key(side: int, x: int, y: int) -> int:
	return (y * w + x) * 2 + side


func key_to_edge(key: int) -> Vector3i:
	var i := key >> 1
	return Vector3i(i % w, i / w, key & 1)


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
	return _pal(palette_floor, _floor_lookup, name)


func wall_id(name: String) -> int:
	return _pal(palette_wall, _wall_lookup, name)


func roof_id(name: String) -> int:
	return _pal(palette_roof, _roof_lookup, name)


func floor_name_at(x: int, y: int) -> String:
	return palette_floor[floor[idx(x, y)]]


# --- Tiles -----------------------------------------------------------------

func set_floor(x: int, y: int, name: String) -> void:
	if in_bounds(x, y):
		floor[idx(x, y)] = floor_id(name)


func fill_floor(r: Rect2i, name: String) -> void:
	var f := floor_id(name)
	for y in range(maxi(r.position.y, 0), mini(r.end.y, h)):
		for x in range(maxi(r.position.x, 0), mini(r.end.x, w)):
			floor[idx(x, y)] = f


func fill_zone(r: Rect2i, z: int) -> void:
	for y in range(maxi(r.position.y, 0), mini(r.end.y, h)):
		for x in range(maxi(r.position.x, 0), mini(r.end.x, w)):
			zone[idx(x, y)] = z


## True when the tile is walkable water (lakes): blocks walking.
func is_water(x: int, y: int) -> bool:
	return in_bounds(x, y) and palette_floor[floor[idx(x, y)]].begins_with("water")


# --- Edges -----------------------------------------------------------------

## Sets an edge. [param material] "" clears it.
func set_edge(side: int, x: int, y: int, material: String, kind: int = Kind.WALL) -> void:
	if not in_bounds(x, y):
		return
	var v := 0
	if material != "":
		v = wall_id(material) | (kind << 8)
	if side == Side.N:
		edge_n[idx(x, y)] = v
	else:
		edge_w[idx(x, y)] = v
	var k := edge_key(side, x, y)
	if kind != Kind.DOOR and kind != Kind.GATE:
		doors.erase(k)
	if kind != Kind.WINDOW:
		windows.erase(k)


func edge_value(side: int, x: int, y: int) -> int:
	if not in_bounds(x, y):
		return 0
	return edge_n[idx(x, y)] if side == Side.N else edge_w[idx(x, y)]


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
	var nx := x + dx
	var ny := y + dy
	if not in_bounds(nx, ny) or solid[idx(nx, ny)] != 0 or is_water(nx, ny):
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
	objects[oid] = o
	_index_object(o, true)
	return oid


func _index_object(o: Dictionary, add: bool) -> void:
	for yy in range(int(o["y"]), int(o["y"]) + int(o["fh"])):
		for xx in range(int(o["x"]), int(o["x"]) + int(o["fw"])):
			if not in_bounds(xx, yy):
				continue
			var i := idx(xx, yy)
			var arr: Array = obj_at.get(i, [])
			if add:
				arr.append(o["oid"])
				obj_at[i] = arr
			else:
				arr.erase(o["oid"])
				if arr.is_empty():
					obj_at.erase(i)
			_recompute_solid(i)


func _recompute_solid(i: int) -> void:
	var s := 0
	for oid in obj_at.get(i, []):
		if bool(objects[oid].get("solid", true)):
			s = 1
			break
	solid[i] = s


func remove_object(oid: int) -> void:
	var o: Dictionary = objects.get(oid, {})
	if o.is_empty():
		return
	_index_object(o, false)
	objects.erase(oid)


## Moves an existing object (furniture can be relocated by the player).
func move_object(oid: int, nx: int, ny: int, rot: int = -1) -> void:
	var o: Dictionary = objects.get(oid, {})
	if o.is_empty():
		return
	_index_object(o, false)
	o["x"] = nx
	o["y"] = ny
	if rot >= 0:
		if (rot - int(o["rot"])) % 2 != 0:
			var t: int = o["fw"]
			o["fw"] = o["fh"]
			o["fh"] = t
		o["rot"] = rot
	_index_object(o, true)


func objects_at(x: int, y: int) -> Array:
	if not in_bounds(x, y):
		return []
	var out: Array = []
	for oid in obj_at.get(idx(x, y), []):
		out.append(objects[oid])
	return out


func chunk_of(x: int, y: int) -> Vector2i:
	return Vector2i(x / CHUNK, y / CHUNK)


func chunks_x() -> int:
	return (w + CHUNK - 1) / CHUNK


func chunks_y() -> int:
	return (h + CHUNK - 1) / CHUNK


## Building id at a tile (0 = outside any building).
func building_at(x: int, y: int) -> int:
	if not in_bounds(x, y):
		return 0
	return building[idx(x, y)]


# --- Ground items & decals -------------------------------------------------

## Marks a disc of radius [param r] tiles around (cx, cy) as explored (map fog).
func mark_explored(cx: int, cy: int, r: int) -> void:
	var r2 := r * r
	for y in range(maxi(cy - r, 0), mini(cy + r + 1, h)):
		for x in range(maxi(cx - r, 0), mini(cx + r + 1, w)):
			if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r2:
				explored[y * w + x] = 1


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


# --- Serialisation ---------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"w": w, "h": h, "floor": floor, "edge_n": edge_n, "edge_w": edge_w, "roof": roof,
		"building": building, "zone": zone, "explored": explored,
		"palette_floor": palette_floor, "palette_wall": palette_wall, "palette_roof": palette_roof,
		"doors": doors, "windows": windows, "objects": objects, "ground": ground, "decals": decals,
		"corpses": corpses, "fires": fires, "vehicles": vehicles, "buildings": buildings, "next_oid": next_oid,
		"spawn_point": spawn_point,
	}


static func from_dict(d: Dictionary) -> MapCanvas:
	var wd := MapCanvas.new()
	wd.w = int(d["w"])
	wd.h = int(d["h"])
	wd.floor = d["floor"]
	wd.edge_n = d["edge_n"]
	wd.edge_w = d["edge_w"]
	wd.roof = d["roof"]
	wd.building = d["building"]
	wd.zone = d["zone"]
	wd.explored = d["explored"]
	wd.palette_floor = d["palette_floor"]
	wd.palette_wall = d["palette_wall"]
	wd.palette_roof = d["palette_roof"]
	wd.doors = d["doors"]
	wd.windows = d["windows"]
	wd.objects = d["objects"]
	wd.ground = d["ground"]
	wd.decals = d["decals"]
	wd.corpses = d["corpses"]
	wd.fires = d.get("fires", {})
	wd.vehicles = d["vehicles"]
	wd.buildings = d["buildings"]
	wd.next_oid = int(d["next_oid"])
	wd.spawn_point = d.get("spawn_point", Vector2(10, 10))
	wd.solid = PackedByteArray()
	wd.solid.resize(wd.w * wd.h)
	wd.obj_at.clear()
	for oid in wd.objects.keys():
		wd._index_object(wd.objects[oid], true)
	return wd
