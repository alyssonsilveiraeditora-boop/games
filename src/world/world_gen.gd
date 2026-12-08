class_name WorldGen
extends RefCounted
## Generates the town of Santa Aurora into a [MapCanvas] (stamped into the
## middle of the streamed [WorldData] by [method WorldData.stamp]). The
## helpers (roads, lots, parking, vehicles) are shared with [SectorGen].
##
## The street plan and lot layout are fixed (players learn the town across
## runs); building interiors, materials, furniture, vehicles and decoration
## vary with [param layout_seed]. Loot is NOT generated here — containers are
## filled lazily on first access (see [LootSystem]).
##
## Usage:
## [codeblock]
## var canvas := WorldGen.new().generate(12345)
## [/codeblock]

const SIZE := 192

var world: MapCanvas
var rng := RandomNumberGenerator.new()
var bgen: BuildingGen
## Building ids by type, for spawns and narrative placement.
var buildings_by_type: Dictionary = {}
var _next_vehicle := 1
## Ground option per role for the area being generated (see [GroundStyle]).
var ground_style: Dictionary = {}


## Generates and returns a complete world.
func generate(layout_seed: int) -> MapCanvas:
	rng.seed = layout_seed
	world = MapCanvas.new()
	world.setup(SIZE, SIZE)
	bgen = BuildingGen.new(world, rng)
	ground_style = GroundStyle.for_area("town", layout_seed)
	_base_terrain()
	_roads()
	_residential()
	_industrial()
	_civic()
	_commercial()
	_school_apartments()
	_farm()
	_forests_and_lake()
	_street_furniture()
	_vehicles()
	_choose_spawn()
	return world


func _v(base: String, count: int) -> String:
	return "%s_%d" % [base, rng.randi() % count]


## Floor for tile (x, y) of [param role] in the current area's ground style.
func _gs(role: String, x: int, y: int) -> String:
	var opt: Array = ground_style.get(role, GroundStyle.choose("rural", role, 0))
	return GroundStyle.tile(opt, x, y, rng)


## Paves [param r] with one ground option ([GroundStyle] [family, variants, joints]).
func _paved_opt(r: Rect2i, opt: Array, zone: int) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			world.set_floor(x, y, GroundStyle.tile(opt, x, y, rng))
	world.fill_zone(r, zone)


## Paves [param r] with the current area's style for [param role].
func _paved_role(r: Rect2i, role: String, zone: int) -> void:
	_paved_opt(r, ground_style.get(role, GroundStyle.choose("rural", role, 0)), zone)


func _add_building(btype: String, r: Rect2i, side: String) -> int:
	var bid := bgen.build(btype, r, side)
	if not buildings_by_type.has(btype):
		buildings_by_type[btype] = []
	buildings_by_type[btype].append(bid)
	return bid


# --- Terrain & roads -------------------------------------------------------

func _base_terrain() -> void:
	for y in world.h:
		for x in world.w:
			var r := rng.randf()
			var name := _v("grass", 4)
			if r < 0.08:
				name = _v("grass_dry", 2)
			elif r < 0.1:
				name = _v("dirt", 2)
			world.floor[world.idx(x, y)] = world.floor_id(name)


func _road_h(y0: int, x0: int, x1: int, sidewalks: bool = true) -> void:
	for x in range(x0, x1 + 1):
		for dy in 4:
			var name := _v("asphalt", 3)
			if rng.randf() < 0.06:
				name = _v("asphalt_crack", 2)
			if dy == 1 and x % 3 != 0:
				name = "asphalt_line_x"
			world.set_floor(x, y0 + dy, name)
			if world.in_bounds(x, y0 + dy):
				world.zone[world.idx(x, y0 + dy)] = WorldData.Zone.ROAD
		if sidewalks:
			for dy in [-2, -1, 4, 5]:
				world.set_floor(x, y0 + dy, _gs("walk", x, y0 + dy))
				if world.in_bounds(x, y0 + dy):
					world.zone[world.idx(x, y0 + dy)] = WorldData.Zone.ROAD


func _road_v(x0: int, y0: int, y1: int, sidewalks: bool = true) -> void:
	for y in range(y0, y1 + 1):
		for dx in 4:
			var name := _v("asphalt", 3)
			if rng.randf() < 0.06:
				name = _v("asphalt_crack", 2)
			if dx == 1 and y % 3 != 0:
				name = "asphalt_line_y"
			world.set_floor(x0 + dx, y, name)
			if world.in_bounds(x0 + dx, y):
				world.zone[world.idx(x0 + dx, y)] = WorldData.Zone.ROAD
		if sidewalks:
			for dx in [-2, -1, 4, 5]:
				if world.zone[world.idx(clampi(x0 + dx, 0, world.w - 1), clampi(y, 0, world.h - 1))] == WorldData.Zone.ROAD and world.floor_name_at(clampi(x0 + dx, 0, world.w - 1), clampi(y, 0, world.h - 1)).begins_with("asphalt"):
					continue
				world.set_floor(x0 + dx, y, _gs("walk", x0 + dx, y))
				if world.in_bounds(x0 + dx, y):
					world.zone[world.idx(x0 + dx, y)] = WorldData.Zone.ROAD


func _clear_intersection(x0: int, y0: int) -> void:
	for y in range(y0, y0 + 4):
		for x in range(x0, x0 + 4):
			world.set_floor(x, y, _v("asphalt", 3))


func _roads() -> void:
	_road_h(58, 0, SIZE - 1)
	_road_h(122, 0, SIZE - 1)
	_road_h(26, 0, 97)
	_road_v(44, 0, SIZE - 1)
	_road_v(100, 0, 127)
	_road_v(150, 0, 127)
	for x0 in [44, 100, 150]:
		for y0 in [58, 122]:
			_clear_intersection(x0, y0)
	_clear_intersection(44, 26)
	# Gravel road towards the lake and farm.
	for y in range(128, SIZE):
		for x in [101, 102]:
			world.set_floor(x, y, _v("gravel", 2))
			world.zone[world.idx(x, y)] = WorldData.Zone.ROAD


# --- Residential -----------------------------------------------------------

## A fenced lot with a house; [param side] is the street side.
func _lot_house(lot: Rect2i, side: String) -> void:
	# Front and back yards: the area's lawn (its worn variant is the rare one).
	for y in range(lot.position.y, lot.end.y):
		for x in range(lot.position.x, lot.end.x):
			world.set_floor(x, y, _gs("lawn", x, y))
	world.fill_zone(lot, WorldData.Zone.RESIDENTIAL)
	var hw := rng.randi_range(9, mini(13, lot.size.x - 4))
	var hh := rng.randi_range(8, mini(11, lot.size.y - 7))
	var hx := lot.position.x + (lot.size.x - hw) / 2 + rng.randi_range(-1, 1)
	var hy := lot.end.y - hh - 4 if side == "s" else lot.position.y + 4
	var house := Rect2i(hx, hy, hw, hh)
	_add_building("house", house, side)
	# Path from door side to the street.
	var path_x := hx + hw / 2
	if side == "s":
		for y in range(house.end.y, lot.end.y):
			world.set_floor(path_x, y, _gs("plaza", path_x, y))
	else:
		for y in range(lot.position.y, house.position.y):
			world.set_floor(path_x, y, _gs("plaza", path_x, y))
	# Picket fence along the street side with a gate on the path.
	var fy := lot.end.y if side == "s" else lot.position.y
	for x in range(lot.position.x, lot.end.x):
		if x == path_x:
			world.add_door(WorldData.Side.N, x, fy, "fence_picket", "gate", false, 20.0)
			world.set_edge(WorldData.Side.N, x, fy, "fence_picket", WorldData.Kind.GATE)
			world.doors[world.edge_key(WorldData.Side.N, x, fy)] = {"open": false, "locked": false, "hp": 20.0,
				"max_hp": 20.0, "barricade": 0, "barricade_hp": 0.0, "style": "gate", "key_id": 0}
		elif x != path_x + 3 or rng.randf() < 0.5:
			world.set_edge(WorldData.Side.N, x, fy, "fence_picket", WorldData.Kind.FENCE)
	# Back fence (wood) and side fences, with gaps.
	var by := lot.position.y if side == "s" else lot.end.y
	for x in range(lot.position.x, lot.end.x):
		if rng.randf() < 0.85:
			world.set_edge(WorldData.Side.N, x, by, "fence_wood", WorldData.Kind.FENCE)
	for y in range(lot.position.y, lot.end.y):
		if rng.randf() < 0.8:
			world.set_edge(WorldData.Side.W, lot.position.x, y, "fence_wood", WorldData.Kind.FENCE)
	# Yard decoration.
	for i in rng.randi_range(2, 5):
		var tx := rng.randi_range(lot.position.x + 1, lot.end.x - 2)
		var ty := rng.randi_range(lot.position.y + 1, lot.end.y - 2)
		if world.building_at(tx, ty) == 0 and world.solid[world.idx(tx, ty)] == 0 and abs(tx - path_x) > 1:
			var tree: String = ["tree_oak", "tree_birch", "tree_pine", "bush", "bush", "hedge"][rng.randi() % 6]
			bgen.place_prop(tree, tx, ty, 0)
	for i in rng.randi_range(3, 8):
		var gx := rng.randi_range(lot.position.x, lot.end.x - 1)
		var gy := rng.randi_range(lot.position.y, lot.end.y - 1)
		if world.building_at(gx, gy) == 0 and world.solid[world.idx(gx, gy)] == 0:
			bgen.place_prop(_v("grass_tuft", 3) if rng.randf() < 0.8 else "flowers", gx, gy, 0, "", false)
	var mx := path_x + 2
	var my := lot.end.y - 1 if side == "s" else lot.position.y
	if world.solid[world.idx(mx, my)] == 0:
		bgen.place_prop("mailbox", mx, my, 0, "trash")
	var tx2 := path_x - 2
	if world.solid[world.idx(tx2, my)] == 0 and world.building_at(tx2, my) == 0:
		bgen.place_prop("trash_can", tx2, my, 0, "trash")
	# Rain barrel in some backyards.
	if rng.randf() < 0.3:
		var rx := house.position.x - 1
		var ry := house.position.y + 1
		if world.in_bounds(rx, ry) and world.solid[world.idx(rx, ry)] == 0 and world.building_at(rx, ry) == 0:
			var oid := bgen.place_prop("rain_collector", rx, ry, 0)
			world.objects[oid]["water"] = rng.randf_range(10.0, 60.0)


func _residential() -> void:
	# Block A/B north of the local street (door faces south onto y=26 street).
	for lot in [Rect2i(1, 1, 20, 22), Rect2i(21, 1, 20, 22), Rect2i(50, 1, 16, 22), Rect2i(66, 1, 16, 22), Rect2i(82, 1, 15, 22)]:
		_lot_house(lot, "s")
	# Between local street and the avenue (doors face the avenue, south).
	for lot in [Rect2i(1, 32, 20, 23), Rect2i(21, 32, 20, 23), Rect2i(50, 32, 16, 23), Rect2i(66, 32, 16, 23), Rect2i(82, 32, 15, 23)]:
		_lot_house(lot, "s")
	# Block E south of the avenue: two rows facing the two streets.
	for lot in [Rect2i(1, 64, 20, 27), Rect2i(21, 64, 20, 27)]:
		_lot_house(lot, "n")
	for lot in [Rect2i(1, 92, 20, 27), Rect2i(21, 92, 20, 27)]:
		_lot_house(lot, "s")


# --- Industrial / commercial / civic --------------------------------------

func _paved(r: Rect2i, base: String, variants: int, zone: int) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			world.set_floor(x, y, _v(base, variants))
	world.fill_zone(r, zone)


func _parking(r: Rect2i, zone: int) -> void:
	_paved(r, "parking", 1, zone)
	for x in range(r.position.x, r.end.x, 3):
		for y in [r.position.y, r.end.y - 1]:
			world.set_floor(x, y, "parking_line_0")


func _industrial() -> void:
	_paved_role(Rect2i(106, 0, 42, 56), "yard", WorldData.Zone.INDUSTRIAL)
	_add_building("warehouse", Rect2i(110, 5, 30, 17), "s")
	_add_building("mechanic", Rect2i(110, 36, 20, 14), "s")
	_parking(Rect2i(132, 38, 13, 14), WorldData.Zone.INDUSTRIAL)
	for i in 6:
		bgen.place_prop("oil_barrel" if i % 2 == 0 else "pallet", 141 + (i % 3), 24 + i / 3, 0, "warehouse_crate" if i % 2 == 1 else "")
	bgen.place_prop("dumpster", 112, 26, 0, "dumpster")
	_paved_role(Rect2i(156, 0, 36, 56), "yard", WorldData.Zone.INDUSTRIAL)
	_add_building("warehouse", Rect2i(162, 5, 24, 16), "s")
	# Gas station: shop + pump island.
	_paved(Rect2i(160, 30, 30, 26), "asphalt", 3, WorldData.Zone.COMMERCIAL)
	_add_building("gas_station", Rect2i(168, 32, 12, 9), "s")
	for px in [166, 171, 176, 181]:
		var oid := bgen.place_prop("gas_pump", px, 48, 0)
		world.objects[oid]["fuel"] = rng.randf_range(80.0, 400.0)
	bgen.place_prop("dumpster", 183, 33, 0, "dumpster")


func _civic() -> void:
	_paved_role(Rect2i(50, 64, 48, 56), "plaza", WorldData.Zone.CIVIC)
	# Lawn islands (5 x 5 beds) instead of salt-and-pepper grass on the paving.
	for by in range(64, 120, 7):
		for bx in range(50, 98, 7):
			if rng.randf() < 0.45:
				for y in range(by + 1, mini(by + 6, 120)):
					for x in range(bx + 1, mini(bx + 6, 98)):
						world.set_floor(x, y, _gs("lawn", x, y))
	_add_building("police", Rect2i(54, 68, 24, 15), "s")
	_parking(Rect2i(54, 86, 24, 6), WorldData.Zone.CIVIC)
	_add_building("clinic", Rect2i(56, 96, 26, 17), "s")
	_parking(Rect2i(82, 70, 13, 20), WorldData.Zone.CIVIC)
	bgen.place_prop("dumpster", 80, 100, 0, "dumpster")


func _commercial() -> void:
	_paved_role(Rect2i(106, 64, 42, 56), "plaza", WorldData.Zone.COMMERCIAL)
	_add_building("supermarket", Rect2i(108, 66, 28, 19), "s")
	_parking(Rect2i(108, 88, 28, 8), WorldData.Zone.COMMERCIAL)
	_add_building("pharmacy", Rect2i(110, 104, 12, 10), "s")
	_add_building("restaurant", Rect2i(126, 102, 16, 12), "s")
	bgen.place_prop("dumpster", 138, 68, 0, "dumpster")
	bgen.place_prop("dumpster", 124, 98, 0, "dumpster")
	for x in [112, 120, 130]:
		bgen.place_prop("bench", x, 117, 0, "", true)


func _school_apartments() -> void:
	_paved_role(Rect2i(156, 64, 36, 56), "lawn", WorldData.Zone.CIVIC)
	_add_building("school", Rect2i(160, 67, 28, 20), "s")
	_paved_role(Rect2i(160, 88, 28, 5), "plaza", WorldData.Zone.CIVIC)
	_add_building("apartments", Rect2i(162, 98, 24, 15), "s")
	world.fill_zone(Rect2i(160, 96, 30, 20), WorldData.Zone.RESIDENTIAL)
	for i in 8:
		var tx := rng.randi_range(157, 190)
		var ty := rng.randi_range(88, 118)
		if world.building_at(tx, ty) == 0 and world.solid[world.idx(tx, ty)] == 0:
			bgen.place_prop("tree_oak", tx, ty, 0)


# --- Farm ------------------------------------------------------------------

func _farm() -> void:
	world.fill_zone(Rect2i(50, 128, 48, 64), WorldData.Zone.FARM)
	_add_building("house", Rect2i(54, 132, 12, 10), "e")
	_add_building("barn", Rect2i(72, 131, 14, 12), "s")
	# Dirt yard.
	for y in range(130, 148):
		for x in range(66, 98):
			if world.building_at(x, y) == 0 and rng.randf() < 0.7:
				world.set_floor(x, y, _v("dirt", 2))
	bgen.place_prop("well", 68, 145, 0)
	for i in 6:
		bgen.place_prop("hay_bale", 88 + i % 3, 140 + i / 3, 0)
	bgen.place_prop("log_pile", 90, 134, 0)
	# Fields with crops behind a fence.
	var field := Rect2i(54, 152, 40, 34)
	for y in range(field.position.y, field.end.y):
		for x in range(field.position.x, field.end.x):
			world.set_floor(x, y, "soil_tilled_0" if (y - field.position.y) % 3 != 2 else _v("dirt", 2))
	var crops := ["potato", "cabbage", "corn", "carrot", "tomato", "strawberry"]
	for y in range(field.position.y, field.end.y):
		if (y - field.position.y) % 3 == 2:
			continue
		var crop: String = crops[((y - field.position.y) / 6) % crops.size()]
		for x in range(field.position.x + 1, field.end.x - 1):
			if rng.randf() < 0.55:
				var stage := 3 if rng.randf() < 0.35 else (2 if rng.randf() < 0.5 else 1)
				var oid := bgen.place_prop("crop_%s_%d" % [crop, stage], x, y, 0, "", false)
				world.objects[oid]["crop"] = {"type": crop, "stage": stage, "age": float(stage) * 5.0, "water": 0.5, "wild": true}
	for x in range(field.position.x, field.end.x):
		world.set_edge(WorldData.Side.N, x, field.position.y, "fence_wood", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.N, x, field.end.y, "fence_wood", WorldData.Kind.FENCE)
	for y in range(field.position.y, field.end.y):
		world.set_edge(WorldData.Side.W, field.position.x, y, "fence_wood", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.W, field.end.x, y, "fence_wood", WorldData.Kind.FENCE)
	world.set_edge(WorldData.Side.N, field.position.x + 20, field.position.y, "fence_wood", WorldData.Kind.GATE)
	world.doors[world.edge_key(WorldData.Side.N, field.position.x + 20, field.position.y)] = {"open": false,
		"locked": false, "hp": 20.0, "max_hp": 20.0, "barricade": 0, "barricade_hp": 0.0, "style": "gate", "key_id": 0}


# --- Nature ----------------------------------------------------------------

func _forests_and_lake() -> void:
	var lake_c := Vector2(152, 162)
	var lake_r := Vector2(18, 12)
	for y in range(128, SIZE):
		for x in range(106, SIZE):
			var d := Vector2((x - lake_c.x) / lake_r.x, (y - lake_c.y) / lake_r.y).length()
			var i := world.idx(x, y)
			if d < 1.0:
				world.floor[i] = world.floor_id(_v("water", 3))
				world.zone[i] = WorldData.Zone.WATER
			elif d < 1.18:
				world.floor[i] = world.floor_id("sand_0" if rng.randf() < 0.7 else "mud_0")
				world.zone[i] = WorldData.Zone.PARK
			else:
				world.zone[i] = WorldData.Zone.FOREST
	for r in [Rect2i(0, 128, 42, 64), Rect2i(106, 128, 86, 64)]:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var i := world.idx(x, y)
				if world.zone[i] == WorldData.Zone.WATER or world.floor_name_at(x, y).begins_with("sand") or world.floor_name_at(x, y).begins_with("gravel"):
					continue
				world.zone[i] = WorldData.Zone.FOREST
				world.floor[i] = world.floor_id(_v("forest_floor", 2) if rng.randf() < 0.7 else _v("grass", 4))
	# Hunting cabin in the woods.
	_add_building("house", Rect2i(118, 176, 8, 7), "n")
	for y in range(128, SIZE):
		for x in range(0, SIZE):
			var i := world.idx(x, y)
			if world.zone[i] != WorldData.Zone.FOREST or world.building_at(x, y) != 0 or world.solid[i] != 0:
				continue
			if world.floor_name_at(x, y).begins_with("gravel"):
				continue
			var roll := rng.randf()
			if roll < 0.14:
				var t: String = ["tree_pine", "tree_pine", "tree_oak", "tree_birch", "tree_dead"][rng.randi() % 5]
				bgen.place_prop(t, x, y, 0)
			elif roll < 0.18:
				bgen.place_prop("bush", x, y, 0)
			elif roll < 0.185:
				bgen.place_prop("rock", x, y, 0)
			elif roll < 0.19:
				bgen.place_prop("log_pile", x, y, 0)
			elif roll < 0.26:
				bgen.place_prop(_v("grass_tuft", 3), x, y, 0, "", false)
	# Scattered trees in the outskirts north and west of town.
	for i in 140:
		var x := rng.randi_range(0, SIZE - 1)
		var y := rng.randi_range(0, 127)
		var ii := world.idx(x, y)
		if world.zone[ii] == WorldData.Zone.NONE and world.solid[ii] == 0 and world.building_at(x, y) == 0:
			bgen.place_prop(["tree_oak", "tree_birch", "bush"][rng.randi() % 3], x, y, 0)


func _street_furniture() -> void:
	# Lamps along the avenues.
	for x in range(4, SIZE, 10):
		for y in [57, 62, 121, 126]:
			if world.solid[world.idx(x, y)] == 0:
				var oid := bgen.place_prop("street_lamp", x, y, 0)
				world.objects[oid]["light"] = true
	for y in range(4, 128, 10):
		for x in [43, 48, 99, 104, 149, 154]:
			if world.in_bounds(x, y) and world.solid[world.idx(x, y)] == 0 and world.zone[world.idx(x, y)] == WorldData.Zone.ROAD:
				var oid := bgen.place_prop("street_lamp", x, y, 0)
				world.objects[oid]["light"] = true
	for p in [Vector2i(60, 57), Vector2i(124, 63), Vector2i(30, 121)]:
		bgen.place_prop("bus_stop", p.x, p.y, 0)
	for i in 14:
		var x := rng.randi_range(0, SIZE - 1)
		var y: int = [57, 62, 121, 126][rng.randi() % 4]
		if world.solid[world.idx(x, y)] == 0:
			bgen.place_prop(["fire_hydrant", "trash_can", "bench", "traffic_cone"][rng.randi() % 4], x, y, 0, "trash")


# --- Vehicles --------------------------------------------------------------

## Creates a vehicle record. Heading in radians (0 = +x).
func add_vehicle(model: String, pos: Vector2, heading: float, cond: float) -> Dictionary:
	var v := {
		"vid": _next_vehicle, "model": model, "x": pos.x, "y": pos.y, "heading": heading,
		"speed": 0.0, "fuel": rng.randf_range(0.0, 0.7) * 50.0, "fuel_max": 50.0,
		"battery": rng.randf_range(0.0, 1.0), "engine": clampf(cond + rng.randf_range(-0.2, 0.1), 0.0, 1.0),
		"tires": [rng.randf_range(0.4, 1.0), rng.randf_range(0.4, 1.0), rng.randf_range(0.4, 1.0), rng.randf_range(0.4, 1.0)],
		"body": clampf(cond, 0.1, 1.0), "lights": rng.randf() < 0.8, "headlights_on": false,
		"locked": rng.randf() < 0.6, "key_in": rng.randf() < 0.12, "key_id": _next_vehicle,
		"alarm": rng.randf() < 0.2, "running": false,
		"trunk": {"loot": "car_trunk", "gen": false, "items": [], "cap": 40.0 if model.begins_with("van") else (60.0 if model.begins_with("pickup") else 30.0), "cold": false},
		"glove": {"loot": "car_glovebox", "gen": false, "items": [], "cap": 2.0, "cold": false},
		"wreck": model == "wreck_burnt",
	}
	if v["wreck"]:
		v["fuel"] = 0.0
		v["engine"] = 0.0
	_next_vehicle += 1
	world.vehicles.append(v)
	return v


func _vehicles() -> void:
	var models := ["sedan_red", "sedan_blue", "sedan_white", "sedan_black", "pickup_green", "pickup_gray", "van_white"]
	# Abandoned along avenues (east-west lanes) and streets.
	for i in 16:
		var x := rng.randf_range(4.0, SIZE - 4.0)
		var y: float = [59.0, 60.6, 123.0, 124.6, 27.0][rng.randi() % 5]
		if x > 40 and x < 52 or x > 96 and x < 108 or x > 146 and x < 158:
			continue
		var model: String = models[rng.randi() % models.size()]
		if rng.randf() < 0.12:
			model = "wreck_burnt"
		var heading := (0.0 if rng.randf() < 0.5 else PI) + rng.randf_range(-0.35, 0.35)
		add_vehicle(model, Vector2(x, y), heading, rng.randf_range(0.3, 0.95))
	for i in 7:
		var y := rng.randf_range(4.0, 120.0)
		var x: float = [45.0, 46.6, 101.0, 102.6, 151.0, 152.6][rng.randi() % 6]
		if y > 52 and y < 66 or y > 116:
			continue
		add_vehicle(models[rng.randi() % models.size()], Vector2(x, y), PI * 0.5 + (0.0 if rng.randf() < 0.5 else PI) + rng.randf_range(-0.3, 0.3), rng.randf_range(0.3, 0.9))
	# Parked: police, supermarket, mechanic, farm.
	add_vehicle("police", Vector2(58.5, 88.5), 0.0, 0.85)
	add_vehicle("police", Vector2(66.5, 88.5), 0.0, 0.7)
	add_vehicle("sedan_white", Vector2(113.5, 91.5), PI * 0.5, 0.8)
	add_vehicle("van_white", Vector2(126.5, 91.5), PI * 0.5, 0.75)
	add_vehicle("pickup_gray", Vector2(136.5, 44.5), PI * 0.5, 0.6)
	var farm_truck := add_vehicle("pickup_green", Vector2(70.0, 146.0), 0.0, 0.9)
	farm_truck["locked"] = false
	add_vehicle("sedan_red", Vector2(186.0, 42.0), PI * 0.5, 0.7)


func _choose_spawn() -> void:
	var houses: Array = buildings_by_type.get("house", [])
	if houses.is_empty():
		world.spawn_point = Vector2(20, 40)
		return
	# Start in the first lot of the block south of the local street.
	var bid: int = houses[5] if houses.size() > 5 else houses[0]
	var b: Dictionary = world.buildings[bid - 1]
	b["start_house"] = true
	var r: Array = b["rect"]
	for y in range(int(r[1]) + 1, int(r[1]) + int(r[3]) - 1):
		for x in range(int(r[0]) + 1, int(r[0]) + int(r[2]) - 1):
			if world.solid[world.idx(x, y)] == 0:
				world.spawn_point = Vector2(x + 0.5, y + 0.5)
				# Unlock the start house's exterior doors.
				for k in world.doors.keys():
					var e := world.key_to_edge(k)
					if abs(e.x - (int(r[0]) + int(r[2]) / 2)) < 10 and abs(e.y - (int(r[1]) + int(r[3]) / 2)) < 8:
						world.doors[k]["locked"] = false
				return
