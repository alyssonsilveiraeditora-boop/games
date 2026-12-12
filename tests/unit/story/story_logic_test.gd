extends "res://tests/framework/test_case.gd"
## Story mode rules without a scene: the conditions of the chapter scripts,
## the cure plan built from the decisions, and which ending is reached
## (design/narrative/modo-historia.md, section 5).


## Flags of a playthrough where every decision went right.
func _all_good() -> Dictionary:
	var f := StoryLogic.START_FLAGS.duplicate(true)
	f.merge({"formula": true, "drums": 2, "eta_ok": true, "substation_ok": true,
		"radio_ok": true, "dose_ok": true, "test_ok": true}, true)
	return f


## A context for StoryLogic.eval with only flags (plus fixed answers).
class Ctx:
	var f: Dictionary
	var pp := Vector2.ZERO
	func _init(flags: Dictionary) -> void:
		f = flags
	func flag(n: String) -> Variant:
		return f.get(n, null)
	func all_flags() -> Dictionary:
		return f
	func event(_n: String) -> bool:
		return false
	func player_pos() -> Vector2:
		return pp
	func target_pos(t: String) -> Vector2:
		return Vector2(10.0, 0.0) if t == "place:a" else Vector2.INF
	func target_rect(_t: String) -> Rect2:
		return Rect2()
	func cast_alive(id: String) -> bool:
		return StoryLogic.truthy(f.get(id + "_alive", false))


func test_everything_right_makes_the_good_ending_possible() -> void:
	var p := StoryLogic.cure_plan(_all_good())
	assert_true(bool(p["possible"]), "possible")
	assert_eq(p["lab"], "celia", "Célia prepares when alive")
	assert_eq(p["methods"], ["street", "vapor"], "both ways to spread")
	assert_eq(p["deadline"], "05:00", "the broadcast moves the deadline")


func test_without_the_formula_there_is_no_dose() -> void:
	var f := _all_good()
	f["formula"] = false
	assert_false(StoryLogic.can_make_dose(f), "no formula, no dose")
	assert_false(bool(StoryLogic.cure_plan(f)["possible"]), "not possible")


func test_marta_prepares_when_celia_is_dead_and_nobody_when_both_are() -> void:
	var f := _all_good()
	f["celia_alive"] = false
	assert_eq(StoryLogic.cure_plan(f)["lab"], "marta", "Marta steps in")
	f["marta_alive"] = false
	assert_eq(StoryLogic.cure_plan(f)["lab"], "", "nobody left")
	assert_false(StoryLogic.can_make_dose(f), "no dose without someone to make it")


func test_ways_to_spread_need_a_drum_and_their_people() -> void:
	var f := _all_good()
	f["tonho_alive"] = false
	assert_eq(StoryLogic.cure_plan(f)["methods"], ["vapor"], "no Tonho, no trio")
	f["eta_ok"] = false
	assert_eq(StoryLogic.cure_plan(f)["methods"], [], "no plant, no vapour")
	assert_false(bool(StoryLogic.cure_plan(f)["possible"]), "nothing to spread with")
	var g := _all_good()
	g["drums"] = 0
	assert_eq(StoryLogic.cure_plan(g)["methods"], [], "no drum, nothing to spread")


func test_deadline_without_the_broadcast_is_one_in_the_morning() -> void:
	var f := _all_good()
	f["radio_ok"] = false
	assert_eq(StoryLogic.cure_plan(f)["deadline"], "01:00", "earlier burning")


func test_ending_is_good_only_when_the_cure_was_spread() -> void:
	assert_eq(StoryLogic.ending(_all_good()), "bad", "a possible cure is not enough")
	var f := _all_good()
	f["cure_spread"] = true
	assert_eq(StoryLogic.ending(f), "good", "spread in time")


func test_epilogue_names_only_the_living() -> void:
	var f := _all_good()
	f["tonho_alive"] = false
	var who := StoryLogic.epilogue_cast(f)
	assert_true("marta" in who and "celia" in who, "the living speak")
	assert_false("tonho" in who, "the dead do not")


func test_conditions_compare_and_combine() -> void:
	var c := Ctx.new({"drums": 2, "chose": "celia"})
	assert_true(StoryLogic.eval({"flag": "drums", "gte": 2}, c), "gte")
	assert_false(StoryLogic.eval({"flag": "drums", "lte": 1}, c), "lte")
	assert_true(StoryLogic.eval({"flag": "chose", "is": "celia"}, c), "is")
	assert_true(StoryLogic.eval({"any": [{"flag": "nope"}, {"flag": "drums"}]}, c), "any")
	assert_false(StoryLogic.eval({"all": [{"flag": "nope"}, {"flag": "drums"}]}, c), "all")
	assert_true(StoryLogic.eval({"not": {"flag": "nope"}}, c), "not")
	assert_true(StoryLogic.eval({}, c), "empty is true")


func test_at_uses_the_radius() -> void:
	var c := Ctx.new({})
	c.pp = Vector2(8.0, 0.0)
	assert_true(StoryLogic.eval({"at": "place:a", "r": 3}, c), "inside")
	assert_false(StoryLogic.eval({"at": "place:a", "r": 1}, c), "outside")
	assert_false(StoryLogic.eval({"at": "place:nowhere", "r": 99}, c), "unknown place")


func test_plan_conditions_read_the_cure_plan() -> void:
	var c := Ctx.new(_all_good())
	assert_true(StoryLogic.eval({"plan": "can_dose"}, c), "can dose")
	assert_true(StoryLogic.eval({"plan_method": "street"}, c), "street ready")
	c.f["tonho_alive"] = false
	assert_false(StoryLogic.eval({"plan_method": "street"}, c), "street gone")


func test_every_chapter_in_the_book_has_a_script() -> void:
	var ids := StoryData.chapter_ids()
	assert_eq(ids.size(), 8, "prologue and seven chapters")
	for id: String in ids:
		assert_false(StoryData.chapter(id).is_empty(), "script for " + id)
	assert_eq(StoryData.next_chapter("ch7"), "", "the last chapter has no next")


func test_both_endings_have_slides() -> void:
	var e: Dictionary = StoryData.book().get("endings", {})
	assert_true(e.has("good") and e.has("bad"), "two endings")
	assert_gt(float((e["good"]["slides"] as Array).size()), 2.0, "good ending slides")
	assert_gt(float((e["bad"]["slides"] as Array).size()), 2.0, "bad ending slides")


func test_every_route_a_chapter_names_resolves_on_the_map() -> void:
	# Chapters say "route:<id>:<n>"; each must find real points on the map.
	var seen := 0
	for ch: String in ["prologue", "ch1", "ch2", "ch3", "ch4", "ch5", "ch6", "ch7"]:
		var text := FileAccess.get_file_as_string("res://assets/data/story/story_ch_%s.json" % ch)
		var rx := RegEx.create_from_string("route:([a-z_]+):(\\d+)")
		for m: RegExMatch in rx.search_all(text):
			var pts := StoryData.route(m.get_string(1))
			assert_true(int(m.get_string(2)) < pts.size(), "%s: %s has %d points" % [ch, m.get_string(0), pts.size()])
			seen += 1
	assert_true(seen > 0, "chapter 7 drives the trio along a route")
