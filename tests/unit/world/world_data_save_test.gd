extends "res://tests/framework/test_case.gd"
## WorldData (sectored, v0.2): edges, objects, explored fog, unloading and
## reloading sectors with their entities, objects that straddle sector
## borders, and the save round-trip (regression: GameSession._load
## discarded the static from_dict result).

const K := Vector2i(10, 10)
## Top-left tile of sector K.
const O := Vector2i(640, 640)


## A world with sector [param k] (and optionally its east neighbour) loaded,
## both empty grass.
func _world(east: bool = false) -> WorldData:
	var w := WorldData.new()
	_load_blank(w, K)
	if east:
		_load_blank(w, K + Vector2i(1, 0))
	return w


func _load_blank(w: WorldData, k: Vector2i) -> void:
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), "grass_0")
	var recs := w.stamp(c, k * WorldData.SECTOR)
	w.insert_sector(recs[k])


func test_wall_edge_blocks_movement() -> void:
	var w := _world()
	w.set_edge(WorldData.Side.W, O.x + 3, O.y + 2, "brick_red")
	assert_false(w.can_step(O.x + 2, O.y + 2, 1, 0), "wall between (2,2) and (3,2)")
	assert_true(w.can_step(O.x + 2, O.y + 3, 1, 0), "open next row")


func test_solid_object_blocks_its_tile() -> void:
	var w := _world()
	w.add_object({"type": "fridge", "x": O.x + 4, "y": O.y + 4})
	assert_false(w.can_step(O.x + 3, O.y + 4, 1, 0))


func test_unloaded_tiles_read_as_solid_and_out_of_bounds() -> void:
	var w := _world()
	assert_true(w.in_bounds(O.x, O.y), "loaded sector is in bounds")
	assert_false(w.in_bounds(O.x - 1, O.y), "west neighbour not loaded")
	assert_eq(w.solid_at(O.x - 1, O.y), 1, "unloaded tile is solid")
	assert_false(w.can_step(O.x, O.y, -1, 0), "cannot walk into an unloaded sector")
	assert_false(w.in_bounds(-5, 3), "outside the world")
	assert_false(w.in_bounds(WorldData.SIZE, 3), "past the east edge")


func test_mark_explored_reveals_disc() -> void:
	var w := _world()
	w.mark_explored(O.x + 4, O.y + 4, 2)
	assert_true(w.is_explored(O.x + 4, O.y + 4), "centre")
	assert_true(w.is_explored(O.x + 6, O.y + 4), "radius edge")
	assert_false(w.is_explored(O.x + 7, O.y + 7), "outside")


func test_unload_and_reload_keeps_entities() -> void:
	var w := _world()
	var oid := w.add_object({"type": "crate_built", "x": O.x + 2, "y": O.y + 5,
		"cont": {"loot": "", "gen": true, "items": [{"id": "nails", "n": 3}], "cap": 30.0}})
	w.add_door(WorldData.Side.N, O.x + 6, O.y + 6, "brick_red", "wood", true)
	w.drop_item(O.x + 3, O.y + 3, {"id": "nails", "n": 5})
	w.add_decal(O.x + 8, O.y + 8, "blood", 1)
	w.corpses.append({"x": O.x + 9.5, "y": O.y + 9.5, "seed": 1, "cont": {"items": []}})
	w.vehicles.append({"vid": 77, "x": O.x + 20.0, "y": O.y + 20.0})
	w.unload_sector(K, {"zombies": [{"zid": 5}], "t": 12.0})
	assert_false(w.is_sector_loaded(K), "sector unloaded")
	assert_true(w.objects.is_empty(), "objects left memory")
	assert_true(w.doors.is_empty() and w.ground.is_empty() and w.decals.is_empty(), "edge/ground/decal state left memory")
	assert_true(w.corpses.is_empty() and w.vehicles.is_empty(), "corpses and vehicles left memory")
	assert_true(w.cold.has(K), "record kept cold")
	var rec := w.take_cold(K)
	assert_eq((rec.get("zombies", []) as Array).size(), 1, "extra data kept in the record")
	w.insert_sector(rec)
	assert_true(w.objects.has(oid), "object back with the same id")
	assert_eq(w.solid_at(O.x + 2, O.y + 5), 1, "solid map rebuilt")
	assert_true(bool(w.doors[w.edge_key(WorldData.Side.N, O.x + 6, O.y + 6)]["locked"]), "door state kept")
	assert_eq(w.ground_items(O.x + 3, O.y + 3).size(), 1, "ground items kept")
	assert_eq((w.decals.get(w.idx(O.x + 8, O.y + 8), []) as Array).size(), 1, "decal kept")
	assert_eq(w.corpses.size(), 1, "corpse kept")
	assert_eq(w.vehicles.size(), 1, "vehicle kept")


func test_object_straddling_a_sector_border() -> void:
	var w := _world()
	# A sofa (2x1) on the last column of sector K reaches into the east sector.
	var oid := w.add_object({"type": "sofa", "x": O.x + 63, "y": O.y + 5, "fw": 2, "fh": 1})
	assert_eq(w.solid_at(O.x + 63, O.y + 5), 1, "own tile solid")
	_load_blank(w, K + Vector2i(1, 0))
	assert_true(oid in w.obj_at.get(w.idx(O.x + 64, O.y + 5), []), "indexed into the neighbour once it loads")
	assert_eq(w.solid_at(O.x + 64, O.y + 5), 1, "neighbour tile solid")
	w.unload_sector(K + Vector2i(1, 0))
	assert_true(w.objects.has(oid), "object stays with its origin sector")
	w.insert_sector(w.take_cold(K + Vector2i(1, 0)))
	assert_eq((w.obj_at.get(w.idx(O.x + 64, O.y + 5), []) as Array).count(oid), 1, "re-indexed exactly once")


func test_stamp_allocates_unique_ids() -> void:
	var w := WorldData.new()
	var ids := {}
	for k in [Vector2i(3, 3), Vector2i(4, 3)]:
		var c := MapCanvas.new()
		c.setup(WorldData.SECTOR, WorldData.SECTOR)
		var bg := BuildingGen.new(c, RandomNumberGenerator.new())
		bg.build("bakery", Rect2i(10, 10, 11, 9), "s")
		var recs := w.stamp(c, k * WorldData.SECTOR)
		for o: Dictionary in recs[k]["objects"]:
			assert_false(ids.has(o["oid"]), "oid %d reused" % int(o["oid"]))
			ids[o["oid"]] = true
		w.insert_sector(recs[k])
	assert_eq(w.buildings.size(), 2, "both buildings listed globally")
	assert_eq(int(w.buildings[1]["id"]), 2, "second stamp offsets building ids")
	assert_eq(w.building_at(4 * 64 + 12, 3 * 64 + 12), 2, "tile building id remapped")
	assert_eq(int(w.buildings[1]["rect"][0]), 4 * 64 + 10, "rect moved to world space")


func test_from_dict_returns_equal_world() -> void:
	var w := _world()
	w.set_edge(WorldData.Side.N, O.x + 1, O.y + 1, "plank")
	var oid := w.add_object({"type": "crate_built", "x": O.x + 2, "y": O.y + 5, "cont": {"loot": "", "gen": true, "items": [], "cap": 30.0}})
	w.drop_item(O.x + 3, O.y + 3, {"id": "nails", "n": 5})
	w.mark_explored(O.x + 4, O.y + 4, 3)
	var copy := WorldData.from_dict(w.to_dict())
	assert_true(copy != null, "loaded")
	assert_eq(Vector2i(copy.w, copy.h), Vector2i(WorldData.SIZE, WorldData.SIZE), "size")
	assert_true(copy.is_sector_loaded(K), "loaded sector restored")
	assert_true(copy.has_edge(WorldData.Side.N, O.x + 1, O.y + 1), "edge kept")
	assert_true(copy.objects.has(oid), "object kept")
	assert_true(oid in copy.obj_at.get(copy.idx(O.x + 2, O.y + 5), []), "object index rebuilt")
	assert_eq((copy.ground_items(O.x + 3, O.y + 3) as Array).size(), 1, "ground items kept")
	assert_true(copy.is_explored(O.x + 4, O.y + 4), "map fog kept")
	assert_eq(copy.next_oid, w.next_oid, "id counter kept")


func test_old_fixed_map_saves_are_rejected() -> void:
	assert_true(WorldData.from_dict({"w": 192, "h": 192}) == null, "v0.1 world dict is not loaded as an empty world")


func test_deferred_unload_is_cold_until_compressed() -> void:
	var w := _world()
	w.drop_item(O.x + 3, O.y + 3, {"id": "nails", "n": 5})
	w.unload_sector(K, {"t": 1.0}, -1, true)
	assert_false(w.is_sector_loaded(K), "sector left the loaded set at once")
	assert_true(w.is_cold(K), "deferred record counts as cold")
	assert_false(w.cold.has(K), "not compressed yet")
	assert_true(w.compress_pending(), "one record compressed")
	assert_true(w.cold.has(K) and w.cold_raw.is_empty(), "moved into the compressed store")
	assert_false(w.compress_pending(), "nothing left to compress")
	w.insert_sector(w.take_cold(K))
	assert_eq(w.ground_items(O.x + 3, O.y + 3).size(), 1, "ground item back after the round trip")


func test_save_includes_records_still_waiting_for_compression() -> void:
	var w := _world(true)
	var east := K + Vector2i(1, 0)
	w.drop_item(O.x + 70, O.y + 3, {"id": "nails", "n": 5})
	w.unload_sector(east, {"t": 1.0}, -1, true)
	var copy := WorldData.from_dict(w.to_dict())
	assert_true(copy.is_cold(east), "pending record saved as cold")
	copy.insert_sector(copy.take_cold(east))
	assert_eq(copy.ground_items(O.x + 70, O.y + 3).size(), 1, "its ground item survived the save")
