extends "res://tests/framework/test_case.gd"
## WorldData: edges, objects, explored fog and the save round-trip
## (regression: GameSession._load discarded the static from_dict result).


func _world() -> WorldData:
	var w := WorldData.new()
	w.setup(8, 8)
	return w


func test_wall_edge_blocks_movement() -> void:
	var w := _world()
	w.set_edge(WorldData.Side.W, 3, 2, "brick_red")
	assert_false(w.can_step(2, 2, 1, 0), "wall between (2,2) and (3,2)")
	assert_true(w.can_step(2, 3, 1, 0), "open next row")


func test_solid_object_blocks_its_tile() -> void:
	var w := _world()
	w.add_object({"type": "fridge", "x": 4, "y": 4})
	assert_false(w.can_step(3, 4, 1, 0))


func test_mark_explored_reveals_disc() -> void:
	var w := _world()
	w.mark_explored(4, 4, 2)
	assert_eq(int(w.explored[w.idx(4, 4)]), 1, "centre")
	assert_eq(int(w.explored[w.idx(6, 4)]), 1, "radius edge")
	assert_eq(int(w.explored[w.idx(7, 7)]), 0, "outside")


func test_from_dict_returns_equal_world() -> void:
	var w := _world()
	w.set_edge(WorldData.Side.N, 1, 1, "plank")
	var oid := w.add_object({"type": "crate_built", "x": 2, "y": 5, "cont": {"loot": "", "gen": true, "items": [], "cap": 30.0}})
	w.drop_item(3, 3, {"id": "nails", "n": 5})
	var copy := WorldData.from_dict(w.to_dict())
	assert_eq(Vector2i(copy.w, copy.h), Vector2i(8, 8), "size")
	assert_true(copy.has_edge(WorldData.Side.N, 1, 1), "edge kept")
	assert_true(copy.objects.has(oid), "object kept")
	assert_true(oid in copy.obj_at.get(copy.idx(2, 5), []), "object index rebuilt")
	assert_eq((copy.ground_items(3, 3) as Array).size(), 1, "ground items kept")
