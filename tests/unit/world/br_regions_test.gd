extends "res://tests/framework/test_case.gd"
## BrRegions / BrGen: the Brazilian regions are few and fixed by the seed,
## never touch the starting town, the hospitals, the safe zones or the
## military bases, and the rest of the map keeps its old districts. A
## generated favela keeps every house door reachable from the streets.

const SEEDS := [1, 12345, 987654321]
## Old district names: every sector outside a region must get one of these.
const OLD_DISTRICTS := ["downtown", "urban", "suburb", "industrial", "country", "forest", "lake", "farm", "coast",
	"town", "military", "safezone", "hospital"]


func test_first_bairro_is_next_to_the_town_with_fixed_roles() -> void:
	for s: int in SEEDS:
		# Arrange
		var f := BrRegions.FIRST
		# Act
		var rows := BrRegions.bairro_roles(f, s)
		# Assert
		assert_eq(rows[0], ["comercio", "carnaval", "feira"], "shops face the town (seed %d)" % s)
		assert_eq(rows[1], ["metro", "metro", "metro"], "metro in the middle (seed %d)" % s)
		assert_eq(rows[2], ["favela", "favela", "favela"], "favela to the south (seed %d)" % s)
		assert_eq(BrRegions.bairro_origin(f + Vector2i(2, 2), s), f, "last sector belongs to the first bairro")
		assert_eq(BrRegions.bairro_name(f, s), "Morro da Aurora", "first bairro name")


func test_town_hospitals_and_safe_zones_are_never_in_a_region() -> void:
	for s: int in SEEDS:
		# Arrange
		var keep: Array[Vector2i] = [Vector2i(130, 128), Vector2i(126, 129), SectorGen.MILITARY_NEAR_TOWN]
		for y in range(126, 131):
			for x in range(126, 131):
				if SectorGen.is_town(Vector2i(x, y)):
					keep.append(Vector2i(x, y))
		for y in range(120, 136):
			for x in range(0, 6):
				if SectorGen.safe_zone_index(Vector2i(x, y)) >= 0:
					keep.append(Vector2i(x, y))
				if SectorGen.safe_zone_index(Vector2i(255 - x, y)) >= 0:
					keep.append(Vector2i(255 - x, y))
		# Act
		var bad: Array = []
		for k in keep:
			if BrRegions.role_at(k, s) != "":
				bad.append(k)
		# Assert
		assert_gt(keep.size(), 10.0, "sectors checked")
		assert_eq(bad, [], "protected sectors inside a region (seed %d)" % s)


func test_bairros_are_few_and_stay_clear_of_special_sectors() -> void:
	for s: int in SEEDS:
		# Act
		var all := BrRegions.all_bairros(s)
		var bad: Array = []
		for o: Vector2i in all:
			for y in range(o.y, o.y + BrRegions.SIZE):
				for x in range(o.x, o.x + BrRegions.SIZE):
					var k := Vector2i(x, y)
					if SectorGen.is_military(k, s) or SectorGen.edge_ring(k) <= SectorGen.COAST or SectorGen.is_town(k):
						bad.append(k)
					if BrRegions.bairro_origin(k, s) != o:
						bad.append(["origin", k])
		var share := all.size() * BrRegions.SIZE * BrRegions.SIZE / float(WorldData.SECTORS * WorldData.SECTORS)
		# Assert
		assert_gt(all.size(), 1.0, "more than the first bairro (seed %d)" % s)
		assert_lt(share, 0.05, "regions cover under 5%% of the map (seed %d)" % s)
		assert_eq(bad, [], "bairro sectors on special ground (seed %d)" % s)
		assert_eq(BrRegions.all_bairros(s), all, "placement is deterministic")


func test_orla_only_on_two_stretches_of_the_west_and_east_coasts() -> void:
	# Arrange
	var last := WorldData.SECTORS - 1
	# Act / Assert
	assert_true(BrRegions.is_orla(Vector2i(1, 120)), "west promenade")
	assert_true(BrRegions.is_orla(Vector2i(last - 1, 130)), "east promenade")
	assert_false(BrRegions.is_orla(Vector2i(1, 100)), "west coast further north stays a coast")
	assert_false(BrRegions.is_orla(Vector2i(128, 1)), "north coast stays a coast")
	assert_false(BrRegions.is_orla(Vector2i(0, 120)), "the outermost ring is the open sea")
	assert_eq(SectorGen.district(Vector2i(1, 100), 12345), "coast", "plain coast district")
	assert_eq(SectorGen.district(Vector2i(1, 120), 12345), BrRegions.ORLA, "promenade district")


func test_sectors_outside_regions_keep_their_old_districts() -> void:
	for s: int in SEEDS:
		# Arrange
		var rng := RandomNumberGenerator.new()
		rng.seed = s
		var bad: Array = []
		# Act
		for i in 400:
			var k := Vector2i(rng.randi_range(0, WorldData.SECTORS - 1), rng.randi_range(0, WorldData.SECTORS - 1))
			var d := SectorGen.district(k, s)
			if BrRegions.role_at(k, s) == "":
				if not d in OLD_DISTRICTS:
					bad.append([k, d])
			elif d != BrRegions.role_at(k, s):
				bad.append([k, d, "role"])
		# Assert
		assert_eq(bad, [], "district mismatches (seed %d)" % s)


func test_favela_doors_all_reach_the_streets() -> void:
	# Arrange
	var k := BrRegions.FIRST + Vector2i(1, 2)
	# Act
	var c := SectorGen.new().generate_sector(k, 12345)
	var reach := _reachable(c)
	var houses := 0
	var doors := 0
	var stuck: Array = []
	for b: Dictionary in c.buildings:
		if str(b["type"]) != "casa_favela":
			continue
		houses += 1
		for d: Vector2i in _door_outsides(c, b["rect"]):
			doors += 1
			if not reach.has(d):
				stuck.append([b["id"], d])
	# Assert
	assert_gt(houses, 30.0, "a dense favela")
	assert_gt(doors, houses - 0.5, "every house has a door")
	assert_eq(stuck, [], "doors opening onto blocked tiles")


func test_station_feira_and_carnaval_sectors_have_their_landmarks() -> void:
	# Arrange
	var f := BrRegions.FIRST
	# Act
	var station := _counts(SectorGen.new().generate_sector(f + Vector2i(1, 1), 12345))
	var feira := _counts(SectorGen.new().generate_sector(f + Vector2i(2, 0), 12345))
	var carnaval := _counts(SectorGen.new().generate_sector(f + Vector2i(1, 0), 12345))
	# Assert
	assert_eq(int(station.get("b:estacao_metro", 0)), 2, "two station halls")
	assert_gt(float(station.get("b:vagao_metro", 0)), 0.5, "a train at the platform")
	assert_gt(float(station.get("catraca", 0)), 3.5, "turnstiles")
	var stalls := 0
	for n: String in feira.keys():
		if n.begins_with("barraca_"):
			stalls += int(feira[n])
	assert_gt(float(stalls), 15.0, "feira stalls")
	assert_gt(float(carnaval.get("grade_contencao", 0)), 20.0, "crowd barriers along the parade")


func test_orla_sector_has_calcadao_sand_and_kiosks() -> void:
	# Arrange
	var k := Vector2i(1, 127)
	# Act
	var c := SectorGen.new().generate_sector(k, 12345)
	var calcadao := 0
	var sand := 0
	for y in c.h:
		var f := c.floor_name_at(BrGen.CALCADAO_FROM + 2 - 64, y)
		if f.begins_with("calcadao"):
			calcadao += 1
		if c.floor_name_at(BrGen.CALCADAO_FROM - 4 - 64, y).begins_with("sand"):
			sand += 1
	var n := _counts(c)
	# Assert
	assert_eq(calcadao, c.h, "calçadão along the whole sector")
	assert_eq(sand, c.h, "sand between the sea and the calçadão")
	assert_gt(float(n.get("tree_coqueiro", 0)), 2.5, "coconut palms")


func test_favela_lajes_are_open_terraces_with_a_water_tank() -> void:
	# Arrange
	var c := SectorGen.new().generate_sector(BrRegions.FIRST + Vector2i(1, 2), 12345)
	var houses: Array = []
	for b: Dictionary in c.buildings:
		if str(b["type"]) == "casa_favela" and bool(b.get("laje", false)):
			houses.append(b)
	assert_gt(float(houses.size()), 3.0, "several favela houses have a laje")
	var ground: Dictionary = houses[0]
	var top := int(ground["floors"])
	# Act
	var lc := PocketGen.new().generate(0, ground, int(ground["id"]), top, 12345)
	var lb: Dictionary = lc.buildings[0]
	var rr: Array = lb["rect"]
	var r := Rect2i(int(rr[0]), int(rr[1]), int(rr[2]), int(rr[3]))
	var roofs := 0
	var walls := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if lc.roof[lc.idx(x, y)] != 0:
				roofs += 1
			for side: int in [WorldData.Side.N, WorldData.Side.W]:
				if lc.has_edge(side, x, y) and lc.edge_kind(side, x, y) != WorldData.Kind.FENCE:
					walls += 1
	var rail := 0
	for x in range(r.position.x, r.end.x):
		for y2: int in [r.position.y, r.end.y]:
			if lc.has_edge(WorldData.Side.N, x, y2) and lc.edge_kind(WorldData.Side.N, x, y2) == WorldData.Kind.FENCE:
				rail += 1
	var n := _counts(lc)
	# Assert
	assert_true(bool(lb.get("laje", false)), "the top level is the laje")
	assert_eq(roofs, 0, "open to the sky (outdoors)")
	assert_eq(walls, 0, "no walls on a laje")
	assert_eq(rail, r.size.x * 2, "railing along the north and south sides")
	assert_eq(int(n.get("caixa_dagua", 0)), 1, "a water tank")
	assert_eq(int(n.get("stairs_down", 0)), 1, "stairs back down")
	assert_eq(int(n.get("stairs_up", 0)), 0, "nothing above the laje")
	assert_eq(WorldRenderer.visual_storeys(ground), top - 1, "a laje is not drawn as a storey from the street")


# --- helpers -------------------------------------------------------------------

## Tiles reachable on foot from the sector border (roads run along it).
func _reachable(c: MapCanvas) -> Dictionary:
	var seen := {}
	var todo: Array[Vector2i] = []
	for x in c.w:
		for y: int in [0, c.h - 1]:
			if _walkable(c, x, y):
				todo.append(Vector2i(x, y))
	for y in c.h:
		for x: int in [0, c.w - 1]:
			if _walkable(c, x, y):
				todo.append(Vector2i(x, y))
	while not todo.is_empty():
		var p: Vector2i = todo.pop_back()
		if seen.has(p):
			continue
		seen[p] = true
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q := p + d
			if c.in_bounds(q.x, q.y) and not seen.has(q) and _walkable(c, q.x, q.y) and not _wall_between(c, p, q):
				todo.append(q)
	return seen


func _walkable(c: MapCanvas, x: int, y: int) -> bool:
	return c.building_at(x, y) == 0 and c.solid[c.idx(x, y)] == 0 and not c.is_water(x, y)


func _wall_between(c: MapCanvas, a: Vector2i, b: Vector2i) -> bool:
	if a.y == b.y:
		var k := c.edge_kind(WorldData.Side.W, maxi(a.x, b.x), a.y)
		return c.has_edge(WorldData.Side.W, maxi(a.x, b.x), a.y) and k != WorldData.Kind.DOORWAY and k != WorldData.Kind.GATE
	var k2 := c.edge_kind(WorldData.Side.N, a.x, maxi(a.y, b.y))
	return c.has_edge(WorldData.Side.N, a.x, maxi(a.y, b.y)) and k2 != WorldData.Kind.DOORWAY and k2 != WorldData.Kind.GATE


## Outside tiles in front of the exterior doors of the building rect [param rr].
func _door_outsides(c: MapCanvas, rr: Array) -> Array[Vector2i]:
	var r := Rect2i(int(rr[0]), int(rr[1]), int(rr[2]), int(rr[3]))
	var out: Array[Vector2i] = []
	for x in range(r.position.x, r.end.x):
		if _is_door(c, WorldData.Side.N, x, r.position.y):
			out.append(Vector2i(x, r.position.y - 1))
		if _is_door(c, WorldData.Side.N, x, r.end.y):
			out.append(Vector2i(x, r.end.y))
	for y in range(r.position.y, r.end.y):
		if _is_door(c, WorldData.Side.W, r.position.x, y):
			out.append(Vector2i(r.position.x - 1, y))
		if _is_door(c, WorldData.Side.W, r.end.x, y):
			out.append(Vector2i(r.end.x, y))
	return out


func _is_door(c: MapCanvas, side: int, x: int, y: int) -> bool:
	if not c.in_bounds(x, y) or not c.has_edge(side, x, y):
		return false
	var k := c.edge_kind(side, x, y)
	return k == WorldData.Kind.DOOR or k == WorldData.Kind.DOORWAY


## Counts of props by name plus "b:<type>" for buildings.
func _counts(c: MapCanvas) -> Dictionary:
	var n := {}
	for o: Dictionary in c.objects.values():
		n[o["type"]] = int(n.get(o["type"], 0)) + 1
	for b: Dictionary in c.buildings:
		var key := "b:" + str(b["type"])
		n[key] = int(n.get(key, 0)) + 1
	return n
