extends "res://tests/framework/test_case.gd"
## v0.9 Brazilian vehicles: per-model data ([VehicleModels]) - lookups and
## defaults, records, handling, the motorbike rules (rider thrown off by fast
## hits, grabbed when slow) and the spawn picks for the Brazilian regions.

const MOTO := "moto_x"
const CAR := "popular_x"
const UNKNOWN := "sedan_red"


## Fixture data in the shape of vehicle_models.json.
func _fixture() -> Dictionary:
	return {
		"kinds": {
			"car": {},
			"moto": {"glovebox": false, "lockable": false, "alarm": false, "windows": false, "tires": 2,
				"trunk_kg": 0, "knock_speed": 4.0, "knock_damage": 10.0, "laceration_speed": 6.0, "helmet_mult": 0.5,
				"grab_speed": 1.5, "grab_radius": 1.0, "grab_time": 1.0, "grab_interval": 2.0},
		},
		"models": {
			CAR: {"kind": "car", "trunk_kg": 25, "speed_mult": 0.9, "accel_mult": 0.8, "steer_mult": 1.2, "fuel_l": 40},
			MOTO: {"kind": "moto", "fuel_l": 10, "accel_mult": 1.5, "steer_mult": 1.5},
			"moto_box": {"kind": "moto", "trunk_kg": 20, "trunk_loot": "box_loot", "fuel_l": 10},
		},
		"spawn": {"rua": {CAR: 3, MOTO: 1}, "favela": {MOTO: 1}},
		"alley_models": [MOTO],
	}


## A record like WorldGen.add_vehicle makes.
func _record(model: String) -> Dictionary:
	return {"vid": 7, "model": model, "x": 10.0, "y": 10.0, "heading": 0.0, "speed": 0.0, "fuel": 25.0, "fuel_max": 50.0,
		"battery": 0.8, "engine": 0.8, "tires": [1.0, 1.0, 1.0, 1.0], "body": 1.0, "locked": true, "key_in": false,
		"alarm": true, "running": false,
		"trunk": {"loot": "car_trunk", "gen": false, "items": [], "cap": 30.0, "cold": false},
		"glove": {"loot": "car_glovebox", "gen": false, "items": [], "cap": 2.0, "cold": false}, "wreck": false}


func before_test() -> void:
	VehicleModels.set_data(_fixture())


func after_test() -> void:
	super.after_test()
	VehicleModels.reload()


func test_lookup_takes_the_model_then_its_kind_then_the_default() -> void:
	assert_near(VehicleModels.num(CAR, "speed_mult", 1.0), 0.9, 0.0001, "the model's own value")
	assert_eq(VehicleModels.param(MOTO, "tires", 4), 2, "the kind's value")
	assert_near(VehicleModels.num(MOTO, "speed_mult", 1.0), 1.0, 0.0001, "neither: the default")
	assert_eq(VehicleModels.kind(MOTO), "moto")
	assert_true(VehicleModels.is_moto(MOTO))
	assert_false(VehicleModels.is_moto(CAR))


func test_models_missing_from_the_file_get_the_callers_defaults() -> void:
	assert_false(VehicleModels.has_model(UNKNOWN))
	assert_eq(VehicleModels.kind(UNKNOWN), "car")
	assert_near(VehicleModels.num(UNKNOWN, "knock_speed", 99.0), 99.0, 0.0001, "kind values do not leak to unlisted models")
	assert_true(VehicleModels.has_trunk(UNKNOWN), "trunk kept")
	assert_true(VehicleModels.has_glovebox(UNKNOWN), "glovebox kept")
	assert_true(VehicleModels.lockable(UNKNOWN), "doors still lock")
	assert_false(VehicleModels.has_sound_system(UNKNOWN))


func test_unlisted_models_drive_with_the_same_tuning() -> void:
	var p := VehicleSystem.drive_params()
	var q := VehicleModels.tune(p, UNKNOWN)
	assert_eq(q, p, "same parameters")


func test_tuning_scales_acceleration_and_steering() -> void:
	var p := VehicleSystem.drive_params()
	var q := VehicleModels.tune(p, MOTO)
	assert_near(float(q["accel"]), float(p["accel"]) * 1.5, 0.0001, "accel_mult")
	assert_near(float(q["grip"]), float(p["grip"]) * 1.5, 0.0001, "steer_mult on grip")
	assert_gt(float(q["max_steer"]), float(p["max_steer"]), "sharper lock")
	assert_lt(float(q["max_steer"]), deg_to_rad(70.1), "within 70 degrees")
	assert_near(float(p["accel"]), float(Data.bal("vehicle.accel", 4.0)), 0.0001, "the base tuning is not modified")


func test_a_motorbike_record_has_no_locks_windows_glovebox_or_trunk() -> void:
	var v := _record(MOTO)
	VehicleModels.init_record(v)
	assert_false(bool(v["locked"]), "no doors to lock")
	assert_false(bool(v["alarm"]), "no alarm")
	assert_near(float(v["glove"]["cap"]), 0.0, 0.0001, "no glovebox")
	assert_false(VehicleModels.has_trunk(MOTO), "no trunk")
	assert_eq((v["tires"] as Array).size(), 2, "two tyres")
	assert_near(float(v["fuel_max"]), 10.0, 0.0001, "tank")
	assert_near(float(v["fuel"]), 5.0, 0.0001, "half full stays half full")


func test_the_delivery_bike_keeps_a_small_box_with_its_own_loot() -> void:
	var v := _record("moto_box")
	VehicleModels.init_record(v)
	assert_true(VehicleModels.has_trunk("moto_box"))
	assert_near(float(v["trunk"]["cap"]), 20.0, 0.0001, "bau capacity")
	assert_eq(str(v["trunk"]["loot"]), "box_loot", "bau loot table")


func test_record_setup_is_idempotent_and_leaves_unlisted_models_alone() -> void:
	var v := _record(CAR)
	VehicleModels.init_record(v)
	var once := v.duplicate(true)
	VehicleModels.init_record(v)
	assert_eq(v, once, "a second call changes nothing")
	assert_near(float(v["fuel"]), 20.0, 0.0001, "25 of 50 l becomes 20 of 40 l")
	var u := _record(UNKNOWN)
	var before := u.duplicate(true)
	VehicleModels.init_record(u)
	assert_eq(u, before, "original models untouched")


func test_a_fast_hit_throws_the_rider_a_slow_one_shoves() -> void:
	assert_eq(VehicleModels.moto_hit(MOTO, 4.0), "throw", "at the knock speed")
	assert_eq(VehicleModels.moto_hit(MOTO, -6.0), "throw", "backwards too")
	assert_eq(VehicleModels.moto_hit(MOTO, 3.9), "shove", "just below")
	assert_eq(VehicleModels.moto_hit(MOTO, 1.0), "", "walking pace")


func test_throw_damage_grows_with_speed_and_a_helmet_softens_it() -> void:
	assert_near(VehicleModels.throw_damage(MOTO, 4.0, false), 10.0, 0.0001, "at the knock speed")
	assert_near(VehicleModels.throw_damage(MOTO, 8.0, false), 20.0, 0.0001, "twice as fast")
	assert_near(VehicleModels.throw_damage(MOTO, 40.0, false), 30.0, 0.0001, "capped at 3x")
	assert_near(VehicleModels.throw_damage(MOTO, 8.0, true), 10.0, 0.0001, "helmet")
	assert_eq(VehicleModels.throw_wound(MOTO, 5.0, false), "scratch")
	assert_eq(VehicleModels.throw_wound(MOTO, 6.0, false), "laceration")
	assert_eq(VehicleModels.throw_wound(MOTO, 6.0, true), "scratch", "helmet")


func test_zombies_grab_a_slow_rider_after_a_moment_then_keep_biting() -> void:
	assert_true(VehicleModels.can_grab(MOTO, 1.0, 0.8), "slow and close")
	assert_false(VehicleModels.can_grab(MOTO, 2.0, 0.8), "moving: out of reach")
	assert_false(VehicleModels.can_grab(MOTO, 0.0, 1.2), "too far")
	var t := 0.0
	var bites := 0
	for i in 40:
		var st := VehicleModels.grab_step(MOTO, t, 0.125)
		t = float(st["t"])
		if bool(st["bite"]):
			bites += 1
	# 5 s next to the rider: first bite at 1 s, then every 2 s (3 s, 5 s).
	assert_eq(bites, 3, "bites in 5 s")


func test_br_picks_follow_the_weights_and_repeat_for_a_seed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	var n := {CAR: 0, MOTO: 0}
	for i in 4000:
		n[VehicleModels.pick_br_model(rng, "rua")] += 1
	assert_near(float(n[CAR]) / 4000.0, 0.75, 0.03, "3:1 weights")
	var a := RandomNumberGenerator.new()
	var b := RandomNumberGenerator.new()
	a.seed = 99
	b.seed = 99
	for i in 20:
		assert_eq(VehicleModels.pick_br_model(a, "favela"), VehicleModels.pick_br_model(b, "favela"), "same rng state, same pick")
	assert_eq(VehicleModels.pick_br_model(a, "nowhere"), VehicleModels.pick_br_model(b, "rua"), "unknown context picks like rua")
	var c := RandomNumberGenerator.new()
	c.seed = 5
	var s0 := c.state
	VehicleModels.pick_br_model(c, "rua")
	var d := RandomNumberGenerator.new()
	d.state = s0
	d.randf()
	assert_eq(c.state, d.state, "one randf per pick")


func test_shipped_data_lists_every_brazilian_model_and_context() -> void:
	VehicleModels.reload()
	for id in ["popular_branco", "popular_vermelho", "popular_azul", "perua_azul", "perua_laranja", "perua_creme",
			"moto_vermelha", "moto_preta", "moto_azul", "moto_entrega", "trio_eletrico"]:
		assert_true(VehicleModels.has_model(id), "listed: " + id)
		assert_true(Data.vehicles_meta.get("models", {}).has(id), "has sprites: " + id)
	assert_true(VehicleModels.has_sound_system("trio_eletrico"))
	assert_eq(VehicleModels.kind("trio_eletrico"), "truck")
	assert_true(VehicleModels.has_trunk("moto_entrega"), "the delivery bike's bau")
	assert_false(VehicleModels.has_trunk("moto_vermelha"))
	for id in VehicleModels.alley_models():
		assert_true(VehicleModels.is_moto(str(id)), "alley model is a bike: " + str(id))
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var count := {}
	for ctx in VehicleModels.CONTEXTS:
		count[ctx] = {"moto": 0, "car": 0, "truck": 0, "perua": 0, "trio": 0}
		for i in 3000:
			var m := VehicleModels.pick_br_model(rng, ctx)
			assert_true(VehicleModels.has_model(m), "a Brazilian model")
			count[ctx][VehicleModels.kind(m)] += 1
			if m.begins_with("perua"):
				count[ctx]["perua"] += 1
			if m == "trio_eletrico":
				count[ctx]["trio"] += 1
	assert_gt(float(count["favela"]["moto"]) / 3000.0, 0.6, "favela: mostly motorbikes")
	assert_lt(float(count["favela"]["perua"]) / 3000.0, 0.1, "favela: hardly any vans")
	assert_eq(count["orla"]["moto"], 0, "orla: cars and vans only")
	assert_gt(float(count["orla"]["perua"]) / 3000.0, 0.3, "orla: plenty of vans")
	assert_gt(count["carnaval"]["trio"], 0, "carnaval: the trio turns up")
	assert_lt(float(count["carnaval"]["trio"]) / 3000.0, 0.06, "carnaval: but rarely")
	assert_eq(count["rua"]["trio"], 0, "never in the streets")
	assert_gt(count["rua"]["moto"], 0, "rua: some bikes")
	assert_gt(count["rua"]["perua"], 0, "rua: some vans")


func test_engine_sound_falls_back_to_the_car_engine() -> void:
	VehicleModels.reload()
	var amb: Dictionary = Data.audio_meta.get("ambient", {})
	var saved := {}
	for id in ["moto_engine_loop", "moto_engine"]:
		if amb.has(id):
			saved[id] = amb[id]
			amb.erase(id)
	assert_eq(VehicleSystem.engine_sound("moto_vermelha"), "car_engine", "no moto loop at all")
	amb["moto_engine"] = "sfx/moto_engine_loop.wav"
	assert_eq(VehicleSystem.engine_sound("moto_vermelha"), "moto_engine", "the second choice when it is the only one")
	amb["moto_engine_loop"] = "sfx/moto_engine_loop.wav"
	assert_eq(VehicleSystem.engine_sound("moto_vermelha"), "moto_engine_loop", "the first choice wins")
	assert_eq(VehicleSystem.engine_sound("sedan_red"), "car_engine", "cars keep theirs")
	for id in ["moto_engine_loop", "moto_engine"]:
		amb.erase(id)
		if saved.has(id):
			amb[id] = saved[id]


func test_the_shipped_moto_has_its_own_engine_and_start_sounds() -> void:
	VehicleModels.reload()
	assert_true(VehicleSystem.engine_sound("moto_vermelha") != "car_engine", "audio.json has a moto engine loop")
	assert_eq(VehicleSystem.start_sound("moto_vermelha"), "moto_start", "its own kick start")
	assert_eq(VehicleSystem.start_sound("sedan_red"), "car_start", "cars keep theirs")
	assert_eq(VehicleSystem.start_sound(""), "car_start", "unknown models too")


func test_the_trio_plays_its_own_music_not_the_car_alarm() -> void:
	VehicleModels.reload()
	assert_eq(VehicleSystem.som_sound(), "trio_som", "trio_som is a sound effect loop in audio.json")
	var sfx: Dictionary = Data.audio_meta.get("sfx", {})
	var old: Variant = sfx.get("trio_som")
	sfx.erase("trio_som")
	assert_eq(VehicleSystem.som_sound(), "car_alarm", "the fallback while the music is missing")
	if old != null:
		sfx["trio_som"] = old
