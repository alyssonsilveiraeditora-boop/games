extends "res://tests/framework/test_case.gd"
## Wardrobe and looks (src/entities/wardrobe.gd, appearance.gd): the data
## refers to real items and sheets, garments paint the right body layers,
## overlays come in the right order with the right sheets, old saves are
## converted, and the creation look becomes the starting clothes.

const PART_TORSO := 3
const PART_UARM := 4
const PART_FARM := 5
const PART_THIGH := 8


func _look(sex: String, wear: Dictionary) -> Dictionary:
	var a := Appearance.default_survivor(sex)
	a["wear"] = wear
	return a


func test_every_garment_names_a_real_item_and_has_colours() -> void:
	for id: String in Data.wardrobe["garments"].keys():
		var g: Dictionary = Data.wardrobe["garments"][id]
		assert_true(Data.items.has(str(g["item"])), "%s -> %s" % [id, g["item"]])
		assert_gt((g["variants"] as Array).size(), 0, id)
		assert_eq(Wardrobe.slot_kind(str(g["slot"])), "garment", id)


func test_every_accessory_has_a_sheet_of_its_kind() -> void:
	var overlays: Dictionary = Data.chars_meta.get("overlays", {})
	var layers: Dictionary = Data.chars_meta.get("layers", {})
	for id: String in Data.wardrobe["accessories"].keys():
		var ov := str(Data.wardrobe["accessories"][id]["overlay"])
		assert_true(overlays.has(ov), "%s -> overlay %s" % [id, ov])
		assert_true(layers.has(ov + "_stand"), ov + "_stand")
		if str(overlays.get(ov, "")) == "torso":
			assert_true(layers.has(ov + "_f_stand"), ov + "_f_stand")


func test_every_hair_and_beard_style_has_a_sheet() -> void:
	var layers: Dictionary = Data.chars_meta.get("layers", {})
	for h: String in Wardrobe.hair_styles():
		var base := Wardrobe.hair_overlay(h)
		assert_true(base == "" or layers.has(base + "_stand"), h)
	for b: String in Wardrobe.beard_styles():
		var base2 := Wardrobe.beard_overlay(b)
		assert_true(base2 == "" or layers.has(base2 + "_stand"), b)


func test_presets_and_professions_use_known_pieces_in_their_slots() -> void:
	var looks: Array = []
	for p: Dictionary in Data.wardrobe["presets"]:
		looks.append(p["m"])
		looks.append(p["f"])
	for prof: String in Data.wardrobe["professions"].keys():
		assert_true(Data.professions_by_id.has(prof), prof)
		looks.append(Data.wardrobe["professions"][prof]["m"])
		looks.append(Data.wardrobe["professions"][prof]["f"])
	for refs: Dictionary in looks:
		for slot: String in refs.keys():
			var id := str(refs[slot]["g"])
			assert_eq(str(Wardrobe.def(id).get("slot", "")), slot, id)
			assert_lt(float(refs[slot].get("v", 0)), float(Wardrobe.variants(id).size()), id)


func test_tshirt_paints_torso_and_short_sleeves_on_the_inner_layer() -> void:
	var p := Wardrobe.body_params(_look("m", {"torso": Wardrobe.entry("tshirt", 0)}))
	assert_eq((p["inner_color"] as PackedColorArray)[PART_TORSO].a, 1.0, "torso covered")
	assert_eq((p["inner_pattern"] as PackedVector4Array)[PART_UARM], Vector4(0, 0, 6, 0), "short sleeve")
	assert_eq((p["inner_color"] as PackedColorArray)[PART_FARM].a, 0.0, "bare forearm")
	assert_eq((p["outer_color"] as PackedColorArray)[PART_TORSO].a, 0.0, "no jacket")


func test_jacket_goes_on_the_outer_layer_open_at_the_front() -> void:
	var p := Wardrobe.body_params(_look("m", {"torso": Wardrobe.entry("tshirt", 0),
		"torso_outer": Wardrobe.entry("jacket", 0)}))
	var op: Vector4 = (p["outer_pattern"] as PackedVector4Array)[PART_TORSO]
	assert_eq(op.x, 5.0, "open front pattern")
	assert_eq((p["outer_color2"] as PackedColorArray)[PART_TORSO].a, 0.0, "the opening shows the shirt")
	assert_eq((p["inner_color"] as PackedColorArray)[PART_TORSO].a, 1.0, "shirt still worn")


func test_long_coat_reaches_the_thighs() -> void:
	var p := Wardrobe.body_params(_look("m", {"torso_outer": Wardrobe.entry("coat", 0)}))
	assert_eq((p["outer_color"] as PackedColorArray)[PART_THIGH].a, 1.0)


func test_female_body_without_a_top_wears_a_bra_band_and_male_does_not() -> void:
	var pf := Wardrobe.body_params(_look("f", {}))
	var pm := Wardrobe.body_params(_look("m", {}))
	assert_eq((pf["inner_color"] as PackedColorArray)[PART_TORSO].a, 1.0)
	var band: Vector4 = (pf["inner_pattern"] as PackedVector4Array)[PART_TORSO]
	assert_eq(Vector2(band.y, band.z), Wardrobe.BRA_V)
	assert_eq((pm["inner_color"] as PackedColorArray)[PART_TORSO].a, 0.0)


func test_overlays_follow_the_draw_order_and_use_the_female_torso_sheets() -> void:
	var a := _look("f", {"head": Wardrobe.entry("cap", 0), "vest": Wardrobe.entry("vest_tactical", 0),
		"eyes": Wardrobe.entry("glasses", 0)})
	a["hair"] = "long"
	var sheets := (Wardrobe.overlays(a) as Array).map(func(o: Dictionary) -> String: return str(o["sheet"]))
	assert_eq(sheets, ["vest_tactical_f", "hair_long", "glasses", "cap"])
	a["sex"] = "m"
	var sheets_m := (Wardrobe.overlays(a) as Array).map(func(o: Dictionary) -> String: return str(o["sheet"]))
	assert_eq(sheets_m[0], "vest_tactical")


func test_a_hat_clips_the_hair_and_a_balaclava_hides_hair_and_beard() -> void:
	var a := _look("m", {"head": Wardrobe.entry("beanie", 0)})
	a["hair"] = "afro"
	a["beard"] = "full"
	var hair: Dictionary = (Wardrobe.overlays(a) as Array).filter(func(o: Dictionary) -> bool: return o["layer"] == "hair")[0]
	assert_lt(float(hair["clip"]), 1.0, "hair above the band is cut")
	a["wear"]["head"] = Wardrobe.entry("balaclava", 0)
	var layers := (Wardrobe.overlays(a) as Array).map(func(o: Dictionary) -> String: return str(o["layer"]))
	assert_false("hair" in layers, "no hair under a balaclava")
	assert_false("beard" in layers, "no beard under a balaclava")


func test_a_look_saved_before_v07_is_converted() -> void:
	var old := {"skin": "c68863", "hair": "short", "hair_color": "3b2a1e", "beard": true, "top": "4a4f3d",
		"top_style": "jacket", "bottom": "2c3648", "bottom_style": "shorts", "shoes": "1f1b18", "cap": true,
		"cap_color": "3a3a3a"}
	var a := Appearance.from_save(old)
	assert_eq(a["sex"], "m")
	assert_eq(a["beard"], "short")
	assert_true(a["skin"] is Color)
	var wear: Dictionary = a["wear"]
	assert_eq(wear["torso_outer"]["g"], "jacket_closed")
	assert_eq(wear["legs"]["g"], "shorts")
	assert_eq(wear["head"]["g"], "cap")
	assert_eq(Color.html(str(wear["legs"]["c"][0])), Color.html("2c3648"))
	assert_false(a.has("top"), "old keys dropped")


func test_save_round_trip_keeps_the_look() -> void:
	var a := _look("f", Appearance.preset_wear("biker", "f"))
	a["hair"] = "bob"
	var back := Appearance.from_save(Appearance.to_save(a))
	assert_eq(back["sex"], "f")
	assert_eq(back["hair"], "bob")
	assert_eq(back["wear"], a["wear"])
	assert_true((back["skin"] as Color).is_equal_approx(a["skin"]))


func test_found_items_get_their_look_and_a_vest_item_shows_as_a_vest() -> void:
	var shirt := Wardrobe.item_look(Items.make("flannel_shirt"), "torso")
	assert_eq(shirt["slot"], "torso")
	assert_eq(shirt["e"]["g"], "flannel")
	assert_eq(str(shirt["e"]["c"][0]), str(Data.item("flannel_shirt")["clothing"]["tint"]))
	var vest := Wardrobe.item_look(Items.make("police_vest"), "torso_outer")
	assert_eq(vest["slot"], "vest")
	var mask := Wardrobe.item_look(Items.make("gas_mask"), "head")
	assert_eq(mask["slot"], "face")
	var styled := Items.make("tshirt")
	styled["look"] = Wardrobe.entry("crop_top", 2)
	assert_eq(Wardrobe.item_look(styled, "torso")["e"]["g"], "crop_top")


func test_creation_clothes_become_the_starting_clothes() -> void:
	var s := Survivor.new()
	var a := _look("f", {"torso": Wardrobe.entry("polo", 3), "torso_outer": Wardrobe.entry("firefighter_coat", 0),
		"legs": Wardrobe.entry("leggings", 1), "feet": Wardrobe.entry("work_boots", 2),
		"head": Wardrobe.entry("cap", 0)})
	s.create({"profession": "unemployed", "appearance": Appearance.to_save(a)})
	assert_eq(s.equip["torso"]["id"], "tshirt")
	assert_eq(s.equip["torso"]["look"]["g"], "polo")
	assert_eq(s.equip["legs"]["id"], "sweatpants")
	assert_eq(s.equip["feet"]["id"], "work_boots")
	assert_eq(s.equip["torso_outer"]["id"], "firefighter_jacket")
	var worn := float(Data.bal("creation.protective_condition", 0.35))
	assert_near(float(s.equip["torso_outer"]["c"]), worn, 0.001, "armour starts worn")
	assert_near(float(s.equip["feet"]["c"]), 1.0, 0.001, "work boots are not armour")
	assert_near(float(s.equip["torso"]["c"]), 1.0, 0.001, "a shirt starts new")
	assert_true((s.equip["head"] as Dictionary).is_empty(), "accessories are not items")


func test_old_profile_without_wear_still_gets_basic_clothes() -> void:
	var s := Survivor.new()
	s.create({"profession": "unemployed", "appearance": {"skin": "c68863", "top": "4a4f3d"}})
	assert_eq(s.equip["torso"]["id"], "tshirt")
	assert_eq(s.equip["legs"]["id"], "jeans")


func test_equipment_decides_the_clothes_and_a_helmet_covers_the_cosmetic_hat() -> void:
	var s := Survivor.new()
	var a := _look("m", {"torso": Wardrobe.entry("hoodie", 1), "head": Wardrobe.entry("cap", 0)})
	s.create({"profession": "unemployed", "appearance": Appearance.to_save(a)})
	var look := s.sprite_appearance()
	assert_eq(look["wear"]["torso"]["g"], "hoodie")
	assert_eq(look["wear"]["head"]["g"], "cap")
	s.unequip("torso")
	assert_false((s.sprite_appearance()["wear"] as Dictionary).has("torso"), "no shirt once taken off")
	s.equip_item(Items.make("hard_hat"))
	assert_eq(s.sprite_appearance()["wear"]["head"]["g"], "hard_hat")
	s.unequip("head")
	assert_eq(s.sprite_appearance()["wear"]["head"]["g"], "cap", "the cosmetic cap comes back")


func test_zombies_use_both_bodies_and_only_the_short_hair_list() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var sexes := {}
	for i in 60:
		var z := Appearance.random_zombie(rng, "police" if i % 5 == 0 else "")
		sexes[z["sex"]] = true
		assert_true(z["hair"] in Appearance.ZOMBIE_HAIR, str(z["hair"]))
		for slot: String in z["wear"].keys():
			assert_false(Wardrobe.def(str(z["wear"][slot]["g"])).is_empty(), slot)
	assert_eq(sexes.size(), 2)


func test_only_sneakers_high_tops_and_work_boots_are_left() -> void:
	# Act
	var feet := Wardrobe.choices("feet")

	# Assert
	assert_eq(feet, ["sneakers", "high_tops", "work_boots"])


func test_an_old_save_with_a_cut_shoe_wears_the_shoe_that_replaced_it() -> void:
	# Arrange: a look saved before the cut, wearing combat boots and flip-flops
	var saved := {"sex": "m", "wear": {"feet": {"g": "combat_boots", "c": ["#2e2e2c", "#1a1a1a"]}}}

	# Act
	var app := Appearance.from_save(saved)
	var shells := Wardrobe.shells(app)

	# Assert
	assert_eq(app["wear"]["feet"]["g"], "work_boots")
	assert_eq(app["wear"]["feet"]["c"], ["#2e2e2c", "#1a1a1a"], "its colours are kept")
	assert_false(shells.is_empty(), "the boots are still drawn")
	assert_eq(Wardrobe.resolve("flip_flops"), "sneakers")
	assert_eq(Wardrobe.resolve("tshirt"), "tshirt", "pieces that were not cut stay as they are")


func test_shoes_offer_a_free_colour_and_sole_palette() -> void:
	# Act
	var pal := Wardrobe.palette("feet")

	# Assert
	assert_true((pal.get("main", []) as Array).size() >= 12, "many shoe colours")
	assert_true((pal.get("second", []) as Array).size() >= 4, "several sole colours")
	assert_true(Wardrobe.palette("torso").is_empty(), "other clothes keep their colour sets")
