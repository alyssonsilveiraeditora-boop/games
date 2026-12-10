extends "res://tests/framework/test_case.gd"
## Survivor missions (v0.5): a mission is made from a role template with a
## count in range and a reward worth at least its target; fetch, kill and
## visit missions track progress from the player's state.


func _fixtures() -> void:
	use_items({
		"t_part": {"category": "material", "value": 2, "stack": 20, "weight": 0.1},
		"t_reward": {"category": "tool", "value": 2, "stack": 1, "weight": 0.5},
	})


## A reward roller that always hands out one t_reward.
func _roller() -> Callable:
	return func(_table: String, _salt: int) -> Array: return [Items.make("t_reward")]


func test_fetch_mission_count_is_in_range_and_reward_covers_its_value() -> void:
	_fixtures()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var m := NpcMissions.make({"type": "fetch", "id": "t_part", "n": [3, 6]}, ["any"], rng, _roller(), 10)
	assert_eq(str(m["type"]), "fetch")
	assert_true(int(m["n"]) >= 3 and int(m["n"]) <= 6, "n=%d" % int(m["n"]))
	var reward := 0.0
	for it: Dictionary in m["reward"]:
		reward += Trade.item_value(it, int(it["n"]))
	assert_true(reward >= NpcMissions.target_value(m) or (m["reward"] as Array).size() == NpcMissions.max_rolls(),
		"reward %.1f vs target %.1f" % [reward, NpcMissions.target_value(m)])
	assert_false(bool(m["accepted"]))


func test_kill_mission_counts_kills_since_it_was_accepted() -> void:
	_fixtures()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var m := NpcMissions.make({"type": "kill", "n": [8, 8]}, ["any"], rng, _roller(), 10)
	NpcMissions.accept(m, {"kills": 10})
	assert_eq(NpcMissions.progress(m, {"kills": 14, "count": 0}), 4)
	assert_false(NpcMissions.is_done(m, {"kills": 17, "count": 0}))
	assert_true(NpcMissions.is_done(m, {"kills": 18, "count": 0}))


func test_fetch_mission_is_done_when_carrying_enough() -> void:
	_fixtures()
	var rng := RandomNumberGenerator.new()
	var m := NpcMissions.make({"type": "fetch", "id": "t_part", "n": [5, 5]}, ["any"], rng, _roller(), 10)
	NpcMissions.accept(m, {"kills": 0})
	assert_false(NpcMissions.is_done(m, {"kills": 0, "count": 4}))
	assert_true(NpcMissions.is_done(m, {"kills": 0, "count": 5}))


func test_visit_mission_is_done_once_the_place_was_entered() -> void:
	_fixtures()
	var rng := RandomNumberGenerator.new()
	var m := NpcMissions.make({"type": "visit", "btype": "hospital"}, ["any"], rng, _roller(), 10)
	NpcMissions.accept(m, {"kills": 0})
	assert_false(NpcMissions.is_done(m, {"kills": 0, "count": 0}))
	assert_false(NpcMissions.note_building(m, "pharmacy"), "another place does not count")
	assert_true(NpcMissions.note_building(m, "hospital"))
	assert_true(NpcMissions.is_done(m, {"kills": 0, "count": 0}))


func test_an_offer_that_was_not_accepted_makes_no_progress() -> void:
	_fixtures()
	var rng := RandomNumberGenerator.new()
	var m := NpcMissions.make({"type": "visit", "btype": "hospital"}, ["any"], rng, _roller(), 10)
	assert_false(NpcMissions.note_building(m, "hospital"))
	assert_false(NpcMissions.is_done(m, {"kills": 99, "count": 99}))


func test_same_seed_makes_the_same_mission() -> void:
	_fixtures()
	var a := RandomNumberGenerator.new()
	a.seed = 42
	var b := RandomNumberGenerator.new()
	b.seed = 42
	var t := {"type": "fetch", "id": "t_part", "n": [2, 20]}
	assert_eq(NpcMissions.make(t, ["any"], a, _roller(), 5)["n"], NpcMissions.make(t, ["any"], b, _roller(), 5)["n"])
