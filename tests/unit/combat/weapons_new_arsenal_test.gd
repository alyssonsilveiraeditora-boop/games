extends "res://tests/framework/test_case.gd"
## v0.3 weapons: automatic fire only for automatic guns, every new weapon
## can be found in the world, and the improvised ones can be built.

const NEW_WEAPONS := ["smg_9mm", "assault_rifle", "crossbow", "pipe_shotgun", "spiked_bat"]
const CRAFTABLE := ["pipe_shotgun", "crossbow", "crossbow_bolt", "spiked_bat"]


func _armed(id: String) -> Survivor:
	var s := Survivor.new()
	assert_true(s.equip_item(Items.make(id)), "equipped " + id)
	return s


func test_automatic_guns_fire_while_held() -> void:
	assert_true(_armed("smg_9mm").is_automatic_equipped(), "SMG is automatic")
	assert_true(_armed("assault_rifle").is_automatic_equipped(), "assault rifle is automatic")


func test_other_weapons_need_a_click_per_shot() -> void:
	for id: String in ["pistol_9mm", "shotgun_12", "rifle_308", "pipe_shotgun", "crossbow", "spiked_bat"]:
		assert_false(_armed(id).is_automatic_equipped(), id + " is not automatic")
	assert_false(Survivor.new().is_automatic_equipped(), "bare hands")


func test_every_new_weapon_can_be_found_in_the_world() -> void:
	for id: String in NEW_WEAPONS:
		var tables := []
		for t: String in Data.loot_tables:
			for e: Dictionary in Data.loot_tables[t]["entries"]:
				if str(e["id"]) == id:
					tables.append(t)
		assert_gt(float(tables.size()), 0.0, id + " appears in a loot table (%s)" % str(tables))


func test_improvised_weapons_can_be_built() -> void:
	for id: String in CRAFTABLE:
		var recipe := {}
		for r: Dictionary in Data.recipes:
			for o: Dictionary in r.get("outputs", []):
				if str(o["id"]) == id:
					recipe = r
		assert_false(recipe.is_empty(), "a recipe makes " + id)
		if recipe.is_empty():
			continue
		for inp: Dictionary in recipe["inputs"]:
			assert_false(Data.item(str(inp["id"])).is_empty(), "%s input %s exists" % [id, inp["id"]])
		# Tools are tags carried by some item ("sharp" is also met by a knife).
		for tool: String in recipe.get("tools", []):
			assert_true(_tag_exists(tool) or (tool == "sharp" and _tag_exists("knife")), "%s tool tag %s exists" % [id, tool])


func _tag_exists(tag: String) -> bool:
	for def: Dictionary in Data.items.values():
		if tag in def.get("tags", []):
			return true
	return false
