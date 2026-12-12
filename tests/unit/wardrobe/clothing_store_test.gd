extends "res://tests/framework/test_case.gd"
## Clothing stores stock the pieces drawn from the player's sketches
## (wardrobe.json "finds"): racks of clothes, shelves of shoes and stands of
## accessories, every found piece named after its design, accessories worn
## in their own equipment slots.

const STORE_TABLES := ["clothing_rack", "shoe_rack", "accessory_rack", "clothing_storage"]
const SEED := 12345


func _roll_all(tables: Array, salts: int) -> Array:
	var ls := LootSystem.new(77, 1.0)
	var out: Array = []
	for t in tables:
		for s in salts:
			out.append_array(ls.roll_table(str(t), s, 0.0))
	return out


func test_every_find_is_a_known_piece_of_that_item() -> void:
	var finds: Dictionary = Data.wardrobe.get("finds", {})
	assert_true(finds.size() >= 30, "finds for clothes and accessories")
	var n := 0
	for iid: String in finds:
		assert_true(Data.items.has(iid), "item " + iid)
		for g in finds[iid]:
			assert_eq(str(Wardrobe.def(str(g)).get("item", "")), iid, "%s belongs to %s" % [g, iid])
			n += 1
	var found_acc := 0
	for aid: String in Data.wardrobe["accessories"]:
		if (Data.wardrobe["accessories"][aid] as Dictionary).has("item"):
			found_acc += 1
	# 34 accessories from the sketches + 14 carnival pieces (v0.9)
	assert_eq(found_acc, 48, "48 accessories are found as items")
	assert_eq(n, Data.wardrobe["garments"].size() + found_acc, "every garment and every found accessory can be found")


func test_store_clothes_always_come_in_a_drawn_design() -> void:
	var items := _roll_all(STORE_TABLES, 60)
	var looks := {}
	var kinds := {}
	for it: Dictionary in items:
		var id := str(it["id"])
		if not Data.item(id).has("clothing") or Wardrobe.finds(id).is_empty():
			continue
		assert_true(it.has("look"), id + " has a look")
		var g := str(it["look"]["g"])
		assert_true(g in Wardrobe.finds(id), "%s look %s is one of its designs" % [id, g])
		assert_eq(Items.label(it), Data.l(Wardrobe.def(g)["name"]), "named after the design")
		looks[g] = true
		kinds[str(Wardrobe.def(g)["slot"])] = true
	assert_true(looks.size() >= 80, "many different designs (%d)" % looks.size())
	for slot in ["torso", "torso_outer", "legs", "feet", "head", "eyes", "neck", "vest"]:
		assert_true(kinds.has(slot), "the stores stock " + slot)


func test_plain_tables_keep_plain_clothes() -> void:
	for it: Dictionary in _roll_all(["fire_locker"], 40):
		assert_false(it.has("look"), "no designs outside stores and homes")


func test_a_styled_piece_keeps_its_name_and_does_not_stack_with_another() -> void:
	var plain := Items.make("hoodie")
	assert_eq(Items.label(plain), Data.item_name("hoodie"))
	var a := Items.make("tshirt")
	a["look"] = Wardrobe.entry(str(Wardrobe.finds("tshirt")[0]), 0)
	var b := Items.make("tshirt")
	b["look"] = Wardrobe.entry(str(Wardrobe.finds("tshirt")[1]), 0)
	assert_false(Items.can_stack(a, b), "two designs stay apart")
	var inv := Inventory.new([], 50.0)
	inv.add(a)
	inv.add(b)
	assert_eq(inv.items.size(), 2)


func test_accessories_are_worn_in_their_own_slots_and_show_on_the_body() -> void:
	var s := Survivor.new()
	s.create({"profession": "unemployed"})
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var want := {"eyewear": "eyes", "face_mask": "face", "earrings": "ears", "scarf": "neck",
		"necklace": "necklace", "light_vest": "vest", "belt_gear": "belt", "sun_hat": "head"}
	var worn := {}
	for iid: String in want:
		var it := Items.make(iid)
		LootSystem.style(it, r)
		assert_eq(Items.wear_slot(iid), want[iid], iid + " slot")
		assert_true(s.equip_item(it), "wear " + iid)
		worn[want[iid]] = str(it["look"]["g"])
	for slot: String in worn:
		assert_false((s.equip[slot] as Dictionary).is_empty(), slot + " filled at the same time")
	var wear: Dictionary = s.sprite_appearance()["wear"]
	for slot: String in worn:
		assert_eq(str(wear[slot]["g"]), worn[slot], "%s shows %s" % [slot, worn[slot]])
	var warm := s.insulation()
	s.unequip("neck")
	assert_true(s.insulation() < warm, "a scarf keeps you warm")
	s.unequip("eyes")
	var after: Dictionary = s.sprite_appearance()["wear"]
	assert_true(not after.has("eyes") or str(after["eyes"]["g"]) != worn["eyes"], "glasses come off")


func test_a_clothing_store_has_clothes_accessories_and_shoes() -> void:
	var found := 0
	for y in range(118, 140):
		for x in range(118, 140):
			var k := Vector2i(x, y)
			if SectorGen.is_town(k) or SectorGen.district(k, SEED) != "downtown":
				continue
			var c := SectorGen.new().generate_sector(k, SEED)
			for b: Dictionary in c.buildings:
				if str(b["type"]) != "clothing" or b.has("level"):
					continue
				var rr: Array = b["rect"]
				var rect := Rect2i(int(rr[0]), int(rr[1]), int(rr[2]), int(rr[3]))
				var tables := {}
				for o: Dictionary in c.objects.values():
					if o.has("cont") and rect.has_point(Vector2i(int(o["x"]), int(o["y"]))):
						tables[str(o["cont"]["loot"])] = true
				for t in ["clothing_rack", "accessory_rack", "shoe_rack"]:
					assert_true(tables.has(t), "store in %s stocks %s" % [k, t])
				found += 1
			if found >= 4:
				return
	assert_true(found >= 1, "a clothing store downtown")
