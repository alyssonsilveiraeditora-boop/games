extends "res://tests/framework/test_case.gd"
## Zombie perception tuning: how fast a zombie that sees the player notices
## them, by distance and by where it is looking.

const DT := 0.3


## Seconds of steady sight until awareness reaches 1 (a chase).
func _seconds_to_notice(dist: float, cosang: float) -> float:
	var vr := float(Data.bal("zombie.sight_day", 10.0))
	var a := 0.0
	var t := 0.0
	while a < 1.0 and t < 60.0:
		a += ZombieManager.notice_gain(dist, vr, cosang, false, DT)
		t += DT
	return t


func test_day_sight_range_is_ten_tiles() -> void:
	assert_eq(float(Data.bal("zombie.sight_day", 0.0)), 10.0, "day sight")
	assert_eq(float(Data.bal("zombie.sight_night", 0.0)), 5.0, "night sight")


func test_mid_range_in_front_takes_about_two_seconds() -> void:
	var t := _seconds_to_notice(5.0, 1.0)
	assert_true(t >= 1.5 and t <= 3.0, "noticed after %.1f s at 5 tiles" % t)


func test_far_in_front_takes_longer_than_near() -> void:
	assert_true(_seconds_to_notice(8.0, 1.0) > _seconds_to_notice(4.0, 1.0), "farther is slower")


func test_from_behind_a_zombie_never_sees_you() -> void:
	assert_eq(ZombieManager.notice_gain(4.0, 10.0, -1.0, false, DT), 0.0, "behind")
	assert_true(_seconds_to_notice(4.0, -1.0) >= 60.0, "never notices from behind")


func test_to_the_side_is_much_slower_than_in_front() -> void:
	assert_true(_seconds_to_notice(4.0, 0.0) > _seconds_to_notice(4.0, 1.0) * 4.0, "side is slow")


func test_right_beside_it_still_notices_fast() -> void:
	assert_true(_seconds_to_notice(1.0, -1.0) <= 1.0, "touching distance")


func test_out_of_range_gains_nothing() -> void:
	assert_eq(ZombieManager.notice_gain(11.0, 10.0, 1.0, false, DT), 0.0, "out of range")


func test_a_chasing_zombie_sees_all_around() -> void:
	assert_true(ZombieManager.notice_gain(4.0, 10.0, -1.0, true, DT) > 0.0, "chasing ignores facing")
