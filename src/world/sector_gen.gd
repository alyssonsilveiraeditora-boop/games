class_name SectorGen
extends WorldGen
## Procedurally generates one sector (64 x 64 tiles) of the endless land
## around the starting town: city centres, suburbs, industrial parks,
## countryside, farms, forests and lakes, with roads on sector boundaries.
##
## Every sector is a pure function of (world seed, sector key), so it can be
## generated on a worker thread and regenerating it gives the same layout.
## Repeated building types get different interiors and, because loot is
## rolled lazily per object id, different loot (see [LootSystem]).
##
## Usage:
## [codeblock]
## var canvas := SectorGen.new().generate_sector(Vector2i(130, 128), seed)
## var records := world.stamp(canvas, WorldData.sector_rect(k).position, clock.hours)
## [/codeblock]

const S := 64
const TOWN_MIN := 127
const TOWN_MAX := 129
## Minimum distance between two generated vehicles (tiles), so cars never
## spawn inside each other.
const CAR_GAP := 5.0
## Sector rings along the world edge given to the sea and its beach, so the
## end of the map reads as a coastline instead of an invisible wall.
const COAST := 3
## Mean distance (tiles) from the world edge to the shoreline.
const SHORE := 110.0
## District kinds, from densest to wildest.
const DISTRICTS := ["downtown", "urban", "suburb", "industrial", "country", "farm", "forest", "lake"]
## Top-left sector of the two 2 x 2-sector safe zones, one at each end of the
## map, both on the east-west highway that runs along the y = 128 boundary.
const SAFE_ZONE_BLOCKS := [Vector2i(3, 127), Vector2i(251, 127)]
## Side of each safe zone facing the rest of the map (its gate).
const SAFE_ZONE_GATES := ["e", "w"]
## A military base always stands here, a short drive north-east of town.
const MILITARY_NEAR_TOWN := Vector2i(134, 123)
## Other bases can only appear on sectors where x and y are both
## [constant MILITARY_GRID] * n + [constant MILITARY_GRID] / 2: spaced out,
## and cheap to list for the map.
const MILITARY_GRID := 8
## Chance that a rural grid sector holds a military base.
const MILITARY_CHANCE := 0.3
## Bases stay out of cities: highest [method urban_value] allowed.
const MILITARY_MAX_URBAN := 0.5
## Building footprint ranges: [min_w, max_w, min_h, max_h].
const BSIZE := {
	"house": [9, 13, 8, 11], "apartments": [18, 26, 13, 16], "supermarket": [22, 28, 16, 20],
	"pharmacy": [10, 13, 9, 11], "bakery": [9, 12, 8, 10], "hardware": [14, 18, 11, 14], "clothing": [10, 14, 9, 11],
	"bar": [10, 13, 9, 11], "restaurant": [13, 16, 10, 12], "office": [16, 22, 13, 17], "police": [20, 24, 13, 15],
	"fire_station": [16, 20, 12, 15], "church": [11, 14, 15, 19], "school": [24, 28, 17, 20], "clinic": [18, 24, 13, 16],
	"hospital": [36, 46, 26, 30], "motel": [24, 32, 8, 9], "gas_station": [12, 12, 9, 9], "mechanic": [16, 20, 12, 14],
	"warehouse": [22, 28, 14, 17], "barn": [12, 14, 10, 12],
	"gun_store": [11, 14, 9, 11], "barracks": [18, 24, 11, 13], "armory": [12, 15, 9, 11], "command": [14, 17, 10, 12],
	"safehouse": [24, 30, 16, 20], "depot": [20, 26, 13, 16],
	"tower_office": [18, 24, 15, 19], "tower_apartments": [18, 24, 14, 17],
	"casa_favela": [5, 7, 5, 7], "padaria": [9, 12, 8, 10], "boteco": [8, 11, 8, 10],
}
## Weighted building picks per district ([type, weight, ...]).
const PICKS := {
	"downtown": ["supermarket", 6, "pharmacy", 4, "bakery", 4, "hardware", 3, "clothing", 7, "bar", 4, "restaurant", 4,
		"office", 5, "police", 1, "fire_station", 1, "church", 1, "clinic", 2, "apartments", 4, "hospital", 1, "gun_store", 2,
		"tower_office", 5, "tower_apartments", 4],
	"urban": ["apartments", 6, "pharmacy", 3, "bakery", 4, "bar", 3, "restaurant", 2, "clothing", 4, "hardware", 2,
		"church", 2, "school", 3, "police", 1, "fire_station", 2, "clinic", 2, "office", 2, "supermarket", 5, "gas_station", 1,
		"gun_store", 2],
	"suburb_shop": ["bakery", 5, "pharmacy", 4, "bar", 4, "church", 3, "gas_station", 3, "clothing", 3, "hardware", 1,
		"restaurant", 2, "supermarket", 3, "fire_station", 1, "school", 1, "gun_store", 1],
	"industrial": ["warehouse", 6, "mechanic", 4, "hardware", 2, "fire_station", 1, "gas_station", 1],
	"country": ["gas_station", 3, "motel", 3, "bar", 1, "church", 1, "mechanic", 1, "gun_store", 1],
}

var district_name := ""
var key := Vector2i.ZERO
var roads := {"n": 0, "s": 0, "w": 0, "e": 0}
var inner := Rect2i()
var urban_roads := true
var _seed := 0
## Builder of the Brazilian region this sector belongs to (null elsewhere).
var _br: BrGen = null


# --- World layout (pure, thread-safe) ---------------------------------------

static func _h01(x: int, y: int, salt: int) -> float:
	return float(hash(Vector3i(x, y, salt)) & 0xFFFFFF) / 16777215.0


static func _vnoise(fx: float, fy: float, salt: int) -> float:
	var ix := floori(fx)
	var iy := floori(fy)
	var tx := fx - ix
	var ty := fy - iy
	tx = tx * tx * (3.0 - 2.0 * tx)
	ty = ty * ty * (3.0 - 2.0 * ty)
	var a := _h01(ix, iy, salt)
	var b := _h01(ix + 1, iy, salt)
	var c := _h01(ix, iy + 1, salt)
	var d := _h01(ix + 1, iy + 1, salt)
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), ty)


## True for the 3 x 3 sectors of the hand-made starting town.
static func is_town(k: Vector2i) -> bool:
	return k.x >= TOWN_MIN and k.x <= TOWN_MAX and k.y >= TOWN_MIN and k.y <= TOWN_MAX


## How built-up the land is around sector [param k] (about 0-1): clusters of
## towns and cities a few kilometres apart, suburbs around the starting town.
static func urban_value(k: Vector2i, seed_v: int) -> float:
	var n := _vnoise(k.x / 7.0, k.y / 7.0, seed_v) * 0.65 + _vnoise(k.x / 2.5, k.y / 2.5, seed_v + 17) * 0.35
	var d := maxi(absi(k.x - 128), absi(k.y - 128))
	return n + maxf(0.0, 0.3 - 0.06 * float(d))


## How many sectors [param k] lies from the world edge (0 = outermost ring).
static func edge_ring(k: Vector2i) -> int:
	return mini(mini(k.x, k.y), mini(WorldData.SECTORS - 1 - k.x, WorldData.SECTORS - 1 - k.y))


## Index (0 west, 1 east) of the safe zone covering sector [param k], or -1.
static func safe_zone_index(k: Vector2i) -> int:
	for i in SAFE_ZONE_BLOCKS.size():
		var b: Vector2i = SAFE_ZONE_BLOCKS[i]
		if k.x >= b.x and k.x <= b.x + 1 and k.y >= b.y and k.y <= b.y + 1:
			return i
	return -1


## World tile at the centre of safe zone [param i].
static func safe_zone_center(i: int) -> Vector2:
	var b: Vector2i = SAFE_ZONE_BLOCKS[i]
	return Vector2((b.x + 1) * S, (b.y + 1) * S)


## World tile on the highway just outside the gate of safe zone [param i].
static func safe_zone_gate(i: int) -> Vector2:
	var b: Vector2i = SAFE_ZONE_BLOCKS[i]
	var x := (b.x + 2) * S + 1 if SAFE_ZONE_GATES[i] == "e" else b.x * S - 2
	return Vector2(x, (b.y + 1) * S)


## True when sector [param k] holds a military base.
static func is_military(k: Vector2i, seed_v: int) -> bool:
	if k == MILITARY_NEAR_TOWN:
		return true
	var half := MILITARY_GRID / 2
	if posmod(k.x, MILITARY_GRID) != half or posmod(k.y, MILITARY_GRID) != half:
		return false
	if edge_ring(k) <= COAST or safe_zone_index(k) >= 0 or is_town(k):
		return false
	if _h01(k.x, k.y, seed_v + 13) >= MILITARY_CHANCE:
		return false
	return urban_value(k, seed_v) <= MILITARY_MAX_URBAN


## Every military base sector of the map (only the sparse grid sectors are
## checked, so this is cheap enough to call when the map opens).
static func military_sites(seed_v: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = [MILITARY_NEAR_TOWN]
	var half := MILITARY_GRID / 2
	for y in range(half, WorldData.SECTORS, MILITARY_GRID):
		for x in range(half, WorldData.SECTORS, MILITARY_GRID):
			var k := Vector2i(x, y)
			if k != MILITARY_NEAR_TOWN and is_military(k, seed_v):
				out.append(k)
	return out


## District kind of sector [param k] (one of [constant DISTRICTS], "town",
## "coast", "hospital", "military", "safezone", or a Brazilian region role:
## "orla" or one of [constant BrRegions.BAIRRO_ROLES]).
static func district(k: Vector2i, seed_v: int) -> String:
	if edge_ring(k) < COAST:
		return BrRegions.ORLA if BrRegions.is_orla(k) else "coast"
	if safe_zone_index(k) >= 0:
		return "safezone"
	if is_town(k):
		return "town"
	if k == Vector2i(130, 128) or k == Vector2i(126, 129):
		return "hospital"
	if is_military(k, seed_v):
		return "military"
	var br := BrRegions.role_at(k, seed_v)
	if br != "":
		return br
	var u := urban_value(k, seed_v)
	var f := _vnoise(k.x / 4.0, k.y / 4.0, seed_v + 31)
	if u > 0.66:
		return "hospital" if _h01(k.x, k.y, seed_v + 5) < 0.08 else "downtown"
	if u > 0.58:
		return "hospital" if _h01(k.x, k.y, seed_v + 5) < 0.04 else "urban"
	if u > 0.5:
		return "industrial" if f > 0.66 else "suburb"
	if u > 0.45 and f > 0.6:
		return "industrial"
	if _h01(k.x, k.y, seed_v + 7) < 0.05:
		return "lake"
	if f > 0.58:
		return "forest"
	if f < 0.36:
		return "farm"
	return "country"


static func _urbanish(d: String) -> bool:
	return d in ["downtown", "urban", "suburb", "industrial", "hospital"] or d in BrRegions.BAIRRO_ROLES


## True when a road runs along the shared boundary of neighbouring sectors
## [param a] and [param b]. Symmetric, so both sides agree.
static func road_between(a: Vector2i, b: Vector2i, seed_v: int) -> bool:
	if edge_ring(a) < COAST or edge_ring(b) < COAST:
		return false
	# Ring road around each safe zone, none inside it.
	var za := safe_zone_index(a)
	var zb := safe_zone_index(b)
	if za >= 0 or zb >= 0:
		return za != zb
	var ta := is_town(a)
	var tb := is_town(b)
	if ta and tb:
		return false
	if ta or tb:
		return true
	var da := district(a, seed_v)
	var db := district(b, seed_v)
	if _urbanish(da) or _urbanish(db) or da == "military" or db == "military":
		return true
	var vertical := a.x != b.x
	if vertical and maxi(a.x, b.x) % 4 == 0:
		return true
	if not vertical and maxi(a.y, b.y) % 4 == 0:
		return true
	return _h01(mini(a.x, b.x) * 2 + (1 if vertical else 0), mini(a.y, b.y), seed_v + 99) < 0.22


# --- Generation --------------------------------------------------------------

## Generates sector [param k] into a new 64 x 64 [MapCanvas].
func generate_sector(k: Vector2i, seed_v: int) -> MapCanvas:
	key = k
	_seed = seed_v
	rng.seed = hash(Vector3i(k.x, k.y, seed_v))
	world = MapCanvas.new()
	world.setup(S, S)
	bgen = BuildingGen.new(world, rng)
	district_name = district(k, seed_v)
	urban_roads = _urbanish(district_name) or district_name in ["military", "safezone"]
	ground_style = GroundStyle.for_area(district_name, hash(Vector3i(k.x, k.y, seed_v)))
	for side: String in ["n", "s", "w", "e"]:
		var nb: Vector2i = k + {"n": Vector2i(0, -1), "s": Vector2i(0, 1), "w": Vector2i(-1, 0), "e": Vector2i(1, 0)}[side]
		roads[side] = 0
		if road_between(k, nb, seed_v):
			roads[side] = 6 if is_town(nb) else 3
	inner = Rect2i(roads["w"], roads["n"], S - roads["w"] - roads["e"], S - roads["n"] - roads["s"])
	_base_terrain()
	_br = BrGen.new(self) if district_name == BrRegions.ORLA or district_name in BrRegions.BAIRRO_ROLES else null
	match district_name:
		"downtown", "urban":
			_city(district_name)
		"hospital":
			_hospital_block()
		"suburb":
			_suburb()
		"industrial":
			_industrial_park()
		"farm":
			_farmstead()
		"forest":
			_forest(0.16)
		"lake":
			_lake()
		"coast":
			_coast()
		"military":
			MilitaryBaseGen.new(self).build()
		"safezone":
			SafeZoneGen.new(self).build()
		"favela", "metro", "comercio", "feira", "carnaval", "orla":
			_br.build()
		_:
			_country()
	_sector_roads()
	if _br != null:
		_br.after_roads()
	if urban_roads:
		_lamps()
	_road_cars()
	if _br != null:
		_br.finish()
	return world


# --- Roads -------------------------------------------------------------------

func _sector_roads() -> void:
	# Per-tile class from the horizontal and vertical roads: 1 shoulder/sidewalk,
	# 2 asphalt, 3 asphalt with lane line.
	var hc := PackedByteArray()
	hc.resize(S * S)
	var vc := PackedByteArray()
	vc.resize(S * S)
	var rows := {}
	if roads["n"] == 3:
		rows = {0: 2, 1: 2, 2: 1}
	elif roads["n"] == 6:
		rows = {0: 1, 1: 2, 2: 3, 3: 2, 4: 2, 5: 1}
	_mark_rows(hc, rows, true)
	rows = {}
	if roads["s"] == 3:
		rows = {61: 1, 62: 2, 63: 3}
	elif roads["s"] == 6:
		rows = {58: 1, 59: 2, 60: 3, 61: 2, 62: 2, 63: 1}
	_mark_rows(hc, rows, true)
	rows = {}
	if roads["w"] == 3:
		rows = {0: 2, 1: 2, 2: 1}
	elif roads["w"] == 6:
		rows = {0: 1, 1: 2, 2: 3, 3: 2, 4: 2, 5: 1}
	_mark_rows(vc, rows, false)
	rows = {}
	if roads["e"] == 3:
		rows = {61: 1, 62: 2, 63: 3}
	elif roads["e"] == 6:
		rows = {58: 1, 59: 2, 60: 3, 61: 2, 62: 2, 63: 1}
	_mark_rows(vc, rows, false)
	for y in S:
		for x in S:
			var i := y * S + x
			var h := hc[i]
			var v := vc[i]
			if h == 0 and v == 0:
				continue
			var name := ""
			if h >= 2 and v >= 2:
				name = _v("asphalt", 3)
			elif h >= 2:
				name = "asphalt_line_x" if h == 3 and x % 3 != 0 else _v("asphalt", 3)
			elif v >= 2:
				name = "asphalt_line_y" if v == 3 and y % 3 != 0 else _v("asphalt", 3)
			else:
				name = _gs("walk", x, y) if urban_roads else _gs("shoulder", x, y)
			if name.begins_with("asphalt_") and not name.contains("line") and rng.randf() < 0.06:
				name = _v("asphalt_crack", 2)
			# Roads never run through buildings or water placed by the district.
			if world.building[i] != 0:
				continue
			world.floor[i] = world.floor_id(name)
			world.zone[i] = WorldData.Zone.ROAD
			for oid in world.obj_at.get(i, []).duplicate():
				world.remove_object(oid)


func _mark_rows(arr: PackedByteArray, rows: Dictionary, horizontal: bool) -> void:
	for r: int in rows.keys():
		for t in S:
			var i := r * S + t if horizontal else t * S + r
			arr[i] = maxi(arr[i], int(rows[r]))


func _lamps() -> void:
	for side: String in ["n", "s", "w", "e"]:
		var wd: int = roads[side]
		if wd == 0:
			continue
		var at: int = {"n": wd - 1, "s": S - wd, "w": wd - 1, "e": S - wd}[side]
		for t in range(5, S - 4, 12):
			var x := t if side in ["n", "s"] else at
			var y := at if side in ["n", "s"] else t
			if world.solid[world.idx(x, y)] == 0 and world.building_at(x, y) == 0:
				var oid := bgen.place_prop("street_lamp" if _br == null else _br.lamp_prop(side), x, y, 0)
				world.objects[oid]["light"] = true
		if rng.randf() < 0.4:
			var t2 := rng.randi_range(8, S - 9)
			var x2 := t2 if side in ["n", "s"] else at
			var y2 := at if side in ["n", "s"] else t2
			if world.solid[world.idx(x2, y2)] == 0 and world.building_at(x2, y2) == 0:
				bgen.place_prop(["fire_hydrant", "trash_can", "bench"][rng.randi() % 3], x2, y2, 0, "trash")


## Places a vehicle unless one is already parked within [constant CAR_GAP]
## tiles of [param pos]; returns an empty dictionary in that case.
func add_vehicle(model: String, pos: Vector2, heading: float, cond: float) -> Dictionary:
	for v: Dictionary in world.vehicles:
		if Vector2(float(v["x"]), float(v["y"])).distance_to(pos) < CAR_GAP:
			return {}
	var nv := super.add_vehicle(model, pos, heading, cond)
	# Models with their own data (the Brazilian cars, motos and the trio) get
	# their tank, trunk, locks and keys now; other records are left alone.
	VehicleModels.init_record(nv)
	return nv


func _road_cars() -> void:
	var models := ["sedan_red", "sedan_blue", "sedan_white", "sedan_black", "pickup_green", "pickup_gray", "van_white"]
	var n := rng.randi_range(2, 5) if urban_roads else rng.randi_range(0, 2)
	for i in n:
		var side: String = ["n", "s", "w", "e"][rng.randi() % 4]
		var wd: int = roads[side]
		if wd == 0:
			continue
		var t := rng.randf_range(6.0, S - 6.0)
		var lane := 0.0
		match side:
			"n":
				lane = 0.9 if wd == 3 else 2.2
			"s":
				lane = 62.8 if wd == 3 else 61.0
			"w":
				lane = 0.9 if wd == 3 else 2.2
			"e":
				lane = 62.8 if wd == 3 else 61.0
		var model: String = models[rng.randi() % models.size()] if _br == null else _br.street_vehicle()
		if rng.randf() < 0.15:
			model = "wreck_burnt"
		var pos := Vector2(t, lane) if side in ["n", "s"] else Vector2(lane, t)
		var heading := (0.0 if rng.randf() < 0.5 else PI) if side in ["n", "s"] else (PI * 0.5 + (0.0 if rng.randf() < 0.5 else PI))
		add_vehicle(model, pos, heading + rng.randf_range(-0.3, 0.3), rng.randf_range(0.3, 0.9))


# --- Buildings on lots -----------------------------------------------------

func _weighted(list: Array) -> String:
	var total := 0
	for i in range(1, list.size(), 2):
		total += int(list[i])
	var r := rng.randi() % maxi(total, 1)
	for i in range(0, list.size(), 2):
		r -= int(list[i + 1])
		if r < 0:
			return list[i]
	return list[0]


func _fits(btype: String, lot: Rect2i) -> bool:
	var b: Array = BSIZE[btype]
	return int(b[0]) + 2 <= lot.size.x and int(b[2]) + 5 <= lot.size.y


## Places a building of a type picked from [param picks] on [param lot],
## facing [param face] ("n" or "s"). Returns the building id or 0.
func _shop_lot(lot: Rect2i, face: String, picks: Array, ground: String = "sidewalk") -> int:
	var btype := ""
	for attempt in 8:
		var t := _weighted(picks)
		if _fits(t, lot):
			btype = t
			break
	if btype == "":
		for i in range(0, picks.size(), 2):
			if _fits(str(picks[i]), lot):
				btype = picks[i]
				break
	if btype == "":
		return 0
	var b: Array = BSIZE[btype]
	var bw := rng.randi_range(int(b[0]), mini(int(b[1]), lot.size.x - 2))
	var bh := rng.randi_range(int(b[2]), mini(int(b[3]), lot.size.y - 5))
	var front := mini(rng.randi_range(3, 6), lot.size.y - bh - 1)
	var bx := lot.position.x + (lot.size.x - bw) / 2
	var by := lot.position.y + front if face == "n" else lot.end.y - front - bh
	var r := Rect2i(bx, by, bw, bh)
	var zone := WorldData.Zone.COMMERCIAL
	# Half the lots keep the block's paving, the others get their own (a
	# mosaic square next to a brick forecourt, a granite plaza...).
	var role := "yard" if ground == "concrete" else "plaza"
	var opt: Array = ground_style.get(role, GroundStyle.choose(district_name, role, 0))
	if rng.randf() < 0.5:
		opt = GroundStyle.choose(district_name, role, hash(Vector3i(key.x * S + lot.position.x, key.y * S + lot.position.y, _seed)))
	_paved_opt(lot, opt, zone)
	# Front apron: parking for big stores, sidewalk otherwise.
	var apron := Rect2i(lot.position.x, lot.position.y, lot.size.x, front) if face == "n" else Rect2i(lot.position.x, r.end.y, lot.size.x, lot.end.y - r.end.y)
	if btype in ["supermarket", "hardware", "warehouse", "mechanic", "motel", "clinic", "police", "fire_station", "school", "office"] and apron.size.y >= 3:
		_parking(apron, zone)
	var bid := _add_building(btype, r, face)
	_lot_extras(btype, r, lot, face, apron)
	# The rest of the lot: extra shops and houses, yards, camps, caches...
	LotFiller.new(self).fill_lot(lot, r, apron, face)
	return bid


func _lot_extras(btype: String, r: Rect2i, lot: Rect2i, face: String, apron: Rect2i) -> void:
	# Dumpster behind or beside commercial buildings.
	if btype != "house" and btype != "casa_favela" and rng.randf() < 0.7:
		var dx := r.end.x + 1 if r.end.x + 2 < lot.end.x else r.position.x - 3
		var dy := r.position.y + 1
		if dx >= lot.position.x and world.in_bounds(dx + 1, dy) and world.solid[world.idx(dx, dy)] == 0 and world.solid[world.idx(dx + 1, dy)] == 0 \
				and world.building_at(dx, dy) == 0 and world.building_at(dx + 1, dy) == 0:
			bgen.place_prop("dumpster" if _br == null else "conteiner_lixo", dx, dy, 0, "dumpster")
	match btype:
		"gas_station":
			var py := apron.position.y + apron.size.y / 2
			for px in range(r.position.x - 1, r.end.x + 1, 4):
				if apron.has_point(Vector2i(px, py)) and world.solid[world.idx(px, py)] == 0:
					var oid := bgen.place_prop("gas_pump", px, py, 0)
					world.objects[oid]["fuel"] = rng.randf_range(40.0, 300.0)
		"hospital", "clinic":
			if apron.size.y >= 4:
				add_vehicle("van_white", Vector2(apron.position.x + 3.5, apron.position.y + apron.size.y * 0.5), 0.0, rng.randf_range(0.3, 0.8))
		"police":
			if apron.size.y >= 3:
				add_vehicle("police", Vector2(apron.position.x + 3.5, apron.position.y + apron.size.y * 0.5), 0.0, rng.randf_range(0.4, 0.9))
		"fire_station", "school", "church":
			for i in 3:
				var tx := rng.randi_range(lot.position.x, lot.end.x - 1)
				var ty := rng.randi_range(lot.position.y, lot.end.y - 1)
				# Keep trees off the apron and two tiles clear of the walls,
				# so none stands in front of a door.
				if world.building_at(tx, ty) == 0 and world.solid[world.idx(tx, ty)] == 0 and not apron.has_point(Vector2i(tx, ty)) \
						and not r.grow(2).has_point(Vector2i(tx, ty)):
					bgen.place_prop("tree_oak", tx, ty, 0)
	if btype in ["supermarket", "hardware", "motel", "bar", "restaurant", "office"] and apron.size.y >= 3 and rng.randf() < 0.6:
		var models := ["sedan_red", "sedan_blue", "sedan_white", "sedan_black", "pickup_gray", "van_white"]
		var cx := rng.randf_range(apron.position.x + 2.0, apron.end.x - 2.0)
		var model: String = models[rng.randi() % models.size()] if _br == null else _br.street_vehicle()
		add_vehicle(model, Vector2(cx, apron.position.y + apron.size.y * 0.5), PI * 0.5, rng.randf_range(0.3, 0.9))


## Splits a strip of width [param w] into lot widths (all >= 13).
func _split_widths(w: int) -> Array:
	var opts: Array = [[w]]
	if w >= 28:
		opts.append([w / 2, w - w / 2])
	if w >= 42:
		opts.append([w / 3, w / 3, w - 2 * (w / 3)])
	if w >= 44:
		opts.append([w / 2, w / 4, w - w / 2 - w / 4])
	return opts[rng.randi() % opts.size()]


func _half_rows() -> Array:
	var top := Rect2i(inner.position.x, inner.position.y, inner.size.x, inner.size.y / 2)
	var bottom := Rect2i(inner.position.x, top.end.y, inner.size.x, inner.end.y - top.end.y)
	var top_face := "n" if roads["n"] > 0 else "s"
	var bottom_face := "s" if roads["s"] > 0 else "n"
	return [[top, top_face], [bottom, bottom_face]]


func _city(kind: String) -> void:
	for row in _half_rows():
		var strip: Rect2i = row[0]
		var x0 := strip.position.x
		for wd in _split_widths(strip.size.x):
			var lot := Rect2i(x0, strip.position.y, int(wd), strip.size.y)
			_shop_lot(lot, row[1], PICKS[kind], "sidewalk")
			x0 += int(wd)


func _hospital_block() -> void:
	_paved_role(inner, "plaza", WorldData.Zone.CIVIC)
	var b: Array = BSIZE["hospital"]
	var bw := mini(rng.randi_range(int(b[0]), int(b[1])), inner.size.x - 4)
	var bh := mini(rng.randi_range(int(b[2]), int(b[3])), inner.size.y - 14)
	var face := "s" if roads["s"] > 0 else "n"
	var bx := inner.position.x + (inner.size.x - bw) / 2
	var by := inner.position.y + 3 if face == "s" else inner.end.y - 3 - bh
	var r := Rect2i(bx, by, bw, bh)
	var apron := Rect2i(inner.position.x + 2, r.end.y + 1, inner.size.x - 4, inner.end.y - r.end.y - 2) if face == "s" \
		else Rect2i(inner.position.x + 2, inner.position.y + 1, inner.size.x - 4, r.position.y - inner.position.y - 2)
	_parking(apron, WorldData.Zone.CIVIC)
	_add_building("hospital", r, face)
	for i in rng.randi_range(2, 4):
		add_vehicle("van_white", Vector2(rng.randf_range(apron.position.x + 2.0, apron.end.x - 2.0), apron.position.y + apron.size.y * 0.5),
			PI * 0.5 + rng.randf_range(-0.4, 0.4), rng.randf_range(0.2, 0.7))
	for i in rng.randi_range(1, 3):
		add_vehicle("wreck_burnt", Vector2(rng.randf_range(apron.position.x + 2.0, apron.end.x - 2.0), apron.position.y + apron.size.y * 0.5),
			rng.randf() * TAU, 0.0)
	for i in 6:
		var tx := rng.randi_range(inner.position.x, inner.end.x - 1)
		var ty := rng.randi_range(inner.position.y, inner.end.y - 1)
		if world.building_at(tx, ty) == 0 and world.solid[world.idx(tx, ty)] == 0 and not apron.has_point(Vector2i(tx, ty)):
			bgen.place_prop(["trash_can", "bench", "tree_dead", "traffic_cone"][rng.randi() % 4], tx, ty, 0, "trash")
	for i in 30:
		var dx := rng.randi_range(apron.position.x, apron.end.x - 1)
		var dy := rng.randi_range(apron.position.y, apron.end.y - 1)
		world.add_decal(dx, dy, "blood" if rng.randf() < 0.6 else "trail", rng.randi() % 2)


func _suburb() -> void:
	for row in _half_rows():
		var strip: Rect2i = row[0]
		var x0 := strip.position.x
		while x0 < strip.end.x:
			var wd := rng.randi_range(15, 20)
			if strip.end.x - (x0 + wd) < 15:
				wd = strip.end.x - x0
			var lot := Rect2i(x0, strip.position.y, wd, strip.size.y)
			if rng.randf() < 0.22:
				if _shop_lot(lot, row[1], PICKS["suburb_shop"], "sidewalk") == 0:
					_lot_house(lot, row[1])
			else:
				_lot_house(lot, row[1])
			x0 += wd


func _industrial_park() -> void:
	_paved_role(inner, "yard", WorldData.Zone.INDUSTRIAL)
	for row in _half_rows():
		var strip: Rect2i = row[0]
		var x0 := strip.position.x
		for wd in _split_widths(strip.size.x):
			var lot := Rect2i(x0, strip.position.y, int(wd), strip.size.y)
			var bid := _shop_lot(lot, row[1], PICKS["industrial"], "concrete")
			if bid > 0:
				world.fill_zone(lot, WorldData.Zone.INDUSTRIAL)
			# Chain-link fence around the yard with a gap on the street side.
			var gap := lot.position.x + lot.size.x / 2
			var fy := lot.position.y if row[1] == "n" else lot.end.y
			for x in range(lot.position.x + 1, lot.end.x - 1):
				if absi(x - gap) > 2 and world.building_at(x, fy) == 0 and world.building_at(x, fy - 1) == 0:
					world.set_edge(WorldData.Side.N, x, fy, "fence_chain", WorldData.Kind.FENCE)
			for i in rng.randi_range(2, 6):
				var px := rng.randi_range(lot.position.x + 1, lot.end.x - 2)
				var py := rng.randi_range(lot.position.y + 1, lot.end.y - 2)
				if world.building_at(px, py) == 0 and world.solid[world.idx(px, py)] == 0:
					var p: String = ["pallet", "oil_barrel", "crate_wood", "tire_stack"][rng.randi() % 4]
					bgen.place_prop(p, px, py, 0, "warehouse_crate" if p in ["pallet", "crate_wood"] else "")
			x0 += int(wd)


func _scatter_trees(r: Rect2i, chance: float, dead: bool = false) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i := world.idx(x, y)
			if world.building[i] != 0 or world.solid[i] != 0 or world.is_water(x, y) or world.zone[i] == WorldData.Zone.ROAD:
				continue
			var fl := world.floor_name_at(x, y)
			if fl.begins_with("soil") or not (GroundStyle.is_soft(fl) or fl.begins_with("gravel") or fl.begins_with("sand")):
				continue
			var roll := rng.randf()
			if roll < chance:
				var t: String = ["tree_pine", "tree_pine", "tree_oak", "tree_birch", "tree_dead" if dead else "tree_oak"][rng.randi() % 5]
				bgen.place_prop(t, x, y, 0)
			elif roll < chance * 1.3:
				bgen.place_prop("bush", x, y, 0)
			elif roll < chance * 1.35:
				bgen.place_rock(x, y)
			elif roll < chance * 1.8:
				bgen.place_prop(_v("grass_tuft", 3), x, y, 0, "", false)


func _forest(density: float) -> void:
	world.fill_zone(inner, WorldData.Zone.FOREST)
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			if rng.randf() < 0.7:
				world.floor[world.idx(x, y)] = world.floor_id(_v("forest_floor", 2))
	if rng.randf() < 0.35:
		var cx := rng.randi_range(inner.position.x + 6, inner.end.x - 16)
		var cy := rng.randi_range(inner.position.y + 6, inner.end.y - 14)
		_add_building("house", Rect2i(cx, cy, rng.randi_range(7, 9), rng.randi_range(6, 8)), "s")
		bgen.place_prop("log_pile", cx - 2, cy + 2, 0)
	if rng.randf() < 0.3:
		var fx := rng.randi_range(inner.position.x + 4, inner.end.x - 5)
		var fy := rng.randi_range(inner.position.y + 4, inner.end.y - 5)
		if world.solid[world.idx(fx, fy)] == 0:
			bgen.place_prop("campfire", fx, fy, 0, "", false)
			bgen.place_prop("crate_wood", fx + 2, fy, 0, "crate_generic")
	if rng.randf() < 0.45:
		LotFiller.new(self).wild_sites(inner)
	_scatter_trees(inner, density)


func _lake() -> void:
	var c := Vector2(inner.position.x + inner.size.x * 0.5, inner.position.y + inner.size.y * 0.5)
	var rad := Vector2(inner.size.x * rng.randf_range(0.28, 0.42), inner.size.y * rng.randf_range(0.25, 0.4))
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			var d := Vector2((x - c.x) / rad.x, (y - c.y) / rad.y).length()
			var i := world.idx(x, y)
			if d < 1.0:
				world.floor[i] = world.floor_id(_v("water", 3))
				world.zone[i] = WorldData.Zone.WATER
			elif d < 1.2:
				world.floor[i] = world.floor_id("sand_0" if rng.randf() < 0.7 else "mud_0")
				world.zone[i] = WorldData.Zone.PARK
			else:
				world.zone[i] = WorldData.Zone.FOREST
				if rng.randf() < 0.6:
					world.floor[i] = world.floor_id(_v("forest_floor", 2))
	if rng.randf() < 0.5:
		var hx := inner.position.x + 3
		var hy := inner.position.y + 3
		_add_building("house", Rect2i(hx, hy, 8, 7), "s")
	_scatter_trees(inner, 0.1)


## Sea along the world edge, a sandy beach, then scrubland. The shoreline is
## computed from world coordinates, so it runs on across sectors.
func _coast() -> void:
	var ox := key.x * S
	var oy := key.y * S
	for y in S:
		for x in S:
			var gx := ox + x
			var gy := oy + y
			var d := float(mini(mini(gx, gy), mini(WorldData.SIZE - 1 - gx, WorldData.SIZE - 1 - gy)))
			var shore := SHORE + (_vnoise(gx / 48.0, gy / 48.0, _seed + 17) - 0.5) * 50.0
			var i := world.idx(x, y)
			if d < shore:
				world.floor[i] = world.floor_id(_v("water", 3))
				world.zone[i] = WorldData.Zone.WATER
			elif d < shore + 9.0:
				world.floor[i] = world.floor_id("sand_0")
				world.zone[i] = WorldData.Zone.PARK
			elif d > shore + 16.0 and rng.randf() < 0.035:
				bgen.place_prop(["tree_pine", "tree_pine", "bush", "tree_dead"][rng.randi() % 4], x, y, 0)


func _crop_field(field: Rect2i) -> void:
	world.fill_zone(field, WorldData.Zone.FARM)
	for y in range(field.position.y, field.end.y):
		for x in range(field.position.x, field.end.x):
			world.set_floor(x, y, "soil_tilled_0" if (y - field.position.y) % 3 != 2 else _v("dirt", 2))
	var crops := ["potato", "cabbage", "corn", "carrot", "tomato", "strawberry"]
	var offset := rng.randi() % crops.size()
	for y in range(field.position.y, field.end.y):
		if (y - field.position.y) % 3 == 2:
			continue
		var crop: String = crops[((y - field.position.y) / 6 + offset) % crops.size()]
		for x in range(field.position.x + 1, field.end.x - 1):
			if rng.randf() < 0.5:
				var stage := 3 if rng.randf() < 0.35 else (2 if rng.randf() < 0.5 else 1)
				var oid := bgen.place_prop("crop_%s_%d" % [crop, stage], x, y, 0, "", false)
				world.objects[oid]["crop"] = {"type": crop, "stage": stage, "age": float(stage) * 5.0, "water": 0.5, "wild": true}
	for x in range(field.position.x, field.end.x):
		world.set_edge(WorldData.Side.N, x, field.position.y, "fence_wood", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.N, x, field.end.y, "fence_wood", WorldData.Kind.FENCE)
	for y in range(field.position.y, field.end.y):
		world.set_edge(WorldData.Side.W, field.position.x, y, "fence_wood", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.W, field.end.x, y, "fence_wood", WorldData.Kind.FENCE)
	var gx := field.position.x + field.size.x / 2
	world.set_edge(WorldData.Side.N, gx, field.position.y, "fence_wood", WorldData.Kind.GATE)
	world.doors[world.edge_key(WorldData.Side.N, gx, field.position.y)] = {"open": false,
		"locked": false, "hp": 20.0, "max_hp": 20.0, "barricade": 0, "barricade_hp": 0.0, "style": "gate", "key_id": 0}


func _farmstead() -> void:
	world.fill_zone(inner, WorldData.Zone.FARM)
	var top := inner.position.y + 2
	var hx := inner.position.x + 3
	_add_building("house", Rect2i(hx, top, rng.randi_range(10, 12), rng.randi_range(8, 10)), "s")
	var bx := hx + 16
	if bx + 14 < inner.end.x:
		_add_building("barn", Rect2i(bx, top, rng.randi_range(12, 14), rng.randi_range(10, 11)), "s")
	for y in range(top, top + 16):
		for x in range(inner.position.x + 1, inner.end.x - 1):
			if world.building_at(x, y) == 0 and rng.randf() < 0.5:
				world.set_floor(x, y, _v("dirt", 2))
	var wx := hx + 4
	if world.solid[world.idx(wx, top + 12)] == 0:
		bgen.place_prop("well", wx, top + 12, 0)
	for i in 4:
		var px := rng.randi_range(bx, mini(bx + 12, inner.end.x - 2))
		var py := top + 13 + i % 2
		if world.in_bounds(px, py) and world.solid[world.idx(px, py)] == 0 and world.building_at(px, py) == 0:
			bgen.place_prop("hay_bale", px, py, 0)
	var truck := add_vehicle("pickup_green", Vector2(hx + 2.0, top + 14.0), 0.0, rng.randf_range(0.4, 0.9))
	if not truck.is_empty():
		truck["locked"] = rng.randf() < 0.4
	var field := Rect2i(inner.position.x + 3, top + 18, inner.size.x - 6, inner.end.y - top - 21)
	if field.size.y >= 6:
		_crop_field(field)
	_scatter_trees(Rect2i(inner.position.x, inner.position.y, inner.size.x, 18), 0.03)


func _country() -> void:
	# Fields and pasture with a few homesteads and a roadside business.
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			if rng.randf() < 0.15:
				world.set_floor(x, y, _v("grass_dry", 2))
	var near_road := ""
	for side: String in ["s", "n"]:
		if roads[side] > 0:
			near_road = side
			break
	if near_road != "" and rng.randf() < 0.55:
		var strip := Rect2i(inner.position.x + rng.randi_range(2, 10), inner.position.y if near_road == "n" else inner.end.y - 24,
			34, 24)
		strip = strip.intersection(inner)
		_shop_lot(strip, near_road, PICKS["country"], "concrete")
	for i in rng.randi_range(0, 2):
		var lot := Rect2i(rng.randi_range(inner.position.x + 2, inner.end.x - 22), rng.randi_range(inner.position.y + 2, inner.end.y - 26), 18, 24)
		var clear := true
		for y in range(lot.position.y, lot.end.y):
			for x in range(lot.position.x, lot.end.x):
				if world.building_at(x, y) != 0 or world.zone[world.idx(x, y)] != WorldData.Zone.NONE:
					clear = false
					break
			if not clear:
				break
		if clear:
			_lot_house(lot, "s")
	if rng.randf() < 0.3:
		var f := Rect2i(inner.position.x + 4, inner.position.y + inner.size.y / 2, inner.size.x / 2, inner.size.y / 2 - 4)
		var free := true
		for y in range(f.position.y, f.end.y + 1):
			for x in range(f.position.x, f.end.x + 1):
				if world.building_at(x, y) != 0 or world.zone[world.idx(x, y)] != WorldData.Zone.NONE:
					free = false
		if free and f.size.y >= 6:
			_crop_field(f)
	LotFiller.new(self).wild_sites(inner)
	_scatter_trees(inner, 0.035)
