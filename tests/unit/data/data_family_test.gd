extends "res://tests/framework/test_case.gd"
## Data families: base.json plus base_*.json, so several authors can own
## separate files of one kind (items_br.json, loot_br.json...). Loot files
## add tables or extend earlier ones; balance files only add keys.


func test_family_files_base_first_then_extras_in_name_order() -> void:
	var files := Data.family_files("items")
	assert_eq(files[0], "items.json", "base file first")
	assert_true(files.has("items_extra.json"), "items_extra.json is part of the family")
	var extras := Array(files.slice(1))
	var sorted := extras.duplicate()
	sorted.sort()
	assert_eq(extras, sorted, "extras in name order")


func test_loot_extend_appends_to_an_earlier_table() -> void:
	var tables := {"shelf": {"rolls": [1, 1], "entries": [{"id": "a", "w": 1}]}}
	var errs := PackedStringArray()
	Data.merge_loot_doc(tables, {"extend": {"shelf": [{"id": "b", "w": 2}]}}, "loot_x.json", errs)
	assert_eq(errs.size(), 0, "no errors")
	var ids: Array = tables["shelf"]["entries"].map(func(e: Dictionary) -> String: return e["id"])
	assert_eq(ids, ["a", "b"], "entry appended after the base entries")


func test_loot_new_table_added_and_duplicates_reported() -> void:
	var tables := {"shelf": {"rolls": [1, 1], "entries": []}}
	var errs := PackedStringArray()
	Data.merge_loot_doc(tables, {"tables": {"stall": {"rolls": [0, 2], "entries": []},
			"shelf": {"rolls": [9, 9], "entries": []}}}, "loot_x.json", errs)
	assert_true(tables.has("stall"), "new table added")
	assert_eq(tables["shelf"]["rolls"], [1, 1], "a table defined twice keeps the first")
	assert_eq(errs.size(), 1, "the duplicate is reported")


func test_loot_extend_of_unknown_table_is_reported() -> void:
	var tables := {}
	var errs := PackedStringArray()
	Data.merge_loot_doc(tables, {"extend": {"nope": [{"id": "a", "w": 1}]}}, "loot_x.json", errs)
	assert_eq(errs.size(), 1, "reported")
	assert_false(tables.has("nope"), "not created")


func test_balance_extras_add_keys_but_never_override() -> void:
	var into := {"vehicle": {"max_speed": 9.0}, "zombie": {"hp": 3}}
	var errs := PackedStringArray()
	Data.merge_new_keys(into, {"vehicle": {"moto_speed": 1.2, "max_speed": 50.0},
			"praia": {"sun": 1}}, "balance_x.json", errs)
	assert_eq(into["vehicle"]["max_speed"], 9.0, "existing value kept")
	assert_eq(into["vehicle"]["moto_speed"], 1.2, "new nested key added")
	assert_true(into.has("praia"), "new section added")
	assert_eq(errs.size(), 1, "the attempted override is reported")


func test_loaded_data_has_no_family_errors() -> void:
	for e in Data.load_errors:
		assert_true(false, "load error: " + e)
	assert_true(Data.items.has("memory_note"), "items_extra.json items still load")
