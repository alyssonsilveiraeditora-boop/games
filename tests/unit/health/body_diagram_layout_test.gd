extends "res://tests/framework/test_case.gd"
## The HUD body: every body part has a shape, and a click finds the part under it.


func test_every_body_part_has_a_shape() -> void:
	for part: String in BodyHealth.PARTS:
		assert_true(BodyDiagram.SHAPES.has(part), part)


func test_a_click_on_the_right_of_the_drawing_is_the_characters_left_arm() -> void:
	# Arrange: drawn at its own size (scale 1, no offset)
	var d := BodyDiagram.new()
	d.size = BodyDiagram.BOX

	# Act / Assert
	assert_eq(d.part_at(Vector2(80, 70)), "arm_l", "viewer's right = character's left")
	assert_eq(d.part_at(Vector2(20, 70)), "arm_r")
	assert_eq(d.part_at(Vector2(50, 16)), "head")
	assert_eq(d.part_at(Vector2(50, 60)), "torso")
	assert_eq(d.part_at(Vector2(62, 202)), "foot_l")
	assert_eq(d.part_at(Vector2(2, 2)), "", "empty corner")
	d.free()
