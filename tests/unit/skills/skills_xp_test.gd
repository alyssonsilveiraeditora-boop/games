extends "res://tests/framework/test_case.gd"
## Skills: XP curve, level-ups, book multiplier, level cap.


func test_xp_to_next_grows_with_level() -> void:
	assert_near(Skills.xp_to_next(0), 50.0)
	assert_near(Skills.xp_to_next(1), 150.0)
	assert_gt(Skills.xp_to_next(5), Skills.xp_to_next(4))


func test_add_xp_levels_up_and_keeps_remainder() -> void:
	var sk := Skills.new()
	var gained := sk.add_xp("carpentry", 60.0)
	assert_eq(gained, 1, "levels gained")
	assert_eq(sk.level("carpentry"), 1)
	assert_near(sk.progress("carpentry"), 10.0 / 150.0, 0.0001, "remainder carried")


func test_book_multiplies_xp_until_its_cap() -> void:
	var sk := Skills.new()
	sk.read_book("cooking", 3.0, 2)
	sk.add_xp("cooking", 10.0)
	assert_near(float(sk.data["cooking"]["xp"]), 30.0, 0.0001, "x3 below cap")
	sk.set_level("cooking", 2)
	assert_near(sk.xp_multiplier("cooking"), 1.0, 0.0001, "no boost at cap")


func test_xp_never_exceeds_max_level() -> void:
	var sk := Skills.new()
	sk.add_xp("mechanics", 1.0e9)
	assert_eq(sk.level("mechanics"), Skills.MAX_LEVEL)
	assert_eq(sk.add_xp("mechanics", 100.0), 0, "no gain at max")


func test_unknown_skill_is_ignored() -> void:
	var sk := Skills.new()
	assert_eq(sk.add_xp("juggling", 100.0), 0)


func test_save_roundtrip_preserves_levels() -> void:
	var sk := Skills.new()
	sk.add_xp("farming", 500.0)
	var copy := Skills.new()
	copy.from_dict(sk.to_dict())
	assert_eq(copy.level("farming"), sk.level("farming"))
