extends "res://tests/framework/test_case.gd"
## SectorGen: deterministic sectors, roads that both neighbours agree on,
## every new building type buildable with loot tables that exist, and the
## structures the player asked for showing up near the starting town.

const SEED := 424242


func test_same_seed_and_key_give_the_same_sector() -> void:
	var k := Vector2i(131, 126)
	var a := SectorGen.new().generate_sector(k, SEED)
	var b := SectorGen.new().generate_sector(k, SEED)
	assert_eq(a.floor, b.floor, "floors equal")
	assert_eq(a.edge_n, b.edge_n, "edges equal")
	assert_eq(a.objects.size(), b.objects.size(), "same number of objects")
	assert_eq(a.buildings.size(), b.buildings.size(), "same buildings")


func test_road_between_is_symmetric() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 200:
		var a := Vector2i(rng.randi_range(100, 160), rng.randi_range(100, 160))
		var b: Vector2i = a + (Vector2i(1, 0) if i % 2 == 0 else Vector2i(0, 1))
		assert_eq(SectorGen.road_between(a, b, SEED), SectorGen.road_between(b, a, SEED), "boundary %s|%s" % [a, b])


func test_town_is_ringed_by_roads() -> void:
	for t in range(SectorGen.TOWN_MIN, SectorGen.TOWN_MAX + 1):
		assert_true(SectorGen.road_between(Vector2i(t, SectorGen.TOWN_MIN), Vector2i(t, SectorGen.TOWN_MIN - 1), SEED), "north of town")
		assert_true(SectorGen.road_between(Vector2i(SectorGen.TOWN_MAX, t), Vector2i(SectorGen.TOWN_MAX + 1, t), SEED), "east of town")
	assert_false(SectorGen.road_between(Vector2i(127, 127), Vector2i(128, 127), SEED), "no road through the hand-made town")


func test_every_sector_building_type_builds_with_known_loot() -> void:
	for btype: String in BuildingGen.SECTOR_TYPES:
		var c := MapCanvas.new()
		c.setup(64, 64)
		var rng := RandomNumberGenerator.new()
		rng.seed = 99
		var b: Array = SectorGen.BSIZE[btype]
		var bid := BuildingGen.new(c, rng).build(btype, Rect2i(4, 4, int(b[1]), int(b[3])), "s")
		assert_eq(bid, 1, btype + " built")
		var containers := 0
		for o: Dictionary in c.objects.values():
			if not o.has("cont"):
				continue
			var table := str(o["cont"].get("loot", ""))
			if table == "":
				continue
			containers += 1
			assert_true(Data.loot_tables.has(table), "%s uses missing loot table '%s'" % [btype, table])
		assert_gt(containers, 0, btype + " has lootable containers")


func test_new_structures_appear_around_the_town() -> void:
	var found := {}
	for sy in range(120, 137):
		for sx in range(120, 137):
			var k := Vector2i(sx, sy)
			if SectorGen.is_town(k):
				continue
			var c := SectorGen.new().generate_sector(k, SEED)
			for b: Dictionary in c.buildings:
				found[str(b["type"])] = int(found.get(str(b["type"]), 0)) + 1
	for wanted: String in ["hospital", "pharmacy", "bakery", "supermarket", "hardware", "house"]:
		assert_gt(float(found.get(wanted, 0)), 0.0, wanted + " generated somewhere within 8 sectors of town")
	assert_gt(float(found.size()), 14.0, "variety of building types (%s)" % str(found))


func test_new_building_types_map_to_memory_places() -> void:
	assert_eq(LootSystem.where_for_building("hospital"), "hospital")
	assert_eq(LootSystem.where_for_building("bakery"), "restaurant")
	assert_eq(LootSystem.where_for_building("motel"), "residential")


func test_generated_vehicles_never_overlap() -> void:
	# Regression: road cars and parking-lot cars could spawn inside each other.
	var checked := 0
	for y in range(120, 136, 3):
		for x in range(120, 136, 3):
			var k := Vector2i(x, y)
			if SectorGen.is_town(k):
				continue
			var c := SectorGen.new().generate_sector(k, SEED)
			for i in c.vehicles.size():
				for j in range(i + 1, c.vehicles.size()):
					var a: Dictionary = c.vehicles[i]
					var b: Dictionary = c.vehicles[j]
					var d := Vector2(float(a["x"]), float(a["y"])).distance_to(Vector2(float(b["x"]), float(b["y"])))
					assert_true(d >= SectorGen.CAR_GAP, "sector %s: cars %d and %d are %.1f tiles apart" % [k, i, j, d])
					checked += 1
	assert_gt(checked, 10, "enough car pairs sampled")


func test_world_edge_is_sea_then_beach_without_roads() -> void:
	var y := 128
	assert_eq(SectorGen.district(Vector2i(0, y), SEED), "coast", "outermost ring is coast")
	assert_eq(SectorGen.district(Vector2i(WorldData.SECTORS - 1, y), SEED), "coast", "east edge too")
	assert_false(SectorGen.road_between(Vector2i(SectorGen.COAST, y), Vector2i(SectorGen.COAST - 1, y), SEED), "no road into the sea")
	# Walk a row from the west edge inland: water, then sand, then land.
	var kinds := []
	for sx in SectorGen.COAST:
		var c := SectorGen.new().generate_sector(Vector2i(sx, y), SEED)
		for x in WorldData.SECTOR:
			var name := c.floor_name_at(x, 20)
			var kind := "water" if c.is_water(x, 20) else ("sand" if name.begins_with("sand") else "land")
			if kinds.is_empty() or kinds[-1] != kind:
				kinds.append(kind)
	assert_eq(kinds, ["water", "sand", "land"], "shore order along the row")
