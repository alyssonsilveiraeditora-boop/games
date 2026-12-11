extends "res://tests/framework/test_case.gd"
## Dressings on wounds (which kind went where) and how the HUD body shows them.

const SEED := 7


func _body() -> BodyHealth:
	var r := RandomNumberGenerator.new()
	r.seed = SEED
	return BodyHealth.new(r)


func test_a_bandage_records_which_dressing_was_put_on() -> void:
	# Arrange
	var b := _body()
	b.inflict("arm_l", "bite", 0.6, 5.0)
	b.inflict("leg_r", "laceration", 0.5, 3.0)

	# Act
	b.bandage("arm_l", 0, true)
	b.bandage("leg_r", 0, false, "rag")

	# Assert
	assert_eq(b.wounds["arm_l"][0]["band_kind"], "gauze")
	assert_eq(b.wounds["leg_r"][0]["band_kind"], "rag")


func test_an_adhesive_strip_covers_a_scratch_but_not_a_bite() -> void:
	# Arrange
	var b := _body()
	b.inflict("hand_r", "scratch", 0.3, 1.0)
	b.inflict("arm_r", "bite", 0.3, 5.0)

	# Act
	var on_scratch := b.bandage("hand_r", 0, true, "adhesive")
	var on_bite := b.bandage("arm_r", 0, true, "adhesive")

	# Assert
	assert_true(on_scratch, "a scratch takes an adhesive strip")
	assert_eq(b.wounds["hand_r"][0]["band_kind"], "adhesive")
	assert_false(on_bite, "a bite is too big for one")
	assert_eq(int(b.wounds["arm_r"][0]["bandage"]), 0, "the bite stays undressed")


func test_a_deep_cut_is_too_big_for_an_adhesive_strip() -> void:
	# Arrange
	var b := _body()
	b.inflict("torso", "laceration", 0.9, 4.0)

	# Act / Assert
	assert_false(b.bandage("torso", 0, true, "adhesive"))


func test_the_hud_body_shows_bleeding_wraps_and_strips_on_the_right_parts() -> void:
	# Arrange
	var b := _body()
	b.inflict("arm_l", "bite", 0.6, 5.0)
	b.inflict("leg_r", "laceration", 0.4, 3.0)
	b.inflict("hand_r", "scratch", 0.2, 1.0)
	b.bandage("arm_l", 0, true)
	b.bandage("hand_r", 0, true, "adhesive")

	# Act
	var arm := BodyDiagram.part_state(b.wounds["arm_l"])
	var leg := BodyDiagram.part_state(b.wounds["leg_r"])
	var hand := BodyDiagram.part_state(b.wounds["hand_r"])
	var head := BodyDiagram.part_state(b.wounds["head"])

	# Assert
	assert_eq(arm["wrap"], "gauze", "the bandage is on the left arm")
	assert_false(arm["bleeding"], "a dressed wound is not shown bleeding")
	assert_true(leg["bleeding"], "the undressed leg cut bleeds")
	assert_eq(leg["wrap"], "", "nothing on the leg")
	assert_eq(hand["adhesive"], 1, "one strip on the right hand")
	assert_eq(hand["wrap"], "", "a strip is not a wrap")
	assert_false(head["wounded"], "the head is fine")


func test_an_old_dirty_bandage_shows_as_dirty() -> void:
	# Arrange
	var b := _body()
	b.inflict("leg_l", "laceration", 0.5, 3.0)
	b.bandage("leg_l", 0, false)

	# Act
	b.wounds["leg_l"][0]["band_age"] = BodyDiagram.DIRTY_H + 1.0
	var st := BodyDiagram.part_state(b.wounds["leg_l"])

	# Assert
	assert_true(st["dirty"])


func test_a_wound_saved_before_dressing_kinds_counts_as_a_bandage() -> void:
	# Arrange: an old save's wound has "bandage" but no "band_kind"
	var w := {"type": "laceration", "sev": 0.5, "bleed": 0.0, "bandage": 1, "band_age": 2.0}

	# Act
	var st := BodyDiagram.part_state([w])

	# Assert
	assert_eq(st["wrap"], "gauze")
