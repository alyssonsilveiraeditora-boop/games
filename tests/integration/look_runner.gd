extends Node
## See look_run.gd.

const SEED := 12345
const SUB := "LOOK"
const ENV := "res://assets/sprites/env/"
var game: GameSession
var failed := 0
var passed := 0
var _records := ""
var _settings := ""
var _platform := ""
var _slots_before: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print(SUB, ": PASS ", id, "  ", detail)
	else:
		failed += 1
		print(SUB, ": FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	_backup_user_files()
	await _boot()
	_art_is_drawn_at_twice_the_detail()
	_world_is_filtered_smoothly()
	_character_sheets_are_packed()
	await _front_walls_inside_are_cut()
	await _oval_opens_behind_a_building()
	await _grazing_prop_stays_solid()
	_finish()


func _boot() -> void:
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	Settings.values["game"]["tutorial"] = false
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	game.zombies.despawn_within(game.player.world_pos, 80.0)


## Puts the player at [param p], standing still, with nobody around, and lets
## the renderer update what covers them.
func _place(p: Vector2) -> void:
	game.streamer.ensure_around(p)
	game.player.world_pos = p
	game.player.set("velocity", Vector2.ZERO)
	game.player.sync()
	game.streamer.ensure_around(p)
	game.zombies.despawn_within(p, 40.0)
	await _frames(14)


## Every occluder the renderer keeps around the player: [sprite, rect, key, bid, kind].
func _occluders() -> Array:
	var out: Array = []
	var r := game.renderer
	var pt := Vector2i(game.player.world_pos.floor())
	var c := game.world.chunk_of(pt.x, pt.y)
	for cy in range(c.y - 1, c.y + 2):
		for cx in range(c.x - 1, c.x + 2):
			var ch: Dictionary = r._chunks.get(Vector2i(cx, cy), {})
			if not ch.is_empty():
				out.append_array(ch["occluders"])
	return out


func _material(name: String) -> Material:
	return game.renderer.get(name) as Material


# --- HD art -----------------------------------------------------------------------

func _art_is_drawn_at_twice_the_detail() -> void:
	for path in [ENV + "walls.png", ENV + "floors.png", ENV + "props_0.png",
			"res://assets/sprites/characters/body_stand.png", "res://assets/sprites/fx/blood_0.png"]:
		var t := Data.tex(path)
		var base: Variant = t.get("base") if t != null else null
		var ok := base is Texture2D and (base as Texture2D).get_width() == t.get_width() * 2 \
				and (base as Texture2D).get_height() == t.get_height() * 2
		_check("hd: %s has 2 texels per logical pixel" % path.get_file(), ok,
			"logical %s, texels %s" % [t.get_size() if t else "-", (base as Texture2D).get_size() if base is Texture2D else "same"])
	# The walls' frames still line up with walls.json at the logical size.
	var walls := Data.tex(ENV + "walls.png")
	var fs: Array = Data.walls_meta.get("frame_size", [80, 112])
	_check("hd: walls atlas is a whole number of logical frames",
		walls != null and walls.get_width() % int(fs[0]) == 0 and walls.get_height() % int(fs[1]) == 0,
		"%s / %s" % [walls.get_size() if walls else "-", fs])


func _world_is_filtered_smoothly() -> void:
	_check("hd: the world is drawn with smooth filtering and mipmaps",
		game.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS, "filter %d" % game.texture_filter)


func _character_sheets_are_packed() -> void:
	var layers: Dictionary = Data.chars_meta.get("layers", {})
	_check("hd: character sheets are packed (frames cropped to their picture)",
		layers.has("body_stand") and layers.has("body_ground"), "%d layers" % layers.size())
	var body: Sprite2D = game.player.sprite.get("body")
	if body == null:
		_check("hd: the player's body sprite exists", false)
		return
	var fs: Array = Data.chars_meta.get("stand", {}).get("frame", [0, 0])
	var reg := body.region_rect
	var size := body.texture.get_size() if body.texture else Vector2.ZERO
	_check("hd: the player's frame is cut from inside the sheet",
		reg.size.x > 0.0 and reg.position.x >= 0.0 and reg.end.x <= size.x and reg.end.y <= size.y,
		"region %s in %s" % [reg, size])
	_check("hd: the player's frame is smaller than a whole grid cell",
		reg.size.x * reg.size.y < float(fs[0]) * float(fs[1]), "region %s vs cell %s" % [reg.size, fs])


# --- Walls cut inside -------------------------------------------------------------

func _front_walls_inside_are_cut() -> void:
	var w := game.world
	var p := game.player.world_pos
	var bid := w.building_at(int(p.x), int(p.y))
	await _place(p)
	var cut_mat := _material("cutaway_material")
	_check("cut: the player starts inside a building", bid != 0, "bid %d" % bid)
	var reach_v: Variant = Data.bal("render.wall_cut_reach", [640.0, 400.0])
	var reach := Vector2(float(reach_v[0]), float(reach_v[1])) if reach_v is Array else Vector2(640.0, 400.0)
	var ps := Iso.to_screen(p)
	var pkey := Iso.sort_key_actor(p)
	var front := 0
	var cut := 0
	var solid_cut := 0
	var far_cut := 0
	var behind_cut := 0
	for occ: Array in _occluders():
		var spr: Sprite2D = occ[0]
		if not is_instance_valid(spr) or not spr.visible or str(occ[4]) != "wall" or int(occ[3]) != bid:
			continue
		var is_cut := cut_mat != null and spr.material == cut_mat
		if float(occ[2]) <= pkey:
			if is_cut:
				behind_cut += 1
			continue
		var d := spr.position - ps
		if absf(d.x) >= reach.x or d.y >= reach.y:
			continue
		front += 1
		if is_cut:
			cut += 1
			if spr.modulate.a >= 0.999:
				solid_cut += 1
			if absf(d.x) >= 288.0:
				far_cut += 1
	_check("cut: walls stand in front of the player in this house", front > 0, "%d walls" % front)
	_check("cut: every wall in front is cut down to a stub", front > 0 and cut == front, "%d of %d cut" % [cut, front])
	_check("cut: cut walls keep full opacity on their stub (not a see-through sheet)",
		cut > 0 and solid_cut == cut, "%d of %d solid" % [solid_cut, cut])
	_check("cut: walls far to the side of the room are cut too", far_cut > 0, "%d beyond 288 px" % far_cut)
	_check("cut: walls behind the player stay whole", behind_cut == 0, "%d cut behind" % behind_cut)


# --- See-through oval ---------------------------------------------------------------

func _oval_opens_behind_a_building() -> void:
	var w := game.world
	var p0 := game.player.world_pos
	var info := w.building_info(w.building_at(int(p0.x), int(p0.y)))
	var rc: Array = info.get("rect", [0, 0, 0, 0])
	# North of the north wall: the building stands between camera and player.
	var spot := Vector2(float(rc[0]) + float(rc[2]) * 0.5, float(rc[1]) - 1.5)
	await _place(spot)
	var see := _material("seethrough_material")
	var see_sway := _material("seethrough_sway_material")
	var opened := 0
	var ghosts := 0
	var opened_sprites: Array = []
	for s: Variant in game.renderer._faded:
		var spr := s as Sprite2D
		if not is_instance_valid(spr):
			continue
		if see != null and (spr.material == see or spr.material == see_sway):
			opened += 1
			opened_sprites.append(spr)
		elif spr.modulate.a < 0.999 and not spr.has_meta(&"base_material"):
			ghosts += 1
	_check("oval: behind a building, what covers the player opens around them", opened > 0, "%d sprites" % opened)
	_check("oval: nothing behind the building is faded whole", ghosts == 0, "%d whole-faded" % ghosts)
	var centre: Variant = see.get_shader_parameter("hole_center") if see else null
	var want := Iso.to_screen(spot) - Vector2(0.0, float(Data.bal("render.see_through.chest", 30.0)))
	_check("oval: it is centred on the player's chest", centre is Vector2 and (centre as Vector2).distance_to(want) < 1.0,
		"%s vs %s" % [centre, want])
	# Walk away: every sprite gets its own look back.
	await _place(p0 + Vector2(0.0, 0.0))
	var restored := 0
	for spr: Sprite2D in opened_sprites:
		if is_instance_valid(spr) and spr.material != see and spr.material != see_sway and spr.modulate.a >= 0.999:
			restored += 1
	_check("oval: walking away gives every sprite its own look back",
		opened_sprites.size() > 0 and restored == opened_sprites.size(), "%d of %d" % [restored, opened_sprites.size()])


func _grazing_prop_stays_solid() -> void:
	var t := _open_spot()
	var oid := game.world.add_object({"type": "wardrobe", "x": t.x, "y": t.y, "rot": 0, "solid": true})
	game.renderer.refresh_tile(t)
	await _place(Vector2(t) + Vector2(3.5, 3.5))
	var ch: Dictionary = game.renderer._chunks.get(game.world.chunk_of(t.x, t.y), {})
	var sprites: Array = (ch.get("objs", {}) as Dictionary).get(oid, [])
	_check("oval: the test wardrobe is drawn", not sprites.is_empty(), "%d sprites" % sprites.size())
	if sprites.is_empty():
		return
	var rects: Array = []
	for spr: Sprite2D in sprites:
		rects.append(Rect2(spr.position + spr.offset, spr.region_rect.size))
	# Step the player straight up the screen from the wardrobe and find a
	# spot where its picture only grazes the feet and one where it hides
	# the legs.
	var min_cover := float(Data.bal("render.see_through.min_cover", 0.2))
	var graze := Vector2.INF
	var hide := Vector2.INF
	for i in range(12, 120):
		var k := float(i) * 0.05
		var p := Vector2(t) + Vector2(0.5 - k, 0.5 - k)
		var ps := Iso.to_screen(p)
		var share := WorldRenderer.cover_share(rects, Rect2(ps.x - 16.0, ps.y - 60.0, 32.0, 64.0))
		if hide == Vector2.INF and share >= 0.5:
			hide = p
		if graze == Vector2.INF and share > 0.0 and share < min_cover * 0.75:
			graze = p
	_check("oval: found spots where the wardrobe grazes and hides the player",
		graze != Vector2.INF and hide != Vector2.INF, "graze %s, hide %s" % [graze, hide])
	if graze == Vector2.INF or hide == Vector2.INF:
		return
	var see := _material("seethrough_material")
	await _place(graze)
	var solid := 0
	for spr: Sprite2D in sprites:
		if (see == null or spr.material != see) and spr.modulate.a >= 0.999:
			solid += 1
	_check("oval: a wardrobe that only grazes the feet stays solid", solid == sprites.size(),
		"%d of %d solid" % [solid, sprites.size()])
	await _place(hide)
	var opened := 0
	for spr: Sprite2D in sprites:
		if see != null and spr.material == see and spr.modulate.a >= 0.999:
			opened += 1
	_check("oval: a wardrobe hiding the legs opens around the player", opened == sprites.size(),
		"%d of %d opened" % [opened, sprites.size()])
	game.world.remove_object(oid)
	game.renderer.refresh_tile(t)


## An open patch of ground near the spawn, with nothing built or standing on
## it within [param rad] tiles.
func _open_spot(rad: int = 6) -> Vector2i:
	var w := game.world
	var c := Vector2i(w.spawn_point)
	for r in range(4, 80, 2):
		for dy in range(-r, r + 1, 2):
			for dx in range(-r, r + 1, 2):
				var t := c + Vector2i(dx, dy)
				game.streamer.ensure_around(Vector2(t))
				if _clear_around(t, rad):
					return t
	return c


func _clear_around(t: Vector2i, rad: int) -> bool:
	var w := game.world
	for y in range(t.y - rad, t.y + rad + 1):
		for x in range(t.x - rad, t.x + rad + 1):
			if not w.in_bounds(x, y) or w.building_at(x, y) != 0:
				return false
			if not (w.obj_at.get(w.idx(x, y), []) as Array).is_empty():
				return false
			for side in [WorldData.Side.N, WorldData.Side.W]:
				if w.has_edge(side, x, y):
					return false
	for v: Dictionary in w.vehicles:
		if Vector2(float(v["x"]), float(v["y"])).distance_to(Vector2(t)) < float(rad) + 3.0:
			return false
	return true


# --- user files -------------------------------------------------------------------

func _slots() -> PackedStringArray:
	var d := DirAccess.open("user://saves")
	return d.get_directories() if d else PackedStringArray()


func _backup_user_files() -> void:
	_records = FileAccess.get_file_as_string("user://records.json") if FileAccess.file_exists("user://records.json") else ""
	_platform = FileAccess.get_file_as_string("user://platform.json") if FileAccess.file_exists("user://platform.json") else ""
	_settings = FileAccess.get_file_as_string(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else ""
	_slots_before = _slots()


func _restore_user_files() -> void:
	for p: Array in [["user://records.json", _records], ["user://platform.json", _platform], [Settings.PATH, _settings]]:
		if str(p[1]) == "":
			if FileAccess.file_exists(str(p[0])):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(str(p[0])))
		else:
			var f := FileAccess.open(str(p[0]), FileAccess.WRITE)
			f.store_string(str(p[1]))
	for sl in _slots():
		if not sl in _slots_before:
			SaveManager.delete_slot(sl)


func _finish() -> void:
	get_tree().paused = false
	print("%s: %d passed, %d failed" % [SUB, passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)
