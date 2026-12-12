extends Node
## See drive_run.gd.

const SEED := 5150
const SUB := "DRIVE"
var game: GameSession
var failed := 0
var passed := 0
var _records := ""
var _settings := ""
var _platform := ""
var _slots_before: PackedStringArray = []
var _next_vid := 900000
var _fps := 0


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
	# Driving runs on real frame time: hold it near 60 fps so the distances
	# below mean the same on any machine.
	_fps = Engine.max_fps
	Engine.max_fps = 60
	await _boot()
	await _reach_and_highlight()
	await _car_into_car()
	await _wall_scrape()
	await _turn_to_the_direction_pressed()
	await _keys_steer_along_the_streets()
	await _reverse_from_behind()
	await _start_with_any_direction()
	await _classic_controls()
	await _camera_looks_ahead()
	await _one_picture_per_heading()
	_finish()


func _boot() -> void:
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	game.zombies.despawn_within(game.player.world_pos, 80.0)
	Settings.values["game"]["drive_mode"] = "screen"
	# The checks below press directions on screen; the street keys have their own.
	Settings.values["game"]["move_keys"] = "screen"


func _place(p: Vector2) -> void:
	game.streamer.ensure_around(p)
	game.player.world_pos = p
	game.player.sync()
	game.streamer.ensure_around(p)
	game.zombies.despawn_within(p, 40.0)


# --- reach through walls, the lit target -------------------------------------

func _reach_and_highlight() -> void:
	var w := game.world
	var found := false
	for oid in w.objects.keys():
		var o: Dictionary = w.objects[oid]
		if o.get("cont") == null or int(o["fw"]) != 1 or int(o["fh"]) != 1:
			continue
		var x := int(o["x"])
		var y := int(o["y"])
		var bid := w.building_at(x, y)
		if bid == 0:
			continue
		# A walkable tile outside, across a wall, and one inside next to it.
		var outside := Vector2i(-1, -1)
		for d: Array in [[Vector2i(-1, 0), WorldData.Side.W, Vector2i(x, y)], [Vector2i(0, -1), WorldData.Side.N, Vector2i(x, y)],
				[Vector2i(1, 0), WorldData.Side.W, Vector2i(x + 1, y)], [Vector2i(0, 1), WorldData.Side.N, Vector2i(x, y + 1)]]:
			var n: Vector2i = Vector2i(x, y) + (d[0] as Vector2i)
			var e: Vector2i = d[2]
			if w.building_at(n.x, n.y) == bid or not w.walkable(n.x, n.y):
				continue
			if w.edge_kind(int(d[1]), e.x, e.y) == WorldData.Kind.WALL:
				outside = n
		var inside := Vector2i(-1, -1)
		for d: Vector2i in [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1)]:
			var n := Vector2i(x, y) + d
			if w.building_at(n.x, n.y) == bid and w.walkable(n.x, n.y) and game.physics.reach_clear(Vector2(n) + Vector2(0.5, 0.5), Vector2(x + 0.5, y + 0.5)):
				inside = n
		if outside.x < 0 or inside.x < 0:
			continue
		found = true
		var at := Vector2(x + 0.5, y + 0.5)
		_place(Vector2(outside) + Vector2(0.5, 0.5))
		await _frames(2)
		_check("reach: a container behind a wall is not offered from outside", not _offers(at, int(oid)),
			"%s at %d,%d from %s" % [o["type"], x, y, outside])
		_place(Vector2(inside) + Vector2(0.5, 0.5))
		await _frames(2)
		_check("reach: the same container is offered from the room", _offers(at, int(oid)), "from %s" % inside)
		# The target of the interact key lights up, and goes dark again.
		game.player.facing = (at - game.player.world_pos).normalized()
		game.hud._update_hint()
		var lit: Array = game.renderer._highlighted
		var ch: Dictionary = game.renderer._chunks.get(w.chunk_of(x, y), {})
		var own_v: Variant = (ch.get("objs", {}) as Dictionary).get(int(oid), [])
		var own: Array = own_v if own_v is Array else [own_v]
		var all_lit := not lit.is_empty() and lit == own
		var before: Array = []
		for s in own:
			before.append((s as CanvasItem).get_meta(&"base_material", null) if is_instance_valid(s) else null)
		for s in lit:
			var mat: Material = (s as CanvasItem).material if is_instance_valid(s) else null
			all_lit = all_lit and mat != null and (mat == game.renderer.highlight_material or mat == game.renderer.highlight_sway_material)
		_check("highlight: the interact key's target is lit", all_lit, "%d of its %d sprites" % [lit.size(), own.size()])
		var was: Array = lit.duplicate()
		game.player.state = "action"
		game.hud._update_hint()
		game.player.state = "normal"
		var dark := true
		for i in was.size():
			var s: Variant = was[i]
			dark = dark and (not is_instance_valid(s) or (s as CanvasItem).material == before[i])
		_check("highlight: it goes dark when there is no target", dark and game.renderer._highlighted.is_empty())
		break
	if not found:
		_check("reach: found a container against an outer wall", false)


func _offers(at: Vector2, oid: int) -> bool:
	for t: Dictionary in game.interactions.targets(at):
		if str(t["type"]) == "object" and int(t["oid"]) == oid:
			return true
	return false


# --- cars ---------------------------------------------------------------------

## A clear rectangle of open ground: no buildings, edges, props, water or
## cars. Looks around the player, then further out of town.
func _open(size: Vector2i) -> Rect2i:
	var w := game.world
	var home := game.player.world_pos
	for off: Vector2 in [Vector2.ZERO, Vector2(160, 0), Vector2(-160, 0), Vector2(0, 160), Vector2(0, -160),
			Vector2(320, 0), Vector2(-320, 0), Vector2(0, 320), Vector2(0, -320), Vector2(320, 320), Vector2(-320, -320)]:
		if off != Vector2.ZERO:
			_place(home + off)
		var p := game.player.tile()
		for rad in range(0, 48, 3):
			for dy in range(-rad, rad + 1, 3):
				for dx in range(-rad, rad + 1, 3):
					if maxi(absi(dx), absi(dy)) != rad:
						continue
					var r := Rect2i(p + Vector2i(dx, dy), size)
					if _clear(w, r):
						return r
	return Rect2i()


func _clear(w: WorldData, r: Rect2i) -> bool:
	for y in range(r.position.y - 1, r.end.y + 1):
		for x in range(r.position.x - 1, r.end.x + 1):
			if not w.in_bounds(x, y) or not w.walkable(x, y) or w.building_at(x, y) != 0:
				return false
			if w.edge_blocks_move(WorldData.Side.N, x, y) or w.edge_blocks_move(WorldData.Side.W, x, y):
				return false
	for v in w.vehicles:
		if Rect2(r.grow(4)).has_point(Vector2(float(v["x"]), float(v["y"]))):
			return false
	return true


func _car(model: String, pos: Vector2, heading: float, running: bool = true) -> Dictionary:
	_next_vid += 1
	var v := {
		"vid": _next_vid, "model": model, "x": pos.x, "y": pos.y, "heading": heading,
		"speed": 0.0, "fuel": 50.0, "fuel_max": 50.0, "battery": 1.0, "engine": 1.0,
		"tires": [1.0, 1.0, 1.0, 1.0], "body": 1.0, "lights": true, "headlights_on": false,
		"locked": false, "key_in": true, "key_id": _next_vid, "alarm": false, "running": running,
		"trunk": {"loot": "car_trunk", "gen": true, "items": [], "cap": 30.0, "cold": false},
		"glove": {"loot": "car_glovebox", "gen": true, "items": [], "cap": 2.0, "cold": false},
		"wreck": false,
	}
	game.world.vehicles.append(v)
	game.vehicles._near_t = 0.0
	return v


func _drive(v: Dictionary) -> void:
	_place(Vector2(float(v["x"]), float(v["y"])))
	game.vehicles._near_t = 0.0
	await _frames(2)
	game.vehicles.enter(v)
	await _frames(2)


func _leave() -> void:
	_release()
	if not game.vehicles.driving.is_empty():
		game.vehicles.driving["speed"] = 0.0
		game.vehicles.exit_vehicle()
	await _frames(2)


func _remove(v: Dictionary) -> void:
	game.world.vehicles.erase(v)
	game.vehicles._near_t = 0.0


## Holds the movement keys for a direction on screen (analog strengths).
func _press(dir: Vector2) -> void:
	_release()
	if dir.x > 0.0:
		Input.action_press("move_right", dir.x)
	elif dir.x < 0.0:
		Input.action_press("move_left", -dir.x)
	if dir.y > 0.0:
		Input.action_press("move_down", dir.y)
	elif dir.y < 0.0:
		Input.action_press("move_up", -dir.y)


func _release() -> void:
	for a: String in ["move_left", "move_right", "move_up", "move_down", "run"]:
		Input.action_release(a)


func _c(v: Dictionary) -> Vector2:
	return Vector2(float(v["x"]), float(v["y"]))


func _h(v: Dictionary) -> Vector2:
	var m: Dictionary = Data.vehicles_meta.get("models", {}).get(str(v["model"]), {})
	return Vector2(float(m.get("length", 4.3)) * 0.5, float(m.get("width", 1.8)) * 0.5)


func _ang(a: float, b: float) -> float:
	return rad_to_deg(absf(wrapf(a - b, -PI, PI)))


func _car_into_car() -> void:
	var r := _open(Vector2i(26, 12))
	_check("cars: found open ground", r.size != Vector2i.ZERO)
	if r.size == Vector2i.ZERO:
		return
	var o := Vector2(r.position) + Vector2(0, 6)
	# The report: a pickup's nose in a box van parked across the road.
	var a := _car("pickup_gray", o + Vector2(4, 0), 0.0)
	var b := _car("van_white", o + Vector2(13, 0.6), PI / 2.0, false)
	var b_at := _c(b)
	# Classic keys (W): the collision is the same in both steering modes.
	Settings.values["game"]["drive_mode"] = "classic"
	await _drive(a)
	_press(Vector2.UP)
	var deepest := 0.0
	var top := 0.0
	for i in 240:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
		top = maxf(top, float(a["speed"]))
		deepest = maxf(deepest, GridPhysics.obb_mtv(_c(a), _h(a), float(a["heading"]), _c(b), _h(b), float(b["heading"])).length())
	_release()
	Settings.values["game"]["drive_mode"] = "screen"
	var touching := GridPhysics.obb_mtv(_c(a), _h(a) + Vector2(0.25, 0.25), float(a["heading"]), _c(b), _h(b), float(b["heading"])) != Vector2.ZERO
	_check("cars: driving into a parked car never goes into it", deepest < 0.05 and top > 3.0, "deepest %.2f tiles, top speed %.1f" % [deepest, top])
	_check("cars: and the car ends up against it", touching and absf(float(a["speed"])) < 1.0,
		"gap %.2f speed %.2f" % [_c(a).distance_to(_c(b)), float(a["speed"])])
	_check("cars: the parked car stays where it was", _c(b) == b_at)
	await _leave()
	_remove(a)
	_remove(b)


func _wall_scrape() -> void:
	for mode: String in ["classic", "screen"]:
		var r := _open(Vector2i(30, 12))
		if r.size == Vector2i.ZERO:
			_check("wall: found open ground", false)
			return
		var w := game.world
		var wy := r.position.y + 8
		for x in range(r.position.x, r.end.x):
			w.set_edge(WorldData.Side.N, x, wy, "brick")
		Settings.values["game"]["drive_mode"] = mode
		# Classic: the car points 20 degrees into the wall and W is held.
		# Screen: the direction pressed is 20 degrees into the wall.
		var into := deg_to_rad(20.0)
		var a := _car("sedan_blue", Vector2(r.position.x + 4.0, wy - 1.7), into if mode == "classic" else 0.0)
		await _drive(a)
		var x0 := float(a["x"])
		_press(Vector2.UP if mode == "classic" else Iso.world_dir_to_screen(Vector2.from_angle(into)))
		var deepest := 0.0
		var touched := false
		for i in 210:
			await get_tree().process_frame
			game.zombies.despawn_within(_c(a), 30.0)
			var c := _c(a)
			var out := game.physics.resolve_obb(c, _h(a), float(a["heading"]))
			deepest = maxf(deepest, out.distance_to(c))
			touched = touched or game.physics.resolve_obb(c, _h(a) + Vector2(0.05, 0.05), float(a["heading"])) != c
		_release()
		var along := float(a["x"]) - x0
		_check("wall (%s): a car steered into a wall never goes into it" % mode, deepest < 0.02, "deepest %.3f" % deepest)
		_check("wall (%s): it scrapes along the wall instead of stopping dead" % mode, touched and along > 6.0,
			"%.1f tiles along, heading %.0f deg" % [along, rad_to_deg(float(a["heading"]))])
		Settings.values["game"]["drive_mode"] = "screen"
		await _leave()
		_remove(a)
		for x in range(r.position.x, r.end.x):
			w.set_edge(WorldData.Side.N, x, wy, "")


## Screen right and up and the world headings they mean.
const H_RIGHT := -0.25 * PI
const H_UP := -0.75 * PI


func _turn_to_the_direction_pressed() -> void:
	var r := _open(Vector2i(24, 24))
	if r.size == Vector2i.ZERO:
		_check("turn: found open ground", false)
		return
	var a := _car("sedan_red", Vector2(r.get_center()), H_RIGHT)
	await _drive(a)
	var s0 := Iso.to_screen(_c(a))
	_press(Vector2.UP)
	for i in 180:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
	_release()
	var s1 := Iso.to_screen(_c(a))
	_check("turn: a car facing right turns up when up is pressed", _ang(float(a["heading"]), H_UP) < 6.0,
		"heading off by %.1f deg" % _ang(float(a["heading"]), H_UP))
	_check("turn: and drives up the screen", s0.y - s1.y > 60.0, "%.0f px up" % (s0.y - s1.y))
	await _leave()
	_remove(a)


## Easy steering with the default keys: D drives along the street (+x) and
## W + D straight right across the screen.
func _keys_steer_along_the_streets() -> void:
	Settings.values["game"]["move_keys"] = "grid"
	for case: Array in [[Vector2.RIGHT, H_RIGHT, 0.0, "D drives along the street (+x)"],
			[Vector2(0.7071, -0.7071), H_UP, H_RIGHT, "W+D drives straight right on screen"]]:
		var r := _open(Vector2i(24, 24))
		if r.size == Vector2i.ZERO:
			_check("keys: found open ground", false)
			break
		var a := _car("sedan_blue", Vector2(r.get_center()), float(case[1]))
		await _drive(a)
		_press(case[0])
		for i in 150:
			await get_tree().process_frame
			game.zombies.despawn_within(_c(a), 30.0)
		_release()
		_check("keys: " + str(case[3]), _ang(float(a["heading"]), float(case[2])) < 6.0,
			"heading off by %.1f deg" % _ang(float(a["heading"]), float(case[2])))
		await _leave()
		_remove(a)
	Settings.values["game"]["move_keys"] = "screen"


func _reverse_from_behind() -> void:
	var r := _open(Vector2i(24, 24))
	if r.size == Vector2i.ZERO:
		_check("reverse: found open ground", false)
		return
	var a := _car("sedan_white", Vector2(r.get_center()), H_UP)
	await _drive(a)
	var s0 := Iso.to_screen(_c(a))
	_press(Vector2.DOWN)
	var lowest := 0.0
	for i in 150:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
		lowest = minf(lowest, float(a["speed"]))
	_release()
	var s1 := Iso.to_screen(_c(a))
	_check("reverse: pressing behind a standing car reverses it", lowest < -1.0 and s1.y - s0.y > 20.0,
		"speed %.1f, %.0f px down" % [lowest, s1.y - s0.y])
	_check("reverse: still facing the same way", _ang(float(a["heading"]), H_UP) < 10.0)
	await _leave()
	_remove(a)


func _start_with_any_direction() -> void:
	var r := _open(Vector2i(20, 20))
	if r.size == Vector2i.ZERO:
		_check("start: found open ground", false)
		return
	# Holding up (W) to start: the key turn used to be cancelled by the very
	# key held to start it. Then any other direction.
	for dir: Vector2 in [Vector2.UP, Vector2.RIGHT]:
		var a := _car("police", Vector2(r.get_center()), 0.0, false)
		await _drive(a)
		game._start_cd = 0.0
		_press(dir)
		for i in 180:
			await get_tree().process_frame
			if bool(a["running"]):
				break
		var went := float(a["speed"])
		for i in 30:
			await get_tree().process_frame
		_release()
		_check("start: holding %s with the engine off starts it" % ("up" if dir == Vector2.UP else "right"), bool(a["running"]))
		_check("start: and the car then drives off", absf(float(a["speed"])) > absf(went) + 0.5, "speed %.1f" % float(a["speed"]))
		await _leave()
		_remove(a)


func _classic_controls() -> void:
	var r := _open(Vector2i(24, 24))
	if r.size == Vector2i.ZERO:
		_check("classic: found open ground", false)
		return
	Settings.values["game"]["drive_mode"] = "classic"
	var a := _car("sedan_black", Vector2(r.position) + Vector2(4, 12), 0.0)
	await _drive(a)
	var x0 := float(a["x"])
	_press(Vector2.UP)
	for i in 90:
		await get_tree().process_frame
	var h1 := float(a["heading"])
	_check("classic: W drives forward along the car", float(a["x"]) - x0 > 2.0 and absf(rad_to_deg(h1)) < 2.0,
		"%.1f tiles, heading %.1f" % [float(a["x"]) - x0, rad_to_deg(h1)])
	_press(Vector2(0.7071, -0.7071))
	for i in 60:
		await get_tree().process_frame
	_release()
	_check("classic: D turns it clockwise", rad_to_deg(wrapf(float(a["heading"]) - h1, -PI, PI)) > 15.0,
		"%.1f deg" % rad_to_deg(wrapf(float(a["heading"]) - h1, -PI, PI)))
	Settings.values["game"]["drive_mode"] = "screen"
	await _leave()
	_remove(a)


func _camera_looks_ahead() -> void:
	var r := _open(Vector2i(28, 28))
	if r.size == Vector2i.ZERO:
		_check("camera: found open ground", false)
		return
	var a := _car("sedan_red", Vector2(r.position) + Vector2(4, 24), H_RIGHT)
	Settings.values["game"]["drive_mode"] = "classic"
	await _drive(a)
	_press(Vector2.UP)
	for i in 120:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
	var lead := (game.camera.position - Iso.to_screen(_c(a))).x
	_release()
	Settings.values["game"]["drive_mode"] = "screen"
	_check("camera: driving right, the view is ahead of the car", lead > 30.0, "%.0f px ahead at %.1f tiles/s" % [lead, float(a["speed"])])
	await _leave()
	_remove(a)


func _one_picture_per_heading() -> void:
	var a := _car("sedan_blue", game.player.world_pos + Vector2(3, 3), 0.0, false)
	game.vehicles.update_view(0.0)
	var frames: Array = Data.vehicles_meta["models"]["sedan_blue"]["frames"]
	var ok := frames.size() == 32
	var bad := ""
	for k in 32:
		a["heading"] = wrapf(k * TAU / 32.0 + 0.01, -PI, PI)
		game.vehicles.update_view(0.0)
		var s: Sprite2D = game.vehicles._nodes.get(int(a["vid"]))
		var rr: Array = frames[k]["rect"]
		if s == null or s.region_rect != Rect2(rr[0], rr[1], rr[2], rr[3]):
			ok = false
			bad += " %d" % k
	_check("picture: 32 car pictures, one per 11.25 deg of heading", ok, "wrong at" + bad if bad != "" else "%d frames" % frames.size())
	_remove(a)


# --- user files ---------------------------------------------------------------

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
	_release()
	Engine.max_fps = _fps
	get_tree().paused = false
	print("%s: %d passed, %d failed" % [SUB, passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)
