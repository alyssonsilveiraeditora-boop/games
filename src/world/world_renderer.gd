class_name WorldRenderer
extends Node2D
## Streams the world around the player in 16x16-tile chunks (sector loading):
## floors are drawn by [ChunkFloor]; walls, doors, windows, props, roofs,
## ground items and corpses become pooled [Sprite2D]s under one y-sorted
## parent. Handles occluder fading (walls/roofs/trees in front of the player
## turn transparent) and roof hiding when the player is indoors.
##
## Usage:
## [codeblock]
## renderer.setup(world)
## renderer.update_view(player.pos)     # every frame
## renderer.refresh_tile(Vector2i(x, y)) # after the world changed
## [/codeblock]

const ENV := "res://assets/sprites/env/"
const TALL_PROPS := ["tree_pine", "tree_oak", "tree_birch", "tree_dead", "street_lamp", "wardrobe",
	"bookshelf", "fridge", "cupboard", "metal_locker", "shelf_store", "shelf_metal", "fridge_display",
	"gun_rack", "toolbox_cabinet", "gas_pump", "bus_stop", "car_lift", "watchtower", "flag_pole", "radio_mast",
	"water_tank", "scaffold", "portable_toilet", "newsstand", "market_stall", "stairs_up"]
const SWAY_PROPS := ["tree_pine", "tree_oak", "tree_birch", "tree_dead", "bush", "hedge",
	"grass_tuft_0", "grass_tuft_1", "grass_tuft_2", "flowers"]

var world: WorldData
## y-sorted parent shared with dynamic actors (player, zombies, vehicles).
var entities: Node2D
var floor_layer: Node2D

var floors_tex: Texture2D
var walls_tex: Texture2D
var roofs_tex: Texture2D
var prop_pages: Array[Texture2D] = []
var sway_material: ShaderMaterial
var decal_textures: Dictionary = {}

var _floor_rects: Dictionary = {}
var _resolved_n := 0
var _chunks: Dictionary = {}          # Vector2i -> {floor, node, occluders: Array, edges: Dictionary, objs: Dictionary}
var _load_queue: Array[Vector2i] = []
var _center := Vector2i(-999, -999)
var _fade_timer := 0.0
var _faded: Array = []
var _hidden_roof_bid := -1
var _player_pos := Vector2.ZERO
var _player_bid := 0
## Building id -> Array of roof sprites (across loaded chunks).
var _roofs_by_bid: Dictionary = {}


## Prepares textures for [param w]. Call once after creating the node.
func setup(w: WorldData) -> void:
	world = w
	floor_layer = Node2D.new()
	floor_layer.name = "Floors"
	floor_layer.z_index = -10
	add_child(floor_layer)
	entities = Node2D.new()
	entities.name = "Entities"
	entities.y_sort_enabled = true
	add_child(entities)
	floors_tex = Data.tex(ENV + "floors.png")
	walls_tex = Data.tex(ENV + "walls.png")
	roofs_tex = Data.tex(ENV + "roofs.png")
	var i := 0
	while ResourceLoader.exists(ENV + "props_%d.png" % i):
		prop_pages.append(Data.tex(ENV + "props_%d.png" % i))
		i += 1
	_resolve_floor_rects()
	for k in 6:
		var t := Data.tex("res://assets/sprites/fx/blood_%d.png" % k)
		if t:
			decal_textures["blood_%d" % k] = t
	for k in 2:
		var t2 := Data.tex("res://assets/sprites/fx/blood_trail_%d.png" % k)
		if t2:
			decal_textures["trail_%d" % k] = t2
	var gl := Data.tex("res://assets/sprites/fx/glass_shards.png")
	if gl:
		decal_textures["glass_0"] = gl
	var sh := load("res://src/shaders/canvas_env_sway.gdshader") as Shader
	if sh:
		sway_material = ShaderMaterial.new()
		sway_material.shader = sh


func _resolve_floor_rects() -> void:
	var frames: Dictionary = Data.floors_meta.get("frames", {})
	_resolved_n = world.palette_floor.size()
	for pi in world.palette_floor.size():
		if _floor_rects.has(pi):
			continue
		var name := world.palette_floor[pi]
		if name == "" or name == PocketGen.VOID:
			continue
		var fi: Variant = frames.get(name)
		if fi == null:
			fi = frames.get(name.rsplit("_", true, 1)[0] + "_0")
		if fi == null:
			fi = frames.get("grass_0")
		if fi != null:
			_floor_rects[pi] = Data.grid_rect(int(fi), Data.floors_meta)


## Loads/unloads chunks around [param player_pos] and updates fading.
func update_view(player_pos: Vector2, delta: float) -> void:
	_player_pos = player_pos
	var c := world.chunk_of(int(player_pos.x), int(player_pos.y))
	var radius := Settings.view_radius()
	if c != _center:
		_center = c
		var wanted := {}
		for cy in range(c.y - radius, c.y + radius + 1):
			for cx in range(c.x - radius, c.x + radius + 1):
				if cx < 0 or cy < 0:
					continue
				if not world.is_sector_loaded(Vector2i(cx >> 2, cy >> 2)):
					continue
				var key := Vector2i(cx, cy)
				wanted[key] = true
				if not _chunks.has(key) and not _load_queue.has(key):
					_load_queue.append(key)
		for key in _chunks.keys():
			if absi(key.x - c.x) > radius + 1 or absi(key.y - c.y) > radius + 1:
				_unload(key)
		_load_queue.sort_custom(func(a: Vector2i, b: Vector2i): return (a - c).length_squared() < (b - c).length_squared())
	# Budgeted loading: at most 2 chunks per frame (all at once on first fill).
	var budget := 2 if _chunks.size() > 0 else 999
	while budget > 0 and not _load_queue.is_empty():
		var k: Vector2i = _load_queue.pop_front()
		if absi(k.x - c.x) <= radius and absi(k.y - c.y) <= radius and world.is_sector_loaded(Vector2i(k.x >> 2, k.y >> 2)):
			_load(k)
			budget -= 1
	_fade_timer -= delta
	if _fade_timer <= 0.0:
		_fade_timer = 0.1
		_update_fading()
	if sway_material:
		sway_material.set_shader_parameter("wind", wind_strength)


## Called by [SectorStreamer] after sector [param k] was loaded: chunks
## inside it are queued on the next [method update_view].
func on_sector_loaded(_k: Vector2i) -> void:
	_center = Vector2i(-999, -999)


## Called by [SectorStreamer] after sector [param k] was unloaded: drops its chunks.
func on_sector_unloaded(k: Vector2i) -> void:
	for cy in range(k.y * 4, k.y * 4 + 4):
		for cx in range(k.x * 4, k.x * 4 + 4):
			var ck := Vector2i(cx, cy)
			_unload(ck)
			_load_queue.erase(ck)


## Wind (0-1) used by the vegetation sway shader; set by the weather system.
var wind_strength := 0.2


## True when the chunk containing the tile is currently built.
func is_loaded(tile: Vector2i) -> bool:
	return _chunks.has(world.chunk_of(tile.x, tile.y))


## Rebuilds the chunk(s) touching [param tile] after a world change.
func refresh_tile(tile: Vector2i) -> void:
	var seen := {}
	for d in [Vector2i.ZERO, Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1)]:
		var t: Vector2i = tile + d
		if not world.in_bounds(t.x, t.y):
			continue
		var c := world.chunk_of(t.x, t.y)
		if seen.has(c) or not _chunks.has(c):
			continue
		seen[c] = true
		_unload(c)
		_load(c)
	_fade_timer = 0.0


## Redraws only the floor of the chunk containing [param tile] (decals).
func refresh_floor(tile: Vector2i) -> void:
	var c := world.chunk_of(tile.x, tile.y)
	if _chunks.has(c):
		(_chunks[c]["floor"] as ChunkFloor).queue_redraw()


func _unload(key: Vector2i) -> void:
	var ch: Dictionary = _chunks.get(key, {})
	if ch.is_empty():
		return
	(ch["floor"] as Node).queue_free()
	(ch["node"] as Node).queue_free()
	for bid in ch["roof_bids"]:
		var arr: Array = _roofs_by_bid.get(bid, [])
		arr = arr.filter(func(s): return is_instance_valid(s) and not (s as Node).is_queued_for_deletion())
		_roofs_by_bid[bid] = arr
	_chunks.erase(key)
	_faded.clear()


func _load(key: Vector2i) -> void:
	if world.palette_floor.size() != _resolved_n:
		_resolve_floor_rects()
	var fl := ChunkFloor.new()
	fl.setup(world, key, floors_tex, _floor_rects, decal_textures)
	floor_layer.add_child(fl)
	var node := Node2D.new()
	node.y_sort_enabled = true
	node.name = "C%d_%d" % [key.x, key.y]
	entities.add_child(node)
	var ch := {"floor": fl, "node": node, "occluders": [], "edges": {}, "objs": {}, "roof_bids": {}}
	_chunks[key] = ch
	var x0 := key.x * WorldData.CHUNK
	var y0 := key.y * WorldData.CHUNK
	for y in range(y0, y0 + WorldData.CHUNK):
		for x in range(x0, x0 + WorldData.CHUNK):
			_build_edge(ch, WorldData.Side.N, x, y)
			_build_edge(ch, WorldData.Side.W, x, y)
			var i := world.idx(x, y)
			if world.roof_at(x, y) != 0:
				_build_roof(ch, x, y)
			for oid in world.obj_at.get(i, []):
				var o: Dictionary = world.objects[oid]
				if int(o["x"]) == x and int(o["y"]) == y:
					_build_object(ch, o)
			var g: Variant = world.ground.get(i)
			if g is Array and not (g as Array).is_empty():
				_build_ground(ch, x, y, g)


# --- Sprite helpers --------------------------------------------------------

func _sprite(tex: Texture2D, region: Rect2, anchor_px: Vector2, at: Vector2, sort_y: float) -> Sprite2D:
	var s := Sprite2D.new()
	s.texture = tex
	s.centered = false
	s.region_enabled = true
	s.region_rect = region
	s.position = Vector2(at.x, sort_y)
	s.offset = Vector2(-anchor_px.x, at.y - sort_y - anchor_px.y)
	return s


func _wall_frame(name: String) -> Variant:
	var frames: Dictionary = Data.walls_meta.get("frames", {})
	if frames.has(name):
		return Data.grid_rect(int(frames[name]), Data.walls_meta)
	return null


func _wall_anchor() -> Vector2:
	var a: Array = Data.walls_meta.get("anchor", [40, 92])
	return Vector2(a[0], a[1])


func _add_occluder(ch: Dictionary, s: Sprite2D, kind: String, bid: int, sort_y: float) -> void:
	var r := Rect2(s.position + s.offset, s.region_rect.size)
	(ch["occluders"] as Array).append([s, r, sort_y, bid, kind])


# --- Edges -----------------------------------------------------------------

## Frame names for the edge: [base, overlay...] and whether the door leaf is open.
func edge_frames(side: int, x: int, y: int) -> Array:
	var v := world.edge_value(side, x, y)
	if (v & 0xFF) == 0:
		return []
	# Player-built materials ("plank_built", "log_built"...) share the art of
	# the plain material; the suffix only marks them as dismantlable.
	var mat := world.palette_wall[v & 0xFF].trim_suffix("_built")
	var kind := (v >> 8) & 0xF
	var o := "n" if side == WorldData.Side.N else "w"
	var k := world.edge_key(side, x, y)
	var out: Array = []
	match kind:
		WorldData.Kind.WALL:
			out.append("%s_%s_plain" % [mat, o])
		WorldData.Kind.WINDOW:
			var wi: Dictionary = world.windows.get(k, {})
			var st := str(wi.get("state", "closed"))
			out.append("%s_%s_window%s" % [mat, o, "" if st == "closed" else "_" + st])
			var bar := int(wi.get("barricade", 0))
			if bar > 0:
				out.append("barricade_%s_%d" % [o, clampi(bar, 1, 4)])
		WorldData.Kind.DOOR:
			var d: Dictionary = world.doors.get(k, {})
			out.append("%s_%s_door_frame" % [mat, o])
			out.append("door_%s_%s_%s" % [str(d.get("style", "wood")), o, "open" if bool(d.get("open", false)) else "closed"])
			var bar2 := int(d.get("barricade", 0))
			if bar2 > 0:
				out.append("barricade_%s_%d" % [o, clampi(bar2, 1, 4)])
		WorldData.Kind.DOORWAY:
			out.append("%s_%s_door_frame" % [mat, o])
		WorldData.Kind.FENCE:
			out.append("%s_%s" % [mat, o])
		WorldData.Kind.GATE:
			var g: Dictionary = world.doors.get(k, {})
			var state := "open" if bool(g.get("open", false)) else "closed"
			if _wall_frame("%s_%s_gate_%s" % [mat, o, state]) != null:
				out.append("%s_%s_gate_%s" % [mat, o, state])
			else:
				out.append("fence_wood_%s_gate_%s" % [o, state])
	return out


func _build_edge(ch: Dictionary, side: int, x: int, y: int) -> void:
	var names := edge_frames(side, x, y)
	if names.is_empty() or walls_tex == null:
		return
	var at := Iso.to_screen(Vector2(x, y))
	var anchor := _wall_anchor()
	var key := Iso.sort_key_edge(x, y)
	var bid := maxi(world.building_at(x, y), world.building_at(x - 1, y) if side == WorldData.Side.W else world.building_at(x, y - 1))
	var sprites: Array = []
	for n in names:
		var r: Variant = _wall_frame(n)
		if r == null:
			continue
		var sort_y := key
		if str(n).ends_with("_open") and str(n).begins_with("door_"):
			sort_y = Iso.sort_key_cell(x, y, 3.0)
		elif str(n).begins_with("barricade") or str(n).begins_with("door_"):
			sort_y = key + 0.5
		var s := _sprite(walls_tex, r, anchor, at, sort_y)
		(ch["node"] as Node2D).add_child(s)
		sprites.append(s)
		var kind := "fence" if str(n).begins_with("fence") else "wall"
		_add_occluder(ch, s, kind, bid, sort_y)
	_build_upper_storeys(ch, side, x, y, at, anchor, key)
	(ch["edges"] as Dictionary)[world.edge_key(side, x, y)] = sprites


## Building on the street with floors above whose outer wall is the edge
## (side, x, y), or {}.
func _tall_building_of(side: int, x: int, y: int) -> Dictionary:
	var a := world.building_at(x, y)
	var b := world.building_at(x - 1, y) if side == WorldData.Side.W else world.building_at(x, y - 1)
	if a == b:
		return {}
	for bid in [a, b]:
		var info := world.building_info(bid)
		if int(info.get("floors", 0)) > 0 and not info.has("level"):
			return info
	return {}


## Outer walls of a building with floors above are drawn that many storeys
## high (at most levels.json "visual_max_storeys"), with windows, so tall
## buildings read as tall from the street. They hide with the roof when the
## player is inside.
func _build_upper_storeys(ch: Dictionary, side: int, x: int, y: int, at: Vector2, anchor: Vector2, key: float) -> void:
	var info := _tall_building_of(side, x, y)
	if info.is_empty():
		return
	var storeys := mini(int(info["floors"]), int(Data.levels.get("visual_max_storeys", 4)))
	var o := "n" if side == WorldData.Side.N else "w"
	var mat := str(info.get("ext", world.edge_material(side, x, y))).trim_suffix("_built")
	var bid := int(info["id"])
	for k in range(1, storeys + 1):
		var name := "%s_%s_%s" % [mat, o, "window" if (x + y + k) % 3 != 0 else "plain"]
		var r: Variant = _wall_frame(name)
		if r == null:
			r = _wall_frame("%s_%s_plain" % [mat, o])
		if r == null:
			return
		var s := _sprite(walls_tex, r, anchor, at + Vector2(0.0, -Iso.WALL_HEIGHT_PX * k), key)
		(ch["node"] as Node2D).add_child(s)
		if not _roofs_by_bid.has(bid):
			_roofs_by_bid[bid] = []
		(_roofs_by_bid[bid] as Array).append(s)
		(ch["roof_bids"] as Dictionary)[bid] = true
		if bid == _hidden_roof_bid:
			s.visible = false
		_add_occluder(ch, s, "wall", bid, key)


# --- Roofs -----------------------------------------------------------------

func _build_roof(ch: Dictionary, x: int, y: int) -> void:
	if roofs_tex == null:
		return
	var name := world.palette_roof[world.roof_at(x, y)]
	var frames: Dictionary = Data.roofs_meta.get("frames", {})
	if not frames.has(name):
		return
	var r := Data.grid_rect(int(frames[name]), Data.roofs_meta)
	var lift := 1
	var tall := world.building_info(world.building_at(x, y))
	if int(tall.get("floors", 0)) > 0 and not tall.has("level"):
		lift += mini(int(tall["floors"]), int(Data.levels.get("visual_max_storeys", 4)))
	var at := Iso.to_screen(Vector2(x, y)) + Vector2(0, -Iso.WALL_HEIGHT_PX * lift)
	var key := Iso.sort_key_cell(x, y, 15.0)
	var s := _sprite(roofs_tex, r, Vector2(32, 0), at, key)
	(ch["node"] as Node2D).add_child(s)
	var bid := world.building_at(x, y)
	if not _roofs_by_bid.has(bid):
		_roofs_by_bid[bid] = []
	(_roofs_by_bid[bid] as Array).append(s)
	(ch["roof_bids"] as Dictionary)[bid] = true
	if bid == _hidden_roof_bid:
		s.visible = false
	_add_occluder(ch, s, "roof", bid, key)


# --- Objects ---------------------------------------------------------------

## Prop frame dictionary for [param prop] rotation [param rot] or {}.
func prop_frame(prop: String, rot: int) -> Dictionary:
	var p: Dictionary = Data.props_meta.get(prop, {})
	if p.is_empty():
		return {}
	var frames: Array = p.get("frames", [])
	if frames.is_empty():
		return {}
	return frames[clampi(rot, 0, frames.size() - 1) if int(p.get("rotations", 1)) > 1 else 0]


## Creates a sprite for a prop at footprint origin (x, y). Returns null if unknown.
func make_prop_sprite(prop: String, rot: int, x: int, y: int, fw: int, fh: int) -> Sprite2D:
	var f := prop_frame(prop, rot)
	if f.is_empty():
		return null
	var page := int(f.get("page", 0))
	if page >= prop_pages.size():
		return null
	var rect: Array = f["rect"]
	var anchor: Array = f["anchor"]
	var at := Iso.to_screen(Vector2(x, y))
	var key := Iso.sort_key_cell(x + fw - 1, y + fh - 1, 8.0)
	var s := _sprite(prop_pages[page], Rect2(rect[0], rect[1], rect[2], rect[3]), Vector2(anchor[0], anchor[1]), at, key)
	if prop in SWAY_PROPS and sway_material and Settings.get_value("graphics", "vegetation_sway", true):
		s.material = sway_material
	return s


func _build_object(ch: Dictionary, o: Dictionary) -> void:
	var s := make_prop_sprite(str(o["type"]), int(o["rot"]), int(o["x"]), int(o["y"]), int(o["fw"]), int(o["fh"]))
	if s == null:
		return
	(ch["node"] as Node2D).add_child(s)
	(ch["objs"] as Dictionary)[o["oid"]] = s
	var t := str(o["type"])
	if t in TALL_PROPS:
		_add_occluder(ch, s, "tall", world.building_at(int(o["x"]), int(o["y"])), s.position.y)


func _build_ground(ch: Dictionary, x: int, y: int, items: Array) -> void:
	var shown := 0
	for it in items:
		if shown >= 3:
			break
		var icon := Data.item_icon(str(it["id"]))
		if icon == null:
			continue
		var s := Sprite2D.new()
		s.texture = icon
		s.scale = Vector2(0.5, 0.5)
		var c := Iso.to_screen(Vector2(x + 0.3 + shown * 0.2, y + 0.4 + shown * 0.15))
		s.position = Vector2(c.x, Iso.sort_key_cell(x, y, 2.0))
		s.offset = Vector2(0, (c.y - s.position.y) * 2.0 - 8.0)
		(ch["node"] as Node2D).add_child(s)
		shown += 1


## Sprites of an edge (for doors toggling without a rebuild). May be empty.
func edge_sprites(side: int, x: int, y: int) -> Array:
	var c := world.chunk_of(x, y)
	if not _chunks.has(c):
		return []
	return _chunks[c]["edges"].get(world.edge_key(side, x, y), [])


# --- Fading ----------------------------------------------------------------

## Sets the player's position used for fading/roof hiding (tiles).
func set_player(pos: Vector2) -> void:
	_player_pos = pos


func _update_fading() -> void:
	for s in _faded:
		if is_instance_valid(s):
			(s as CanvasItem).modulate.a = 1.0
	_faded.clear()
	var pt := Vector2i(int(floor(_player_pos.x)), int(floor(_player_pos.y)))
	var bid := world.building_at(pt.x, pt.y)
	_player_bid = bid
	if bid != _hidden_roof_bid:
		if _roofs_by_bid.has(_hidden_roof_bid):
			for s in _roofs_by_bid[_hidden_roof_bid]:
				if is_instance_valid(s):
					(s as CanvasItem).visible = true
		_hidden_roof_bid = bid
		if bid != 0 and _roofs_by_bid.has(bid):
			for s in _roofs_by_bid[bid]:
				if is_instance_valid(s):
					(s as CanvasItem).visible = false
	var ps := Iso.to_screen(_player_pos)
	var pkey := Iso.sort_key_actor(_player_pos)
	var prect := Rect2(ps.x - 16.0, ps.y - 60.0, 32.0, 64.0)
	var c := world.chunk_of(pt.x, pt.y)
	for cy in range(c.y - 1, c.y + 2):
		for cx in range(c.x - 1, c.x + 2):
			var ch: Dictionary = _chunks.get(Vector2i(cx, cy), {})
			if ch.is_empty():
				continue
			for occ in ch["occluders"]:
				var spr: Sprite2D = occ[0]
				if not is_instance_valid(spr) or not spr.visible:
					continue
				var key: float = occ[2]
				if key <= pkey:
					continue
				var kind: String = occ[4]
				var obid: int = occ[3]
				var fade := false
				if (occ[1] as Rect2).intersects(prect):
					fade = true
				elif bid != 0 and obid == bid and kind == "wall":
					# Inside: open up the walls in front of the player within the building.
					var sp: Vector2 = spr.position
					if absf(sp.x - ps.x) < 260.0 and sp.y - ps.y < 220.0:
						fade = true
				if fade:
					spr.modulate.a = 0.28 if kind != "roof" else 0.15
					_faded.append(spr)


## Building id the player is currently inside (0 outdoors).
func player_building() -> int:
	return _player_bid
