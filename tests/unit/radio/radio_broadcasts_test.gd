extends "res://tests/framework/test_case.gd"
## RadioBroadcasts: every broadcast has its text in both languages, the day
## picks the list (later days reuse the last one), places name the nearest
## bairro and beach, and the station goes off the air after a few days.


func test_every_broadcast_has_text_in_both_languages() -> void:
	# Arrange
	var pools: Array = Data.bal("radio.pools", [])
	var missing: Array = []
	# Act
	for pool: Array in pools:
		for key: String in pool:
			var e: Variant = Data.strings.get(key)
			if not (e is Dictionary and (e as Dictionary).has("pt_BR") and (e as Dictionary).has("en")):
				missing.append(key)
	# Assert
	assert_gt(float(pools.size()), 3.5, "a list per day of the first days")
	assert_eq(missing, [], "broadcast keys without pt_BR/en text")


func test_day_picks_its_list_and_later_days_reuse_the_last() -> void:
	# Arrange
	var pools: Array = Data.bal("radio.pools", [])
	var last: Array = pools[pools.size() - 1]
	# Act
	var first := RadioBroadcasts.pick(0, 0.0)
	var late := RadioBroadcasts.pick(40, 0.999)
	var mid := RadioBroadcasts.pick(1, 0.5)
	# Assert
	assert_eq(first, "msg_radio_day0", "first broadcast of day 0")
	assert_eq(late, str(last[last.size() - 1]), "day 40 uses the last list")
	assert_true(mid in (pools[1] as Array), "day 1 uses its own list")


func test_places_name_the_nearest_bairro_and_beach() -> void:
	# Arrange
	var near_first := BrRegions.bairro_center(BrRegions.FIRST) + Vector2(10.0, 0.0)
	# Act
	var west := RadioBroadcasts.places(Vector2(100.0, near_first.y), 12345)
	var at_first := RadioBroadcasts.places(near_first, 12345)
	var east := RadioBroadcasts.places(Vector2(WorldData.SIZE - 100.0, near_first.y), 12345)
	# Assert
	assert_eq(at_first[0], "Morro da Aurora", "bairro next to the listener")
	assert_eq(west[1], BrRegions.ORLA_NAMES[0], "west beach")
	assert_eq(east[1], BrRegions.ORLA_NAMES[1], "east beach")


func test_station_goes_off_the_air_after_the_first_days() -> void:
	# Arrange
	var last_day := int(Data.bal("radio.jingle_until_day", 2))
	# Act / Assert
	assert_true(RadioBroadcasts.station_on_air(0), "on the air on day 0")
	assert_true(RadioBroadcasts.station_on_air(last_day), "still on the air on its last day")
	assert_false(RadioBroadcasts.station_on_air(last_day + 1), "only static afterwards")
