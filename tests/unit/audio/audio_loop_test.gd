extends "res://tests/framework/test_case.gd"
## Audio positional loops (loop_at / move_loop / set_loop_pitch / stop_loop) and the
## unknown-id rule: play nothing, warn once.

const KEY := "unit_test_loop"


func after_test() -> void:
	Audio.stop_loop(KEY)
	super()


func test_loop_at_starts_a_positional_loop() -> void:
	Audio.loop_at(KEY, "trio_som", Vector2(3, 4), -3.0)
	assert_true(Audio.has_loop(KEY), "loop created")
	var p := Audio.get_loop_player(KEY)
	assert_true(p != null and p.playing, "playing")
	if p == null:
		return
	assert_eq(p.global_position, Iso.to_screen(Vector2(3, 4)), "placed at the iso position")
	assert_near(p.volume_db, -3.0)
	assert_eq(p.bus, &"SFX", "bus")
	assert_near(p.max_distance, 1400.0, 0.001, "same distance model as play_at")
	assert_near(p.attenuation, 1.6, 0.001, "same attenuation as play_at")
	var w := p.stream as AudioStreamWAV
	assert_true(w != null and w.loop_mode == AudioStreamWAV.LOOP_FORWARD, "stream loops")


func test_move_loop_moves_the_sound() -> void:
	Audio.loop_at(KEY, "moto_engine_loop", Vector2.ZERO)
	Audio.move_loop(KEY, Vector2(10, -2))
	assert_eq(Audio.get_loop_player(KEY).global_position, Iso.to_screen(Vector2(10, -2)))


func test_same_id_keeps_the_player_and_updates_it() -> void:
	Audio.loop_at(KEY, "trio_som", Vector2.ZERO)
	var p := Audio.get_loop_player(KEY)
	var s := p.stream
	Audio.loop_at(KEY, "trio_som", Vector2(1, 1), -6.0)
	assert_true(Audio.get_loop_player(KEY) == p, "same player")
	assert_true(p.stream == s, "stream not restarted")
	assert_near(p.volume_db, -6.0)
	assert_eq(p.global_position, Iso.to_screen(Vector2(1, 1)))


func test_another_id_replaces_the_sound() -> void:
	Audio.loop_at(KEY, "trio_som", Vector2.ZERO)
	var s := Audio.get_loop_player(KEY).stream
	Audio.loop_at(KEY, "orelhao_toque", Vector2.ZERO)
	assert_true(Audio.get_loop_player(KEY).stream != s, "stream replaced")
	assert_eq(str(Audio.get_loop_player(KEY).get_meta("id")), "orelhao_toque")


func test_ambient_ids_can_loop_in_the_world() -> void:
	Audio.loop_at(KEY, "beach", Vector2.ZERO)
	assert_true(Audio.has_loop(KEY), "ambient id accepted")


func test_set_loop_pitch_is_clamped() -> void:
	Audio.loop_at(KEY, "moto_engine_loop", Vector2.ZERO)
	Audio.set_loop_pitch(KEY, 1.3)
	assert_near(Audio.get_loop_player(KEY).pitch_scale, 1.3)
	Audio.set_loop_pitch(KEY, 9.0)
	assert_near(Audio.get_loop_player(KEY).pitch_scale, 4.0)


func test_stop_loop_removes_it_and_is_idempotent() -> void:
	Audio.loop_at(KEY, "orelhao_toque", Vector2.ZERO)
	Audio.stop_loop(KEY)
	assert_false(Audio.has_loop(KEY), "removed")
	Audio.stop_loop(KEY)
	Audio.move_loop(KEY, Vector2.ONE)
	assert_false(Audio.has_loop(KEY), "no-ops on a missing key")


func test_loop_at_unknown_id_is_a_noop_that_warns() -> void:
	var id := "no_such_sound_loop_test"
	Audio.loop_at(KEY, id, Vector2.ZERO)
	assert_false(Audio.has_loop(KEY), "nothing created")
	assert_true(Audio.has_warned(id), "warned")
	Audio.loop_at(KEY, id, Vector2.ZERO)
	assert_false(Audio.has_loop(KEY), "still nothing")


func test_unknown_id_leaves_a_running_loop_alone() -> void:
	Audio.loop_at(KEY, "trio_som", Vector2.ZERO)
	Audio.loop_at(KEY, "no_such_sound_keep_test", Vector2.ZERO)
	assert_eq(str(Audio.get_loop_player(KEY).get_meta("id")), "trio_som")


func test_play_at_unknown_id_warns_and_known_id_does_not() -> void:
	Audio.play_at("no_such_sound_play_test", Vector2.ZERO)
	assert_true(Audio.has_warned("no_such_sound_play_test"), "unknown id warned")
	Audio.play_at("rojao", Vector2.ZERO, -80.0)
	assert_false(Audio.has_warned("rojao"), "known id plays without warning")
	Audio.play_at("", Vector2.ZERO)
	assert_false(Audio.has_warned(""), "empty id stays silent")


func test_loop_id_names_the_sound_a_loop_plays() -> void:
	Audio.loop_at(KEY, "trio_som", Vector2.ZERO)
	assert_eq(Audio.loop_id(KEY), "trio_som", "while it plays")
	Audio.stop_loop(KEY)
	assert_eq(Audio.loop_id(KEY), "", "nothing once stopped")
