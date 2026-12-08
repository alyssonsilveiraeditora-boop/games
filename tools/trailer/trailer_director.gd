extends Node
## Trailer director: stages one shot of the real game (--shot=<name>) while
## the engine's Movie Maker records it, then writes <out>/<shot>.json with
## the frame range worth keeping ("start" .. "end").
##
## Everything on screen is the game itself: the director only picks the
## place, time and weather, spawns zombies, presses the player's movement
## keys and calls the same actions a player triggers (attack, chop, build).
## A black cover hides the loading frames before the shot rolls.

## Frame rate of the recording; matches --fixed-fps in record.sh.
const MOVIE_FPS := 30
const SEED := 12345
const CAM_LIFT := Vector2(0, -28)

var game: GameSession
var shot := ""
var out := ""
var rng := RandomNumberGenerator.new()

var _cover: ColorRect
var _start_frame := -1
## World point the camera looks at while [member _cam_free] is set.
var cam_world := Vector2.ZERO
var _cam_free := false
## World point the player walks to (steered by key presses), or INF.
var _goal := Vector2.INF
var _goal_run := false
var _held: Array[String] = []


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return def


func _ready() -> void:
	process_priority = 1000
	rng.seed = 2004
	shot = _arg("shot", "test")
	out = _arg("out", "/tmp")
	var layer := CanvasLayer.new()
	layer.layer = 128
	add_child(layer)
	_cover = ColorRect.new()
	_cover.color = Color.BLACK
	_cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_cover)
	Settings.values["game"]["tutorial"] = false
	if not has_method("shot_" + shot):
		push_error("trailer: no shot %s" % shot)
		get_tree().quit(1)
		return
	await call("shot_" + shot)
	_finish()


func _process(_delta: float) -> void:
	if game == null or not is_instance_valid(game):
		return
	if _cam_free:
		game.camera.position = Iso.to_screen(cam_world) + CAM_LIFT
	_steer()


# --- Shot plumbing -------------------------------------------------------------

## Starts a fresh survivor run and waits until it is on screen.
func _start(hour: float, weather_kind: String = "clear", zoom: int = 2, seed: int = SEED) -> void:
	var mode: Dictionary = Data.modes.get("survivor", {})
	Router.pending_world = {"mode": "survivor", "options": (mode.get("options", {}) as Dictionary).duplicate(true), "seed": seed}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _wait(0.5)
	game = get_tree().current_scene as GameSession
	game.clock.hours = hour
	_weather(weather_kind)
	game._zoom_i = zoom
	game.camera.zoom = Vector2.ONE * float(GameSession.ZOOMS[zoom])
	game.hud.visible = false
	# The trailer has its own score; keep the game's sounds and ambience.
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), -80.0)


## Sets the weather at once (no slow blend) and holds it.
func _weather(kind: String) -> void:
	var w := game.weather
	w.set_kind(kind)
	w.rain = w._target_rain
	w.fog = w._target_fog
	w.cloud = w._target_cloud
	w._next_change = 9999.0


## Lifts the black cover: from here on the footage is kept.
func _roll() -> void:
	await _wait(0.1)
	_cover.visible = false
	_start_frame = Engine.get_frames_drawn()
	print("trailer: %s rolls at frame %d" % [shot, _start_frame])


func _finish() -> void:
	var end := Engine.get_frames_drawn()
	var f := FileAccess.open(out.path_join(shot + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"shot": shot, "start": _start_frame, "end": end, "fps": MOVIE_FPS}))
	f.close()
	print("trailer: %s frames %d..%d" % [shot, _start_frame, end])
	for a in _held:
		Input.action_release(a)
	if game != null and game.slot != "":
		SaveManager.delete_slot(game.slot)
	get_tree().quit(0)


func _wait(secs: float) -> void:
	await get_tree().create_timer(secs).timeout


# --- Staging helpers -----------------------------------------------------------

## Moves the player (and the camera) to [param p] and loads the area.
func _place(p: Vector2) -> void:
	game.player.world_pos = p
	game.player.sync()
	game.streamer.ensure_around(p)
	game.camera.position = Iso.to_screen(p) + CAM_LIFT
	game.camera.reset_smoothing()


## Hides the player and lets the camera move on its own; zombies stop
## noticing the (hidden) player so they keep to their own business.
func _camera_only(at: Vector2) -> void:
	game.player.visible = false
	_blind(true)
	cam_world = at
	_cam_free = true
	game.camera.position_smoothing_enabled = false


func _blind(on: bool) -> void:
	var zb: Dictionary = Data.balance["zombie"]
	zb["sight_day"] = 0.0 if on else 15.0
	zb["sight_night"] = 0.0 if on else 6.0


## Glides the free camera from [param a] to [param b] over [param secs].
func _glide(a: Vector2, b: Vector2, secs: float) -> void:
	var t := 0.0
	while t < secs:
		var k := t / secs
		cam_world = a.lerp(b, k * k * (3.0 - 2.0 * k) * 0.35 + k * 0.65)
		# The renderer and the streamer follow the player, so it rides along.
		game.player.world_pos = cam_world
		await get_tree().process_frame
		t += get_process_delta_time()


func _give(ids: Array, equip_first: bool = true) -> void:
	var s := game.survivor
	for i in ids.size():
		var it := Items.make(str(ids[i]))
		if i == 0 and equip_first:
			s.equip_item(it, "primary")
		else:
			s.main.add(it)
	game.player.refresh_look()


func _flashlight() -> void:
	_give(["flashlight", "battery"], false)
	if not game.player.flashlight_on:
		game.toggle_flashlight()


func _spawn(center: Vector2, n: int, rmin: float, rmax: float, outfit: String = "") -> Array[Zombie]:
	var made: Array[Zombie] = []
	var tries := 0
	while made.size() < n and tries < n * 30:
		tries += 1
		var p := center + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(rmin, rmax)
		var t := Vector2i(int(floor(p.x)), int(floor(p.y)))
		if not game.world.walkable(t.x, t.y):
			continue
		var z := game.zombies.spawn_zombie(p, outfit)
		z.tier = Zombie.Tier.SHAMBLER
		z.crawler = false
		made.append(z)
	return made


## Sends [param zs] walking to [param to] (spread a little).
func _march(zs: Array[Zombie], to: Vector2, spread: float = 2.0) -> void:
	for z in zs:
		z.state = "migrate"
		z.state_t = 0.0
		z.target = to + Vector2(rng.randf_range(-spread, spread), rng.randf_range(-spread, spread))


func _chase(zs: Array[Zombie]) -> void:
	for z in zs:
		z.awareness = 2.0
		z.last_seen = game.player.world_pos
		z.state = "chase"


func _walk_to(p: Vector2, run: bool = false) -> void:
	_goal = p
	_goal_run = run


func _stop() -> void:
	_goal = Vector2.INF
	_press({})


func _steer() -> void:
	if _goal == Vector2.INF or game.player.state not in ["normal"]:
		return
	var d := _goal - game.player.world_pos
	if d.length() < 0.25:
		_stop()
		return
	var sd := (Iso.to_screen(d.normalized()) - Iso.to_screen(Vector2.ZERO)).normalized()
	var keys := {}
	if sd.x > 0.05:
		keys["move_right"] = sd.x
	elif sd.x < -0.05:
		keys["move_left"] = -sd.x
	if sd.y > 0.05:
		keys["move_down"] = sd.y
	elif sd.y < -0.05:
		keys["move_up"] = -sd.y
	if _goal_run:
		keys["run"] = 1.0
	_press(keys)


func _press(keys: Dictionary) -> void:
	for a in _held.duplicate():
		if not keys.has(a):
			Input.action_release(a)
			_held.erase(a)
	for a: String in keys.keys():
		Input.action_press(a, float(keys[a]))
		if not (a in _held):
			_held.append(a)


## Faces [param p] and swings or fires the equipped weapon once.
func _attack(p: Vector2) -> void:
	var pl := game.player
	if pl.state != "normal":
		return
	pl.facing = (p - pl.world_pos).normalized()
	pl.dir8 = Iso.dir8_from_world(pl.facing)
	var mods: Dictionary = game.survivor.survival.modifiers(game.survivor.body)
	if game.survivor.is_firearm_equipped():
		pl._try_shoot(mods)
	else:
		pl._start_melee(mods)


func _nearest_zombie(p: Vector2, r: float) -> Zombie:
	var best: Zombie = null
	var bd := r
	for z in game.zombies.query(p, r):
		if z.state == "dead" or z.state == "down":
			continue
		var d := z.pos.distance_to(p)
		if d < bd:
			bd = d
			best = z
	return best


## Rect of the nearest building of [param btype] around the town, loading
## sectors ring by ring; Rect2i() when none.
func _building(btype: String) -> Rect2i:
	var c := WorldData.TOWN_SECTOR
	for r in 8:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				game.streamer.ensure_around(Vector2(WorldData.sector_rect(c + Vector2i(dx, dy)).get_center()))
				for b: Dictionary in game.world.buildings:
					if str(b.get("type", "")) != btype:
						continue
					var rc: Array = b["rect"]
					var rect := Rect2i(int(rc[0]), int(rc[1]), int(rc[2]), int(rc[3]))
					if game.world.is_sector_loaded(WorldData.sector_key(rect.position.x, rect.position.y)):
						return rect
	return Rect2i()


## A straight run of [param n] road tiles along +x or +y near [param from]:
## [start, step] or [] when none.
func _road(from: Vector2i, n: int) -> Array:
	var w := game.world
	for rad in range(0, 64):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dy)) != rad:
					continue
				var t := from + Vector2i(dx, dy)
				for step: Vector2i in [Vector2i(1, 0), Vector2i(0, 1)]:
					var ok := true
					for k in n:
						var q := t + step * k
						if not w.floor_name_at(q.x, q.y).begins_with("asphalt"):
							ok = false
							break
					if ok:
						return [t, step]
	return []


## Top-left of an open block (walkable, outside buildings, no edges or
## objects) of [param size] near [param from], or (-1, -1).
func _open_lot(from: Vector2i, size: Vector2i) -> Vector2i:
	var w := game.world
	for rad in range(0, 56):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dy)) != rad:
					continue
				var c := from + Vector2i(dx, dy)
				var ok := true
				for yy in range(c.y, c.y + size.y):
					for xx in range(c.x, c.x + size.x):
						if ok:
							ok = w.walkable(xx, yy) and w.building_at(xx, yy) == 0 and w.roof_at(xx, yy) == 0 \
								and not w.has_edge(WorldData.Side.N, xx, yy) and not w.has_edge(WorldData.Side.W, xx, yy) \
								and w.obj_at.get(w.idx(xx, yy), []).is_empty() and not w.is_water(xx, yy)
				if ok:
					return c
	return Vector2i(-1, -1)


func _sfx(id: String, p: Vector2, db: float = 0.0) -> void:
	Audio.play_at(id, p, db)


# --- Shots ----------------------------------------------------------------------
# Each shot_<name>() stages the scene, calls _roll() when the kept footage
# starts and returns when it ends. Lengths include a little handle on both
# ends for the edit.

## Test: the player walks a few tiles in the morning.
func shot_test() -> void:
	await _start(3.0, "clear", 2)
	var p := game.player.world_pos
	await _roll()
	_walk_to(p + Vector2(3, 0))
	await _wait(2.0)


## Dawn fog over an empty street, a few dead shapes drifting; the camera
## slides along the road.
func shot_dawn() -> void:
	await _start(0.4, "fog", 1)
	var rd := _road(game.player.tile() + Vector2i(0, -6), 18)
	var a := Vector2(rd[0] as Vector2i) + Vector2(0.5, 0.5)
	var step := Vector2(rd[1] as Vector2i)
	_place(a)
	_camera_only(a)
	game.zombies.despawn_within(a, 30.0)
	var zs := _spawn(a + step * 9.0, 4, 2.0, 6.0)
	_march(zs, a + step * 4.0, 3.0)
	await _wait(1.0)
	await _roll()
	await _glide(a, a + step * 6.0, 8.0)


## Overcast afternoon: a crowd shambles up the street toward the camera.
func shot_shamblers() -> void:
	await _start(9.5, "cloudy", 2)
	var rd := _road(game.player.tile() + Vector2i(6, 6), 20)
	var a := Vector2(rd[0] as Vector2i) + Vector2(0.5, 0.5)
	var step := Vector2(rd[1] as Vector2i)
	_place(a)
	_camera_only(a)
	game.zombies.despawn_within(a, 30.0)
	var zs := _spawn(a + step * 11.0, 14, 0.5, 4.5)
	_march(zs, a - step * 4.0, 2.5)
	await _wait(2.5)
	await _roll()
	await _glide(a + step * 1.5, a, 6.0)


## Night street: a lone survivor with a flashlight, shapes waiting ahead.
func shot_alone() -> void:
	await _start(13.9, "clear", 2)
	var rd := _road(game.player.tile() + Vector2i(-10, 8), 16)
	var a := Vector2(rd[0] as Vector2i) + Vector2(0.5, 0.5)
	var step := Vector2(rd[1] as Vector2i)
	_place(a)
	game.zombies.despawn_within(a, 30.0)
	_flashlight()
	game.player.facing = step
	var zs := _spawn(a + step * 9.0, 3, 0.5, 2.0)
	for z in zs:
		z.state = "idle"
		z.facing = -step
	await _wait(1.0)
	await _roll()
	_walk_to(a + step * 6.0)
	await _wait(5.0)


## Day downtown: run along the mosaic sidewalk.
func shot_explore() -> void:
	await _start(4.0, "clear", 2)
	var r := _building("office")
	var start := Vector2(r.position) + Vector2(-1.5, float(r.size.y) + 1.5)
	_place(start)
	game.zombies.despawn_within(start, 25.0)
	_give(["baseball_bat"])
	await _wait(1.0)
	await _roll()
	_walk_to(start + Vector2(12, 0), true)
	await _wait(5.0)


## Looting: a pharmacy shelf opened, the loot window up.
func shot_loot() -> void:
	await _start(5.0, "clear", 3)
	var r := _building("pharmacy")
	var oid := -1
	for id: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[id]
		if o.has("cont") and r.has_point(Vector2i(int(o["x"]), int(o["y"]))):
			oid = id
			break
	var o2: Dictionary = game.world.objects[oid]
	var stand := Vector2(float(o2["x"]) + 0.5, float(o2["y"]) + float(o2.get("fh", 1)) + 0.6)
	_place(stand)
	game.zombies.despawn_within(stand, 20.0)
	game.hud.visible = true
	await _wait(1.0)
	await _roll()
	await _wait(0.8)
	game.interactions.open_object_container(oid)
	await _wait(4.0)


## Melee in the street: a bat against a small group.
func shot_melee() -> void:
	await _start(8.0, "cloudy", 3)
	var rd := _road(game.player.tile() + Vector2i(-8, 4), 10)
	var a := Vector2(rd[0] as Vector2i) + Vector2(0.5, 0.5) + Vector2(rd[1] as Vector2i) * 4.0
	_place(a)
	game.zombies.despawn_within(a, 30.0)
	_give(["baseball_bat"])
	var zs := _spawn(a, 5, 3.0, 5.0)
	_chase(zs)
	await _wait(0.6)
	await _roll()
	var t := 0.0
	while t < 7.0:
		var z := _nearest_zombie(game.player.world_pos, 1.4)
		if z != null:
			_attack(z.pos)
		await get_tree().process_frame
		t += get_process_delta_time()


## Night, rain: an assault rifle against a horde coming down the road.
func shot_guns() -> void:
	await _start(10.0, "rain", 2)
	var rd := _road(game.player.tile() + Vector2i(10, -6), 16)
	var a := Vector2(rd[0] as Vector2i) + Vector2(0.5, 0.5)
	var step := Vector2(rd[1] as Vector2i)
	_place(a)
	game.zombies.despawn_within(a, 30.0)
	_give(["assault_rifle", "ammo_556", "ammo_556", "ammo_556"])
	_reload_full()
	_flashlight()
	game.player.facing = step
	var zs := _spawn(a + step * 11.0, 16, 0.5, 4.0)
	_march(zs, a, 1.5)
	await _wait(1.0)
	await _roll()
	var t := 0.0
	while t < 7.0:
		var z := _nearest_zombie(game.player.world_pos, 9.0)
		if z != null and t > 1.2:
			_attack(z.pos)
		await get_tree().process_frame
		t += get_process_delta_time()


## Gathering: an axe brings a tree down.
func shot_chop() -> void:
	await _start(5.5, "clear", 3)
	_give(["axe"])
	var oid := _near_object(func(t: String) -> bool: return t in Gathering.TREES)
	var o: Dictionary = game.world.objects[oid]
	var stand := Vector2(float(o["x"]) + 0.5, float(o["y"]) + float(o.get("fh", 1)) + 0.45)
	_place(stand)
	game.zombies.despawn_within(stand, 20.0)
	await _wait(1.0)
	await _roll()
	await _wait(0.5)
	Gathering.chop(game, oid)
	var t := 0.0
	while game.player.state == "action" and t < 12.0:
		await _wait(0.1)
		t += 0.1
	await _wait(1.6)


## Building: a log cabin goes up piece by piece around the player, then the
## roof closes over and the player steps inside.
func shot_build() -> void:
	await _start(6.0, "clear", 2)
	_give(["hammer"])
	var w := game.world
	var size := Vector2i(5, 4)
	var lot := _open_lot(game.player.tile(), size + Vector2i(6, 6))
	var p := lot + Vector2i(3, 3)
	var stand := Vector2(p) + Vector2(float(size.x) + 1.2, float(size.y) + 1.2)
	_place(stand)
	game.zombies.despawn_within(stand, 25.0)
	var pieces := _cabin_pieces(p, size, "log")
	await _wait(1.0)
	await _roll()
	await _wait(0.4)
	var k := 0
	for pc: Dictionary in pieces:
		_put_piece(pc)
		k += 1
		if str(pc["kind"]) != "roof" or k % 2 == 0:
			if k % 2 == 0:
				_sfx("barricade_hammer", game.player.world_pos, -6.0)
			await _wait(0.12 if str(pc["kind"]) in ["floor", "roof"] else 0.2)
	await _wait(0.6)
	_walk_to(Vector2(p) + Vector2(2.5, 3.6))
	await _wait(3.0)


## Storm at dusk: running through the rain while lightning cracks.
func shot_storm() -> void:
	await _start(8.5, "storm", 2)
	var rd := _road(game.player.tile() + Vector2i(-4, -10), 14)
	var a := Vector2(rd[0] as Vector2i) + Vector2(0.5, 0.5)
	var step := Vector2(rd[1] as Vector2i)
	_place(a)
	game.zombies.despawn_within(a, 30.0)
	await _wait(1.0)
	await _roll()
	_walk_to(a + step * 12.0, true)
	await _wait(5.5)


## Night inside a house that has caught fire: flames all around.
func shot_fire() -> void:
	await _start(15.0, "clear", 2)
	var pt := game.player.tile()
	var bid := game.world.building_at(pt.x, pt.y)
	var r := _rect_of(bid)
	game.zombies.despawn_within(game.player.world_pos, 30.0)
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if Vector2(x + 0.5, y + 0.5).distance_to(game.player.world_pos) > 1.8 and rng.randf() < 0.5:
				game.fires.ignite(Vector2i(x, y), 3.0)
	var zs := _spawn(game.player.world_pos, 3, 3.0, 5.0)
	_chase(zs)
	await _wait(1.5)
	await _roll()
	_walk_to(game.player.world_pos + Vector2(0, 1.5), true)
	await _wait(5.5)


## Dusk drive: headlights on, engine running down the road.
func shot_drive() -> void:
	await _start(9.0, "cloudy", 2)
	var v := _near_vehicle()
	v["fuel"] = maxf(float(v.get("fuel", 0.0)), 20.0)
	v["battery"] = 1.0
	v["engine"] = 1.0
	v["running"] = true
	v["headlights_on"] = true
	var c := Vector2(float(v["x"]), float(v["y"]))
	_place(c)
	game.zombies.despawn_within(c, 30.0)
	game.vehicles.enter(v)
	await _wait(1.0)
	await _roll()
	_press({"move_up": 1.0})
	await _wait(6.0)
	_press({})


## Military base: watchtowers, sandbags and soldiers who did not make it.
func shot_military() -> void:
	await _start(7.0, "cloudy", 1)
	var r := _building("command")
	if r == Rect2i():
		r = _building("barracks")
	var a := Vector2(r.get_center()) + Vector2(-4, 6)
	_place(a)
	_camera_only(a)
	var zs := _spawn(a, 6, 2.0, 8.0, "soldier")
	_march(zs, a + Vector2(4, -4), 6.0)
	await _wait(1.5)
	await _roll()
	await _glide(a, a + Vector2(6, -6), 6.0)


## The map: how far the city goes.
func shot_map() -> void:
	await _start(5.0, "clear", 2)
	var home := game.player.world_pos
	var c := WorldData.TOWN_SECTOR
	for dy in range(-3, 4):
		for dx in range(-3, 4):
			var cen := WorldData.sector_rect(c + Vector2i(dx, dy)).get_center()
			game.streamer.ensure_around(Vector2(cen))
			for oy in [-24, 0, 24]:
				for ox in [-24, 0, 24]:
					game.world.mark_explored(cen.x + ox, cen.y + oy, 22)
			for kk: Vector2i in game.world.sectors.keys():
				if maxi(absi(kk.x - (c.x + dx)), absi(kk.y - (c.y + dy))) > 1:
					game.streamer.unload(kk)
	_place(home)
	game.hud.visible = true
	game.windows.toggle("map")
	await _wait(1.0)
	await _roll()
	await _wait(4.5)


## Climax: night, the cabin under siege, fists on the door and the window.
func shot_siege() -> void:
	await _start(10.8, "cloudy", 2)
	var size := Vector2i(5, 4)
	var lot := _open_lot(game.player.tile(), size + Vector2i(8, 8))
	var p := lot + Vector2i(4, 2)
	for pc: Dictionary in _cabin_pieces(p, size, "log"):
		_put_piece(pc)
	var stand := Vector2(p) + Vector2(2.5, float(size.y) + 0.8)
	_place(stand)
	game.zombies.despawn_within(stand, 30.0)
	_give(["shotgun_12", "shells_12", "shells_12"])
	_reload_full()
	game.player.facing = Vector2(0, 1)
	var zs := _spawn(stand + Vector2(0, 8.0), 12, 0.5, 4.0)
	zs.append_array(_spawn(stand + Vector2(6.0, 5.0), 6, 0.5, 3.0))
	_march(zs, stand, 1.0)
	await _wait(0.5)
	await _roll()
	var t := 0.0
	while t < 7.0:
		var z := _nearest_zombie(game.player.world_pos, 7.0)
		if z != null and t > 1.5:
			_attack(z.pos)
		await get_tree().process_frame
		t += get_process_delta_time()


# --- Shot helpers ----------------------------------------------------------------

## World point just outside a door of building [param bid], or INF.
func _door_of(bid: int) -> Vector2:
	var r := _rect_of(bid)
	for k: int in game.world.doors.keys():
		var d: Dictionary = game.world.doors[k]
		var x := int(d.get("x", -1))
		var y := int(d.get("y", -1))
		if r.grow(1).has_point(Vector2i(x, y)):
			var side := int(d.get("side", WorldData.Side.N))
			var out_p := Vector2(x + 0.5, y - 0.8) if side == WorldData.Side.N else Vector2(x - 0.8, y + 0.5)
			if game.world.building_at(int(out_p.x), int(out_p.y)) == bid:
				out_p = Vector2(x + 0.5, y + 0.8) if side == WorldData.Side.N else Vector2(x + 0.8, y + 0.5)
			return out_p
	return Vector2.INF


func _rect_of(bid: int) -> Rect2i:
	var rc: Array = game.world.building_info(bid).get("rect", [0, 0, 1, 1])
	return Rect2i(int(rc[0]), int(rc[1]), int(rc[2]), int(rc[3]))


func _near_object(pred: Callable) -> int:
	var best := -1
	var bd := INF
	var w := game.world
	var pp := game.player.world_pos
	for ring in 4:
		for oid: int in w.objects.keys():
			var o: Dictionary = w.objects[oid]
			if not bool(pred.call(str(o["type"]))):
				continue
			var x := int(o["x"])
			var y := int(o["y"]) + int(o.get("fh", 1))
			if not w.walkable(x, y) or not w.walkable(x + 1, y) or not w.walkable(x, y + 1) \
					or w.building_at(x, y) != 0 or w.building_at(x, y + 1) != 0:
				continue
			var d := Vector2(x, y).distance_to(pp)
			if d < bd:
				bd = d
				best = oid
		if best >= 0:
			return best
		var home := WorldData.sector_key(int(pp.x), int(pp.y))
		for dy in range(-ring - 1, ring + 2):
			for dx in range(-ring - 1, ring + 2):
				game.streamer.ensure_around(Vector2(WorldData.sector_rect(home + Vector2i(dx, dy)).get_center()))
	return best


func _near_vehicle() -> Dictionary:
	var best: Dictionary = {}
	var bd := INF
	for v: Dictionary in game.world.vehicles:
		var d := Vector2(float(v["x"]), float(v["y"])).distance_to(game.player.world_pos)
		if d < bd:
			bd = d
			best = v
	return best


func _reload_full() -> void:
	var it: Dictionary = game.survivor.equip["primary"]
	var fa: Dictionary = (Data.items.get(str(it.get("id", "")), {}) as Dictionary).get("firearm", {})
	it["ammo"] = int(fa.get("mag", 30))


## Pieces of a [param size] cabin at [param p] in build order: walls, door
## and windows, floor, then roof.
func _cabin_pieces(p: Vector2i, size: Vector2i, style: String) -> Array:
	var door_at := Vector2i(p.x + 2, p.y + size.y)
	var wins := [Vector2i(p.x + size.x, p.y + 1), Vector2i(p.x + 1, p.y + size.y), Vector2i(p.x + 3, p.y)]
	var out_l: Array = []
	var edges: Array = []
	for x in range(p.x, p.x + size.x):
		edges.append([WorldData.Side.N, x, p.y])
	for y in range(p.y, p.y + size.y):
		edges.append([WorldData.Side.W, p.x, y])
	for y in range(p.y, p.y + size.y):
		edges.append([WorldData.Side.W, p.x + size.x, y])
	for x in range(p.x, p.x + size.x):
		edges.append([WorldData.Side.N, x, p.y + size.y])
	for e: Array in edges:
		var at := Vector2i(int(e[1]), int(e[2]))
		if at == door_at or at in wins:
			continue
		out_l.append({"kind": "edge", "b": "wall_" + style, "side": int(e[0]), "at": at})
	out_l.append({"kind": "edge", "b": "door_plank", "side": WorldData.Side.N, "at": door_at})
	for i in wins.size():
		out_l.append({"kind": "edge", "b": "window_built", "side": WorldData.Side.W if i == 0 else WorldData.Side.N, "at": wins[i]})
	for y in range(p.y, p.y + size.y):
		for x in range(p.x, p.x + size.x):
			out_l.append({"kind": "floor", "b": "floor_stone", "at": Vector2i(x, y)})
	for y in range(p.y, p.y + size.y):
		for x in range(p.x, p.x + size.x):
			out_l.append({"kind": "roof", "b": "roof_wood", "at": Vector2i(x, y)})
	return out_l


func _put_piece(pc: Dictionary) -> void:
	var b: Dictionary = Data.buildables_by_id[str(pc["b"])]
	var at: Vector2i = pc["at"]
	match str(pc["kind"]):
		"edge":
			BuildSystem.create_edge(game.world, b, int(pc["side"]), at.x, at.y)
			game.refresh_edge(int(pc["side"]), at.x, at.y)
		"floor":
			game.world.set_floor(at.x, at.y, BuildSystem.floor_for(b, at.x * 7 + at.y * 13))
			game.renderer.refresh_tile(at)
		"roof":
			BuildSystem.place_roof(game.world, at.x, at.y, str(b.get("roof", "roof_planks")))
			game.renderer.refresh_tile(at)
