extends "res://tests/framework/test_case.gd"
## GroundStyle: every floor a district palette can lay exists in the floor
## atlas, joints only fall on the slab grid, worn variants are rare, areas
## pick different pavings, and the new floors get the right map colour.


func test_every_palette_floor_exists_in_the_atlas() -> void:
	# Arrange
	var frames: Dictionary = Data.floors_meta.get("frames", {})
	var missing: Array = []
	# Act
	for d: String in GroundStyle.PALETTES.keys():
		var pal: Dictionary = GroundStyle.PALETTES[d]
		for role: String in pal.keys():
			for opt: Array in pal[role]:
				for n in GroundStyle.names_of(opt):
					if not frames.has(n):
						missing.append("%s/%s: %s" % [d, role, n])
	# Assert
	assert_eq(missing, [], "floors missing from floors.json")


func test_every_district_palette_has_all_roles() -> void:
	for d: String in GroundStyle.PALETTES.keys():
		for role in ["walk", "plaza", "yard", "shoulder", "lawn"]:
			assert_true((GroundStyle.PALETTES[d] as Dictionary).has(role), "%s has role %s" % [d, role])


func test_joint_tiles_fall_only_on_the_slab_grid() -> void:
	# Arrange
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var opt := ["concrete", 4, 4]
	# Act / Assert
	for y in 12:
		for x in 12:
			var n := GroundStyle.tile(opt, x, y, rng)
			var on_grid := x % 4 == 0 or y % 4 == 0
			assert_eq(n.begins_with("concrete_j"), on_grid, "tile %d,%d -> %s" % [x, y, n])
	assert_eq(GroundStyle.tile(opt, 4, 8, rng), "concrete_jnw")
	assert_eq(GroundStyle.tile(opt, 4, 9, rng), "concrete_jw")
	assert_eq(GroundStyle.tile(opt, 5, 8, rng), "concrete_jn")


func test_worn_last_variant_is_rare() -> void:
	# Arrange
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var worn := 0
	# Act
	for i in 2000:
		if GroundStyle.tile(["sidewalk", 3], 1, 1, rng) == "sidewalk_2":
			worn += 1
	# Assert
	assert_gt(worn, 40.0, "worn variant still appears")
	assert_lt(worn, 2000 * 0.12, "worn variant is rare (%d of 2000)" % worn)


func test_areas_pick_different_plazas_deterministically() -> void:
	# Arrange
	var fams := {}
	# Act
	for i in 30:
		var h := hash(Vector3i(100 + i, 120, 12345))
		var a := GroundStyle.for_area("downtown", h)
		var b := GroundStyle.for_area("downtown", h)
		assert_eq(a, b, "same key, same style")
		fams[str((a["plaza"] as Array)[0])] = true
	# Assert
	assert_gt(fams.size(), 3.0, "downtown plazas seen: %s" % [fams.keys()])


func test_unknown_districts_fall_back_to_rural_ground() -> void:
	var pal := GroundStyle.palette("forest")
	assert_eq(pal, GroundStyle.PALETTES["rural"])


func test_soft_ground_is_natural_only() -> void:
	for n in ["grass_0", "lawn_1", "clay_0", "dirt_1", "forest_floor_0", "soil_tilled_0", "mud_0"]:
		assert_true(GroundStyle.is_soft(n), n + " is soft")
	for n in ["pavers_red_0", "concrete_0", "mosaic_wave_1", "sidewalk_jn", "floor_stone_0", "gravel_0"]:
		assert_false(GroundStyle.is_soft(n), n + " is not soft")


func test_new_floors_get_map_colours() -> void:
	# Arrange
	var w := WorldData.new()
	# Act / Assert
	for n in ["pavers_red_0", "mosaic_wave_1", "cobble_2", "slab_light_0", "hex_pavers_1", "terracotta_0", "basket_brick_0"]:
		assert_eq(w.map_class(w.floor_id(n), 0, 0), WorldData.MapClass.SIDEWALK, n)
	assert_eq(w.map_class(w.floor_id("clay_0"), 0, 0), WorldData.MapClass.DIRT, "clay")
	assert_eq(w.map_class(w.floor_id("lawn_0"), 0, 0), WorldData.MapClass.GRASS, "lawn")
	assert_eq(w.map_class(w.floor_id("concrete_stained_jn"), 0, 0), WorldData.MapClass.PAVED, "stained concrete")
	assert_eq(w.map_class(w.floor_id("floor_stone_0"), 0, 0), WorldData.MapClass.PAVED, "built stone floor")
