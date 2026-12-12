extends Node
## Generates the whole Vale do Turvo, writes a top-down picture of it and
## checks every named place of the story map: inside the map, on a free tile
## and reachable on foot from the avenue (doors count as passable).
## Started by story_map_check.gd (a SceneTree script cannot use the autoloads).

const S := 64
const ZONE_COLORS := {0: Color(0.42, 0.55, 0.3), 1: Color(0.6, 0.62, 0.45), 2: Color(0.62, 0.6, 0.58),
	3: Color(0.5, 0.48, 0.45), 4: Color(0.66, 0.64, 0.6), 5: Color(0.55, 0.45, 0.28), 6: Color(0.2, 0.38, 0.2),
	7: Color(0.45, 0.6, 0.35), 8: Color(0.2, 0.4, 0.75), 9: Color(0.25, 0.25, 0.27)}


func _ready() -> void:
	var out := "res://production/qa/evidence/story_map_overview.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var sz: Array = StoryData.map_plan().get("size", [12, 12])
	var W := int(sz[0]) * S
	var H := int(sz[1]) * S
	var blk := PackedByteArray(); blk.resize(W * H)
	var en := PackedByteArray(); en.resize(W * H)
	var ew := PackedByteArray(); ew.resize(W * H)
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	var o := StoryData.origin_sector()
	var t0 := Time.get_ticks_msec()
	var locked_doors := 0
	for sy in int(sz[1]):
		for sx in int(sz[0]):
			var c := StoryMapGen.new().generate_sector(o + Vector2i(sx, sy), 1)
			for y in S:
				for x in S:
					var gx := sx * S + x
					var gy := sy * S + y
					var gi := gy * W + gx
					var i := c.idx(x, y)
					var water := c.zone[i] == MapCanvas.Zone.WATER
					blk[gi] = 1 if c.solid[i] != 0 or water else 0
					for pair: Array in [[MapCanvas.Side.N, en], [MapCanvas.Side.W, ew]]:
						if c.has_edge(pair[0], x, y):
							var k := c.edge_kind(pair[0], x, y)
							(pair[1] as PackedByteArray)[gi] = 0 if k in [MapCanvas.Kind.DOOR, MapCanvas.Kind.GATE, MapCanvas.Kind.DOORWAY] else 1
					var col: Color = ZONE_COLORS.get(int(c.zone[i]), Color.MAGENTA)
					if c.building[i] != 0:
						col = Color(0.78, 0.7, 0.55) if c.roof[i] != 0 else Color(0.7, 0.65, 0.6)
					if c.solid[i] != 0 and not water:
						col = col.darkened(0.45)
					if en[gi] != 0 or ew[gi] != 0:
						col = Color(0.12, 0.1, 0.1)
					img.set_pixel(gx, gy, col)
			for d: Dictionary in c.doors.values():
				if bool(d.get("locked", false)):
					locked_doors += 1
	print("story_map_check: generated %d sectors in %d ms, %d locked doors" % [int(sz[0]) * int(sz[1]), Time.get_ticks_msec() - t0, locked_doors])
	# Flood fill from the avenue.
	var start := _local(StoryData.place_pos("avenida_bloco"))
	var seen := PackedByteArray(); seen.resize(W * H)
	var stack: Array[int] = [start.y * W + start.x]
	seen[stack[0]] = 1
	while not stack.is_empty():
		var i: int = stack.pop_back()
		var x := i % W
		var y := i / W
		# North and west edges are stored on the tile itself; south and east
		# on the neighbour.
		if y > 0 and en[i] == 0:
			_visit(i - W, blk, seen, stack)
		if y + 1 < H and en[i + W] == 0:
			_visit(i + W, blk, seen, stack)
		if x > 0 and ew[i] == 0:
			_visit(i - 1, blk, seen, stack)
		if x + 1 < W and ew[i + 1] == 0:
			_visit(i + 1, blk, seen, stack)
	# Control: the middle of the river must not be reachable, or the fill
	# ignores water and the check proves nothing.
	var river := _local(Vector2(StoryData.tile_of([9, 6], [30, 30])))
	var bad := 0 if seen[river.y * W + river.x] == 0 else 1
	if bad > 0:
		print("story_map_check: CONTROL FAILED, the river is reachable")
	var ids: Array = StoryData.place_ids()
	for id: String in ids:
		var p := _local(StoryData.place_pos(id))
		var ok := false
		var rect := StoryData.place_rect(id)
		if rect.size != Vector2.ZERO:
			var r := Rect2i(_local(rect.position), Vector2i(rect.size))
			for yy in range(r.position.y, r.end.y):
				for xx in range(r.position.x, r.end.x):
					if xx >= 0 and yy >= 0 and xx < W and yy < H and seen[yy * W + xx] != 0:
						ok = true
		else:
			# A point place: its tile or one next to it reachable.
			for d in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = p + d
				if q.x >= 0 and q.y >= 0 and q.x < W and q.y < H and seen[q.y * W + q.x] != 0:
					ok = true
		if not ok:
			bad += 1
			print("story_map_check: UNREACHABLE %s at %s" % [id, p])
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var q := p + Vector2i(dx, dy)
				if q.x >= 0 and q.y >= 0 and q.x < W and q.y < H:
					img.set_pixel(q.x, q.y, Color(0.95, 0.15, 0.15) if not ok else Color(1.0, 0.9, 0.1))
	img.save_png(out)
	print("story_map_check: %d places, %d unreachable -> %s" % [ids.size(), bad, out])
	get_tree().quit(1 if bad > 0 else 0)


func _visit(ni: int, blk: PackedByteArray, seen: PackedByteArray, stack: Array[int]) -> void:
	if seen[ni] == 0 and blk[ni] == 0:
		seen[ni] = 1
		stack.append(ni)


func _local(p: Vector2) -> Vector2i:
	return Vector2i(p.floor()) - StoryData.origin_sector() * S
