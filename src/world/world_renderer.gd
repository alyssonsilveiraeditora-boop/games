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
	"clothes_rack", "shoe_shelf",
	"gun_rack", "toolbox_cabinet", "gas_pump", "bus_stop", "car_lift", "watchtower", "flag_pole", "radio_mast",
	"water_tank", "scaffold", "portable_toilet", "newsstand", "market_stall", "stairs_up",
	# Brazilian regions.
	"tree_coqueiro", "poste_eletrico", "poste_curvo", "caixa_dagua_suporte", "escada_laje", "orelhao",
	"placa_metro", "placa_estacao", "cobertura_estacao", "bilheteria", "mascara_gigante", "faixa_carnaval",
	"lona", "varal", "caixa_som"]
const SWAY_PROPS := ["tree_pine", "tree_oak", "tree_birch", "tree_dead", "bush", "hedge",
	"grass_tuft_0", "grass_tuft_1", "grass_tuft_2", "flowers", "tree_coqueiro", "tree_coqueiro_jovem"]

var world: WorldData
## y-sorted parent shared with dynamic actors (player, zombies, vehicles).
var entities: Node2D
var floor_layer: Node2D

var floors_tex: Texture2D
var walls_tex: Texture2D
var roofs_tex: Texture2D
var prop_pages: Array[Texture2D] = []
var sway_material: ShaderMaterial
## Material of a wall cut down to a stub in front of the player
## (canvas_env_cutaway.gdshader), shared by every cut wall.
var cutaway_material: ShaderMaterial
## Material of a sprite that covers the player and turns see-through in an
## oval around them (canvas_env_seethrough.gdshader); the swaying variant is
## for trees. Shared by every such sprite; [method update_view] moves the oval.
var seethrough_material: ShaderMaterial
var seethrough_sway_material: ShaderMaterial
var decal_textures: Dictionary = {}

var _floor_rects: Dictionary = {}
var _resolved_n := 0
var _chunks: Dictionary = {}          # Vector2i -> {floor, node, occluders: Array, edges: Dictionary, objs: Dictionary}
var _load_queue: Array[Vector2i] = []
var _center := Vector2i(-999, -999)
var _fade_timer := 0.0
var _faded: Array = []
var _cut_reach := Vector2(640.0, 400.0)  # balance render.wall_cut_reach
## Graffiti frames per orientation in the walls atlas (pichacao_n_0..11).
const GRAFFITI_FRAMES := 12
## Decal variants of the Carnaval streets (assets/sprites/fx/confete_N.png,
## latinhas_N.png).
const CONFETTI_VARIANTS := 4
const CANS_VARIANTS := 2
## Share of graffiti per wall material (balance render.graffiti).
var _graffiti: Dictionary = {}
var _hole_lift := 30.0                   # balance render.see_through.chest
var _hole_radius := Vector2(32.0, 46.0)  # balance render.see_through.radius
var _hole_softness := 0.6                # balance render.see_through.softness
var _min_cover := 0.2                    # balance render.see_through.min_cover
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
	var dp := decal_paths()
	for key: String in dp:
		var t := Data.tex(str(dp[key]))
		if t:
			decal_textures[key] = t
	var sh := load("res://src/shaders/canvas_env_sway.gdshader") as Shader
	if sh:
		sway_material = ShaderMaterial.new()
		sway_material.shader = sh
	var hl := load("res://src/shaders/canvas_fx_highlight.gdshader") as Shader
	if hl:
		highlight_material = ShaderMaterial.new()
		highlight_material.shader = hl
		highlight_sway_material = ShaderMaterial.new()
		highlight_sway_material.shader = hl
		highlight_sway_material.set_shader_parameter("sway", true)
	var cut := load("res://src/shaders/canvas_env_cutaway.gdshader") as Shader
	if cut:
		cutaway_material = ShaderMaterial.new()
		cutaway_material.shader = cut
		var fs: Array = Data.walls_meta.get("frame_size", [80, 112])
		var an: Array = Data.walls_meta.get("anchor", [40, 92])
		cutaway_material.set_shader_parameter("frame_size", Vector2(fs[0], fs[1]))
		cutaway_material.set_shader_parameter("anchor", Vector2(an[0], an[1]))
		cutaway_material.set_shader_parameter("hd_scale", float(Data.hd_scale(ENV + "walls.png")))
		cutaway_material.set_shader_parameter("stub_height", float(Data.bal("render.wall_cut_height", 10.0)))
	_graffiti = Data.bal("render.graffiti", {})
	var reach: Variant = Data.bal("render.wall_cut_reach", [640.0, 400.0])
	if reach is Array and (reach as Array).size() == 2:
		_cut_reach = Vector2(float(reach[0]), float(reach[1]))
	var st := load("res://src/shaders/canvas_env_seethrough.gdshader") as Shader
	if st:
		var cfg: Variant = Data.bal("render.see_through", {})
		var d: Dictionary = cfg if cfg is Dictionary else {}
		var rad: Array = d.get("radius", [32.0, 46.0])
		_hole_lift = float(d.get("chest", 30.0))
		_hole_radius = Vector2(float(rad[0]), float(rad[1]))
		_hole_softness = float(d.get("softness", 0.6))
		_min_cover = float(d.get("min_cover", 0.2))
		seethrough_material = ShaderMaterial.new()
		seethrough_material.shader = st
		seethrough_sway_material = ShaderMaterial.new()
		seethrough_sway_material.shader = st
		seethrough_sway_material.set_shader_parameter("sway", true)
		for m: ShaderMaterial in [seethrough_material, seethrough_sway_material]:
			m.set_shader_parameter("hole_radius", _hole_radius)
			m.set_shader_parameter("softness", _hole_softness)
			m.set_shader_parameter("min_alpha", float(d.get("min_alpha", 0.25)))


## Ground decal textures by the key [method MapCanvas.add_decal] stores
## ("<kind>_<variant>"): blood pools and trails, glass shards, and the
## confetti and crushed cans left in the Carnaval streets.
static func decal_paths() -> Dictionary:
	var fx := "res://assets/sprites/fx/"
	var out := {}
	for k in 6:
		out["blood_%d" % k] = fx + "blood_%d.png" % k
	for k in 2:
		out["trail_%d" % k] = fx + "blood_trail_%d.png" % k
	out["glass_0"] = fx + "glass_shards.png"
	for k in CONFETTI_VARIANTS:
		out["confete_%d" % k] = fx + "confete_%d.png" % k
	for k in CANS_VARIANTS:
		out["latinhas_%d" % k] = fx + "latinhas_%d.png" % k
	return out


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
	if highlight_sway_material:
		highlight_sway_material.set_shader_parameter("wind", wind_strength)
	if seethrough_material:
		# Every frame, so the oval follows the player smoothly between the
		# fade updates.
		var hole := hole_center()
		seethrough_material.set_shader_parameter("hole_center", hole)
		seethrough_sway_material.set_shader_parameter("hole_center", hole)
		seethrough_sway_material.set_shader_parameter("wind", wind_strength)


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


## Wall frames drawn under another name. A metro car is three tiles wide, so
## its cab front is three wall pieces: the two halves of the cab with their
## headlights ("trem_frente_a" and "trem_frente_c") and a windscreen panel
## between them ("trem_frente_b").
const WALL_ALIASES := {
	"trem_frente_a_n_plain": "trem_frente_n_a", "trem_frente_a_w_plain": "trem_frente_w_a",
	"trem_frente_b_n_plain": "trem_n_window", "trem_frente_b_w_plain": "trem_w_window",
	"trem_frente_c_n_plain": "trem_frente_n_b", "trem_frente_c_w_plain": "trem_frente_w_b",
	"trem_frente_n_plain": "trem_frente_n", "trem_frente_w_plain": "trem_frente_w",
}


## The walls atlas frame a wall piece named [param name] is drawn with.
static func wall_frame_name(name: String) -> String:
	return str(WALL_ALIASES.get(name, name))


func _wall_frame(name: String) -> Variant:
	var frames: Dictionary = Data.walls_meta.get("frames", {})
	var real := wall_frame_name(name)
	if frames.has(real):
		return Data.grid_rect(int(frames[real]), Data.walls_meta)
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
			var tag := graffiti_frame(mat, side, x, y)
			if tag != "":
				out.append(tag)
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


## Graffiti overlay for the plain wall edge (side, x, y) of material
## [param mat], or "". Only the materials of the Brazilian regions listed in
## balance render.graffiti carry one, on a share of the faces the camera sees
## from outdoors (the south face of an N edge, the east face of a W edge),
## picked by position so it never changes.
func graffiti_frame(mat: String, side: int, x: int, y: int) -> String:
	var share := float(_graffiti.get(mat, 0.0))
	if share <= 0.0 or world.building_at(x, y) != 0:
		return ""
	var h := hash(Vector3i(x, y, side * 7919 + 17)) & 0x7FFFFFFF
	if float(h % 1000) / 1000.0 >= share:
		return ""
	var name := "pichacao_%s_%d" % ["n" if side == WorldData.Side.N else "w", (h / 1000) % GRAFFITI_FRAMES]
	return name if _wall_frame(name) != null else ""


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


## Storeys drawn above the ground floor of the street building [param info]
## (its floors above, capped by levels.json "visual_max_storeys"); a rooftop
## terrace (laje) on top is not a storey.
static func visual_storeys(info: Dictionary) -> int:
	var n := int(info.get("floors", 0)) - (1 if bool(info.get("laje", false)) else 0)
	return clampi(n, 0, int(Data.levels.get("visual_max_storeys", 4)))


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
	var storeys := visual_storeys(info)
	if storeys <= 0:
		return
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
	if not tall.has("level"):
		lift += visual_storeys(tall)
	var at := Iso.to_screen(Vector2(x, y)) + Vector2(0, -Iso.WALL_HEIGHT_PX * lift)
	var key := Iso.sort_key_cell(x, y, 15.0)
	var dm: Array = Data.roofs_meta.get("diamond", [0, 0, 64, 32])
	var s := _sprite(roofs_tex, r, Vector2(32.0 + float(dm[0]), float(dm[1])), at, key)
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


## Creates the sprites of a prop at footprint origin (x, y); empty if unknown.
## A one-tile prop is one sprite. A bigger one is cut into vertical strips half
## a tile wide, each sorted by the front-most footprint cell under it
## ([method prop_strips]): sorted as one piece by its front cell, the back of a
## bed or desk would be drawn over the wall behind it and show outside the house.
func make_prop_sprites(prop: String, rot: int, x: int, y: int, fw: int, fh: int) -> Array:
	var f := prop_frame(prop, rot)
	if f.is_empty():
		return []
	var page := int(f.get("page", 0))
	if page >= prop_pages.size():
		return []
	var rect: Array = f["rect"]
	var anchor := Vector2(float(f["anchor"][0]), float(f["anchor"][1]))
	var at := Iso.to_screen(Vector2(x, y))
	var sway := prop in SWAY_PROPS and sway_material != null and bool(Settings.get_value("graphics", "vegetation_sway", true))
	var out: Array = []
	# Swaying plants stay whole: the sway shader bends the sprite as one piece.
	var strips := [[0.0, float(rect[2]), fw - 1, fh - 1]] if sway else prop_strips(anchor.x, float(rect[2]), fw, fh)
	for st: Array in strips:
		var l := float(st[0])
		var key := Iso.sort_key_cell(x + int(st[2]), y + int(st[3]), 8.0)
		var region := Rect2(float(rect[0]) + l, float(rect[1]), float(st[1]) - l, float(rect[3]))
		var s := _sprite(prop_pages[page], region, Vector2(anchor.x - l, anchor.y), at, key)
		if sway:
			s.material = sway_material
		out.append(s)
	return out


## How a prop sprite [param width] px wide, whose footprint origin corner sits
## at x = [param anchor_x] px in it, splits for sorting: [[left px, right px,
## i, k]], where cell (i, k) of the [param fw] x [param fh] footprint is the
## front-most one under that strip. Strip j covers the screen columns
## [anchor_x + j * HALF_W, anchor_x + (j + 1) * HALF_W] and lies over the
## cells with i - k == j or j + 1; the outer strips also take whatever the
## art draws beyond the footprint. A one-tile prop is one strip.
static func prop_strips(anchor_x: float, width: float, fw: int, fh: int) -> Array:
	if fw <= 1 and fh <= 1:
		return [[0.0, width, 0, 0]]
	var out: Array = []
	for j in range(-fh, fw):
		var l := anchor_x + j * Iso.HALF_W
		var r := l + Iso.HALF_W
		if j == -fh:
			l = minf(l, 0.0)
		if j == fw - 1:
			r = maxf(r, width)
		l = clampf(l, 0.0, width)
		r = clampf(r, 0.0, width)
		if r <= l:
			continue
		var best := -1
		var cell := Vector2i.ZERO
		for i in fw:
			for k in fh:
				if (i - k == j or i - k == j + 1) and i + k > best:
					best = i + k
					cell = Vector2i(i, k)
		out.append([l, r, cell.x, cell.y])
	return out


func _build_object(ch: Dictionary, o: Dictionary) -> void:
	var sprites := make_prop_sprites(str(o["type"]), int(o["rot"]), int(o["x"]), int(o["y"]), int(o["fw"]), int(o["fh"]))
	if sprites.is_empty():
		return
	var tall := str(o["type"]) in TALL_PROPS
	for s: Sprite2D in sprites:
		(ch["node"] as Node2D).add_child(s)
		if tall:
			_add_occluder(ch, s, "tall", world.building_at(int(o["x"]), int(o["y"])), s.position.y)
	(ch["objs"] as Dictionary)[o["oid"]] = sprites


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


## Material of the thing the interact key would use (see
## [method highlight_target]); the swaying variant is for lit plants. A
## modulate above 1.0 would not show in the Compatibility renderer, so the
## light is a shader (canvas_fx_highlight.gdshader).
var highlight_material: ShaderMaterial
var highlight_sway_material: ShaderMaterial
var _highlighted: Array = []


## Brightens the sprites of interaction target [param t] (a dict from
## [method Interactions.targets]; {} for none), so it is clear what the
## interact key acts on. Only one target is lit at a time.
func highlight_target(t: Dictionary) -> void:
	var want: Array = []
	match str(t.get("type", "")):
		"object":
			var o: Dictionary = world.objects.get(int(t["oid"]), {})
			if not o.is_empty():
				var ch: Dictionary = _chunks.get(world.chunk_of(int(o["x"]), int(o["y"])), {})
				want = (ch.get("objs", {}) as Dictionary).get(int(t["oid"]), [])
		"edge":
			want = edge_sprites(int(t["side"]), int(t["x"]), int(t["y"]))
	if want == _highlighted or highlight_material == null:
		return
	for s in _highlighted:
		if is_instance_valid(s):
			(s as CanvasItem).material = (s as CanvasItem).get_meta(&"base_material", null)
			(s as CanvasItem).remove_meta(&"base_material")
	_highlighted = want.duplicate()
	for s in _highlighted:
		if is_instance_valid(s):
			var ci := s as CanvasItem
			ci.set_meta(&"base_material", ci.material)
			ci.material = highlight_sway_material if ci.material != null and ci.material == sway_material else highlight_material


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
			_uncut(s as CanvasItem)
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
	var prect := player_rect()
	var hole := hole_rect()
	# Occluders in front of the player that reach the see-through oval, and
	# how much of the player's body they hide together.
	var front: Array = []
	var covering: Array = []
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
				var r: Rect2 = occ[1]
				if bid != 0 and obid == bid and kind == "wall":
					# Inside: cut every wall of the building in front of the
					# player (within balance render.wall_cut_reach) down to a
					# stub, so the rooms show clearly.
					var sp: Vector2 = spr.position
					if absf(sp.x - ps.x) < _cut_reach.x and sp.y - ps.y < _cut_reach.y:
						if cutaway_material != null:
							_cut(spr)
						else:
							spr.modulate.a = 0.28
						_faded.append(spr)
						continue
				if r.intersects(prect):
					covering.append(r)
				if r.intersects(hole):
					front.append([spr, r, kind])
	# A corner that only grazes the player's feet opens nothing; once the
	# player is hidden, everything in front of them inside the oval opens
	# together, so the oval is not broken at sprite edges.
	if cover_share(covering, prect) < _min_cover:
		return
	for f in front:
		var spr: Sprite2D = f[0]
		if seethrough_material == null or spr.has_meta(&"base_material"):
			# Whole-sprite fade: only for what actually covers the player.
			if not (f[1] as Rect2).intersects(prect):
				continue
		_see_through(spr, str(f[2]))
		_faded.append(spr)


## Share of [param body] hidden by the rects [param rects] (0 = none, 1 =
## all; rects that overlap each other count twice, which only errs towards
## opening the oval). The oval around the player opens from balance
## render.see_through.min_cover up.
static func cover_share(rects: Array, body: Rect2) -> float:
	var area := body.get_area()
	if area <= 0.0:
		return 0.0
	var sum := 0.0
	for r: Rect2 in rects:
		sum += r.intersection(body).get_area()
	return sum / area


## The player's body on the canvas (logical px), for occlusion tests.
func player_rect() -> Rect2:
	var ps := Iso.to_screen(_player_pos)
	return Rect2(ps.x - 16.0, ps.y - 60.0, 32.0, 64.0)


## Bounds of the see-through oval around the player, soft rim included.
func hole_rect() -> Rect2:
	var half := _hole_radius * (1.0 + _hole_softness)
	return Rect2(hole_center() - half, half * 2.0)


## Centre of the see-through oval on the canvas: the player's chest.
func hole_center() -> Vector2:
	return Iso.to_screen(_player_pos) - Vector2(0.0, _hole_lift)


## Cuts wall sprite [param s] down to a stub. A wall lit as the interaction
## target keeps its highlight and is only made see-through.
func _cut(s: CanvasItem) -> void:
	if s.has_meta(&"base_material"):
		s.modulate.a = 0.28
		return
	s.set_meta(&"cut_from", s.material)
	s.material = cutaway_material


## Makes sprite [param s] (an occluder of [param kind]) see-through in an oval
## around the player. Without the shader, or while [param s] is lit as the
## interaction target, the whole sprite fades instead.
func _see_through(s: CanvasItem, kind: String) -> void:
	if seethrough_material == null or s.has_meta(&"base_material"):
		s.modulate.a = 0.28 if kind != "roof" else 0.15
		return
	s.set_meta(&"cut_from", s.material)
	s.material = seethrough_sway_material if s.material != null and s.material == sway_material else seethrough_material


## True for the materials [method _cut] and [method _see_through] put on.
func _is_fade_material(m: Material) -> bool:
	return m != null and (m == cutaway_material or m == seethrough_material or m == seethrough_sway_material)


## Undoes [method _cut], [method _see_through] and the whole-sprite fade.
func _uncut(s: CanvasItem) -> void:
	s.modulate.a = 1.0
	if s.has_meta(&"cut_from"):
		if _is_fade_material(s.material):
			s.material = s.get_meta(&"cut_from")
		elif s.has_meta(&"base_material") and _is_fade_material(s.get_meta(&"base_material")):
			s.set_meta(&"base_material", s.get_meta(&"cut_from"))
		s.remove_meta(&"cut_from")


## Whether wall sprite [param s] is cut down to a stub now.
func is_cut(s: CanvasItem) -> bool:
	return is_instance_valid(s) and s.material == cutaway_material and cutaway_material != null


## True while sprite [param s] is see-through around the player
## ([method _see_through]).
func is_see_through(s: CanvasItem) -> bool:
	return is_instance_valid(s) and seethrough_material != null and (s.material == seethrough_material or s.material == seethrough_sway_material)


## Building id the player is currently inside (0 outdoors).
func player_building() -> int:
	return _player_bid
