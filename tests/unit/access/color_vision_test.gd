extends "res://tests/framework/test_case.gd"
## Colour-blind mode (v0.5): the correction filter keeps neutral colours,
## does nothing when off, and makes red and green (or blue and green for
## tritan) easier to tell apart for the matching colour vision.

const RED := Color(0.85, 0.15, 0.12)
const GREEN := Color(0.2, 0.75, 0.25)
const BLUE := Color(0.2, 0.3, 0.9)
const ORANGE := Color(0.9, 0.5, 0.1)
const LIME := Color(0.4, 0.7, 0.2)


func _seen_gap(a: Color, b: Color, mode: int, corrected: bool) -> float:
	var ca := ColorVision.correct(a, mode) if corrected else a
	var cb := ColorVision.correct(b, mode) if corrected else b
	var sa := ColorVision.simulate(ca, mode)
	var sb := ColorVision.simulate(cb, mode)
	return Vector3(sa.r - sb.r, sa.g - sb.g, sa.b - sb.b).length()


func test_off_leaves_colours_untouched() -> void:
	assert_eq(ColorVision.correct(RED, 0), RED)
	assert_eq(ColorVision.correct(BLUE, 0), BLUE)


func test_greys_stay_grey_in_every_mode() -> void:
	for mode in [1, 2, 3]:
		for v in [0.0, 0.5, 1.0]:
			var c := ColorVision.correct(Color(v, v, v), mode)
			assert_near(c.r, v, 0.03, "mode %d r" % mode)
			assert_near(c.g, v, 0.03, "mode %d g" % mode)
			assert_near(c.b, v, 0.03, "mode %d b" % mode)


func test_correction_separates_red_and_green_for_protan_and_deutan() -> void:
	for mode in [1, 2]:
		for pair in [[RED, GREEN], [ORANGE, LIME]]:
			var before := _seen_gap(pair[0], pair[1], mode, false)
			var after := _seen_gap(pair[0], pair[1], mode, true)
			assert_gt(after, before * 1.2, "mode %d: %.3f -> %.3f" % [mode, before, after])


func test_correction_separates_blue_and_green_for_tritan() -> void:
	var before := _seen_gap(BLUE, GREEN, 3, false)
	var after := _seen_gap(BLUE, GREEN, 3, true)
	assert_gt(after, before * 1.5, "%.3f -> %.3f" % [before, after])


func test_modes_match_the_setting_names() -> void:
	assert_eq(ColorVision.MODES, ["off", "protan", "deutan", "tritan"])
	assert_eq(ColorVision.mode_index("deutan"), 2)
	assert_eq(ColorVision.mode_index("nonsense"), 0)
