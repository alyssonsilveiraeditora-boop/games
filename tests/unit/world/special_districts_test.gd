extends "res://tests/framework/test_case.gd"
## Safe zones and military bases: where they are, the roads around them,
## what they contain (walls, gate, buildings, vehicles, loot) and that they
## regenerate identically.

const SEED := 424242
const SAFE_TABLES := ["safezone_armory", "safezone_ammo", "safezone_medical", "safezone_food", "safezone_gear",
	"safezone_tools", "safezone_materials"]
const MILITARY_TABLES := ["military_armory", "military_ammo", "military_crate", "army_locker"]


func _block_sectors(i: int) -> Array[Vector2i]:
	var b: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[i]
	return [b, b + Vector2i(1, 0), b + Vector2i(0, 1), b + Vector2i(1, 1)]


func _loot_tables(c: MapCanvas) -> Dictionary:
	var out := {}
	for o: Dictionary in c.objects.values():
		var t := str(o.get("cont", {}).get("loot", ""))
		if t != "":
			out[t] = int(out.get(t, 0)) + 1
	return out


func _building_types(c: MapCanvas) -> Array:
	var out := []
	for b: Dictionary in c.buildings:
		out.append(str(b["type"]))
	return out


# --- Safe zones ------------------------------------------------------------------

func test_two_safe_zones_one_at_each_end_of_the_map() -> void:
	assert_eq(SectorGen.SAFE_ZONE_BLOCKS.size(), 2, "two safe zones")
	for i in 2:
		for k: Vector2i in _block_sectors(i):
			assert_eq(SectorGen.district(k, SEED), "safezone", "sector %s of zone %d" % [k, i])
			assert_eq(SectorGen.safe_zone_index(k), i, "index of %s" % k)
	var west := SectorGen.safe_zone_center(0)
	var east := SectorGen.safe_zone_center(1)
	assert_lt(west.x, WorldData.SIZE * 0.05, "west zone near the west end")
	assert_gt(east.x, WorldData.SIZE * 0.95, "east zone near the east end")
	assert_eq(SectorGen.safe_zone_index(Vector2i(128, 128)), -1, "town is not a safe zone")


func test_highway_reaches_each_safe_zone_gate() -> void:
	# The continuous east-west highway runs on the y = 128 sector boundary.
	for i in 2:
		var b: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[i]
		var gx := b.x + 2 if SectorGen.SAFE_ZONE_GATES[i] == "e" else b.x - 1
		assert_true(SectorGen.road_between(Vector2i(gx, b.y), Vector2i(gx, b.y + 1), SEED), "highway outside zone %d" % i)
		var gate := SectorGen.safe_zone_gate(i)
		assert_eq(SectorGen.safe_zone_index(WorldData.sector_key(int(gate.x), int(gate.y))), -1, "gate point lies outside the walls")


func test_safe_zone_has_ring_road_and_no_road_inside() -> void:
	for i in 2:
		var b: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[i]
		assert_false(SectorGen.road_between(b, b + Vector2i(1, 0), SEED), "no road between the north quarters")
		assert_false(SectorGen.road_between(b, b + Vector2i(0, 1), SEED), "no road between the far quarters")
		assert_false(SectorGen.road_between(b + Vector2i(1, 1), b + Vector2i(0, 1), SEED), "no road between the south quarters")
		assert_true(SectorGen.road_between(b, b + Vector2i(0, -1), SEED), "ring road along the north side")
		assert_true(SectorGen.road_between(b + Vector2i(0, 1), b + Vector2i(0, 2), SEED), "ring road along the south side")


func test_safe_zone_is_walled_with_an_open_gate() -> void:
	for i in 2:
		var gate_doors := 0
		var walls := 0
		for k: Vector2i in _block_sectors(i):
			var c := SectorGen.new().generate_sector(k, SEED)
			for key: int in c.doors.keys():
				var d: Dictionary = c.doors[key]
				if str(d.get("style", "")) == "metal" and float(d.get("max_hp", 0.0)) >= SafeZoneGen.GATE_HP:
					gate_doors += 1
					assert_true(bool(d["open"]), "gate starts open")
					assert_false(bool(d["locked"]), "gate not locked")
			for y in WorldData.SECTOR:
				for x in WorldData.SECTOR:
					if c.edge_material(WorldData.Side.W, x, y) == "concrete" and c.building_at(x, y) == 0 and c.building_at(x - 1, y) == 0:
						walls += 1
		assert_eq(gate_doors, 6, "six-tile gate in zone %d" % i)
		assert_gt(walls, 100, "concrete perimeter walls in zone %d" % i)


func test_safe_zone_holds_the_best_supplies_and_ready_vehicles() -> void:
	for i in 2:
		var tables := {}
		var types := []
		var ready := 0
		for k: Vector2i in _block_sectors(i):
			var c := SectorGen.new().generate_sector(k, SEED)
			for t: String in _loot_tables(c):
				tables[t] = true
			types.append_array(_building_types(c))
			for v: Dictionary in c.vehicles:
				if float(v["fuel"]) >= float(v["fuel_max"]) and not bool(v["locked"]) and bool(v["key_in"]):
					ready += 1
		for t: String in SAFE_TABLES:
			assert_true(tables.has(t), "zone %d has %s containers" % [i, t])
			assert_true(Data.loot_tables.has(t), t + " exists")
		assert_eq(types.count("safehouse"), 2, "two shelters in zone %d" % i)
		assert_eq(types.count("depot"), 1, "one supply depot in zone %d" % i)
		assert_gt(ready, 1, "fuelled, unlocked vehicles with keys in zone %d" % i)


func test_safe_zone_armory_table_beats_a_police_armory() -> void:
	# "The best supplies in the game": more rolls, and a bigger share of the
	# weight on firearms, than the best civilian armory.
	var safe: Dictionary = Data.loot_tables["safezone_armory"]
	var police: Dictionary = Data.loot_tables["police_armory"]
	assert_gt(float(safe["rolls"][0]), float(police["rolls"][0]), "more guaranteed rolls")
	assert_gt(_firearm_share(safe), _firearm_share(police), "more of the weight on guns")
	var ids := []
	for e: Dictionary in safe["entries"]:
		ids.append(str(e["id"]))
	assert_true("assault_rifle" in ids, "safe-zone armory can hold the assault rifle")


func _firearm_share(table: Dictionary) -> float:
	var guns := 0.0
	var total := 0.0
	for e: Dictionary in table["entries"]:
		total += float(e["w"])
		if Data.item(str(e["id"])).has("firearm"):
			guns += float(e["w"])
	return guns / maxf(total, 0.001)


# --- Military bases --------------------------------------------------------------

func test_military_base_near_town_and_spread_over_the_map() -> void:
	assert_eq(SectorGen.district(SectorGen.MILITARY_NEAR_TOWN, SEED), "military", "base near town")
	var sites := SectorGen.military_sites(SEED)
	assert_eq(sites[0], SectorGen.MILITARY_NEAR_TOWN, "listed first")
	assert_gt(float(sites.size()), 20.0, "many bases across the map")
	for k: Vector2i in sites:
		assert_eq(SectorGen.district(k, SEED), "military", "listed site %s is a base" % k)
		assert_gt(float(SectorGen.edge_ring(k)), float(SectorGen.COAST), "%s is inland" % k)
	# Off-grid sectors are never bases (except the one near town).
	assert_false(SectorGen.is_military(Vector2i(135, 123), SEED), "off-grid sector")
	var near := SectorGen.MILITARY_NEAR_TOWN - Vector2i(128, 128)
	assert_lt(near.length(), 12.0, "the guaranteed base is a short trip from town")


func test_military_base_has_its_buildings_fence_and_loot() -> void:
	var c := SectorGen.new().generate_sector(SectorGen.MILITARY_NEAR_TOWN, SEED)
	var types := _building_types(c)
	assert_eq(types.count("barracks"), 2, "two barracks")
	assert_eq(types.count("armory"), 1, "an armory")
	assert_eq(types.count("command"), 1, "a command post")
	var tables := _loot_tables(c)
	for t: String in MILITARY_TABLES:
		assert_true(tables.has(t), "base has %s containers" % t)
	var fence := 0
	for y in WorldData.SECTOR:
		for x in WorldData.SECTOR:
			if c.edge_material(WorldData.Side.N, x, y) == "fence_chain":
				fence += 1
	assert_gt(fence, 80, "chain-link perimeter")
	var army := 0
	for v: Dictionary in c.vehicles:
		if str(v["model"]).begins_with("army_"):
			army += 1
			assert_eq(str(v["trunk"]["loot"]), "military_crate", "army vehicle trunk holds military supplies")
	assert_gt(army, 1, "army vehicles parked on the base")


func test_military_and_safe_zone_sectors_are_deterministic() -> void:
	for k: Vector2i in [SectorGen.MILITARY_NEAR_TOWN, SectorGen.SAFE_ZONE_BLOCKS[0], SectorGen.SAFE_ZONE_BLOCKS[1] + Vector2i(0, 1)]:
		var a := SectorGen.new().generate_sector(k, SEED)
		var b := SectorGen.new().generate_sector(k, SEED)
		assert_eq(a.floor, b.floor, "%s floors" % k)
		assert_eq(a.edge_n, b.edge_n, "%s edges" % k)
		assert_eq(a.objects.size(), b.objects.size(), "%s objects" % k)
		assert_eq(a.vehicles.size(), b.vehicles.size(), "%s vehicles" % k)
