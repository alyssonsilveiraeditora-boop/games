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
