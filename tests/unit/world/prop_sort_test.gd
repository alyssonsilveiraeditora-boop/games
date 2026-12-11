extends "res://tests/framework/test_case.gd"
## Depth sorting of props that cover more than one tile (v0.5.2): a bed or a
## desk against an outer wall was sorted as one piece by its front-most cell,
## so its back half was drawn over the wall behind it and showed outside the
## house. Props are now cut into vertical strips (see
## [method WorldRenderer.prop_strips]); every wall in front of a strip must
## sort after it and every wall behind it before.

const X := 8100
const Y := 8200
## Sub-key the renderer gives prop sprites (see WorldRenderer.make_prop_sprites).
const PROP_SUB := 8.0
const SIZES := [Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 1), Vector2i(1, 3), Vector2i(3, 2), Vector2i(2, 3)]


## Typical art: the footprint diamond plus a few pixels of overhang each side.
func _strips(fw: int, fh: int) -> Array:
	var margin := 3.0
	return WorldRenderer.prop_strips(fh * Iso.HALF_W + margin, (fw + fh) * Iso.HALF_W + 2.0 * margin, fw, fh)


## Sort key of the strip drawn at sprite-local x [param px].
func _key_at(strips: Array, px: float) -> float:
	for st: Array in strips:
		if px >= float(st[0]) and px < float(st[1]):
			return Iso.sort_key_cell(X + int(st[2]), Y + int(st[3]), PROP_SUB)
	return NAN


func test_a_one_tile_prop_stays_one_sprite() -> void:
	var s := WorldRenderer.prop_strips(40.0, 70.0, 1, 1)
	assert_eq(s.size(), 1, "one strip")
	assert_eq(float(s[0][0]), 0.0, "from the left edge")
	assert_eq(float(s[0][1]), 70.0, "to the right edge")


func test_strips_cover_the_whole_sprite_without_gaps() -> void:
	for sz: Vector2i in SIZES:
		var margin := 3.0
		var width := (sz.x + sz.y) * Iso.HALF_W + 2.0 * margin
		var s := _strips(sz.x, sz.y)
		assert_gt(float(s.size()), 1.0, "%s is cut" % sz)
		assert_eq(float(s[0][0]), 0.0, "%s starts at the left edge" % sz)
		assert_eq(float(s[s.size() - 1][1]), width, "%s ends at the right edge" % sz)
		for i in range(1, s.size()):
			assert_eq(float(s[i][0]), float(s[i - 1][1]), "%s strip %d follows the one before" % [sz, i])
		for st: Array in s:
			assert_true(int(st[2]) >= 0 and int(st[2]) < sz.x and int(st[3]) >= 0 and int(st[3]) < sz.y,
				"%s strip cell %d,%d is in the footprint" % [sz, st[2], st[3]])


func test_walls_in_front_of_a_prop_are_drawn_over_it() -> void:
	for sz: Vector2i in SIZES:
		var s := _strips(sz.x, sz.y)
		var ax := sz.y * Iso.HALF_W + 3.0
		# East wall of footprint row k: edge W(X + fw, Y + k), screen strip j = fw - k - 1.
		for k in sz.y:
			var px := ax + (sz.x - k - 1) * Iso.HALF_W + Iso.HALF_W * 0.5
			var wall := Iso.sort_key_edge(X + sz.x, Y + k)
			assert_lt(_key_at(s, px), wall, "%s: east wall at row %d is in front" % [sz, k])
		# South wall of footprint column i: edge N(X + i, Y + fh), strip j = i - fh.
		for i in sz.x:
			var px := ax + (i - sz.y) * Iso.HALF_W + Iso.HALF_W * 0.5
			var wall := Iso.sort_key_edge(X + i, Y + sz.y)
			assert_lt(_key_at(s, px), wall, "%s: south wall at column %d is in front" % [sz, i])


func test_walls_behind_a_prop_stay_behind_it() -> void:
	for sz: Vector2i in SIZES:
		var s := _strips(sz.x, sz.y)
		var ax := sz.y * Iso.HALF_W + 3.0
		# West wall of row k: edge W(X, Y + k), strip j = -k - 1.
		for k in sz.y:
			var px := ax + (-k - 1) * Iso.HALF_W + Iso.HALF_W * 0.5
			assert_gt(_key_at(s, px), Iso.sort_key_edge(X, Y + k), "%s: west wall at row %d is behind" % [sz, k])
		# North wall of column i: edge N(X + i, Y), strip j = i.
		for i in sz.x:
			var px := ax + i * Iso.HALF_W + Iso.HALF_W * 0.5
			assert_gt(_key_at(s, px), Iso.sort_key_edge(X + i, Y), "%s: north wall at column %d is behind" % [sz, i])


func test_someone_standing_beside_a_long_prop_is_not_hidden_by_it() -> void:
	# A survivor just east of the back cell of a 1x3 bed is in front of that
	# part of the bed, so it must not cover them.
	var s := _strips(1, 3)
	var ax := 3 * Iso.HALF_W + 3.0
	var who := Vector2(X + 1.5, Y + 0.5)
	var px := ax + (who.x - who.y - (X - Y)) * Iso.HALF_W
	assert_lt(_key_at(s, px), Iso.sort_key_actor(who), "the survivor is drawn over the bed's back")
