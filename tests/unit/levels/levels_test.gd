extends "res://tests/framework/test_case.gd"
## Upper floors and basements (v0.5): pocket sectors for the levels, the
## stair rules between levels, the stair hall on the street floor and the
## generation of a level.


func _tower(seed_v: int) -> Dictionary:
	var c := MapCanvas.new()
	c.setup(64, 64)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var bid := BuildingGen.new(c, rng).build("tower_office", Rect2i(6, 6, 20, 16), "s")
	return {"canvas": c, "info": c.buildings[bid - 1]}


func _stairs_in(c: MapCanvas, r: Rect2i) -> Dictionary:
	var out := {}
	for o: Dictionary in c.objects.values():
		if Stairs.is_stairs(str(o["type"])) and r.has_point(Vector2i(int(o["x"]), int(o["y"]))):
			out[str(o["type"])] = Vector2i(int(o["x"]), int(o["y"]))
	return out


func test_slots_live_south_of_the_map_and_never_load_together() -> void:
	for slot in [0, 1, 2, 127, 128, 400]:
		var k := Levels.slot_key(slot)
		assert_eq(Levels.slot_of(k), slot, "round trip %d" % slot)
		assert_true(k.y >= WorldData.SECTORS + 2, "slot %d is off the map" % slot)
		assert_true(Levels.is_pocket_key(k))
		# The 3 x 3 block loaded around a slot holds no other slot.
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if dx != 0 or dy != 0:
					assert_eq(Levels.slot_of(k + Vector2i(dx, dy)), -1, "neighbour of slot %d" % slot)
	assert_false(Levels.is_pocket_key(Vector2i(128, WorldData.SECTORS - 1)), "the map is not pocket space")


func test_pocket_rect_is_centred_in_the_slot_sector() -> void:
	var r := Levels.pocket_rect(3, Vector2i(20, 16))
	var s := WorldData.sector_rect(Levels.slot_key(3))
	assert_eq(r.size, Vector2i(20, 16))
	assert_true(s.encloses(r))
	assert_eq(r.position - s.position, Vector2i(22, 24))


func test_stairs_link_each_level_to_the_next() -> void:
	# A building with two floors and a basement.
	var g := Levels.stairs_on(0, 2, true)
	var f1 := Levels.stairs_on(1, 2, true)
	var f2 := Levels.stairs_on(2, 2, true)
	var b := Levels.stairs_on(-1, 2, true)
	assert_eq(g, {"up": 0, "down": 1})
	assert_eq(f1, {"up": 1, "down": 0})
	assert_eq(f2, {"up": -1, "down": 1})
	assert_eq(b, {"up": 1, "down": -1})
	# Going up from level L lands on the way down of level L + 1.
	for l in range(-1, 2):
		assert_eq(int(Levels.stairs_on(l, 2, true)["up"]), int(Levels.stairs_on(l + 1, 2, true)["down"]), "level %d" % l)
	# No basement, no floors: no stairs.
	assert_eq(Levels.stairs_on(0, 0, false), {"up": -1, "down": -1})


func test_plan_follows_the_data() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 20:
		var p := Levels.plan("tower_office", rng)
		var up: Array = Data.levels["types"]["tower_office"]["up"]
		assert_true(int(p["floors"]) >= int(up[0]) and int(p["floors"]) <= int(up[1]), str(p))
	assert_eq(Levels.plan("gas_station", rng), {"floors": 0, "basement": false}, "types not in levels.json stay single-storey")


func test_tower_gets_a_clear_stair_hall_on_the_street_floor() -> void:
	var t := _tower(11)
	var c: MapCanvas = t["canvas"]
	var b: Dictionary = t["info"]
	assert_true(int(b.get("floors", 0)) >= 3, str(b.get("floors")))
	var r := Rect2i(int(b["rect"][0]), int(b["rect"][1]), int(b["rect"][2]), int(b["rect"][3]))
	var spot := r.position + Vector2i(int(b["stair"][0]), int(b["stair"][1]))
	var hall := Levels.hall_rect(spot)
	assert_true(r.encloses(hall), "the hall is inside the building")
	var st := _stairs_in(c, r)
	assert_eq(st.get("stairs_up"), spot + Vector2i(Levels.link_spot(0), 0))
	assert_eq(st.has("stairs_down"), bool(b.get("basement", false)))
	for s in 2:
		var land := Levels.landing(spot, s)
		assert_eq(c.solid[c.idx(land.x, land.y)], 0, "landing %d is free" % s)
	for yy in range(hall.position.y, hall.end.y):
		for xx in range(hall.position.x, hall.end.x):
			if xx > hall.position.x:
				assert_false(c.has_edge(WorldData.Side.W, xx, yy), "no wall inside the hall")
			if yy > hall.position.y:
				assert_false(c.has_edge(WorldData.Side.N, xx, yy), "no wall inside the hall")


func _level_canvas(b: Dictionary, level: int, slot: int) -> Dictionary:
	# The street floor as the world would hold it (global rect).
	var g := b.duplicate(true)
	var size := Vector2i(int(b["rect"][2]), int(b["rect"][3]))
	g["rect"] = [100, 100, size.x, size.y]
	var c := PocketGen.new().generate(slot, g, 42, level, 1234)
	var r := Levels.pocket_rect(slot, size)
	r.position -= WorldData.sector_rect(Levels.slot_key(slot)).position
	return {"canvas": c, "rect": r, "ground": g}


func test_upper_floor_has_stairs_in_place_windows_and_no_door_out() -> void:
	var b: Dictionary = _tower(11)["info"]
	var lv := _level_canvas(b, 1, 5)
	var c: MapCanvas = lv["canvas"]
	var r: Rect2i = lv["rect"]
	var info: Dictionary = c.buildings[0]
	assert_eq(int(info["level"]), 1)
	assert_eq(int(info["base"]), 42)
	assert_eq(str(info["type"]), "tower_office")
	var spot := r.position + Vector2i(int(b["stair"][0]), int(b["stair"][1]))
	var st := _stairs_in(c, r)
	assert_eq(st.get("stairs_down"), spot + Vector2i(Levels.link_spot(0), 0), "way down above the way up")
	assert_eq(st.get("stairs_up"), spot + Vector2i(Levels.link_spot(1), 0), "way up to floor 2")
	var doors := 0
	var windows := 0
	for x in range(r.position.x, r.end.x):
		for y2 in [r.position.y, r.end.y]:
			doors += int(c.edge_kind(WorldData.Side.N, x, y2) == WorldData.Kind.DOOR)
			windows += int(c.edge_kind(WorldData.Side.N, x, y2) == WorldData.Kind.WINDOW)
	assert_eq(doors, 0, "no door out on the perimeter")
	assert_gt(windows, 0, "upper floors have windows")
	assert_eq(c.floor_name_at(0, 0), PocketGen.VOID, "dark space around the level")


func test_basement_has_no_windows_and_only_the_way_up() -> void:
	var b: Dictionary = _tower(11)["info"]
	b["basement"] = true
	var lv := _level_canvas(b, -1, 9)
	var c: MapCanvas = lv["canvas"]
	var r: Rect2i = lv["rect"]
	var windows := 0
	for x in range(r.position.x, r.end.x):
		for y2 in [r.position.y, r.end.y]:
			windows += int(c.edge_kind(WorldData.Side.N, x, y2) == WorldData.Kind.WINDOW)
	for y in range(r.position.y, r.end.y):
		for x2 in [r.position.x, r.end.x]:
			windows += int(c.edge_kind(WorldData.Side.W, x2, y) == WorldData.Kind.WINDOW)
	assert_eq(windows, 0)
	var st := _stairs_in(c, r)
	assert_true(st.has("stairs_up") and not st.has("stairs_down"), str(st))


func test_a_level_is_the_same_every_time() -> void:
	var b: Dictionary = _tower(11)["info"]
	var a: MapCanvas = _level_canvas(b, 2, 4)["canvas"]
	var a2: MapCanvas = _level_canvas(b, 2, 4)["canvas"]
	assert_eq(a.objects.size(), a2.objects.size())
	assert_eq(a.edge_n, a2.edge_n)
	assert_eq(a.floor, a2.floor)
