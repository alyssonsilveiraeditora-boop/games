extends "res://tests/framework/test_case.gd"
## Free conversations with the story's characters (StoryLogic.pick_talk and
## the data in story_talk.json).

const STEPS := ["a", "b", "c", "d"]
const TALK := {
	"entries": [
		{"from": "", "to": "c", "lines": [["celia", "k0"], ["player", "k0p"]]},
		{"from": "b", "to": "", "lines": [["celia", "k1"]]},
		{"from": "c", "to": "", "lines": [["celia", "k2"]]},
	],
	"idle": [["celia", "i0"], ["celia", "i1"]],
}


func test_first_unheard_entry_in_its_window() -> void:
	var p := StoryLogic.pick_talk(TALK, STEPS, 0, [], 0)
	assert_eq(int(p["entry"]), 0)
	assert_eq((p["lines"] as Array).size(), 2)


func test_heard_entries_are_skipped() -> void:
	assert_eq(int(StoryLogic.pick_talk(TALK, STEPS, 1, [0], 0)["entry"]), 1)


func test_entries_wait_for_their_step() -> void:
	# At step "a" only entry 0 is open; once heard, idle lines follow.
	assert_eq(int(StoryLogic.pick_talk(TALK, STEPS, 0, [0], 0)["entry"]), -1)


func test_entries_close_at_their_to_step() -> void:
	# Entry 0 ends at step "c": at "c" the next open one is entry 1.
	assert_eq(int(StoryLogic.pick_talk(TALK, STEPS, 2, [], 0)["entry"]), 1)


func test_idle_lines_rotate() -> void:
	var a := StoryLogic.pick_talk(TALK, STEPS, 3, [1, 2], 0)
	var b := StoryLogic.pick_talk(TALK, STEPS, 3, [1, 2], 1)
	assert_eq(int(a["entry"]), -1)
	assert_true(str(a["lines"][0][1]) != str(b["lines"][0][1]), "idle lines rotate")


func test_nothing_to_say_is_empty() -> void:
	assert_true(StoryLogic.pick_talk({}, STEPS, 0, [], 0).is_empty())


## Every conversation in story_talk.json points at real steps, speakers and strings.
func test_talk_data_is_consistent() -> void:
	StoryData.reload()
	var f := FileAccess.get_file_as_string("res://assets/data/story/story_talk.json")
	assert_true(f != "", "story_talk.json exists")
	if f == "":
		return
	var talk: Dictionary = (JSON.parse_string(f) as Dictionary).get("talk", {})
	for ch: String in talk.keys():
		assert_true(ch in StoryData.chapter_ids(), "chapter " + ch)
		var ids: Array = []
		for st: Dictionary in StoryData.chapter(ch).get("steps", []):
			ids.append(str(st.get("id", "")))
		for cid: String in talk[ch].keys():
			assert_false(StoryData.cast(cid).is_empty(), "cast " + cid)
			var t: Dictionary = talk[ch][cid]
			var all_lines: Array = (t.get("idle", []) as Array).duplicate()
			for e: Dictionary in t.get("entries", []):
				for k in ["from", "to"]:
					var sid := str(e.get(k, ""))
					assert_true(sid == "" or sid in ids, "%s/%s step %s" % [ch, cid, sid])
				all_lines.append_array(e.get("lines", []))
			for l: Array in all_lines:
				var who := str(l[0])
				assert_true(who == "player" or not StoryData.cast(who).is_empty(), "speaker " + who)
				assert_true(Data.t(str(l[1])) != str(l[1]), "string " + str(l[1]))
