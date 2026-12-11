extends "res://tests/framework/test_case.gd"
## Car hitboxes (v0.5.2). A driven car was checked against other cars with
## one circle at its centre, so its nose went into the car in front; and it
## stopped dead at any wall it touched. Cars are now oriented boxes: other
## cars and the world push them out by the smallest move
## ([method GridPhysics.obb_mtv], [method GridPhysics.resolve_obb]), which
## lets a car scraping a wall slide along it.

const K := Vector2i(10, 10)
const N := WorldData.Side.N
## A sedan: half length, half width.
const CAR := Vector2(2.15, 0.9)


func _world() -> WorldData:
	var w := WorldData.new()
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), "grass_0")
	var recs := w.stamp(c, K * WorldData.SECTOR)
	w.insert_sector(recs[K])
	return w


func _o() -> Vector2i:
	return K * WorldData.SECTOR + Vector2i(30, 30)


## A wall along the north edges of row [param y], from x0 to x1.
func _wall(w: WorldData, x0: int, x1: int, y: int) -> void:
	for x in range(x0, x1 + 1):
		w.set_edge(N, x, y, "brick")


func test_overlapping_boxes_are_pushed_apart_by_the_smallest_move() -> void:
	var m := GridPhysics.obb_mtv(Vector2.ZERO, CAR, 0.0, Vector2(3.8, 0.5), CAR, 0.0)
	assert_near(m.x, -0.5, 0.0001, "back by the overlap along the length")
	assert_near(m.y, 0.0, 0.0001, "not sideways (that overlap is bigger)")
	var after := GridPhysics.obb_mtv(m, CAR, 0.0, Vector2(3.8, 0.5), CAR, 0.0)
	assert_eq(after, Vector2.ZERO, "then they only touch")


func test_boxes_apart_do_not_collide() -> void:
	assert_eq(GridPhysics.obb_mtv(Vector2.ZERO, CAR, 0.0, Vector2(5.0, 0.0), CAR, 0.0), Vector2.ZERO, "end to end with a gap")


func test_a_turned_car_whose_corner_misses_does_not_collide() -> void:
	# Their bounding squares overlap; the boxes themselves do not.
	var m := GridPhysics.obb_mtv(Vector2.ZERO, Vector2(2.0, 0.5), PI / 4.0, Vector2(1.2, -1.2), Vector2(0.4, 0.4), 0.0)
	assert_eq(m, Vector2.ZERO, "diagonal car beside a post")


func test_a_car_nose_into_another_is_pushed_back_along_its_length() -> void:
	# The bug in the report: a pickup's nose in a van parked across its path.
	# The van is turned across the road: 0.97 of it lies along the car's path,
	# so with 2.5 between centres the nose is 2.15 + 0.97 - 2.5 = 0.62 in.
	var m := GridPhysics.obb_mtv(Vector2.ZERO, CAR, 0.0, Vector2(2.5, 0.0), Vector2(2.45, 0.97), PI / 2.0)
	assert_near(m.x, -0.62, 0.0001, "pushed back by how far the nose went in")
	assert_near(m.y, 0.0, 0.0001, "straight back")


func test_a_car_alongside_a_wall_slides_along_it() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	_wall(w, o.x - 6, o.x + 6, o.y)
	# Parallel to the wall and 0.26 into it.
	var c := Vector2(o.x + 0.5, o.y - 0.7)
	var r := phys.resolve_obb(c, CAR, 0.0)
	assert_near(r.y, o.y - CAR.y - GridPhysics.WALL_HALF_THICK, 0.001, "pushed out to touch the wall")
	assert_near(r.x, c.x, 0.0001, "not held back along it")


func test_a_car_sliding_along_a_wall_is_not_caught_on_a_joint() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	_wall(w, o.x - 6, o.x + 6, o.y)
	# 0.11 into the wall, an end of the car 0.03 past the joint between two
	# wall tiles; both ends, as the tiles are checked in one order.
	for end: float in [1.0, -1.0]:
		var c := Vector2(o.x + end * (2.03 - CAR.x), o.y - 0.85)
		var r := phys.resolve_obb(c, CAR, 0.0 if end > 0.0 else PI)
		assert_near(r.x, c.x, 0.0001, "not pushed back at the joint (end %d)" % end)
		assert_near(r.y, o.y - CAR.y - GridPhysics.WALL_HALF_THICK, 0.001, "only out of the wall (end %d)" % end)


func test_a_car_sliding_along_a_shore_is_not_caught_on_a_joint() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	for y in range(o.y, o.y + 4):
		for x in range(o.x - 6, o.x + 7):
			w.set_floor(x, y, "water_lake")
	for end: float in [1.0, -1.0]:
		var c := Vector2(o.x + end * (2.03 - CAR.x), o.y - 0.85)
		var r := phys.resolve_obb(c, CAR, 0.0 if end > 0.0 else PI)
		assert_near(r.x, c.x, 0.0001, "not pushed back at the joint (end %d)" % end)
		assert_near(r.y, o.y - CAR.y, 0.001, "only out of the water (end %d)" % end)


func test_a_car_driving_into_a_wall_is_pushed_straight_back() -> void:
	var w := _world()
	var o := _o()
	var phys := GridPhysics.new(w)
	_wall(w, o.x - 6, o.x + 6, o.y)
	# Facing the wall (+y), nose 0.15 past it.
	var c := Vector2(o.x + 0.5, o.y - 2.0)
	var r := phys.resolve_obb(c, CAR, PI / 2.0)
	assert_near(r.y, o.y - CAR.x - GridPhysics.WALL_HALF_THICK, 0.001, "back to the wall")
	assert_near(r.x, c.x, 0.0001, "and no sideways jump")


func test_a_car_in_the_open_stays_where_it_is() -> void:
	var w := _world()
	var o := _o()
	var c := Vector2(o.x + 0.3, o.y + 0.6)
	assert_eq(GridPhysics.new(w).resolve_obb(c, CAR, 0.7), c, "nothing to hit")


func test_a_solid_prop_blocks_a_car() -> void:
	var w := _world()
	var o := _o()
	w.add_object({"type": "street_lamp", "x": o.x, "y": o.y, "solid": true})
	var r := GridPhysics.new(w).resolve_obb(Vector2(o.x - 1.5, o.y + 0.5), CAR, 0.0)
	assert_lt(r.x + CAR.x, o.x + 0.08 + 0.0001, "the nose stops at the post")


func test_ground_that_is_not_loaded_blocks_a_car() -> void:
	var w := _world()
	var edge := K * WorldData.SECTOR
	var r := GridPhysics.new(w).resolve_obb(Vector2(edge.x + 1.0, edge.y + 20.5), CAR, 0.0)
	assert_gt(r.x - CAR.x, float(edge.x) - 0.0001, "kept on loaded ground")
