extends "res://tests/framework/test_case.gd"
## Own base (v0.4): roofs need support from walls, roofed tiles become one
## player base (indoors), bases merge, doors and windows match the built wall
## beside them, built edges and roofs can be dismantled for a refund, every
## buildable has art, and roofs survive a sector unload/reload.

const K := Vector2i(10, 10)
const O := Vector2i(640, 640)
const N := WorldData.Side.N
const W := WorldData.Side.W


func _world() -> WorldData:
	var w := WorldData.new()
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), "grass_0")
	var recs := w.stamp(c, K * WorldData.SECTOR)
	w.insert_sector(recs[K])
	return w


func _b(id: String) -> Dictionary:
	return Data.buildables_by_id[id]


func _span() -> int:
	return int(Data.bal("build.roof_span", 0))


## Walls on all four sides of the [param r] rectangle (built log walls).
func _box(w: WorldData, r: Rect2i) -> void:
	for x in range(r.position.x, r.end.x):
		BuildSystem.create_edge(w, _b("wall_log"), N, x, r.position.y)
		BuildSystem.create_edge(w, _b("wall_log"), N, x, r.end.y)
	for y in range(r.position.y, r.end.y):
		BuildSystem.create_edge(w, _b("wall_log"), W, r.position.x, y)
		BuildSystem.create_edge(w, _b("wall_log"), W, r.end.x, y)


func test_a_roof_needs_a_wall_or_a_roof_to_rest_on() -> void:
	var w := _world()
	assert_false(BuildSystem.roof_supported(w, O.x + 10, O.y + 10, _span()), "open field: no support")
	BuildSystem.create_edge(w, _b("wall_stone"), N, O.x + 10, O.y + 10)
	assert_true(BuildSystem.roof_supported(w, O.x + 10, O.y + 10, _span()), "wall on its north edge")
	assert_true(BuildSystem.roof_supported(w, O.x + 10, O.y + 9, _span()), "the tile north of that wall too")
	assert_false(BuildSystem.roof_supported(w, O.x + 12, O.y + 10, _span()), "two tiles away with no roof between")


func test_roofs_chain_from_a_wall_only_up_to_the_span() -> void:
	var w := _world()
	var span := _span()
	assert_gt(float(span), 0.0, "balance build.roof_span is set")
	BuildSystem.create_edge(w, _b("wall_plank"), W, O.x + 5, O.y + 5)
	BuildSystem.place_roof(w, O.x + 5, O.y + 5, "roof_planks")
	for i in range(1, span + 1):
		assert_true(BuildSystem.roof_supported(w, O.x + 5 + i, O.y + 5, span), "roof %d tile(s) out is held" % i)
		BuildSystem.place_roof(w, O.x + 5 + i, O.y + 5, "roof_planks")
	assert_false(BuildSystem.roof_supported(w, O.x + 6 + span, O.y + 5, span), "one past the span falls")


func test_roofing_a_walled_room_makes_one_player_base_that_counts_as_indoors() -> void:
	var w := _world()
	var r := Rect2i(O.x + 20, O.y + 20, 3, 3)
	_box(w, r)
	var n0 := w.buildings.size()
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			assert_true(BuildSystem.can_roof(w, x, y) and BuildSystem.roof_supported(w, x, y, _span()), "can roof %d,%d" % [x, y])
			BuildSystem.place_roof(w, x, y, "roof_planks")
	assert_eq(w.buildings.size(), n0 + 1, "one new building record")
	var bid := w.building_at(r.position.x, r.position.y)
	assert_true(BuildSystem.is_player_building(w, bid), "it is the player's base")
	assert_eq(str(w.building_info(bid)["type"]), BuildSystem.BASE_TYPE)
	assert_eq(w.building_info(bid)["rect"], [r.position.x, r.position.y, 3, 3], "record covers the room")
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			# GameSession counts a tile as indoors when it has a building and a roof.
			assert_true(w.building_at(x, y) == bid and w.roof_at(x, y) != 0, "%d,%d indoors" % [x, y])
	assert_eq(w.roof_name_at(r.position.x, r.position.y), "roof_planks")
	assert_eq(w.building_at(r.end.x, r.position.y), 0, "outside the room stays outdoors")


func test_a_roof_bridging_two_bases_merges_them() -> void:
	var w := _world()
	BuildSystem.create_edge(w, _b("wall_log"), N, O.x + 30, O.y + 30)
	BuildSystem.create_edge(w, _b("wall_log"), N, O.x + 32, O.y + 30)
	var a := BuildSystem.place_roof(w, O.x + 30, O.y + 30, "roof_planks")
	var b := BuildSystem.place_roof(w, O.x + 32, O.y + 30, "roof_metal")
	assert_true(a != b, "two separate bases first")
	var c := BuildSystem.place_roof(w, O.x + 31, O.y + 30, "roof_planks")
	assert_eq(w.building_at(O.x + 30, O.y + 30), c, "west part joined")
	assert_eq(w.building_at(O.x + 32, O.y + 30), c, "east part joined")
	assert_eq(w.building_info(c)["rect"], [O.x + 30, O.y + 30, 3, 1], "merged record spans both")
	var gone := b if c == a else a
	assert_eq((w.building_info(gone)["rect"] as Array).size(), 0, "the absorbed record no longer claims ground")


func test_no_roof_inside_a_generated_building_or_over_a_roof() -> void:
	var w := _world()
	var other := w.add_building("house", Rect2i(O.x + 40, O.y + 40, 2, 2))
	w.set_building(O.x + 40, O.y + 40, other)
	assert_false(BuildSystem.can_roof(w, O.x + 40, O.y + 40), "not inside a town building")
	BuildSystem.create_edge(w, _b("wall_log"), N, O.x + 45, O.y + 45)
	BuildSystem.place_roof(w, O.x + 45, O.y + 45, "roof_planks")
	assert_false(BuildSystem.can_roof(w, O.x + 45, O.y + 45), "not twice on the same tile")
	assert_false(BuildSystem.can_roof(w, O.x - 1, O.y), "not on an unloaded tile")


func test_removing_a_roof_puts_the_tile_back_outdoors() -> void:
	var w := _world()
	BuildSystem.create_edge(w, _b("wall_log"), N, O.x + 8, O.y + 8)
	BuildSystem.place_roof(w, O.x + 8, O.y + 8, "roof_metal")
	assert_eq(BuildSystem.remove_roof(w, O.x + 8, O.y + 8), "roof_metal", "returns what was removed")
	assert_eq(w.roof_at(O.x + 8, O.y + 8), 0, "open sky")
	assert_eq(w.building_at(O.x + 8, O.y + 8), 0, "outdoors")
	assert_eq(BuildSystem.remove_roof(w, O.x + 8, O.y + 8), "", "nothing left to remove")
	var town := w.add_building("house", Rect2i(O.x + 2, O.y + 2, 1, 1))
	w.set_building(O.x + 2, O.y + 2, town)
	w.set_roof(O.x + 2, O.y + 2, "roof_tar")
	assert_eq(BuildSystem.remove_roof(w, O.x + 2, O.y + 2), "", "town roofs cannot be taken down")


func test_doors_and_windows_take_the_material_of_the_wall_beside_them() -> void:
	var w := _world()
	BuildSystem.create_edge(w, _b("wall_stone"), N, O.x + 10, O.y + 12)
	BuildSystem.create_edge(w, _b("door_plank"), N, O.x + 11, O.y + 12)
	assert_eq(w.edge_material(N, O.x + 11, O.y + 12), "stone_built", "door frame of stone")
	var d: Dictionary = w.doors[w.edge_key(N, O.x + 11, O.y + 12)]
	assert_true(bool(d["built"]) and str(d["bid"]) == "door_plank", "door remembers it was built")
	BuildSystem.create_edge(w, _b("wall_log"), W, O.x + 15, O.y + 14)
	BuildSystem.create_edge(w, _b("window_built"), W, O.x + 15, O.y + 15)
	assert_eq(w.edge_material(W, O.x + 15, O.y + 15), "log_built", "window in a log wall")
	assert_eq(w.edge_kind(W, O.x + 15, O.y + 15), WorldData.Kind.WINDOW)
	BuildSystem.create_edge(w, _b("door_metal"), N, O.x + 30, O.y + 30)
	assert_eq(w.edge_material(N, O.x + 30, O.y + 30), "plank_built", "no wall beside: default frame")


func test_only_player_built_edges_can_be_dismantled() -> void:
	var w := _world()
	w.set_edge(N, O.x + 3, O.y + 3, "brick_red")
	w.add_door(N, O.x + 4, O.y + 3, "brick_red", "wood")
	w.set_edge(N, O.x + 6, O.y + 3, "fence_wood", WorldData.Kind.FENCE)
	assert_false(BuildSystem.is_built_edge(w, N, O.x + 3, O.y + 3), "town wall")
	assert_false(BuildSystem.is_built_edge(w, N, O.x + 4, O.y + 3), "town door")
	assert_false(BuildSystem.is_built_edge(w, N, O.x + 6, O.y + 3), "town fence")
	for id: String in ["wall_plank", "wall_log", "wall_stone", "window_built", "door_metal", "fence_wood", "gate_wood"]:
		var x := O.x + 10 + ["wall_plank", "wall_log", "wall_stone", "window_built", "door_metal", "fence_wood", "gate_wood"].find(id) * 2
		BuildSystem.create_edge(w, _b(id), W, x, O.y + 20)
		assert_true(BuildSystem.is_built_edge(w, W, x, O.y + 20), id + " is dismantlable")
		assert_eq(str(BuildSystem.edge_buildable(w, W, x, O.y + 20).get("id", "")), id, id + " maps back to its buildable")


func test_dismantling_refunds_half_of_the_items() -> void:
	assert_eq(BuildSystem.refund(_b("wall_stone"), 0.5), {"stone": 4})
	assert_eq(BuildSystem.refund(_b("roof_wood"), 0.5), {"plank": 1, "nails": 2})
	assert_eq(BuildSystem.roof_buildable("roof_metal")["id"], "roof_metal")


func test_stone_floor_uses_its_variants() -> void:
	var seen := {}
	for roll in 6:
		seen[BuildSystem.floor_for(_b("floor_stone"), roll)] = true
	assert_eq(seen.size(), int(_b("floor_stone")["variants"]), "every variant can come up: %s" % [seen.keys()])
	assert_eq(BuildSystem.floor_for(_b("floor_plank"), 5), "floor_plank_0", "single floors stay as they are")


func test_every_buildable_has_its_art() -> void:
	var walls: Dictionary = Data.walls_meta.get("frames", {})
	var roofs: Dictionary = Data.roofs_meta.get("frames", {})
	var floors: Dictionary = Data.floors_meta.get("frames", {})
	for b: Dictionary in Data.buildables:
		var id := str(b["id"])
		match str(b.get("kind", "")):
			"edge":
				var mat := str(b.get("material", "")).trim_suffix("_built")
				var frame: String = {"wall": "%s_n_plain", "door": "%s_n_door_frame", "window": "%s_n_window",
					"fence": "%s_n", "gate": "%s_n_gate_closed"}[str(b.get("edge_kind", "wall"))] % mat
				assert_true(walls.has(frame), "%s: wall frame %s" % [id, frame])
				if str(b.get("edge_kind", "")) == "door":
					assert_true(walls.has("door_%s_n_closed" % str(b.get("style", ""))), id + ": door leaf")
			"roof":
				assert_true(roofs.has(str(b["roof"])), "%s: roof frame %s" % [id, b["roof"]])
			"floor":
				for v in int(b.get("variants", 1)):
					var f := BuildSystem.floor_for(b, v)
					assert_true(floors.has(f), "%s: floor %s" % [id, f])
			_:
				assert_true(Data.props_meta.has(str(b.get("prop", ""))), "%s: prop %s" % [id, b.get("prop", "")])
	for m: String in ["log", "stone"]:
		for p: String in ["plain", "window", "window_open", "window_broken", "door_frame"]:
			for o: String in ["n", "w"]:
				assert_true(walls.has("%s_%s_%s" % [m, o, p]), "wall piece %s_%s_%s" % [m, o, p])


func test_base_building_needs_only_gatherable_or_findable_materials() -> void:
	# Log walls need nothing but logs and an axe; stone walls and floors only stone.
	var inputs: Array = _b("wall_log")["inputs"]
	assert_eq(inputs.size(), 1, "one input")
	assert_eq(str(inputs[0]["id"]), "log", "logs only")
	assert_eq(_b("wall_log")["tools"], ["axe"])
	for id: String in ["wall_stone", "floor_stone"]:
		for e: Dictionary in _b(id)["inputs"]:
			assert_eq(str(e["id"]), "stone", id + " is built from stone")


func test_roofs_and_base_survive_a_sector_unload() -> void:
	var w := _world()
	var r := Rect2i(O.x + 12, O.y + 30, 2, 2)
	_box(w, r)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			BuildSystem.place_roof(w, x, y, "roof_planks")
	var bid := w.building_at(r.position.x, r.position.y)
	w.unload_sector(K, {})
	w.insert_sector(w.take_cold(K))
	assert_eq(w.building_at(r.position.x + 1, r.position.y + 1), bid, "base id kept")
	assert_eq(w.roof_name_at(r.position.x + 1, r.position.y + 1), "roof_planks", "roof kept")
	assert_true(BuildSystem.is_built_edge(w, N, r.position.x, r.position.y), "built wall kept")
	var back := WorldData.from_dict(w.to_dict())
	assert_true(BuildSystem.is_player_building(back, bid), "base record saved with the world")
