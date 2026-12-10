extends "res://tests/framework/test_case.gd"
## Foraging (v0.5): bushes can be searched for wild food once per cooldown,
## using the forest table in woods and parks and the field table elsewhere,
## so berries, mushrooms, herbs and worms can be found at all.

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


func test_woods_and_parks_use_the_forest_table() -> void:
	assert_eq(Gathering.forage_table(WorldData.Zone.FOREST), "forage_forest")
	assert_eq(Gathering.forage_table(WorldData.Zone.PARK), "forage_forest")
	assert_eq(Gathering.forage_table(WorldData.Zone.FARM), "forage_field")
	assert_eq(Gathering.forage_table(WorldData.Zone.RESIDENTIAL), "forage_field")


func test_a_bush_can_be_searched_once_per_cooldown() -> void:
	var w := _world()
	var bush := w.add_object({"type": "bush", "x": O.x + 3, "y": O.y + 3})
	var cd := float(Data.bal("gather.forage_cooldown_h", 0.0))
	assert_gt(cd, 0.0, "cooldown comes from balance.json")
	assert_true(Gathering.can_forage(w.objects[bush], 50.0), "an untouched bush")
	Gathering.mark_foraged(w, bush, 50.0)
	assert_false(Gathering.can_forage(w.objects[bush], 50.0 + cd * 0.5), "searched too recently")
	assert_true(Gathering.can_forage(w.objects[bush], 50.0 + cd + 0.1), "grown back after the cooldown")


func test_only_bushes_can_be_searched() -> void:
	var w := _world()
	var rock := w.add_object({"type": "rock", "x": O.x + 6, "y": O.y + 6})
	var tree := w.add_object({"type": "tree_oak", "x": O.x + 8, "y": O.y + 8})
	assert_false(Gathering.can_forage(w.objects[rock], 50.0))
	assert_false(Gathering.can_forage(w.objects[tree], 50.0))


func test_forest_foraging_finds_wild_food_over_many_bushes() -> void:
	var loot := LootSystem.new(7, 1.0)
	var seen := {}
	for i in 200:
		for it: Dictionary in loot.roll_table(Gathering.forage_table(WorldData.Zone.FOREST), i, 0.0):
			seen[str(it["id"])] = true
	for id in ["berries", "mushroom_edible", "wild_herbs", "worm"]:
		assert_true(seen.has(id), id + " turns up when foraging in the woods")
