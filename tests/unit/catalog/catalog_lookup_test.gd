extends "res://tests/framework/test_case.gd"
## Item catalog (v0.5): every item says how to get it and what it is for,
## search ignores case and accents, loot chances follow the roll rules, and
## every loot table the game rolls belongs to a named place.

const TABLE_ONE_ROLL := {"rolls": [1, 1], "entries": [{"id": "a", "w": 1}, {"id": "b", "w": 3}]}
const TABLE_ZERO_TO_TWO := {"rolls": [0, 2], "entries": [{"id": "a", "w": 1}, {"id": "b", "w": 3}]}

var _locale := ""


func before_test() -> void:
	_locale = Data.locale
	Data.locale = "pt_BR"


func after_test() -> void:
	Data.locale = _locale
	super.after_test()


func _has(entries: Array, want: Dictionary) -> bool:
	for e: Dictionary in entries:
		var ok := true
		for k: String in want.keys():
			if str(e.get(k, "")) != str(want[k]):
				ok = false
				break
		if ok:
			return true
	return false


func test_every_item_has_a_way_to_get_it() -> void:
	var none: Array = []
	for id: String in Data.items.keys():
		# Retired items and story-mode quest items are not in the catalog.
		if Data.items[id].has("retired") or Data.items[id].get("story", false):
			continue
		if Catalog.sources(id).is_empty():
			none.append(id)
	assert_eq(none, [], "items with no source")


func test_an_item_lists_the_recipe_that_makes_it() -> void:
	for r: Dictionary in Data.recipes:
		for o: Dictionary in r.get("outputs", []):
			assert_true(_has(Catalog.sources(str(o["id"])), {"kind": "recipe", "id": r["id"]}),
				"%s should come from %s" % [o["id"], r["id"]])


func test_a_tagged_input_lists_every_item_with_that_tag() -> void:
	var cotton: Array = []
	for id: String in Data.items.keys():
		if Data.item_has_tag(id, "cotton"):
			cotton.append(id)
	assert_gt(cotton.size(), 1, "fixture: several cotton items")
	for id: String in cotton:
		assert_true(_has(Catalog.uses(id), {"kind": "input", "id": "rip_clothing"}), "%s rips into rags" % id)


func test_a_knife_counts_as_a_sharp_tool() -> void:
	var sharp_recipe := ""
	for r: Dictionary in Data.recipes:
		if "sharp" in r.get("tools", []):
			sharp_recipe = str(r["id"])
			break
	assert_true(sharp_recipe != "", "fixture: a recipe needs a sharp tool")
	var knife := ""
	for id: String in Data.items.keys():
		if Data.item_has_tag(id, "knife") and not Data.item_has_tag(id, "sharp"):
			knife = id
			break
	if knife == "":
		return
	assert_true(_has(Catalog.uses(knife), {"kind": "tool", "id": sharp_recipe}), knife + " works as sharp")


func test_building_materials_list_what_they_build() -> void:
	assert_true(_has(Catalog.uses("plank"), {"kind": "build_input", "id": "wall_plank"}))
	assert_true(_has(Catalog.uses("hammer"), {"kind": "build_tool", "id": "wall_plank"}))


func test_guns_and_their_ammo_point_at_each_other() -> void:
	assert_true(_has(Catalog.uses("ammo_9mm"), {"kind": "ammo_for", "id": "pistol_9mm"}))
	assert_true(_has(Catalog.uses("pistol_9mm"), {"kind": "fires", "id": "ammo_9mm"}))


func test_seeds_grow_the_crop_and_the_crop_gives_seeds_back() -> void:
	assert_true(_has(Catalog.uses("seeds_tomato"), {"kind": "plant", "id": "tomato"}))
	assert_true(_has(Catalog.sources("tomato"), {"kind": "harvest", "id": "seeds_tomato"}))
	assert_true(_has(Catalog.sources("seeds_tomato"), {"kind": "harvest_seed", "id": "tomato"}))


func test_gathered_materials_name_the_way_to_gather_them() -> void:
	assert_true(_has(Catalog.sources("log"), {"kind": "method", "id": "chop_tree"}))
	assert_true(_has(Catalog.sources("stone"), {"kind": "method", "id": "mine_rock"}))
	assert_true(_has(Catalog.uses("axe"), {"kind": "tag", "id": "axe"}))


func test_chance_in_a_table_follows_weights_and_rolls() -> void:
	assert_near(Catalog.chance_in(TABLE_ONE_ROLL, "a"), 0.25, 0.0001, "one roll, weight 1 of 4")
	# Rolls 0, 1 or 2 equally likely: (0 + 0.25 + (1 - 0.75^2)) / 3.
	assert_near(Catalog.chance_in(TABLE_ZERO_TO_TWO, "a"), (0.0 + 0.25 + 0.4375) / 3.0, 0.0001)
	assert_eq(Catalog.chance_in(TABLE_ONE_ROLL, "missing"), 0.0)


func test_places_are_sorted_by_chance_and_skip_tables_never_rolled() -> void:
	var places: Array = []
	for s: Dictionary in Catalog.sources("canned_beans"):
		if s["kind"] == "place":
			places.append(s)
	assert_gt(places.size(), 1, "beans are found in several places")
	for i in range(1, places.size()):
		assert_true(float(places[i - 1]["chance"]) >= float(places[i]["chance"]), "sorted by chance")
	for s: Dictionary in Catalog.sources("small_fish"):
		assert_true(s["kind"] != "place", "the fishing table is never rolled as loot")


func test_search_ignores_case_and_accents() -> void:
	assert_true("canned_beans" in Catalog.search("FEIJAO"), "feijão")
	assert_true("canned_beans" in Catalog.search("lata feij"), "every word must match")
	assert_false("canned_beans" in Catalog.search("feijao picareta"))
	var live := Data.items.values().filter(func(it: Dictionary) -> bool: return not it.has("retired") and not it.get("story", false)).size()
	assert_eq(Catalog.search("").size(), live, "empty search lists everything still in the game")


func test_category_filter_keeps_only_that_category() -> void:
	var guns := Catalog.search("", "firearm")
	assert_gt(guns.size(), 0)
	for id: String in guns:
		assert_eq(str(Data.item(id).get("category", "")), "firearm")


func test_every_rolled_loot_table_belongs_to_a_place() -> void:
	var placed := {}
	for p: Dictionary in Data.catalog.get("places", {}).values():
		for t: String in p.get("tables", []):
			placed[t] = true
	for t: String in Data.catalog.get("unused_tables", []):
		placed[t] = true
	for t: String in Data.loot_tables.keys():
		assert_true(placed.has(t), "loot table %s has no place" % t)


func test_a_pinned_goal_is_kept_in_the_save() -> void:
	var s := Survivor.new()
	s.pinned = "r:stone_axe"
	var back := Survivor.new()
	back.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	assert_eq(back.pinned, "r:stone_axe")
	var old := s.to_dict()
	old.erase("pinned")
	var older := Survivor.new()
	older.from_dict(old)
	assert_eq(older.pinned, "", "saves from 0.4 have no goal")


func test_a_retired_item_is_left_out_of_the_catalog() -> void:
	# Act
	var found := Catalog.search("")

	# Assert
	assert_false("combat_boots" in found, "cut shoes are not listed")
	assert_true("work_boots" in found, "the boots that replaced them are")
