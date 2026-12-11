class_name ChunkFloor
extends Node2D
## Draws the floor tiles and floor decals (blood, footprints) of one chunk.
## Redrawn only when the chunk changes, so the cost per frame is zero.

var world: WorldData
var chunk: Vector2i
var floor_tex: Texture2D
var floor_rects: Dictionary = {}   # palette index -> Rect2 (resolved by WorldRenderer)
var decal_tex: Dictionary = {}     # "blood_0" -> Texture2D


func setup(w: WorldData, c: Vector2i, tex: Texture2D, rects: Dictionary, decals: Dictionary) -> void:
	world = w
	chunk = c
	floor_tex = tex
	floor_rects = rects
	decal_tex = decals
	z_index = -10
	queue_redraw()


func _draw() -> void:
	if world == null or floor_tex == null:
		return
	var x0 := chunk.x * WorldData.CHUNK
	var y0 := chunk.y * WorldData.CHUNK
	var x1 := x0 + WorldData.CHUNK
	var y1 := y0 + WorldData.CHUNK
	# One triangle list for the whole chunk: each tile is its diamond, cut
	# out of a frame whose margin continues the pattern (floors.json
	# "diamond"), so smooth sampling never shows a seam between tiles.
	var dm: Array = Data.floors_meta.get("diamond", [0, 0, 64, 32])
	var uv_tl := Vector2(float(dm[0]), float(dm[1]))
	var inv := Vector2.ONE / floor_tex.get_size()
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for y in range(y0, y1):
		for x in range(x0, x1):
			var fid := world.floor_at(x, y)
			var r: Variant = floor_rects.get(fid)
			if r == null:
				continue
			var s := Iso.to_screen(Vector2(x, y))
			var o: Vector2 = (r as Rect2).position + uv_tl
			var n := pts.size()
			pts.append(s)
			pts.append(s + Vector2(32.0, 16.0))
			pts.append(s + Vector2(0.0, 32.0))
			pts.append(s + Vector2(-32.0, 16.0))
			uvs.append((o + Vector2(32.0, 0.0)) * inv)
			uvs.append((o + Vector2(64.0, 16.0)) * inv)
			uvs.append((o + Vector2(32.0, 32.0)) * inv)
			uvs.append((o + Vector2(0.0, 16.0)) * inv)
			idx.append_array([n, n + 1, n + 2, n, n + 2, n + 3])
	if not idx.is_empty():
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts,
				PackedColorArray([Color.WHITE]), uvs, PackedInt32Array(), PackedFloat32Array(),
				floor_tex.get_rid())
	for y in range(y0, y1):
		for x in range(x0, x1):
			var arr: Variant = world.decals.get(world.idx(x, y))
			if arr == null:
				continue
			var c := Iso.to_screen(Vector2(x + 0.5, y + 0.5))
			for d in arr:
				var key := "%s_%d" % [d[0], int(d[1])]
				var t: Texture2D = decal_tex.get(key)
				if t:
					var sz := t.get_size()
					draw_texture(t, c - sz * 0.5 + Vector2(float(int(d[1]) % 3 - 1) * 5.0, float(int(d[1]) % 2) * 3.0 - 1.5))
