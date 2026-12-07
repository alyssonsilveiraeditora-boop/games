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
	var x1 := mini(x0 + WorldData.CHUNK, world.w)
	var y1 := mini(y0 + WorldData.CHUNK, world.h)
	# Draw in diagonal order so neighbouring diamonds overlap consistently.
	for y in range(y0, y1):
		for x in range(x0, x1):
			var fid := world.floor[world.idx(x, y)]
			var r: Variant = floor_rects.get(fid)
			if r == null:
				continue
			var s := Iso.to_screen(Vector2(x, y))
			draw_texture_rect_region(floor_tex, Rect2(s.x - 32.0, s.y, 64.0, 32.0), r)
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
