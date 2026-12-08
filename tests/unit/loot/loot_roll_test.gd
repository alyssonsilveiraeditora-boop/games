extends "res://tests/framework/test_case.gd"
## LootSystem: seeded, reproducible rolls; scarcity; lazy generation.

const TABLE := {"rolls": [4, 4], "entries": [{"id": "t_can", "w": 1, "min": 1, "max": 1}]}


func before_test() -> void:
	use_items({"t_can": {"name": "Can", "category": "food", "weight": 0.4, "stack": 1, "food": {"hunger": 5}}})
	Data.loot_tables["t_table"] = TABLE


func after_test() -> void:
	Data.loot_tables.erase("t_table")
	super.after_test()


func test_same_seed_and_salt_roll_the_same_items() -> void:
	var a := LootSystem.new(99, 1.0).roll_table("t_table", 5, 0.0)
	var b := LootSystem.new(99, 1.0).roll_table("t_table", 5, 0.0)
	assert_eq(a.size(), b.size())
	assert_eq(str(a), str(b))


func test_roll_count_follows_rolls_and_mult() -> void:
	assert_eq(LootSystem.new(1, 1.0).roll_table("t_table", 1, 0.0).size(), 4, "4 rolls")
	assert_eq(LootSystem.new(1, 0.5).roll_table("t_table", 1, 0.0).size(), 2, "half loot")


func test_scarcity_reduces_rolls() -> void:
	assert_eq(LootSystem.new(1, 1.0).roll_table("t_table", 1, 0.0, 0.5).size(), 2)


func test_ensure_generates_once() -> void:
	var ls := LootSystem.new(3, 1.0)
	var cont := {"loot": "t_table", "gen": false, "items": []}
	ls.ensure(cont, 11, 0.0, 0.0, "street")
	var n := (cont["items"] as Array).size()
	assert_true(bool(cont["gen"]), "flagged generated")
	ls.ensure(cont, 11, 0.0, 0.0, "street")
	assert_eq((cont["items"] as Array).size(), n, "second call adds nothing")


func test_unknown_table_rolls_nothing() -> void:
	assert_eq(LootSystem.new(1, 1.0).roll_table("no_such_table", 1, 0.0).size(), 0)


func test_repeated_building_layout_rolls_different_loot() -> void:
	# The endless map repeats building plans; the same plan stamped twice
	# gets new object ids, and loot is salted by object id.
	var w := WorldData.new()
	var a: Array = w.stamp(_supermarket_plan(), Vector2i(3, 3) * WorldData.SECTOR)[Vector2i(3, 3)]["objects"]
	var b: Array = w.stamp(_supermarket_plan(), Vector2i(9, 3) * WorldData.SECTOR)[Vector2i(9, 3)]["objects"]
	assert_eq(a.size(), b.size(), "same plan, same furniture")
	var loot := LootSystem.new(77, 1.0)
	var rolled_a := []
	var rolled_b := []
	for i in a.size():
		var oa: Dictionary = a[i]
		var ob: Dictionary = b[i]
		if not (oa.get("cont") is Dictionary) or str(oa["cont"].get("loot", "")) == "":
			continue
		var table := str(oa["cont"]["loot"])
		rolled_a.append(loot.roll_table(table, int(oa["oid"]), 0.0))
		rolled_b.append(loot.roll_table(table, int(ob["oid"]), 0.0))
	assert_gt(rolled_a.size(), 5, "plan has containers with loot tables")
	assert_true(str(rolled_a) != str(rolled_b), "second copy of the plan holds different loot")


## The same supermarket plan every call (fixed generator seed).
func _supermarket_plan() -> MapCanvas:
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	BuildingGen.new(c, rng).build("supermarket", Rect2i(8, 8, 24, 18), "s")
	return c
