extends "res://tests/framework/test_case.gd"
## Every floor, wall, roof, prop, decal and car the Brazilian regions place
## has art. A missing name is no error in the game: the floor falls back to
## grass, a wall or prop is simply not drawn and a decal is skipped. So this
## test generates the first bairro and both beaches and looks every name up in
## the shipped atlases.

const SEEDS := [12345, 777]


func _sectors() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in BrRegions.SIZE:
		for x in BrRegions.SIZE:
			out.append(BrRegions.FIRST + Vector2i(x, y))
	out.append(Vector2i(1, 120))                        # west beach
	out.append(Vector2i(WorldData.SECTORS - 2, 126))    # east beach
	return out


func _canvases() -> Array:
	var out: Array = []
	for s: int in SEEDS:
		for k in _sectors():
			out.append([s, k, SectorGen.new().generate_sector(k, s)])
	return out


## The frame names [method WorldRenderer.edge_frames] asks for, without the
## door leaves and barricades (those come from the existing door styles).
func _edge_names(mat: String, kind: int, o: String) -> Array:
	match kind:
		MapCanvas.Kind.WALL:
			return ["%s_%s_plain" % [mat, o]]
		MapCanvas.Kind.WINDOW:
			return ["%s_%s_window" % [mat, o]]
		MapCanvas.Kind.DOOR, MapCanvas.Kind.DOORWAY:
			return ["%s_%s_door_frame" % [mat, o]]
		MapCanvas.Kind.FENCE:
			return ["%s_%s" % [mat, o]]
	return []


func test_every_region_floor_has_a_frame() -> void:
	# Arrange
	var frames: Dictionary = Data.floors_meta.get("frames", {})
	var missing := {}
	# Act
	for row: Array in _canvases():
		var c: MapCanvas = row[2]
		for name: String in c.palette_floor:
			if name == "" or name == PocketGen.VOID:
				continue
			if not frames.has(name) and not frames.has(name.rsplit("_", true, 1)[0] + "_0"):
				missing[name] = "%s seed %d" % [row[1], row[0]]
	# Assert
	assert_eq(missing, {}, "floor names without a frame (they would draw as grass)")


func test_every_region_wall_has_a_frame() -> void:
	# Arrange
	var frames: Dictionary = Data.walls_meta.get("frames", {})
	var missing := {}
	# Act
	for row: Array in _canvases():
		var c: MapCanvas = row[2]
		for i in c.edge_n.size():
			for pair: Array in [[c.edge_n[i], "n"], [c.edge_w[i], "w"]]:
				var v := int(pair[0])
				if (v & 0xFF) == 0:
					continue
				var mat := c.palette_wall[v & 0xFF].trim_suffix("_built")
				for name: String in _edge_names(mat, (v >> 8) & 0xF, str(pair[1])):
					if not frames.has(WorldRenderer.wall_frame_name(name)):
						missing[name] = "%s seed %d" % [row[1], row[0]]
	# Assert
	assert_eq(missing, {}, "wall frames that would not be drawn")


func test_every_region_roof_and_prop_has_art() -> void:
	# Arrange
	var roofs: Dictionary = Data.roofs_meta.get("frames", {})
	var missing := {}
	# Act
	for row: Array in _canvases():
		var c: MapCanvas = row[2]
		for name: String in c.palette_roof:
			if name != "" and not roofs.has(name):
				missing["roof " + name] = str(row[1])
		for o: Dictionary in c.objects.values():
			if not Data.props_meta.has(str(o["type"])):
				missing["prop " + str(o["type"])] = str(row[1])
	# Assert
	assert_eq(missing, {}, "roofs and props without art")


func test_every_region_decal_is_loaded_by_the_renderer() -> void:
	# Arrange
	var paths := WorldRenderer.decal_paths()
	var missing := {}
	var seen := 0
	# Act
	for row: Array in _canvases():
		var c: MapCanvas = row[2]
		for arr: Array in c.decals.values():
			for d: Array in arr:
				var key := "%s_%d" % [d[0], int(d[1])]
				seen += 1
				if not paths.has(key) or not ResourceLoader.exists(str(paths[key])):
					missing[key] = str(row[1])
	# Assert
	assert_true(seen > 100, "the carnival streets are strewn with confetti (%d decals)" % seen)
	assert_eq(missing, {}, "decals the renderer would skip")


func test_every_region_vehicle_has_a_model() -> void:
	# Arrange
	var models: Dictionary = Data.vehicles_meta.get("models", {})
	var missing := {}
	# Act
	for row: Array in _canvases():
		var c: MapCanvas = row[2]
		for v: Dictionary in c.vehicles:
			if not models.has(str(v.get("model", ""))):
				missing[str(v.get("model", ""))] = str(row[1])
	# Assert
	assert_eq(missing, {}, "vehicle models without sprites")
