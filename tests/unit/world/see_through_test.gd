extends "res://tests/framework/test_case.gd"
## The see-through oval around the player (WorldRenderer.cover_share): it
## opens only once something really hides the player, not when the corner
## of a tall prop's picture grazes their feet (0.5.3 faded such props whole
## and they read as ghost panels).

const BODY := Rect2(-16.0, -60.0, 32.0, 64.0)


func _min_cover() -> float:
	return float(Data.bal("render.see_through.min_cover", 0.2))


func test_corner_grazing_the_feet_does_not_open_the_oval() -> void:
	# Arrange: a wardrobe-sized picture whose top edge is 8 px above the feet.
	var wardrobe := Rect2(-20.0, -8.0, 56.0, 99.0)
	# Act
	var share := WorldRenderer.cover_share([wardrobe], BODY)
	# Assert
	assert_true(share > 0.0, "the picture touches the body")
	assert_true(share < _min_cover(), "grazing share %.3f stays under %.2f" % [share, _min_cover()])


func test_prop_hiding_the_legs_opens_the_oval() -> void:
	# Arrange: the same picture standing in front of the player's legs.
	var wardrobe := Rect2(-28.0, -40.0, 56.0, 99.0)
	# Act
	var share := WorldRenderer.cover_share([wardrobe], BODY)
	# Assert
	assert_true(share >= _min_cover(), "hiding share %.3f reaches %.2f" % [share, _min_cover()])


func test_roof_tiles_add_up() -> void:
	# Arrange: four small roof pieces, each hiding a quarter of the body.
	var tiles := [Rect2(-16.0, -60.0, 16.0, 32.0), Rect2(0.0, -60.0, 16.0, 32.0),
		Rect2(-16.0, -28.0, 16.0, 32.0), Rect2(0.0, -28.0, 16.0, 32.0)]
	# Act
	var one := WorldRenderer.cover_share([tiles[0]], BODY)
	var all := WorldRenderer.cover_share(tiles, BODY)
	# Assert
	assert_eq(snappedf(one, 0.001), 0.25, "one piece hides a quarter")
	assert_eq(snappedf(all, 0.001), 1.0, "together they hide the whole body")


func test_nothing_in_front_hides_nothing() -> void:
	assert_eq(WorldRenderer.cover_share([], BODY), 0.0, "no rects")
	assert_eq(WorldRenderer.cover_share([Rect2(100.0, 100.0, 10.0, 10.0)], BODY), 0.0, "far away")
