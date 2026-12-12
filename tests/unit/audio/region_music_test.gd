extends "res://tests/framework/test_case.gd"
## RegionMusic: each Brazilian region plays its own tracks when they exist,
## and falls back to the usual score when they are missing or outside the
## regions.

const ALL := {"br_samba": "x", "br_forro": "x", "br_bossa": "x", "br_axe": "x", "br_tensao": "x"}


func test_every_region_role_lists_day_tracks() -> void:
	# Arrange
	var regions: Dictionary = Data.bal("music.regions", {})
	var roles: Array = BrRegions.BAIRRO_ROLES.duplicate()
	roles.append(BrRegions.ORLA)
	var missing: Array = []
	# Act
	for role: String in roles:
		if (regions.get(role, {}).get("day", []) as Array).is_empty():
			missing.append(role)
	# Assert
	assert_eq(missing, [], "region roles without day music")


func test_region_picks_its_own_tracks() -> void:
	# Arrange
	var day: Array = Data.bal("music.regions", {})["carnaval"]["day"]
	# Act
	var first := RegionMusic.pick("carnaval", false, 0.0, ALL, "explore_day")
	var last := RegionMusic.pick("carnaval", false, 0.999, ALL, "explore_day")
	# Assert
	assert_eq(first, str(day[0]), "lowest roll takes the first track")
	assert_eq(last, str(day[day.size() - 1]), "highest roll takes the last track")


func test_outside_regions_and_missing_tracks_fall_back() -> void:
	# Arrange
	var none := {}
	# Act
	var outside := RegionMusic.pick("", false, 0.5, ALL, "explore_day")
	var missing := RegionMusic.pick("favela", false, 0.5, none, "explore_day")
	var empty_night := RegionMusic.pick("favela", true, 0.5, ALL, "explore_night")
	var chase_out := RegionMusic.tension("", ALL, "tension_loop")
	var chase_missing := RegionMusic.tension("favela", none, "tension_loop")
	# Assert
	assert_eq(outside, "explore_day", "outside the regions")
	assert_eq(missing, "explore_day", "region tracks not in the manifest")
	assert_eq(empty_night, "explore_night", "a region with no night list")
	assert_eq(chase_out, "tension_loop", "chase outside the regions")
	assert_eq(chase_missing, "tension_loop", "chase track not in the manifest")


func test_region_chase_and_beach_ambient() -> void:
	# Arrange
	var amb := {"beach": "x", "day": "x"}
	# Act
	var chase := RegionMusic.tension("carnaval", ALL, "tension_loop")
	var beach := RegionMusic.ambient(BrRegions.ORLA, amb, "day")
	var favela := RegionMusic.ambient("favela", amb, "day")
	var no_beach := RegionMusic.ambient(BrRegions.ORLA, {"day": "x"}, "day")
	# Assert
	assert_eq(chase, str(Data.bal("music.tension", "")), "regions share the chase track")
	assert_eq(beach, "beach", "waves on the beach")
	assert_eq(favela, "day", "no special ambient in the favela")
	assert_eq(no_beach, "day", "beach loop missing from the manifest")
