extends "res://tests/framework/test_case.gd"
## Gamepad (v0.5): the right stick aims in screen directions, aim assist
## picks the closest zombie in front when the stick is idle, the virtual
## cursor stays on screen, every action a controller needs is bound, and
## hotbar cycling skips empty slots.

const POS := Vector2(100.0, 100.0)


func test_right_stick_aims_in_its_screen_direction() -> void:
	# Straight up on screen is world (-1, -1) in this isometric projection.
	var p := PadAim.aim_point(POS, Vector2(1, 0), Vector2(0, -1), [], false)
	var d := (p - POS).normalized()
	assert_near(d.x, d.y, 0.001, "up on screen is the world diagonal")
	assert_lt(d.x, 0.0)
	assert_gt((p - POS).length(), PadAim.STICK_MIN_DIST - 0.01)


func test_idle_stick_without_assist_points_ahead() -> void:
	var p := PadAim.aim_point(POS, Vector2(1, 0), Vector2.ZERO, [POS + Vector2(3, 0)], false)
	assert_near(p.x, POS.x + PadAim.AHEAD, 0.001)
	assert_near(p.y, POS.y, 0.001)


func test_assist_picks_the_closest_zombie_in_front() -> void:
	var ahead_far := POS + Vector2(6, 0.5)
	var ahead_near := POS + Vector2(3, -0.4)
	var behind := POS + Vector2(-1.5, 0)
	var p := PadAim.aim_point(POS, Vector2(1, 0), Vector2.ZERO, [ahead_far, behind, ahead_near], true)
	assert_eq(p, ahead_near)


func test_assist_ignores_zombies_out_of_range_or_off_to_the_side() -> void:
	var side := POS + Vector2(0.5, 3.0)
	var far := POS + Vector2(PadAim.ASSIST_RANGE + 1.0, 0)
	var p := PadAim.aim_point(POS, Vector2(1, 0), Vector2.ZERO, [side, far], true)
	assert_near(p.x, POS.x + PadAim.AHEAD, 0.001, "nothing to snap to")


func test_stick_wins_over_assist() -> void:
	var p := PadAim.aim_point(POS, Vector2(1, 0), Vector2(-1, 0), [POS + Vector2(3, 0)], true)
	assert_true(p != POS + Vector2(3, 0), "the player's own aim comes first")


func test_use_focus_stays_within_reach_in_the_stick_or_facing_direction() -> void:
	var ahead := PadAim.focus_point(POS, Vector2(0, 1), Vector2.ZERO)
	assert_eq(ahead, POS + Vector2(0, 1) * PadAim.AHEAD)
	var pushed := PadAim.focus_point(POS, Vector2(0, 1), Vector2(1, 0))
	var dir := (pushed - POS).normalized()
	assert_near(dir.x, Iso.screen_dir_to_world(Vector2(1, 0)).x, 0.001, "points along the stick")
	assert_near(pushed.distance_to(POS), PadAim.AHEAD, 0.001, "never past the reach")


func test_cursor_moves_with_the_stick_and_stays_on_screen() -> void:
	var screen := Vector2(1280, 720)
	assert_eq(Pad.move_cursor(Vector2(100, 100), Vector2(1, 0), 50.0, screen), Vector2(150, 100))
	assert_eq(Pad.move_cursor(Vector2(1270, 5), Vector2(1, -1), 50.0, screen), Vector2(1279, 0))


func test_every_gameplay_action_has_a_controller_button() -> void:
	for a in ["move_up", "move_down", "move_left", "move_right", "attack", "aim", "interact", "run",
			"dodge", "push", "reload", "inventory", "map", "flashlight", "pause", "hotbar_prev",
			"hotbar_next", "sneak_toggle", "zoom_cycle", "pad_menu", "look_left", "look_right"]:
		assert_true(Settings.pad_label(a) != "", a + " has a pad control")
		var has_pad := false
		for ev in InputMap.action_get_events(a):
			if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
				has_pad = true
		assert_true(has_pad, a + " is bound to the controller in the input map")


func test_no_two_actions_share_a_controller_button() -> void:
	var seen := {}
	for a: String in Settings.PAD_BINDINGS.keys():
		for spec: Dictionary in Settings.PAD_BINDINGS[a]:
			var key := ("j%d" % int(spec["j"])) if spec.has("j") else ("a%d:%d" % [int(spec["a"]), int(spec["d"])])
			assert_false(seen.has(key), "%s is used by %s and %s" % [key, seen.get(key, ""), a])
			seen[key] = a


func test_hotbar_cycling_skips_empty_slots_and_wraps() -> void:
	var bar := ["", "knife", "", "", "pistol_9mm", "", "", "", ""]
	assert_eq(PadAim.next_slot(bar, 1, 1), 4)
	assert_eq(PadAim.next_slot(bar, 4, 1), 1, "wraps around")
	assert_eq(PadAim.next_slot(bar, 1, -1), 4, "backwards wraps too")
	assert_eq(PadAim.next_slot(["", "", "", "", "", "", "", "", ""], 0, 1), -1, "nothing to pick")
