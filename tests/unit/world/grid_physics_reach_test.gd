extends "res://tests/framework/test_case.gd"
## Reach (v0.5.2): the interact key could open a fridge or desk inside a house
## from the street, through the wall. [method GridPhysics.reach_clear] tells
## whether a hand gets from one point to another: walls, windows, fences and
## closed doors stop it; an open door or a doorway does not, and neither does
## a solid prop (you reach over a counter).

const K := Vector2i(10, 10)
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


## Origin tile of the test area, well inside the stamped sector.
func _o() -> Vector2i:
	return K * WorldData.SECTOR + Vector2i(20, 20)


func test_a_wall_between_stops_the_reach() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	var hand := Vector2(o.x + 0.5, o.y + 0.5)
	var beyond := Vector2(o.x + 0.5, o.y + 1.05)
	assert_true(phys.reach_clear(hand, beyond), "open ground: reachable")
	w.set_edge(N, o.x, o.y + 1, "brick")
	assert_false(phys.reach_clear(hand, beyond), "wall on the edge between: not reachable")
	assert_false(phys.reach_clear(beyond, hand), "nor from the other side")


func test_a_window_stops_the_reach() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	w.set_edge(W, o.x + 1, o.y, "brick", WorldData.Kind.WINDOW)
	w.windows[w.edge_key(W, o.x + 1, o.y)] = {"state": "closed", "barricade": 0, "barricade_hp": 0.0, "hp": 12.0}
	assert_false(phys.reach_clear(Vector2(o.x + 0.5, o.y + 0.5), Vector2(o.x + 1.05, o.y + 0.5)), "through a window")


func test_a_door_stops_the_reach_only_while_closed() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	var k := w.edge_key(N, o.x, o.y + 1)
	w.set_edge(N, o.x, o.y + 1, "brick", WorldData.Kind.DOOR)
	w.doors[k] = {"open": false, "locked": false, "hp": 60.0, "max_hp": 60.0, "barricade": 0, "barricade_hp": 0.0, "style": "wood", "key_id": 0}
	var hand := Vector2(o.x + 0.5, o.y + 0.5)
	var beyond := Vector2(o.x + 0.5, o.y + 1.4)
	assert_false(phys.reach_clear(hand, beyond), "closed door")
	w.doors[k]["open"] = true
	assert_true(phys.reach_clear(hand, beyond), "open door")
	w.set_edge(N, o.x, o.y + 1, "brick", WorldData.Kind.DOORWAY)
	assert_true(phys.reach_clear(hand, beyond), "doorway")


func test_a_solid_prop_does_not_stop_the_reach() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	w.add_object({"type": "counter", "x": o.x + 1, "y": o.y, "solid": true})
	assert_true(w.solid_at(o.x + 1, o.y) != 0, "the counter is solid")
	var hand := Vector2(o.x + 0.5, o.y + 0.5)
	var on_counter := Vector2(o.x + 1.6, o.y + 0.5)
	assert_false(phys.walkable_line(hand, on_counter), "you cannot walk into it")
	assert_true(phys.reach_clear(hand, on_counter), "but you reach over it")
