extends "res://tests/framework/test_case.gd"
## BodyHealth: wounds, bleeding, treatments, zombie infection roll.


func _body() -> BodyHealth:
	var r := RandomNumberGenerator.new()
	r.seed = 7
	return BodyHealth.new(r)


func test_inflict_adds_wound_and_damage() -> void:
	var b := _body()
	b.inflict("arm_l", "laceration", 0.5, 8.0)
	assert_eq((b.wounds["arm_l"] as Array).size(), 1, "wound count")
	assert_near(b.health, 92.0, 0.0001, "health")


func test_bandage_stops_bleeding() -> void:
	var b := _body()
	b.inflict("leg_r", "laceration", 0.6, 2.0)
	assert_gt(b.bleeding_rate(), 0.0, "bleeds before")
	assert_true(b.bandage("leg_r", 0, true), "bandage applied")
	assert_near(b.bleeding_rate(), 0.0, 0.0001, "bleeding after")


func test_fracture_needs_splint_not_bandage() -> void:
	var b := _body()
	b.inflict("leg_l", "fracture", 0.7, 5.0)
	assert_false(b.bandage("leg_l", 0, true), "cannot bandage a fracture")
	assert_true(b.splint("leg_l", 0), "splint applied")
	assert_false(b.splint("leg_l", 0), "second splint refused")


func test_suture_zeroes_bleed() -> void:
	var b := _body()
	b.inflict("torso", "deep", 0.8, 6.0)
	assert_true(b.suture("torso", 0))
	assert_near(b.bleeding_rate(), 0.0, 0.0001)


func test_zombie_chance_one_always_infects() -> void:
	var b := _body()
	b.inflict("hand_r", "bite", 0.5, 4.0, 1.0)
	assert_true(b.infected, "infected")
	assert_gt(b.zombie_infection, 0.0, "infection started")


func test_zombie_chance_zero_never_infects() -> void:
	var b := _body()
	for i in 20:
		b.inflict("hand_r", "scratch", 0.3, 0.1, 0.0)
	assert_false(b.infected)


func test_untreated_bleeding_drains_health_over_time() -> void:
	var b := _body()
	b.inflict("neck", "deep", 1.0, 0.0)
	var before := b.health
	b.update(1.0, {"hunger": 0.0, "thirst": 0.0, "body_temp": 37.0, "sleeping": false})
	assert_lt(b.health, before, "health falls while bleeding")


func test_painkiller_reduces_pain() -> void:
	var b := _body()
	b.inflict("arm_r", "fracture", 0.8, 0.0)
	var raw := b.pain()
	b.take_painkiller(1.0)
	assert_lt(b.pain(), raw)


func test_save_roundtrip_keeps_wounds() -> void:
	var b := _body()
	b.inflict("foot_l", "glass", 0.4, 1.0)
	var c := _body()
	c.from_dict(b.to_dict())
	assert_eq((c.wounds["foot_l"] as Array).size(), 1)
	assert_near(c.health, b.health)
