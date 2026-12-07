extends "res://tests/framework/test_case.gd"
## LootSystem memory placement: a fragment is only placed where its "where"
## keys allow. Regression: fragments tagged only "office" could never spawn,
## because containers were keyed by building type alone (no building is an
## "office"; it is a room with desks and filing cabinets).

const FRAG_ID := "t_mem_office"

var _saved_frags: Dictionary = {}
var _saved_balance: Dictionary = {}


func before_test() -> void:
	use_items({"memory_note": {"name": "Note", "category": "memory", "weight": 0.01, "stack": 1}})
	_saved_frags = Data.memory_fragments
	_saved_balance = Data.balance
	Data.memory_fragments = {FRAG_ID: {"id": FRAG_ID, "type": "note", "where": ["office"]}}
	var bal: Dictionary = Data.balance.duplicate(true)
	var loot: Dictionary = bal.get("loot", {})
	loot["memory_chance"] = 1.0
	bal["loot"] = loot
	Data.balance = bal


func after_test() -> void:
	Data.memory_fragments = _saved_frags
	Data.balance = _saved_balance
	super.after_test()


func test_office_fragment_not_placed_in_plain_house_container() -> void:
	var where := LootSystem.where_for_container("house", "res_dresser")
	var mem := LootSystem.new(5, 1.0).maybe_memory(1, where)
	assert_true(mem.is_empty(), "dresser in a house is not an office: " + where)


func test_office_fragment_placed_in_desk_container() -> void:
	var where := LootSystem.where_for_container("house", "office_desk")
	var mem := LootSystem.new(5, 1.0).maybe_memory(1, where)
	assert_eq(str(mem.get("mem", "")), FRAG_ID, "desk counts as office: " + where)


func test_desk_keeps_its_building_location() -> void:
	var keys := LootSystem.where_for_container("school", "school_desk").split(",")
	assert_true("school" in keys, "school desk is still in a school")
	assert_true("office" in keys, "school desk is also an office")
