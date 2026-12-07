extends "res://tests/framework/test_case.gd"
## Survival: need growth rates, mode multiplier, exertion.


func test_hunger_grows_by_balance_rate_per_hour() -> void:
	var s := Survival.new()
	s.hunger = 10.0
	s.update(1.0, {"activity": "idle"})
	var rate := float(Data.bal("needs.hunger_per_hour", 3.6))
	assert_near(s.hunger, 10.0 + rate, 0.001)


func test_needs_mult_scales_hunger() -> void:
	var a := Survival.new()
	var b := Survival.new()
	b.needs_mult = 2.0
	a.update(1.0, {"activity": "idle"})
	b.update(1.0, {"activity": "idle"})
	assert_near(b.hunger - 10.0, (a.hunger - 10.0) * 2.0, 0.001)


func test_running_burns_more_than_idle() -> void:
	var idle := Survival.new()
	var run := Survival.new()
	idle.update(1.0, {"activity": "idle"})
	run.update(1.0, {"activity": "run"})
	assert_gt(run.hunger, idle.hunger)


func test_needs_are_clamped_to_100() -> void:
	var s := Survival.new()
	s.update(500.0, {"activity": "run"})
	assert_true(s.hunger <= 100.0 and s.thirst <= 100.0)


func test_zero_time_changes_nothing() -> void:
	var s := Survival.new()
	var h := s.hunger
	s.update(0.0, {})
	assert_near(s.hunger, h)
