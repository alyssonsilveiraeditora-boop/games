extends "res://tests/framework/test_case.gd"
## v0.9 trio eletrico: the sound system ("Ligar o som") needs a working
## battery, lures zombies with a noise every few seconds, switches itself off
## after som_minutes or with a flat battery and survives a save; the 12 m
## truck is drawn in screen strips sorted by the front-most footprint point.

const TRIO := "trio_x"


func _fixture() -> Dictionary:
	return {
		"kinds": {"truck": {}},
		"models": {TRIO: {"kind": "truck", "sound_system": true, "fuel_l": 300}, "popular_x": {"kind": "car"}},
		"trio": {"som_minutes": 30, "lure_radius": 60, "lure_interval_s": 4.0, "min_battery": 0.15,
			"battery_per_hour": 0.4, "off_battery": 0.03, "volume": 1.0, "hear_radius": 50},
	}


func _trio(battery: float) -> Dictionary:
	return {"vid": 3, "model": TRIO, "x": 100.0, "y": 50.0, "heading": 0.0, "battery": battery}


func before_test() -> void:
	VehicleModels.set_data(_fixture())


func after_test() -> void:
	super.after_test()
	VehicleModels.reload()


func test_the_sound_needs_a_working_battery() -> void:
	var v := _trio(0.1)
	assert_eq(VehicleModels.som_start(v, 10.0), "brv_msg_trio_no_battery")
	assert_false(bool(v.get("som_on", false)), "stays off")
	var car := {"vid": 4, "model": "popular_x", "battery": 1.0}
	assert_eq(VehicleModels.som_start(car, 10.0), "brv_msg_trio_no_som", "only the trio has one")


func test_switching_on_and_off() -> void:
	var v := _trio(0.9)
	assert_eq(VehicleModels.som_start(v, 10.0), "", "on")
	assert_true(bool(v["som_on"]))
	assert_near(float(v["som_until"]), 10.5, 0.0001, "30 game minutes")
	assert_eq(VehicleModels.som_tick(v, 10.25), "", "still playing")
	VehicleModels.som_stop(v)
	assert_false(bool(v["som_on"]), "off")
	assert_eq(VehicleModels.som_tick(v, 10.3), "off", "nothing to do when off")


func test_it_switches_itself_off_after_som_minutes() -> void:
	var v := _trio(0.9)
	VehicleModels.som_start(v, 20.0)
	var h := 20.0
	var why := ""
	while why == "" and h < 22.0:
		h += 1.0 / 60.0
		why = VehicleModels.som_tick(v, h)
	assert_eq(why, "timeout")
	assert_near(h, 20.5, 1.1 / 60.0, "after half an hour")
	assert_false(bool(v["som_on"]))
	assert_near(float(v["battery"]), 0.9 - 0.5 * 0.4, 0.01, "battery drained while playing")


func test_a_flat_battery_stops_it() -> void:
	var v := _trio(0.16)
	VehicleModels.som_start(v, 5.0)
	var why := ""
	var h := 5.0
	while why == "" and h < 6.0:
		h += 1.0 / 60.0
		why = VehicleModels.som_tick(v, h)
	assert_eq(why, "battery", "0.13 of battery lasts ~20 minutes at 0.4 per hour")
	assert_lt(h, 5.5, "before the timeout")


func test_the_lure_pulses_every_few_seconds() -> void:
	var v := _trio(0.9)
	VehicleModels.som_start(v, 1.0)
	var pulses := 0
	for i in 200:
		if VehicleModels.som_lure_due(v, 0.1):
			pulses += 1
	# 20 s: at once, then every 4 s (0, 4, 8, 12, 16).
	assert_eq(pulses, 5, "pulses in 20 s")


func test_volume_falls_off_with_distance() -> void:
	assert_near(VehicleModels.som_volume(0.0), 1.0, 0.0001)
	assert_near(VehicleModels.som_volume(25.0), 0.5, 0.0001)
	assert_near(VehicleModels.som_volume(80.0), 0.0, 0.0001, "silent past hear_radius")


func test_a_saved_and_loaded_trio_keeps_playing_and_still_stops() -> void:
	var v := _trio(0.9)
	VehicleModels.som_start(v, 30.0)
	VehicleModels.som_tick(v, 30.1)
	var back: Variant = JSON.parse_string(JSON.stringify(v))
	assert_true(back is Dictionary, "round trip")
	var w: Dictionary = back
	assert_true(bool(w["som_on"]), "still on after loading")
	assert_eq(VehicleModels.som_tick(w, 30.2), "", "plays on")
	assert_eq(VehicleModels.som_tick(w, 30.6), "timeout", "and stops at the same game hour")


func test_strips_sort_by_the_front_most_point_under_them() -> void:
	# A 12 x 2.6 truck along +x: screen columns u = x - y.
	var poly := VehicleSystem.obb_corners(Vector2(100, 50), Vector2(6.0, 1.3), 0.0)
	var mid := VehicleSystem.strip_front(poly, 49.5, 50.5)
	assert_near(mid.x - mid.y, 50.5, 0.0001, "inside the column")
	assert_near(mid.y, 51.3, 0.0001, "on the near (front) side")
	var back := VehicleSystem.strip_front(poly, 44.0, 44.5)
	var front := VehicleSystem.strip_front(poly, 56.0, 56.5)
	assert_lt(back.x + back.y, front.x + front.y, "the rear end sorts behind the front end")
	var beside := VehicleSystem.strip_front(poly, 70.0, 71.0)
	assert_near(beside.x - beside.y, 106.0 - 48.7, 0.0001, "an overhang column takes the nearest corner")
