extends "res://tests/framework/test_case.gd"
## v0.9 Brazilian recipes and the slingshot: the clay filter cleans tainted
## water without a fire, a blade opens a coconut into its water and flesh,
## the caipirinha and the feijoada use what they should, and the estilingue
## is a quiet, weak gun that shoots plain stones and knocks the dead down.


func _game(items: Array) -> GameSession:
	var g := GameSession.new()
	g.survivor = Survivor.new()
	for id: String in items:
		g.survivor.main.add(Items.make(id))
	return g


func _ids(list: Array) -> Array:
	var out: Array = []
	for e: Dictionary in list:
		out.append([str(e.get("id", "")), int(e.get("count", 1))])
	return out


func test_the_clay_filter_turns_tainted_water_into_clean_water_without_fire() -> void:
	var r := BrItems.recipe("filtrar_agua")
	assert_false(r.is_empty(), "recipe filtrar_agua")
	assert_eq(_ids(r.get("inputs", [])), [["water_bottle_tainted", 1]], "takes one tainted bottle")
	assert_eq(_ids(r.get("outputs", [])), [["water_bottle", 1]], "gives one clean bottle")
	assert_eq(str(r.get("station", "")), "", "no fire or stove")
	assert_true(Data.item_has_tag(BrItems.FILTER, "water_filter"), "the filtro de barro is the tool")
	assert_true(int(r.get("minutes", 0)) >= 120, "slowly (hours)")
	var g := _game([BrItems.FILTER, "water_bottle_tainted"])
	assert_true(bool(Crafting.check(g, r)["ok"]), "filter + tainted water: ok")
	g.free()
	g = _game(["water_bottle_tainted"])
	assert_false(bool(Crafting.check(g, r)["ok"]), "no filter: missing tool")
	g.free()
	g = _game([BrItems.FILTER])
	assert_false(bool(Crafting.check(g, r)["ok"]), "no tainted water: missing input")
	g.free()


func test_a_blade_opens_a_coconut_into_water_and_flesh() -> void:
	var r := BrItems.recipe("abrir_coco")
	assert_eq(_ids(r.get("inputs", [])), [[BrItems.COCONUT, 1]], "one whole coconut")
	assert_eq(_ids(r.get("outputs", [])), [["coconut_water", 1], ["polpa_coco", 1]], "its water and its flesh")
	for blade: String in ["machete", "kitchen_knife", "axe"]:
		var g := _game([BrItems.COCONUT, blade])
		assert_true(bool(Crafting.check(g, r)["ok"]), "opens with a " + blade)
		g.free()
	var bare := _game([BrItems.COCONUT, "hammer"])
	assert_false(bool(Crafting.check(bare, r)["ok"]), "not with a hammer")
	bare.free()


func test_brazilian_recipes_use_the_right_ingredients() -> void:
	var cai := BrItems.recipe("caipirinha")
	assert_eq(_ids(cai.get("inputs", [])), [["cachaca", 1], ["limao", 3], ["sugar", 1]], "caipirinha")
	var br := BrItems.recipe("brigadeiro")
	assert_eq(_ids(br.get("inputs", [])), [["condensed_milk", 1], ["achocolatado", 1]], "brigadeiro")
	assert_true(str(br.get("station", "")) in ["stove", "fire"], "brigadeiro is cooked")
	for id: String in ["feijoada", "feijoada_linguica"]:
		var fe := BrItems.recipe(id)
		var ins: Array = _ids(fe.get("inputs", []))
		assert_true(["dried_beans", 1] in ins, id + ": dried beans")
		assert_true(["charque", 1] in ins or ["sausage", 1] in ins, id + ": charque or linguiça")
		assert_eq(_ids(fe.get("outputs", []))[0], ["feijoada", 8], id + ": a pot of feijoada")
	assert_eq(str(BrItems.recipe("mandioca_cozida").get("station", "")), "stove", "raw cassava must be cooked")
	assert_true(bool((Data.item("mandioca").get("food", {}) as Dictionary).get("raw", false)), "raw cassava is raw food")
	assert_eq(_ids(BrItems.recipe("cafe_coado").get("outputs", []))[0], ["cafe_coado", 8], "a pot of coffee")


func test_the_slingshot_is_a_quiet_weak_gun_that_shoots_stones_and_knocks_down() -> void:
	var f: Dictionary = Data.item(BrItems.SLINGSHOT).get("firearm", {})
	var pistol: Dictionary = Data.item("pistol_9mm").get("firearm", {})
	assert_eq(str(Data.item(BrItems.SLINGSHOT).get("category", "")), "firearm", "aimed and shot like a gun (aiming skill)")
	assert_eq(str(f.get("ammo", "")), "stone", "plain stones as ammo")
	assert_eq(str(Data.item("stone").get("category", "")), "material", "the stone stays a plain material")
	assert_lt(float(f.get("noise", 99.0)), 10.0, "almost silent")
	assert_lt(float(f.get("damage", 99.0)), float(pistol.get("damage", 0.0)), "weaker than a pistol")
	assert_lt(float(f.get("damage", 99.0)), Zombie.new().hp, "one stone does not kill")
	assert_true(float(f.get("knockback", 0.0)) >= 0.8, "it knocks the dead down most of the time")
	assert_eq(int(f.get("mag", 0)), 1, "one stone at a time")
	assert_true(Data.weapons_meta.has(str(f.get("visual", ""))), "has a sprite in hand")
	var s := Survivor.new()
	assert_true(s.equip_item(Items.make(BrItems.SLINGSHOT)), "can be held")
	s.main.add(Items.make("stone", 3))
	assert_eq(s.count_item(str(f.get("ammo", ""))), 3, "the stones in the bag are its ammo")
