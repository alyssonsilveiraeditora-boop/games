extends "res://tests/framework/test_case.gd"
## Gathering (v0.4): felling trees leaves a stump and yields logs and branches,
## rocks give stone (more with a pickaxe), boulders need a pickaxe and last
## several uses, branches regrow daily, tools wear out, and the world
## generator places boulders and quarries.

const K := Vector2i(10, 10)
const O := Vector2i(640, 640)


func _world() -> WorldData:
	var w := WorldData.new()
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), "grass_0")
	var recs := w.stamp(c, K * WorldData.SECTOR)
	w.insert_sector(recs[K])
	return w


func _rng(seed_v: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	return r


func _range(key: String) -> Array:
	return Data.bal("gather." + key, [])


func _types_at(w: WorldData, x: int, y: int) -> Array:
	var out: Array = []
	for oid in w.obj_at.get(w.idx(x, y), []):
		out.append(str(w.objects[oid]["type"]))
	return out


func test_felling_a_tree_leaves_a_walkable_stump() -> void:
	var w := _world()
	var oid := w.add_object({"type": "tree_oak", "x": O.x + 5, "y": O.y + 5})
	assert_eq(w.solid_at(O.x + 5, O.y + 5), 1, "a standing tree blocks its tile")
	var got := Gathering.harvest_tree(w, oid, _rng(1))
	assert_false(w.objects.has(oid), "the tree is gone")
	assert_eq(_types_at(w, O.x + 5, O.y + 5), ["tree_stump"], "a stump stays on the tile")
	assert_eq(w.solid_at(O.x + 5, O.y + 5), 0, "the stump can be walked over")
	assert_gt(float(got.get("log", 0)), 0.0, "gives logs")
	assert_gt(float(got.get("branch", 0)), 0.0, "gives branches")


func test_tree_yields_stay_inside_the_balance_ranges() -> void:
	var logs: Dictionary = Data.bal("gather.tree_logs", {})
	for t: String in Gathering.TREES:
		var lr: Array = logs[t]
		var br := _range("tree_branches")
		for s in 12:
			var w := _world()
			var got := Gathering.harvest_tree(w, w.add_object({"type": t, "x": O.x + 3, "y": O.y + 3}), _rng(s))
			assert_true(int(got["log"]) >= int(lr[0]) and int(got["log"]) <= int(lr[1]), "%s logs %d in %s" % [t, got["log"], lr])
			assert_true(int(got["branch"]) >= int(br[0]) and int(got["branch"]) <= int(br[1]), "%s branches" % t)


func test_a_coconut_palm_gives_logs_and_coconuts() -> void:
	assert_eq(Gathering.kind_of("tree_coqueiro"), "tree", "palms can be felled")
	var extra: Array = ((Data.bal("gather.tree_extra", {}) as Dictionary).get("tree_coqueiro", {}) as Dictionary).get("coco", [])
	assert_eq(extra.size(), 2, "coconuts per palm in balance")
	if extra.size() < 2:
		return
	for s in 12:
		var w := _world()
		var got := Gathering.harvest_tree(w, w.add_object({"type": "tree_coqueiro", "x": O.x + 4, "y": O.y + 4}), _rng(s))
		assert_true(int(got.get("coco", -1)) >= int(extra[0]) and int(got.get("coco", -1)) <= int(extra[1]), "coconuts %s" % [got])
		assert_gt(float(got.get("log", 0)), 0.0, "and logs")
	var w2 := _world()
	var oak := Gathering.harvest_tree(w2, w2.add_object({"type": "tree_oak", "x": O.x + 4, "y": O.y + 4}), _rng(1))
	assert_false(oak.has("coco"), "an oak drops no coconuts")


func test_only_trees_can_be_felled() -> void:
	var w := _world()
	var oid := w.add_object({"type": "fridge", "x": O.x + 2, "y": O.y + 2})
	assert_eq(Gathering.harvest_tree(w, oid, _rng(1)), {}, "a fridge is not a tree")
	assert_true(w.objects.has(oid), "and it is left alone")


func test_clearing_a_stump_gives_firewood_and_frees_the_tile() -> void:
	var w := _world()
	Gathering.harvest_tree(w, w.add_object({"type": "tree_pine", "x": O.x + 6, "y": O.y + 6}), _rng(2))
	var stump: int = w.obj_at[w.idx(O.x + 6, O.y + 6)][0]
	var got := Gathering.clear_stump(w, stump, _rng(3))
	var fr := _range("stump_firewood")
	assert_true(int(got.get("firewood", 0)) >= int(fr[0]), "gives firewood")
	assert_true(_types_at(w, O.x + 6, O.y + 6).is_empty(), "tile is clear")


func test_a_pickaxe_gets_more_stone_from_a_rock_than_bare_hands() -> void:
	var hand := 0
	var pick := 0
	for s in 20:
		var w := _world()
		hand += int(Gathering.mine(w, w.add_object({"type": "rock", "x": O.x + 1, "y": O.y + 1}), _rng(s), false)["stone"])
		var w2 := _world()
		pick += int(Gathering.mine(w2, w2.add_object({"type": "rock", "x": O.x + 1, "y": O.y + 1}), _rng(s), true)["stone"])
	assert_gt(float(pick), float(hand), "pickaxe %d > hand %d stones over 20 rocks" % [pick, hand])
	var w3 := _world()
	var oid := w3.add_object({"type": "rock", "x": O.x + 1, "y": O.y + 1})
	assert_true(bool(Gathering.mine(w3, oid, _rng(1), false)["depleted"]), "a small rock is used up at once")
	assert_false(w3.objects.has(oid), "and removed")


func test_boulders_need_a_pickaxe() -> void:
	var w := _world()
	var oid := w.add_object({"type": "boulder", "x": O.x + 8, "y": O.y + 8, "fw": 2, "fh": 2})
	assert_eq(Gathering.mine(w, oid, _rng(1), false), {}, "bare hands take nothing")
	assert_true(w.objects.has(oid), "the boulder stays")


func test_a_boulder_lasts_its_charges_then_disappears() -> void:
	var w := _world()
	var oid := w.add_object({"type": "boulder", "x": O.x + 8, "y": O.y + 8, "fw": 2, "fh": 2})
	var charges := int(Data.bal("gather.boulder_charges", 0))
	assert_gt(float(charges), 1.0, "boulders give stone more than once")
	var total := 0
	for i in charges:
		assert_true(w.objects.has(oid), "still there before use %d" % (i + 1))
		var got := Gathering.mine(w, oid, _rng(i), true)
		total += int(got["stone"])
		assert_eq(bool(got["depleted"]), i == charges - 1, "depleted only on the last use (%d)" % (i + 1))
	assert_false(w.objects.has(oid), "gone after %d uses" % charges)
	assert_eq(w.solid_at(O.x + 9, O.y + 9), 0, "its whole 2x2 footprint is free again")
	assert_gt(float(total), float(charges * 3), "a boulder is worth more than a rock")


func test_branches_can_be_picked_once_per_cooldown() -> void:
	var w := _world()
	var oid := w.add_object({"type": "bush", "x": O.x + 4, "y": O.y + 9})
	var cd := float(Data.bal("gather.hand_branch_cooldown_h", 0.0))
	assert_gt(float(Gathering.pick_branches(w, oid, _rng(1), 100.0)), 0.0, "first pick gives branches")
	assert_eq(Gathering.pick_branches(w, oid, _rng(2), 100.0 + cd * 0.5), 0, "nothing again too soon")
	assert_gt(float(Gathering.pick_branches(w, oid, _rng(3), 100.0 + cd + 0.1)), 0.0, "branches back after the cooldown")
	var rock := w.add_object({"type": "rock", "x": O.x + 2, "y": O.y + 9})
	assert_eq(Gathering.pick_branches(w, rock, _rng(4), 100.0), 0, "rocks have no branches")


func test_stone_tools_are_slower_and_skill_speeds_work_up() -> void:
	var m := 50.0
	assert_gt(Gathering.job_hours(m, "stone_axe", 0), Gathering.job_hours(m, "axe", 0), "stone axe is slower")
	assert_gt(Gathering.job_hours(m, "stone_pickaxe", 0), Gathering.job_hours(m, "pickaxe", 0), "stone pickaxe is slower")
	assert_lt(Gathering.job_hours(m, "axe", 5), Gathering.job_hours(m, "axe", 0), "strength level 5 is faster")


func test_tools_wear_out_and_steel_outlasts_stone() -> void:
	var stone := Items.make("stone_axe")
	var steel := Items.make("axe")
	var stone_jobs := 0
	while not Gathering.wear_tool(stone) and stone_jobs < 200:
		stone_jobs += 1
	var steel_jobs := 0
	while not Gathering.wear_tool(steel) and steel_jobs < 200:
		steel_jobs += 1
	assert_lt(float(stone_jobs), 200.0, "a stone axe breaks eventually")
	assert_gt(float(steel_jobs), float(stone_jobs * 3), "steel %d jobs vs stone %d" % [steel_jobs, stone_jobs])


func test_every_axe_and_pickaxe_can_wear() -> void:
	var n := 0
	for id: String in Data.items.keys():
		if Data.item_has_tag(id, "axe") or Data.item_has_tag(id, "pickaxe"):
			n += 1
			assert_gt(float(Data.item(id).get("melee", {}).get("durability", 0)), 0.0, id + " has a durability")
	assert_true(Data.item_has_tag("pickaxe", "pickaxe") and Data.item_has_tag("stone_pickaxe", "pickaxe"), "both pickaxes are tagged")
	assert_gt(float(n), 5.0, "axes and pickaxes exist")


func test_stone_pickaxe_is_craftable_by_hand_from_nature() -> void:
	var r: Dictionary = Data.recipes_by_id.get("stone_pickaxe", {})
	assert_false(r.is_empty(), "recipe exists")
	assert_eq((r.get("tools", []) as Array).size(), 0, "needs no tools")
	assert_eq(str(r.get("station", "")), "", "needs no station")
	for e: Dictionary in r["inputs"]:
		assert_true(str(e["id"]) in ["branch", "stone", "twine"], "input %s comes from nature" % e["id"])


func test_place_rock_puts_boulders_where_there_is_room() -> void:
	var c := MapCanvas.new()
	c.setup(64, 64)
	c.fill_floor(Rect2i(0, 0, 64, 64), "grass_0")
	var bg := BuildingGen.new(c, _rng(5))
	var boulders := 0
	var rocks := 0
	for y in range(0, 60, 4):
		for x in range(0, 60, 4):
			var oid := bg.place_rock(x, y)
			match str(c.objects[oid]["type"]):
				"boulder":
					boulders += 1
					assert_eq(int(c.objects[oid]["fw"]), 2, "boulder is 2 tiles wide")
				"rock":
					rocks += 1
	assert_gt(float(boulders), 0.0, "some boulders")
	assert_gt(float(rocks), 0.0, "and small rocks")
	# No room: a boulder never overlaps a building.
	var c2 := MapCanvas.new()
	c2.setup(8, 8)
	c2.fill_floor(Rect2i(0, 0, 8, 8), "grass_0")
	for y in 8:
		for x in 8:
			if x == 4 or y == 4:
				c2.building[c2.idx(x, y)] = 1
	var bg2 := BuildingGen.new(c2, _rng(6))
	for y in [0, 3]:
		for x in [0, 3]:
			var oid := bg2.place_rock(x, y)
			if str(c2.objects[oid]["type"]) == "boulder":
				assert_true(x + 1 < 4 and y + 1 < 4, "boulder at %d,%d fits beside the wall" % [x, y])


func test_quarry_has_boulders_and_a_tool_crate() -> void:
	var g := SectorGen.new()
	g.rng.seed = 77
	g.world = MapCanvas.new()
	g.world.setup(SectorGen.S, SectorGen.S)
	g.world.fill_floor(Rect2i(0, 0, SectorGen.S, SectorGen.S), "grass_0")
	g.bgen = BuildingGen.new(g.world, g.rng)
	g.district_name = "rural"
	g.inner = Rect2i(0, 0, SectorGen.S, SectorGen.S)
	LotFiller.new(g).quarry(Rect2i(10, 10, 14, 12))
	var types := {}
	var loots := {}
	for o: Dictionary in g.world.objects.values():
		types[str(o["type"])] = int(types.get(str(o["type"]), 0)) + 1
		if o.has("cont"):
			loots[str(o["cont"]["loot"])] = true
	assert_gt(float(types.get("boulder", 0)), 0.0, "quarry has boulders: %s" % types)
	assert_gt(float(types.get("rock", 0)), 0.0, "and loose rocks")
	assert_true(Data.loot_tables.has("quarry_tools"), "quarry loot table exists")
	var has_pick := false
	for e: Dictionary in Data.loot_tables["quarry_tools"]["entries"]:
		has_pick = has_pick or Data.item_has_tag(str(e["id"]), "pickaxe")
	assert_true(has_pick, "quarry crates can hold a pickaxe")
