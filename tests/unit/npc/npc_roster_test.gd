extends "res://tests/framework/test_case.gd"
## Safe-zone survivors (v0.5): each safe zone gets one survivor per role,
## named from the data pools, living in the quadrant its role belongs to;
## the roster depends only on the world seed and survives a save.


func test_each_safe_zone_has_one_survivor_per_role() -> void:
	var r := NpcSystem.roster(1234)
	var roles: Array = Data.npcs["role_order"]
	assert_eq(r.size(), SectorGen.SAFE_ZONE_BLOCKS.size() * roles.size())
	var ids := {}
	for n: Dictionary in r:
		ids[str(n["id"])] = true
		assert_true(str(n["role"]) in roles)
	assert_eq(ids.size(), r.size(), "ids are unique")


func test_names_come_from_the_pools_and_match_the_gender() -> void:
	var pools: Dictionary = Data.npcs["names"]
	for n: Dictionary in NpcSystem.roster(99):
		var parts := str(n["name"]).split(" ")
		assert_true(parts[0] in (pools[str(n["g"])] as Array), str(n["name"]))
		assert_true(parts[1] in (pools["last"] as Array), str(n["name"]))


func test_roster_depends_only_on_the_seed() -> void:
	var a := NpcSystem.roster(5)
	var b := NpcSystem.roster(5)
	var c := NpcSystem.roster(6)
	var names_a := a.map(func(n: Dictionary) -> String: return str(n["name"]))
	assert_eq(names_a, b.map(func(n: Dictionary) -> String: return str(n["name"])))
	assert_true(names_a != c.map(func(n: Dictionary) -> String: return str(n["name"])), "another world, other people")


func test_roles_live_in_their_quadrant_of_the_safe_zone() -> void:
	# Zone 0's gate faces east: the headquarters is the north-east sector,
	# the market the south-west one. Zone 1 is mirrored.
	var b0: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[0]
	var b1: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[1]
	assert_eq(NpcSystem.quadrant_sector(0, "hq"), b0 + Vector2i(1, 0))
	assert_eq(NpcSystem.quadrant_sector(0, "market"), b0 + Vector2i(0, 1))
	assert_eq(NpcSystem.quadrant_sector(1, "hq"), b1 + Vector2i(0, 0))
	assert_eq(NpcSystem.quadrant_sector(1, "depot"), b1 + Vector2i(0, 1))
	assert_eq(NpcSystem.quadrant_sector(1, "camp"), b1 + Vector2i(1, 0))
	for n: Dictionary in NpcSystem.roster(1):
		var role: Dictionary = Data.npcs["roles"][str(n["role"])]
		assert_eq(Vector2i(int(n["home"][0]), int(n["home"][1])), NpcSystem.quadrant_sector(int(n["zone"]), str(role["quadrant"])))


func test_survivors_survive_a_save() -> void:
	var a := NpcSystem.new()
	a.npcs = NpcSystem.roster(77)
	var n0: Dictionary = a.npcs[0]
	n0["pos"] = [12.5, 40.5]
	n0["stock"] = [Items.make("bandage", 3)]
	n0["mission"] = {"type": "kill", "n": 9, "accepted": true, "start": 4, "reward": []}
	n0["done"] = 2
	var b := NpcSystem.new()
	b.from_save(JSON.parse_string(JSON.stringify(a.to_save())))
	var m0: Dictionary = b.npcs[0]
	assert_eq(str(m0["name"]), str(n0["name"]))
	assert_eq(Vector2(float(m0["pos"][0]), float(m0["pos"][1])), Vector2(12.5, 40.5))
	assert_eq(int((m0["stock"] as Array)[0]["n"]), 3)
	assert_eq(int(m0["mission"]["n"]), 9)
	assert_eq(int(m0["done"]), 2)
	a.free()
	b.free()


func test_old_saves_without_survivors_get_a_fresh_roster() -> void:
	var s := NpcSystem.new()
	s.from_save({}, 77)
	assert_eq(s.npcs.size(), NpcSystem.roster(77).size())
	s.free()
