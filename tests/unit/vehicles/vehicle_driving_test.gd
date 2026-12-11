extends "res://tests/framework/test_case.gd"
## Driving controls (v0.5.2). The old tank controls (W forward relative to
## the car, A/D rotate) were hard to use in the isometric view; by default the
## car now turns towards the direction pressed on screen and drives there,
## braking and reversing when the direction is behind it. Speed and turn rate
## change smoothly, and a car cannot turn standing still.

const DT := 1.0 / 60.0
const LEN := 4.3
const MAX_V := 9.0
## Screen directions and the world heading each one means (see Iso.screen_dir_to_world).
const UP := Vector2(0, -1)
const RIGHT := Vector2(1, 0)
const DOWN := Vector2(0, 1)
const H_UP := -0.75 * PI
const H_RIGHT := -0.25 * PI


func _p() -> Dictionary:
	return VehicleSystem.drive_params()


func _err(a: float, b: float) -> float:
	return absf(wrapf(a - b, -PI, PI))


func test_the_screen_directions_map_to_the_expected_headings() -> void:
	assert_near(Iso.screen_dir_to_world(UP).angle(), H_UP, 0.001, "up")
	assert_near(Iso.screen_dir_to_world(RIGHT).angle(), H_RIGHT, 0.001, "right")


func test_no_input_asks_for_nothing() -> void:
	var it := VehicleSystem.screen_intent(Vector2.ZERO, 0.3, 4.0, _p())
	assert_eq(float(it["throttle"]), 0.0, "no throttle")
	assert_eq(float(it["brake"]), 0.0, "no brake")
	assert_eq(float(it["heading_err"]), 0.0, "no turn")


func test_pressing_where_the_car_points_drives_it_straight() -> void:
	var it := VehicleSystem.screen_intent(UP, H_UP, 0.0, _p())
	assert_gt(float(it["throttle"]), 0.99, "full throttle")
	assert_near(float(it["heading_err"]), 0.0, 0.001, "no turn")
	assert_eq(float(it["brake"]), 0.0, "no brake")


func test_pressing_to_one_side_turns_the_car_to_that_side_and_settles() -> void:
	var p := _p()
	var it := VehicleSystem.screen_intent(RIGHT, H_UP, 0.0, p)
	assert_gt(float(it["throttle"]), 0.0, "drives while turning")
	assert_gt(float(it["heading_err"]), 0.0, "turns clockwise on screen (to the right)")
	var speed := 0.0
	var yaw := 0.0
	var hd := H_UP
	var worst_after := 0.0
	for i in 240:
		var c := VehicleSystem.control_step(speed, yaw, hd, RIGHT, false, false, MAX_V, true, LEN, p, DT)
		speed = float(c["speed"])
		yaw = float(c["yaw"])
		hd += yaw * DT
		if i > 150:
			worst_after = maxf(worst_after, _err(hd, H_RIGHT))
	assert_lt(_err(hd, H_RIGHT), deg_to_rad(2.0), "after 4 s it points right on screen")
	assert_lt(worst_after, deg_to_rad(4.0), "and does not swing past it")
	assert_gt(speed, 4.0, "and is driving there")


func test_pressing_behind_a_moving_car_brakes_it_then_reverses() -> void:
	var p := _p()
	var it := VehicleSystem.screen_intent(DOWN, H_UP, 6.0, p)
	assert_gt(float(it["brake"]), 0.9, "brakes")
	assert_eq(float(it["throttle"]), 0.0, "no throttle while braking")
	var speed := 6.0
	var yaw := 0.0
	var crossed := false
	var smooth := true
	var lowest := 0.0
	for i in 300:
		var c := VehicleSystem.control_step(speed, yaw, H_UP, DOWN, false, false, MAX_V, true, LEN, p, DT)
		var ns := float(c["speed"])
		if absf(ns - speed) > float(p["brake"]) * DT + 0.0001:
			smooth = false
		if ns < 0.0:
			crossed = true
		if crossed and ns > 0.0:
			smooth = false
		speed = ns
		yaw = float(c["yaw"])
		lowest = minf(lowest, speed)
	assert_true(crossed, "it ends up reversing")
	assert_true(smooth, "speed changes no faster than the brakes and never bounces forward again")
	assert_lt(lowest, -2.0, "it reverses at a useful speed")
	assert_gt(lowest, -MAX_V * float(p["reverse_ratio"]) - 0.01, "but no faster than reverse allows")


func test_a_car_standing_still_cannot_turn() -> void:
	var p := _p()
	assert_eq(VehicleSystem.max_yaw(0.0, LEN, p), 0.0, "standing still")
	assert_gt(VehicleSystem.max_yaw(2.0, LEN, p), 0.0, "rolling")
	assert_lt(VehicleSystem.max_yaw(9.0, LEN, p), VehicleSystem.max_yaw(5.0, LEN, p), "tyres limit the turn at speed")


func test_acceleration_eases_off_and_stops_at_top_speed() -> void:
	var p := _p()
	var s0 := VehicleSystem.next_speed(0.0, 1.0, 0.0, MAX_V, true, p, DT)
	var s8 := VehicleSystem.next_speed(8.0, 1.0, 0.0, MAX_V, true, p, DT) - 8.0
	assert_gt(s0, s8, "picks up speed faster from a stop than near the top")
	var s := 0.0
	for i in 900:
		s = VehicleSystem.next_speed(s, 1.0, 0.0, MAX_V, true, p, DT)
	assert_near(s, MAX_V, 0.001, "reaches the top speed and stays there")


func test_a_half_pressed_stick_drives_slower() -> void:
	var p := _p()
	var s := 0.0
	for i in 900:
		s = VehicleSystem.next_speed(s, 0.5, 0.0, MAX_V, true, p, DT)
	assert_near(s, MAX_V * 0.5, 0.001, "half the top speed")


func test_without_the_engine_the_car_only_rolls_to_a_stop() -> void:
	var p := _p()
	var s := 5.0
	var rose := false
	for i in 300:
		var ns := VehicleSystem.next_speed(s, 1.0, 0.0, MAX_V, false, p, DT)
		rose = rose or ns > s
		s = ns
	assert_false(rose, "never speeds up")
	assert_eq(s, 0.0, "stops")


func test_classic_keys_steer_mirrored_when_reversing() -> void:
	var p := _p()
	var it := VehicleSystem.classic_intent(Vector2(1, -1))
	assert_eq(float(it["throttle"]), 1.0, "up is throttle")
	assert_gt(VehicleSystem.wanted_yaw(it, 5.0, LEN, p), 0.0, "right turns clockwise going forwards")
	assert_lt(VehicleSystem.wanted_yaw(it, -2.0, LEN, p), 0.0, "and the other way reversing")


func test_the_run_key_brakes_hard() -> void:
	var p := _p()
	var c := VehicleSystem.control_step(6.0, 0.0, 0.0, Vector2.ZERO, false, true, MAX_V, true, LEN, p, 0.1)
	assert_lt(float(c["speed"]), 6.0 - float(p["coast"]) * 0.1 - 0.5, "much faster than rolling")
