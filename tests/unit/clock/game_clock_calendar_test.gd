extends "res://tests/framework/test_case.gd"
## GameClock: start date, month rollover, hour signal, seasons.


func test_starts_at_outbreak_date_and_hour() -> void:
	var c := GameClock.new(60.0)
	assert_eq(c.date(), [GameClock.START_YEAR, GameClock.START_MONTH, GameClock.START_DAY])
	assert_near(c.hour_of_day(), GameClock.START_HOUR)


func test_date_rolls_over_month_end() -> void:
	var c := GameClock.new(60.0)
	# 14 March + 18 days = 1 April (March has 31 days)
	c.advance_hours(24.0 * 18.0)
	assert_eq(c.date(), [2004, 4, 1])


func test_advance_emits_hour_changed() -> void:
	var c := GameClock.new(60.0)
	var seen: Array = []
	c.hour_changed.connect(func(h: int) -> void: seen.append(h))
	c.advance_hours(1.0)
	assert_eq(seen, [int(GameClock.START_HOUR) + 1])


func test_real_seconds_follow_day_length() -> void:
	var c := GameClock.new(30.0)
	var dh := c.advance_real(60.0)
	# 30 real minutes per game day -> 60 s is 0.8 game hours
	assert_near(dh, 0.8, 0.0001)


func test_march_is_autumn_in_southern_hemisphere() -> void:
	var c := GameClock.new(60.0)
	assert_eq(c.season(), "autumn")


func test_save_roundtrip_keeps_hours() -> void:
	var c := GameClock.new(60.0)
	c.advance_hours(33.5)
	var d := GameClock.new(60.0)
	d.from_dict(c.to_dict())
	assert_near(d.hours, 33.5)
