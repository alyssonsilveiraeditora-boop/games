extends Node
## See move_run.gd.

const SEED := 6060
const SUB := "MOVE"
var game: GameSession
var failed := 0
var passed := 0
var _records := ""
var _settings := ""
var _platform := ""
var _slots_before: PackedStringArray = []
var _fps := 0
var _spot := Vector2.ZERO
var _next_vid := 950000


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
	# Movement runs on real frame time: hold it near 60 fps so the numbers
	# below mean the same on any machine.
	_fps = Engine.max_fps
	Engine.max_fps = 60
	await _boot()
	var t := _open_spot()
	_check("setup: found open ground to walk on", _clear_around(t, 6), str(t))
	_spot = Vector2(t) + Vector2(0.5, 0.5)
	await _eases_in()
	await _slides_to_a_stop()
	await _keys_follow_the_streets()
	await _turns_through_the_directions()
	await _breathes_standing_still()
	await _gaits_keep_pace_with_the_ground()
	await _camera_looks_ahead()
	await _walls_stop_at_once()
	await _cars_stop_the_feet()
	_zombies_step_out_of_time()
	_zombies_turn_round()
	_survivors_turn_round()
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
	# The checks below press directions on screen; the street keys have their own.
	Settings.values["game"]["move_keys"] = "screen"


## Puts the player at [param p], standing still, with nobody around.
func _place(p: Vector2) -> void:
	_release()
	game.streamer.ensure_around(p)
	game.player.world_pos = p
	game.player.set("velocity", Vector2.ZERO)
	game.player.sync()
	game.streamer.ensure_around(p)
	game.zombies.despawn_within(p, 40.0)
	# Nothing slows the test survivor down.
	game.player.s.survival.endurance = 100.0


func _open_spot() -> Vector2i:
	var w := game.world
	var c := Vector2i(w.spawn_point)
	# The start town is dense (clothing shops fill the suburbs since 0.7.3):
	# look far enough out to find open ground.
	for r in range(4, 200, 2):
		for dy in range(-r, r + 1, 2):
			for dx in range(-r, r + 1, 2):
				var t := c + Vector2i(dx, dy)
				# Unloaded sectors read as empty ground: load before looking.
				game.streamer.ensure_around(Vector2(t))
				if _clear_around(t, 6):
					return t
	push_error("move: no open ground near the spawn")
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


## Holds the screen direction [param dir] (and the run key with [param run]).
func _press(dir: Vector2, run: bool = false) -> void:
	_release()
	if dir.x > 0.0:
		Input.action_press("move_right", dir.x)
	elif dir.x < 0.0:
		Input.action_press("move_left", -dir.x)
	if dir.y > 0.0:
		Input.action_press("move_down", dir.y)
	elif dir.y < 0.0:
		Input.action_press("move_up", -dir.y)
	if run:
		Input.action_press("run")


func _release() -> void:
	for a: String in ["move_left", "move_right", "move_up", "move_down", "run", "sneak"]:
		Input.action_release(a)


func _walk_speed() -> float:
	var p := game.player
	return p._speed(p.s.survival.modifiers(p.s.body))


## Delta the game uses this frame (it caps long frames at 0.1 s).
func _dt() -> float:
	return minf(get_process_delta_time(), 0.1)


## Ground speed over the next frame, as a share of [param full].
func _frame_speed(full: float) -> float:
	var dt := _dt()
	var before := game.player.world_pos
	await get_tree().process_frame
	return game.player.world_pos.distance_to(before) / maxf(full * dt, 0.000001)


func _anim(a: String) -> Dictionary:
	return (Data.chars_meta.get("stand", {}) as Dictionary).get("anims", {}).get(a, {})


# --- starting and stopping ----------------------------------------------------

func _eases_in() -> void:
	_place(_spot)
	await _frames(10)
	var full := _walk_speed()
	_press(Vector2.RIGHT)
	var first: float = await _frame_speed(full)
	await _frames(20)
	var later: float = await _frame_speed(full)
	_release()
	_check("start: the first frame does not jump to full speed", first > 0.0 and first < 0.6,
		"%.2f of walking speed" % first)
	_check("start: walking speed within a third of a second", later > 0.9, "%.2f of walking speed" % later)


func _slides_to_a_stop() -> void:
	_place(_spot)
	await _frames(5)
	_press(Vector2.RIGHT)
	await _frames(60)
	_release()
	var from := game.player.world_pos
	var t := 0.0
	var stopped_at := -1.0
	for i in 40:
		var dt := _dt()
		var before := game.player.world_pos
		await get_tree().process_frame
		t += dt
		if stopped_at < 0.0 and game.player.world_pos == before:
			stopped_at = t
	var slide := game.player.world_pos.distance_to(from)
	_check("stop: a short slide instead of a dead stop", slide > 0.03 and slide < 0.3, "%.3f tiles" % slide)
	_check("stop: standing still within 0.4 s", stopped_at > 0.0 and stopped_at < 0.4, "%.2f s" % stopped_at)


# --- keys that follow the streets -------------------------------------------------

## With the default setting each key walks along a street (D along +x, W
## along -y) and two keys go straight across the screen (W + D to the right).
func _keys_follow_the_streets() -> void:
	Settings.values["game"]["move_keys"] = "grid"
	for case: Array in [[Vector2.RIGHT, Vector2(1, 0), "D walks along the street (+x)"],
			[Vector2.UP, Vector2(0, -1), "W walks along the street (-y)"],
			[Vector2(0.7071, -0.7071), Vector2(1, -1).normalized(), "W+D walks straight right on screen"]]:
		_place(_spot)
		await _frames(5)
		_press(case[0])
		await _frames(20)
		var p0 := game.player.world_pos
		await _frames(30)
		var d := game.player.world_pos - p0
		_release()
		_check("keys: " + str(case[2]), d.length() > 0.5 and d.normalized().dot(case[1]) > 0.995,
			"moved (%.2f, %.2f)" % [d.x, d.y])
	Settings.values["game"]["move_keys"] = "screen"


# --- turning ------------------------------------------------------------------

func _turns_through_the_directions() -> void:
	_place(_spot)
	await _frames(5)
	_press(Vector2.RIGHT)
	await _frames(30)
	var start := game.player.dir8
	_press(Vector2.LEFT)
	var seen := {}
	var settled_at := -1.0
	var t := 0.0
	var end := -1
	for i in 30:
		var dt := _dt()
		await get_tree().process_frame
		t += dt
		seen[game.player.dir8] = true
		end = game.player.dir8
		if settled_at < 0.0 and game.player.facing.dot(Iso.screen_dir_to_world(Vector2.LEFT)) > 0.999:
			settled_at = t
	_release()
	var between := 0
	for d: int in seen.keys():
		if d != start and d != end:
			between += 1
	_check("turn: turning round shows the directions in between", between >= 2,
		"from d%d to d%d via %d others" % [start, end, between])
	_check("turn: a half turn takes under 0.35 s", settled_at > 0.0 and settled_at < 0.35, "%.2f s" % settled_at)


# --- animation ----------------------------------------------------------------

func _breathes_standing_still() -> void:
	_place(_spot)
	await _frames(30)
	var cols := {}
	for i in 180:
		await get_tree().process_frame
		# packed sheets: each distinct picture has its own crop rect
		cols[game.player.sprite.body.region_rect.position] = true
	_check("idle: standing still breathes (the picture changes)", cols.size() >= 3,
		"%d different frames in 3 s" % cols.size())


## Walks (or runs, or sneaks) for a second and a half and returns the
## animation shown and how many cycle frames passed per tile travelled.
func _gait(run: bool, sneak: bool) -> Dictionary:
	_place(_spot + Vector2(-3.0, 0.0))
	await _frames(5)
	_press(Iso.world_dir_to_screen(Vector2(1, 0)), run)
	if sneak:
		Input.action_press("sneak")
	await _frames(30)
	var anim := game.player.sprite.anim
	var frames := 0.0
	var dist := 0.0
	var count := float(_anim(anim).get("count", 1))
	for i in 60:
		var f0 := game.player.sprite.frame_f
		var p0 := game.player.world_pos
		await get_tree().process_frame
		if game.player.sprite.anim == anim:
			frames += fposmod(game.player.sprite.frame_f - f0, count)
		dist += game.player.world_pos.distance_to(p0)
	_release()
	return {"anim": anim, "per_tile": frames / maxf(dist, 0.001), "dist": dist}


func _gaits_keep_pace_with_the_ground() -> void:
	for g: Array in [["walk", false, false], ["run", true, false], ["sneak", false, true]]:
		var r: Dictionary = await _gait(bool(g[1]), bool(g[2]))
		var want := str(g[0])
		_check("gait: %s shows the %s cycle" % [want, want], str(r["anim"]) == want, "showed %s" % r["anim"])
		var info := _anim(want)
		var drawn := float(info.get("speed", 0.0))
		# Frames per tile the cycle was drawn for: fps / drawn speed.
		var ideal := float(info.get("fps", 1)) / drawn if drawn > 0.0 else 0.0
		var got := float(r["per_tile"])
		_check("gait: the %s cycle keeps pace with the ground (feet do not skate)" % want,
			ideal > 0.0 and absf(got - ideal) <= ideal * 0.15,
			"%.2f frames per tile, drawn for %.2f" % [got, ideal])


# --- camera -------------------------------------------------------------------

func _camera_offset() -> Vector2:
	var p := game.player
	return game.camera.position - (Iso.to_screen(p.world_pos, p.height) + Vector2(0, -28))


func _camera_looks_ahead() -> void:
	_place(_spot + Vector2(-3.0, 0.0))
	await _frames(60)
	var still := _camera_offset().length()
	var dir := Iso.world_dir_to_screen(Vector2(1, 0))
	_press(dir)
	await _frames(70)
	var ahead := _camera_offset().dot(dir)
	_release()
	await _frames(120)
	var back := _camera_offset().length()
	_check("camera: looks ahead of a walking player", ahead > 5.0, "%.1f px ahead" % ahead)
	_check("camera: centred again on a player standing still", still < 2.0 and back < 3.0,
		"%.1f px before, %.1f px after" % [still, back])


# --- walls --------------------------------------------------------------------

func _walls_stop_at_once() -> void:
	var w := game.world
	var t := Vector2i(_spot)
	var wy := t.y
	for x in range(t.x - 5, t.x + 6):
		w.set_edge(WorldData.Side.N, x, wy, "brick")
	# Walk into the wall for a second, then away from it.
	_place(Vector2(t.x + 0.5, wy + 1.2))
	await _frames(5)
	_press(Iso.world_dir_to_screen(Vector2(0, -1)))
	await _frames(60)
	var at_wall := game.player.world_pos
	_press(Iso.world_dir_to_screen(Vector2(0, 1)))
	await _frames(9)
	var away := game.player.world_pos.y - at_wall.y
	_check("wall: walking into a wall goes no further", at_wall.y > float(wy) + 0.2, "y %.3f, wall at %d" % [at_wall.y, wy])
	_check("wall: turning away from a wall leaves it at once (no speed built up against it)", away > 0.1,
		"%.3f tiles in 0.15 s" % away)
	# Into the wall at 45 degrees: slides along it.
	_place(Vector2(t.x - 3.5, wy + 0.6))
	await _frames(5)
	var full := _walk_speed()
	_press(Iso.world_dir_to_screen(Vector2(1, -1).normalized()))
	await _frames(30)
	var x0 := game.player.world_pos.x
	var dt_sum := 0.0
	for i in 30:
		dt_sum += _dt()
		await get_tree().process_frame
	var along := (game.player.world_pos.x - x0) / maxf(dt_sum, 0.001)
	_release()
	_check("wall: sliding along a wall keeps going", along > full * 0.707 * 0.6, "%.2f tiles/s along it" % along)
	for x in range(t.x - 5, t.x + 6):
		w.set_edge(WorldData.Side.N, x, wy, "")


# --- parked cars ----------------------------------------------------------------

## Found by this test: a parked car pushed the player back after the move,
## so the speed stayed up and the walk cycle played on the spot.
func _cars_stop_the_feet() -> void:
	_next_vid += 1
	var car := {
		"vid": _next_vid, "model": "sedan_blue", "x": _spot.x + 1.5, "y": _spot.y, "heading": PI / 2.0,
		"speed": 0.0, "fuel": 10.0, "fuel_max": 50.0, "battery": 1.0, "engine": 1.0,
		"tires": [1.0, 1.0, 1.0, 1.0], "body": 1.0, "lights": true, "headlights_on": false,
		"locked": true, "key_in": false, "key_id": _next_vid, "alarm": false, "running": false,
		"trunk": {"loot": "car_trunk", "gen": true, "items": [], "cap": 30.0, "cold": false},
		"glove": {"loot": "car_glovebox", "gen": true, "items": [], "cap": 2.0, "cold": false},
		"wreck": false,
	}
	game.world.vehicles.append(car)
	_place(_spot + Vector2(-1.5, 0.0))
	game.vehicles._near_t = 0.0
	await _frames(5)
	# Straight at the side of the car, for a second and a half.
	_press(Iso.world_dir_to_screen(Vector2(1, 0)))
	await _frames(60)
	var anims := {}
	var moved := 0.0
	for i in 30:
		var p0 := game.player.world_pos
		await get_tree().process_frame
		anims[game.player.sprite.anim] = true
		moved += game.player.world_pos.distance_to(p0)
	_release()
	game.world.vehicles.erase(car)
	game.vehicles._near_t = 0.0
	_check("car: walking into a parked car stops at it", moved < 0.25, "%.3f tiles in half a second" % moved)
	_check("car: and the feet stop too (no walking on the spot)", not anims.has("walk"), "showed %s" % ", ".join(anims.keys()))


# --- zombies and survivors ----------------------------------------------------

func _zombie(seed_v: int) -> ZombieNode:
	var z := Zombie.new()
	z.seed = seed_v
	z.pos = _spot + Vector2(2.0, 2.0)
	z._last_pos = z.pos
	z.facing = Vector2(1, 0)
	z.state = "wander"
	var n := ZombieNode.new()
	add_child(n)
	n.bind(z)
	return n


func _zombies_step_out_of_time() -> void:
	var phases := {}
	var nodes: Array[ZombieNode] = []
	for i in 4:
		var n := _zombie(1000 + i * 77)
		n.update_visual(1.0 / 60.0)
		nodes.append(n)
		phases[snappedf(n.sprite.frame_f, 0.01)] = true
	_check("zombies: a crowd does not step in time", phases.size() >= 3,
		"%d different points of the cycle among 4" % phases.size())
	for n in nodes:
		n.queue_free()


func _zombies_turn_round() -> void:
	var n := _zombie(4242)
	for i in 60:
		n.update_visual(1.0 / 60.0)
	var start := n.sprite.dir
	n.z.facing = Vector2(-1, 0)
	var seen := {}
	for i in 40:
		n.update_visual(1.0 / 60.0)
		seen[n.sprite.dir] = true
	var end := n.sprite.dir
	var between := 0
	for d: int in seen.keys():
		if d != start and d != end:
			between += 1
	_check("zombies: turning round shows the directions in between", between >= 2,
		"from d%d to d%d via %d others" % [start, end, between])
	_check("zombies: they end up facing the new way", end == Iso.dir8_from_world(Vector2(-1, 0)), "d%d" % end)
	n.queue_free()


func _survivors_turn_round() -> void:
	if game.npcs.npcs.is_empty():
		_check("survivors: there are survivors to test", false)
		return
	var npc: Dictionary = game.npcs.npcs[0]
	var n := NpcNode.new()
	add_child(n)
	n.bind(npc)
	var at := NpcSystem.pos_of(npc)
	# The player comes close on one side, then on the other.
	for i in 60:
		n.update_visual(1.0 / 60.0, at + Vector2(3.0, 0.0))
	var start := n.sprite.dir
	var seen := {}
	for i in 40:
		n.update_visual(1.0 / 60.0, at + Vector2(-3.0, 0.0))
		seen[n.sprite.dir] = true
	var end := n.sprite.dir
	var between := 0
	for d: int in seen.keys():
		if d != start and d != end:
			between += 1
	_check("survivors: turn to face the player instead of snapping", between >= 2,
		"from d%d to d%d via %d others" % [start, end, between])
	n.queue_free()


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
