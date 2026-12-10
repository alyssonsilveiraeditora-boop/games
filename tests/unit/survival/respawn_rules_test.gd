extends "res://tests/framework/test_case.gd"
## Respawn rules (src/systems/respawn.gd): death mode parsing, stripping the
## inventory, and the full reset of health and needs on respawn.


func _survivor_with_stuff() -> Survivor:
	var s := Survivor.new()
	s.main.add(Items.make("chips", 2))
	s.main.add(Items.make("bandage", 1))
	var bag := Items.make("backpack_school")
	s.equip_item(bag)
	var b := s.bag()
	if b != null:
		b.add(Items.make("canned_beans", 1))
	s.equip["primary"] = Items.make("kitchen_knife")
	return s


func test_missing_or_unknown_death_mode_is_permadeath() -> void:
	assert_eq(Respawn.mode_of({}), "permadeath")
	assert_eq(Respawn.mode_of({"death_mode": "nonsense"}), "permadeath")
	assert_false(Respawn.enabled({}))


func test_every_listed_death_mode_is_known() -> void:
	var doc: Dictionary = Data._read_json("res://assets/data/modes.json", true)
	var ids: Array = []
	for dm: Dictionary in doc.get("death_modes", []):
		ids.append(str(dm.get("id", "")))
		assert_eq(Respawn.mode_of({"death_mode": str(dm["id"])}), str(dm["id"]))
	assert_eq(ids, Respawn.MODES)


func test_respawn_modes_are_enabled() -> void:
	for m in ["keep", "drop", "lose"]:
		assert_true(Respawn.enabled({"death_mode": m}), m)


func test_every_fixed_mode_defaults_to_permadeath() -> void:
	for id: String in Data.modes.keys():
		var opts: Dictionary = (Data.modes[id] as Dictionary).get("options", {})
		assert_eq(Respawn.mode_of(opts), "permadeath", id)


func test_sofa_is_not_a_bed() -> void:
	assert_false(Respawn.is_bed("sofa"))
	assert_true(Respawn.is_bed("bed_single"))
	assert_true(Respawn.is_bed("bed_built"))


func test_strip_takes_worn_held_and_carried_items() -> void:
	var s := _survivor_with_stuff()
	var items := Respawn.strip(s)
	assert_true(s.main.items.is_empty(), "main inventory emptied")
	for slot: String in s.equip.keys():
		assert_true((s.equip[slot] as Dictionary).is_empty(), slot + " emptied")
	var ids: Array = []
	for it: Dictionary in items:
		ids.append(str(it["id"]))
	for want in ["chips", "bandage", "backpack_school", "kitchen_knife"]:
		assert_true(want in ids, want + " taken")


func test_strip_keeps_bag_contents_inside_the_bag() -> void:
	var s := _survivor_with_stuff()
	var items := Respawn.strip(s)
	var bag: Dictionary = {}
	for it: Dictionary in items:
		if str(it["id"]) == "backpack_school":
			bag = it
	assert_false(bag.is_empty())
	var inner: Array = (bag.get("inv", {}) as Dictionary).get("items", []) if bag.get("inv") is Dictionary else bag.get("inv", [])
	var found := false
	for it: Dictionary in inner:
		if str(it["id"]) == "canned_beans":
			found = true
	assert_true(found, "beans stay in the bag")


func test_revive_heals_and_cures() -> void:
	var s := Survivor.new()
	s.body.inflict("neck", "bite", 1.0, 30.0, 1.0)
	s.body.inflict("arm_l", "laceration", 1.0, 20.0, 0.0)
	s.body.zombie_infection = 0.8
	s.body.infected = true
	s.body.sickness = 0.5
	s.body.health = 3.0
	s.survival.hunger = 95.0
	s.survival.thirst = 97.0
	s.survival.body_temp = 33.0
	s.survival.wetness = 80.0
	Respawn.revive(s)
	assert_near(s.body.health, 100.0)
	assert_eq(s.body.zombie_infection, 0.0)
	assert_false(s.body.infected)
	assert_eq(s.body.sickness, 0.0)
	for p: String in s.body.wounds.keys():
		assert_true((s.body.wounds[p] as Array).is_empty(), p + " has no wounds")
	assert_near(s.survival.hunger, float(Data.bal("respawn.hunger", 20.0)))
	assert_near(s.survival.thirst, float(Data.bal("respawn.thirst", 20.0)))
	assert_near(s.survival.body_temp, 37.0)
	assert_eq(s.survival.wetness, 0.0)
	assert_false(s.body.is_dead())


func test_revive_keeps_trait_multipliers_and_weight() -> void:
	var s := Survivor.new()
	s.body.healing_rate = 1.4
	s.survival.weight = 64.0
	Respawn.revive(s)
	assert_near(s.body.healing_rate, 1.4)
	assert_near(s.survival.weight, 64.0)


func test_spawn_bed_and_death_spot_survive_a_save() -> void:
	var s := Survivor.new()
	s.spawn_bed = {"x": 10, "y": 12, "type": "bed_single", "map": [10.0, 12.0]}
	s.death_spot = {"x": 3, "y": 4, "map": [3.0, 4.0]}
	var t := Survivor.new()
	t.from_dict(s.to_dict())
	assert_eq(int(t.spawn_bed["x"]), 10)
	assert_eq(int(t.death_spot["y"]), 4)


func test_old_saves_have_no_spawn_bed() -> void:
	var s := Survivor.new()
	var d := s.to_dict()
	d.erase("spawn_bed")
	d.erase("death_spot")
	var t := Survivor.new()
	t.from_dict(d)
	assert_true(t.spawn_bed.is_empty())
	assert_true(t.death_spot.is_empty())
