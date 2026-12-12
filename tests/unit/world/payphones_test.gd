extends "res://tests/framework/test_case.gd"
## Orelhões ring on fixed days: a share of the phones, decided by the phone's
## id and the day, so a reload does not reroll it.


func test_the_ringing_share_follows_the_chance() -> void:
	var n := 0
	for oid in 4000:
		if Payphones.rings_on(oid, 3, 0.3):
			n += 1
	assert_gt(float(n) / 4000.0, 0.26, "about 30% ring")
	assert_lt(float(n) / 4000.0, 0.34, "about 30% ring")


func test_a_phone_rings_on_some_days_and_not_others() -> void:
	var days := 0
	for d in 40:
		if Payphones.rings_on(77, d, 0.3):
			days += 1
	assert_gt(float(days), 4.0, "rings now and then")
	assert_lt(float(days), 24.0, "not every day")


func test_the_same_phone_and_day_always_give_the_same_answer() -> void:
	for oid in [1, 50, 9999]:
		for d in [0, 5, 31]:
			assert_eq(Payphones.rings_on(oid, d, 0.3), Payphones.rings_on(oid, d, 0.3), "phone %d day %d" % [oid, d])
	assert_false(Payphones.rings_on(12, 2, 0.0), "chance 0: never")
	assert_true(Payphones.rings_on(12, 2, 1.0), "chance 1: always")


func test_shipped_lines_and_strings_exist() -> void:
	var lines: Array = Data.bal("payphone.lines", [])
	assert_gt(float(lines.size()), 2.0, "several lines")
	for k in lines + ["act_atender_orelhao", "msg_orelhao_tocando"]:
		assert_true(Data.t(str(k)) != str(k), "string %s exists" % k)
	assert_true(Audio.has_method("loop_at") and (Data.audio_meta.get("sfx", {}) as Dictionary).has(Payphones.SOUND), "the ring sound exists")
