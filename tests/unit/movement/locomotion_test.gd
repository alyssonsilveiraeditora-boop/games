extends "res://tests/framework/test_case.gd"
## Smooth movement (v0.5.3). Until 0.5.2 the survivor jumped to full speed
## and stopped dead, snapped round to face a new direction, played the walk
## cycle at one pace whatever the real speed and stepped on a timer. These
## check the helpers that replace that: speed that eases in and out, a body
## that turns, a cycle that keeps pace with the ground and footsteps that
## fall on the frames where a foot lands.

const DT := 1.0 / 60.0
const WALK := 2.1
const ACCEL := 16.0
const STOP := 20.0
const TURN := deg_to_rad(900.0)


func _run(vel: Vector2, target: Vector2, seconds: float) -> Dictionary:
	var dist := 0.0
	for i in int(round(seconds / DT)):
		vel = Locomotion.approach_velocity(vel, target, ACCEL, STOP, DT)
		dist += vel.length() * DT
	return {"vel": vel, "dist": dist}


func test_starting_to_walk_eases_in_quickly_but_not_instantly() -> void:
	var one := _run(Vector2.ZERO, Vector2(WALK, 0), DT)
	assert_gt(one["vel"].length(), 0.0, "moving after one frame")
	assert_lt(one["vel"].length(), WALK * 0.5, "but not at full speed yet")
	var quarter := _run(Vector2.ZERO, Vector2(WALK, 0), 0.25)
	assert_gt(quarter["vel"].length(), WALK * 0.95, "close to full speed in a quarter second")


func test_letting_go_stops_in_a_quarter_second_after_a_short_slide() -> void:
	var r := _run(Vector2(WALK, 0), Vector2.ZERO, 0.25)
	assert_eq(r["vel"], Vector2.ZERO, "standing still")
	assert_lt(r["dist"], 0.2, "slid less than a fifth of a tile")
	assert_gt(r["dist"], 0.02, "but did not stop dead")


func test_turning_round_slows_through_a_stop_instead_of_flipping() -> void:
	var v := Locomotion.approach_velocity(Vector2(WALK, 0), Vector2(-WALK, 0), ACCEL, STOP, DT)
	assert_gt(v.x, 0.0, "still going the old way after one frame")
	assert_lt(v.x, WALK, "but slower")


func test_the_body_turns_at_most_the_turn_rate_per_frame() -> void:
	var f := Locomotion.turn_toward(Vector2.RIGHT, Vector2.LEFT, TURN * DT)
	assert_near(absf(f.angle()), TURN * DT, 0.0001, "one frame of turning")
	var g := Vector2.RIGHT
	for i in 15:
		g = Locomotion.turn_toward(g, Vector2.LEFT, TURN * DT)
	assert_near(g.angle_to(Vector2.LEFT), 0.0, 0.0001, "half a turn in a quarter second")


func test_the_body_turns_the_short_way_round() -> void:
	var from := Vector2.from_angle(deg_to_rad(170.0))
	var f := Locomotion.turn_toward(from, Vector2.from_angle(deg_to_rad(-170.0)), deg_to_rad(5.0))
	assert_near(rad_to_deg(f.angle()), 175.0, 0.01, "through 180, not back through 0")


func test_a_half_turn_shows_the_directions_in_between() -> void:
	var f := Vector2(1, 1).normalized()
	var want := -f
	var seen := {Iso.dir8_from_world(f): true}
	for i in 30:
		f = Locomotion.turn_toward(f, want, TURN * DT)
		seen[Iso.dir8_from_world(f)] = true
	assert_eq(seen.size(), 5, "start, end and three directions in between")


func test_close_enough_snaps_to_the_wanted_direction() -> void:
	var want := Vector2.from_angle(0.1)
	assert_eq(Locomotion.turn_toward(Vector2.RIGHT, want, 0.2), want)


func test_the_walk_cycle_keeps_pace_with_the_ground() -> void:
	assert_near(Locomotion.playback_rate(1.86, 1.86, 0.4, 1.6), 1.0, 0.0001, "drawn speed plays at 1x")
	assert_near(Locomotion.playback_rate(0.93, 1.86, 0.4, 1.6), 0.5, 0.0001, "half the speed, half the pace")
	assert_near(Locomotion.playback_rate(0.1, 1.86, 0.4, 1.6), 0.4, 0.0001, "slowest pace")
	assert_near(Locomotion.playback_rate(9.0, 1.86, 0.4, 1.6), 1.6, 0.0001, "fastest pace")


func test_footsteps_fall_twice_per_cycle_on_the_contact_frames() -> void:
	var steps := 0
	var f := 0.3
	for i in 160:
		var nf := f + 0.1
		if Locomotion.step_crossed(f, nf, 8):
			steps += 1
		f = fmod(nf, 8.0)
	assert_eq(steps, 4, "two cycles, four steps")
	assert_true(Locomotion.step_crossed(7.8, 0.2, 8), "a wrap past the end lands a foot")
	assert_false(Locomotion.step_crossed(1.0, 3.5, 8), "no foot lands between")
	assert_false(Locomotion.step_crossed(2.0, 2.0, 8), "no time, no step")


func test_every_locomotion_cycle_says_what_speed_it_is_drawn_for() -> void:
	var anims: Dictionary = Data.chars_meta.get("stand", {}).get("anims", {})
	for a: String in ["walk", "run", "sneak"]:
		assert_true(anims.has(a), a + " exists")
		assert_gt(float(anims.get(a, {}).get("speed", 0.0)), 0.0, a + " has a drawn speed")
	assert_gt(float(anims["run"]["speed"]), float(anims["walk"]["speed"]), "running covers more ground per second")
	assert_gt(int(anims["idle"]["count"]), 1, "standing still breathes")


func test_footsteps_follow_the_sheet_footfall_frames() -> void:
	# The sneak cycle starts an eighth in, so its feet land at 2.25 and 5.25.
	var marks := [5.25, 2.25]
	assert_true(Locomotion.step_crossed(2.0, 2.5, 6, marks), "a foot lands at 2.25")
	assert_false(Locomotion.step_crossed(2.5, 5.0, 6, marks), "none between the footfalls")
	assert_true(Locomotion.step_crossed(5.0, 5.5, 6, marks), "the other foot at 5.25")
	assert_false(Locomotion.step_crossed(5.9, 0.1, 6, marks), "the cycle's frame 0 is not a footfall here")


func test_switching_walk_to_run_keeps_the_stride() -> void:
	# Half way from the left footfall to the right one in the walk...
	var walk_steps := [0.0, 4.0]
	var run_steps := [0.322, 4.322]
	var f := Locomotion.carry_phase(2.0, 8, walk_steps, 8, run_steps)
	# ...is half way between the same footfalls in the run.
	assert_near(f, 2.322, 0.001, "same share of the stride")
	assert_near(Locomotion.carry_phase(4.0, 8, walk_steps, 6, [5.25, 2.25]), 2.25, 0.001,
		"the right foot landing in the walk is the right foot landing in the sneak")
	assert_near(Locomotion.carry_phase(7.9, 8, [], 8, []), 7.9, 0.001, "no footfalls given: phase kept as is")


func test_every_locomotion_cycle_lists_two_footfalls_half_a_cycle_apart() -> void:
	var anims: Dictionary = Data.chars_meta.get("stand", {}).get("anims", {})
	for a: String in ["walk", "run", "sneak"]:
		var info: Dictionary = anims.get(a, {})
		var steps: Array = info.get("steps", [])
		var n := float(info.get("count", 0))
		assert_eq(steps.size(), 2, a + " has a footfall per foot")
		if steps.size() == 2:
			assert_near(fposmod(float(steps[1]) - float(steps[0]), n), n * 0.5, 0.01, a + " feet alternate evenly")
