extends "res://tests/framework/test_case.gd"
## BuildingGen.PROP_FOOT, the area the map gives a prop, matches the area its
## art is drawn for (props.json, frames[0].foot, at rotation 0). A smaller
## table entry lets the player walk through half a stall and stacks two
## benches on one tile; a bigger one blocks empty ground.


func test_every_prop_footprint_matches_its_art() -> void:
	# Arrange
	var wrong := {}
	# Act
	for id: String in Data.props_meta:
		var frames: Array = (Data.props_meta[id] as Dictionary).get("frames", [])
		if frames.is_empty():
			continue
		var art: Array = (frames[0] as Dictionary).get("foot", [1, 1])
		var table: Array = BuildingGen.PROP_FOOT.get(id, [1, 1])
		if int(art[0]) != int(table[0]) or int(art[1]) != int(table[1]):
			wrong[id] = "art %s, table %s" % [art, table]
	# Assert
	assert_eq(wrong, {}, "prop footprints that differ from the art")
