extends "res://tests/framework/test_case.gd"
## v0.9 botijão de gás (BrItems): blast damage falls off with distance, one
## cylinder sets off the others near it (chain reaction), cylinders lying on
## the floor are found around a point and along a shot, and only real
## gunshots (not the quiet slingshot or crossbow) set one off.

const K := Vector2i(10, 10)
const O := Vector2i(640, 640)


func _world() -> WorldData:
	var w := WorldData.new()
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), "grass_0")
	var recs := w.stamp(c, K * WorldData.SECTOR)
	w.insert_sector(recs[K])
	return w


func test_blast_is_full_near_the_cylinder_and_fades_to_nothing_at_the_radius() -> void:
	assert_near(BrItems.blast_falloff(0.0, 5.0, 1.2), 1.0, 0.0001, "at the cylinder")
	assert_near(BrItems.blast_falloff(1.2, 5.0, 1.2), 1.0, 0.0001, "edge of the inner circle")
	assert_near(BrItems.blast_falloff(3.1, 5.0, 1.2), 0.5, 0.0001, "half way out")
	assert_near(BrItems.blast_falloff(5.0, 5.0, 1.2), 0.0, 0.0001, "at the radius")
	assert_near(BrItems.blast_falloff(9.0, 5.0, 1.2), 0.0, 0.0001, "beyond it")
	var last := 2.0
	for i in 26:
		var k := BrItems.blast_falloff(i * 0.2, 5.0, 1.2)
		assert_true(k <= last, "never grows with distance (%.1f tiles)" % (i * 0.2))
		last = k


func test_blast_damage_kills_zombies_close_by_and_only_scratches_far_ones() -> void:
	var dmg := float(Data.bal("br_items.botijao.damage", 0.0))
	var radius := float(Data.bal("br_items.botijao.radius", 0.0))
	assert_gt(dmg, 0.0, "balance br_items.botijao.damage is set")
	assert_gt(radius, 0.0, "balance br_items.botijao.radius is set")
	var hp := Zombie.new().hp
	assert_true(BrItems.blast_damage(1.0, dmg) >= hp, "a zombie one tile away dies")
	assert_true(BrItems.blast_damage(radius * 0.5, dmg) >= hp, "half the radius still kills")
	assert_lt(BrItems.blast_damage(radius - 0.3, dmg), hp, "at the edge it survives")
	assert_near(BrItems.blast_damage(radius + 1.0, dmg), 0.0, 0.0001, "outside: no damage")
	var player := float(Data.bal("br_items.botijao.player_damage", 0.0))
	assert_gt(player, 30.0, "standing on a blowing cylinder hurts badly")
	assert_lt(player, 100.0, "but a full-health player can survive it")


func test_one_cylinder_sets_off_the_others_within_reach_one_after_another() -> void:
	var others: Array = [Vector2(3, 0), Vector2(6, 0), Vector2(20, 0), Vector2(2, 2)]
	assert_eq(BrItems.chain_order(Vector2.ZERO, others, 3.5), [0, 3, 1],
		"the two near ones, then the one next to the first; the far one stays")
	assert_eq(BrItems.chain_order(Vector2.ZERO, others, 1.0), [], "none close enough")
	var r := float(Data.bal("br_items.botijao.chain_radius", 0.0))
	assert_gt(r, 1.0, "balance chain_radius: cylinders side by side chain")
	assert_lt(r, float(Data.bal("br_items.botijao.radius", 0.0)), "the chain reaches less than the blast")


func test_cylinders_on_the_floor_are_found_around_a_point_and_along_a_shot() -> void:
	var w := _world()
	var t := O + Vector2i(5, 5)
	var cyl := Items.make(BrItems.CYLINDER)
	w.drop_item(t.x, t.y, cyl)
	w.drop_item(t.x + 1, t.y, Items.make("stone"))
	var gone := Items.make(BrItems.CYLINDER)
	gone["boom"] = true
	w.drop_item(t.x, t.y + 3, gone)
	var near := BrItems.cylinders_near(w, Vector2(t) + Vector2(0.5, 0.5), 2.0)
	assert_eq(near.size(), 1, "one cylinder near; the stone is not one")
	assert_true(is_same((near[0] as Dictionary)["item"], cyl), "it is that cylinder")
	assert_eq(BrItems.cylinders_near(w, Vector2(t) + Vector2(0.5, 3.5), 0.8).size(), 0,
		"a cylinder already blowing up is left out")
	var from := Vector2(t.x - 3.0, t.y + 0.5)
	var hit := BrItems.cylinder_on_ray(w, from, Vector2(1, 0), 10.0)
	assert_false(hit.is_empty(), "a shot along the row crosses it")
	assert_eq(hit.get("tile"), t, "at its tile")
	assert_near(float(hit.get("t", 0.0)), 3.5, 0.01, "3.5 tiles from the muzzle")
	assert_true(BrItems.cylinder_on_ray(w, from, Vector2(0, 1), 10.0).is_empty(), "a shot the other way misses it")
	assert_true(BrItems.cylinder_on_ray(w, from, Vector2(1, 0), 2.0).is_empty(), "the shot stops short of it")


func test_only_real_gunshots_set_a_cylinder_off() -> void:
	assert_true(BrItems.shot_ignites(Data.item("pistol_9mm")), "pistol")
	assert_true(BrItems.shot_ignites(Data.item("shotgun_12")), "shotgun")
	assert_false(BrItems.shot_ignites(Data.item(BrItems.SLINGSHOT)), "a slingshot stone does not")
	assert_false(BrItems.shot_ignites(Data.item("crossbow")), "a crossbow bolt does not")
	assert_false(BrItems.shot_ignites(Data.item("bat")), "not a gun at all")
