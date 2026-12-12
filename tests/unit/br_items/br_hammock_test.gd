extends "res://tests/framework/test_case.gd"
## v0.9 rede de dormir (BrItems): the hammock is set up on two free tiles in
## front of the player (never across a wall, never on the player), it is a
## bed for the respawn rules, it has art in both rotations and it is taken
## down again as the same item, condition kept.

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


## Crates on every tile a hammock spot near [param pt] could use (a spot
## starts at most 2 tiles away and is 2 tiles long), except [param keep].
func _crates_around(w: WorldData, pt: Vector2i, keep: Array) -> void:
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var c := pt + Vector2i(dx, dy)
			if c != pt and not c in keep:
				w.add_object({"type": "crate_wood", "x": c.x, "y": c.y})


func test_the_hammock_goes_on_the_two_tiles_in_front_of_the_player() -> void:
	var w := _world()
	var pt := O + Vector2i(10, 10)
	var east := BrItems.hammock_spot(w, pt, Vector2(1, 0))
	assert_eq([int(east.get("x", 0)), int(east.get("y", 0)), int(east.get("fw", 0)), int(east.get("fh", 0))],
		[pt.x + 1, pt.y, 2, 1], "facing east: along x, right in front")
	assert_eq(int(east.get("rot", -1)), 1, "rotation 1 for 2x1")
	var south := BrItems.hammock_spot(w, pt, Vector2(0, 1))
	assert_eq([int(south.get("x", 0)), int(south.get("y", 0)), int(south.get("fw", 0)), int(south.get("fh", 0))],
		[pt.x, pt.y + 1, 1, 2], "facing south: along y")
	assert_eq(int(south.get("rot", -1)), 0, "rotation 0 for 1x2")
	for spot: Dictionary in [east, south]:
		assert_false(pt in BrItems.cells_of(spot), "never on the player's own tile")


func test_no_room_when_the_tiles_around_are_taken_or_out_of_reach() -> void:
	var w := _world()
	var pt := O + Vector2i(10, 10)
	assert_true(BrItems.hammock_spot(w, pt, Vector2(1, 0), func(_q: Vector2) -> bool: return false).is_empty(),
		"nothing the hand can reach")
	_crates_around(w, pt, [])
	assert_true(BrItems.hammock_spot(w, pt, Vector2(1, 0)).is_empty(), "boxed in by crates")


func test_the_hammock_never_spans_a_wall() -> void:
	var w := _world()
	var pt := O + Vector2i(10, 10)
	var a := pt + Vector2i(1, 0)
	var b := pt + Vector2i(2, 0)
	_crates_around(w, pt, [a, b])
	var spot := BrItems.hammock_spot(w, pt, Vector2(1, 0))
	assert_eq([int(spot.get("x", 0)), int(spot.get("fw", 0))], [a.x, 2], "the only free pair")
	BuildSystem.create_edge(w, Data.buildables_by_id["wall_log"], WorldData.Side.W, b.x, b.y)
	assert_true(BrItems.hammock_spot(w, pt, Vector2(1, 0)).is_empty(), "a wall between the two tiles")


func test_a_hammock_set_up_is_a_bed_and_taken_down_is_the_same_item() -> void:
	var w := _world()
	var spot := {"x": O.x + 20, "y": O.y + 20, "rot": 0, "fw": 1, "fh": 2}
	var it := Items.make(BrItems.HAMMOCK_ITEM)
	it["c"] = 0.6
	var oid := BrItems.add_hammock(w, spot, it)
	var o: Dictionary = w.objects[oid]
	assert_eq(str(o["type"]), BrItems.HAMMOCK_PROP, "object type")
	assert_true(Respawn.is_bed(BrItems.HAMMOCK_PROP), "a bed for the respawn rules")
	assert_true(Respawn.bed_at(w, Vector2i(O.x + 20, O.y + 20)), "bed at its head")
	assert_true(Respawn.bed_at(w, Vector2i(O.x + 20, O.y + 21)), "and at its foot")
	assert_false(w.walkable(O.x + 20, O.y + 21), "it blocks the way like a bed")
	assert_false((o.get("data", {}) as Dictionary).has("built"), "not a built object: no generic dismantle")
	var back := BrItems.remove_hammock(w, oid)
	assert_eq(str(back.get("id", "")), BrItems.HAMMOCK_ITEM, "taken down as the item")
	assert_near(float(back.get("c", 0.0)), 0.6, 0.0001, "condition kept")
	assert_false(Respawn.bed_at(w, Vector2i(O.x + 20, O.y + 20)), "no bed left")
	assert_true(w.walkable(O.x + 20, O.y + 21), "the way is free again")
	assert_true(BrItems.remove_hammock(w, oid).is_empty(), "nothing to take down twice")


func test_the_hammock_has_art_in_both_rotations() -> void:
	var p: Dictionary = Data.props_meta.get(BrItems.HAMMOCK_PROP, {})
	assert_eq(int(p.get("rotations", 0)), 2, "two rotations in props.json")
	var frames: Array = p.get("frames", [])
	assert_eq(frames.size(), 2, "two frames")
	if frames.size() == 2:
		for k in 2:
			var foot: Array = (frames[k] as Dictionary).get("foot", [])
			assert_eq([int(foot[0]), int(foot[1])], [1, 2] if k == 0 else [2, 1], "frame %d footprint" % k)
