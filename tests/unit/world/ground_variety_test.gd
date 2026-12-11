extends "res://tests/framework/test_case.gd"
## Ground variety: the paved ground of shop lots differs between areas
## instead of the same sidewalk everywhere, and plain concrete/sidewalk tiles
## no longer carry a dark joint on every 1 m tile edge (the dashed grid).
## Written without referencing GroundStyle so it also runs on older code.

const SEED := 12345
## Families that are roads or car parks, not the lot's own paving.
const NOT_PAVING := ["asphalt", "asphalt_crack", "asphalt_line", "parking", "parking_line"]


## Floor family of a tile name: "pavers_red_2" -> "pavers_red", "concrete_jnw" -> "concrete".
func _family(name: String) -> String:
	var parts := name.rsplit("_", true, 1)
	if parts.size() == 2 and (parts[1].is_valid_int() or parts[1].begins_with("j")):
		return parts[0]
	return name


## Count of each paving family on the open commercial ground of a sector.
func _pavings(c: MapCanvas) -> Dictionary:
	var out := {}
	for y in c.h:
		for x in c.w:
			var i := c.idx(x, y)
			if c.building[i] != 0 or c.zone[i] != WorldData.Zone.COMMERCIAL:
				continue
			var fam := _family(c.palette_floor[c.floor[i]])
			if fam in NOT_PAVING:
				continue
			out[fam] = int(out.get(fam, 0)) + 1
	return out


func _dominant(counts: Dictionary) -> String:
	var best := ""
	for k: String in counts.keys():
		if best == "" or int(counts[k]) > int(counts[best]):
			best = k
	return best


func _downtown_sectors(limit: int) -> Array:
	var out: Array = []
	for y in range(112, 148):
		for x in range(112, 148):
			var k := Vector2i(x, y)
			if SectorGen.district(k, SEED) == "downtown":
				out.append(k)
				if out.size() >= limit:
					return out
	return out


func test_downtown_sectors_use_several_pavings() -> void:
	# Arrange
	var keys := _downtown_sectors(8)
	assert_gt(keys.size(), 3, "enough downtown sectors near the town")
	# Act
	var union := {}
	var dominants := {}
	for k: Vector2i in keys:
		var counts := _pavings(SectorGen.new().generate_sector(k, SEED))
		for f: String in counts.keys():
			union[f] = true
		dominants[_dominant(counts)] = true
	# Assert
	assert_gt(union.size(), 4.0, "paving families over downtown: %s" % [union.keys()])
	assert_gt(dominants.size(), 2.0, "main paving differs between downtown sectors: %s" % [dominants.keys()])


## Mean luminance of the diamond's rim (its outermost logical pixel) over the
## mean of the whole diamond. A floor frame is the 64x32 diamond plus a gutter
## (floors.json "frame_size", "diamond"), stored Data.hd_meta "scale" times
## larger; the diamond is found by geometry, not by alpha (frames are opaque).
func _rim_ratio(img: Image, frame: int) -> float:
	var sc := int(Data.hd_meta.get("scale", 1))
	var fs: Array = Data.floors_meta.get("frame_size", [64, 32])
	var dm: Array = Data.floors_meta.get("diamond", [0, 0, 64, 32])
	var cols := int(Data.floors_meta.get("columns", 8))
	var fw := int(fs[0]) * sc
	var fh := int(fs[1]) * sc
	var ox := (frame % cols) * fw
	var oy := (frame / cols) * fh
	var rim := 0.0
	var nrim := 0
	var all := 0.0
	var nall := 0
	for y in fh:
		for x in fw:
			if not _in_diamond(x, y, sc, dm):
				continue
			var c := img.get_pixel(ox + x, oy + y)
			var lum := c.r * 0.3 + c.g * 0.55 + c.b * 0.15
			all += lum
			nall += 1
			var edge := false
			for d: Vector2i in [Vector2i(sc, 0), Vector2i(-sc, 0), Vector2i(0, sc), Vector2i(0, -sc)]:
				if not _in_diamond(x + d.x, y + d.y, sc, dm):
					edge = true
			if edge:
				rim += lum
				nrim += 1
	return (rim / maxf(nrim, 1)) / maxf(all / maxf(nall, 1), 0.001)


## Whether texel (x, y) of a floor frame lies inside its diamond.
func _in_diamond(x: int, y: int, sc: int, dm: Array) -> bool:
	var sx := (x + 0.5) / sc - float(dm[0]) - 32.0
	var sy := (y + 0.5) / sc - float(dm[1])
	var tx := (sx / 32.0 + sy / 16.0) * 0.5
	var ty := (sy / 16.0 - sx / 32.0) * 0.5
	return tx >= 0.0 and tx < 1.0 and ty >= 0.0 and ty < 1.0


func test_plain_concrete_and_sidewalk_tiles_have_no_edge_joints() -> void:
	# Arrange
	var img := Image.load_from_file(ProjectSettings.globalize_path("res://assets/sprites/env/floors.png"))
	var frames: Dictionary = Data.floors_meta.get("frames", {})
	var checked := 0
	# Act / Assert
	for name in ["concrete_0", "concrete_1", "sidewalk_0", "sidewalk_1"]:
		assert_true(frames.has(name), "floor %s exists" % name)
		if not frames.has(name):
			continue
		var ratio := _rim_ratio(img, int(frames[name]))
		assert_gt(ratio, 0.93, "%s rim/mean luminance %.2f: no dark joint on every tile edge" % [name, ratio])
		checked += 1
	assert_eq(checked, 4)
