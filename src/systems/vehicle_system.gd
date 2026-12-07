class_name VehicleSystem
extends Node
## Vehicles: drawing the cars near the player, entering (keys, broken
## windows), starting (key or hot-wiring), driving physics with fuel use,
## wear, crash damage and running over zombies, engine noise, headlights,
## horn, alarms, trunk/glovebox storage and basic repairs.
## Vehicle state is the plain dictionary stored in [member WorldData.vehicles].

const VEH_PATH := "res://assets/sprites/env/"

var game: GameSession
var parent: Node2D
var driving: Dictionary = {}
var _nodes: Dictionary = {}      # vid -> Sprite2D
var _near: Array = []
var _near_t := 0.0
var _noise_t := 0.0
var _pages: Array[Texture2D] = []
var _alarm_t := 0.0


func setup(g: GameSession, p: Node2D) -> void:
	game = g
	parent = p
	for pg in Data.vehicles_meta.get("pages", ["vehicles.png"]):
		_pages.append(Data.tex(VEH_PATH + str(pg)))


static func _find(game: GameSession, vid: int) -> Dictionary:
	for v in game.world.vehicles:
		if int(v["vid"]) == vid:
			return v
	return {}


func _model(v: Dictionary) -> Dictionary:
	return Data.vehicles_meta.get("models", {}).get(str(v.get("model", "")), {})


func _half(v: Dictionary) -> Vector2:
	var m := _model(v)
	return Vector2(float(m.get("length", 4.3)) * 0.5, float(m.get("width", 1.8)) * 0.5)


# --- Options ---------------------------------------------------------------

## Context-menu options for vehicle [param vid].
static func options(game: GameSession, vid: int) -> Array:
	return game.vehicles.vehicle_options(vid)


func vehicle_options(vid: int) -> Array:
	var v := _find(game, vid)
	if v.is_empty():
		return []
	var out: Array = []
	var s := game.survivor
	var wreck := bool(v.get("wreck", false))
	var name := Data.t("vehicle_" + str(v.get("model", "")))
	if not wreck:
		if bool(v.get("locked", false)):
			if _has_key(v):
				out.append({"label": Data.t("act_unlock_vehicle", [name]), "fn": func() -> void:
					v["locked"] = false
					Audio.play_at("car_door", game.player.world_pos, -6.0)})
			else:
				out.append({"label": Data.t("act_try_vehicle_door"), "fn": func() -> void: game.message(Data.t("msg_vehicle_locked"), "info")})
				out.append({"label": Data.t("act_smash_car_window"), "fn": func() -> void: _smash(v)})
		else:
			out.append({"label": Data.t("act_enter_vehicle", [name]), "fn": func() -> void: enter(v)})
			out.append({"label": Data.t("act_glovebox"), "fn": func() -> void: _open_cont(v, "glove", Data.t("label_glovebox"))})
	if not bool(v.get("locked", false)) or wreck:
		out.append({"label": Data.t("act_trunk"), "fn": func() -> void: _open_cont(v, "trunk", Data.t("label_trunk"))})
	if not wreck:
		var can := _fuel_can()
		if not can.is_empty():
			out.append({"label": Data.t("act_refuel_vehicle"), "fn": func() -> void: _refuel(v, can)})
		out.append({"label": Data.t("act_inspect_vehicle"), "fn": func() -> void: _inspect(v)})
		if s.count_item("car_battery") > 0 and float(v.get("battery", 0.0)) < 0.3:
			out.append({"label": Data.t("act_install_battery"), "fn": func() -> void: _install_battery(v)})
		if s.count_item("tire") > 0 and s.has_tag("jack") and s.has_tag("lug_wrench"):
			out.append({"label": Data.t("act_change_tire"), "fn": func() -> void: _change_tire(v)})
	return out


func _has_key(v: Dictionary) -> bool:
	if bool(v.get("key_in", false)):
		return true
	for inv in game.survivor.inventories():
		for it in (inv as Inventory).items:
			if str(it["id"]) == "car_key" and int(it.get("key", -1)) == int(v["vid"]):
				return true
	return false


func _fuel_can() -> Dictionary:
	for inv in game.survivor.inventories():
		for it in (inv as Inventory).items:
			if str(it.get("ft", "")) == "gasoline" and float(it.get("fl", 0.0)) > 0.0:
				return it
	return {}


func _open_cont(v: Dictionary, key: String, title: String) -> void:
	var c: Dictionary = v[key]
	game.loot.ensure(c, int(v["vid"]) * 31 + (1 if key == "trunk" else 2), game.clock.hours, game.clock.days_survived(), "street")
	# Keys are sometimes in the glovebox.
	if key == "glove" and not bool(c.get("key_checked", false)):
		c["key_checked"] = true
		if game.rng.randf() < 0.25:
			var k := Items.make("car_key")
			k["key"] = int(v["vid"])
			(c["items"] as Array).append(k)
	Audio.play_at("car_door", game.player.world_pos, -6.0)
	game.windows.open_loot(c, title)


func _smash(v: Dictionary) -> void:
	game.player.start_action(Data.t("act_smash_car_window"), 1.0, func() -> void:
		v["locked"] = false
		Audio.play_at("glass_break", Vector2(float(v["x"]), float(v["y"])))
		game.emit_noise(Vector2(float(v["x"]), float(v["y"])), 16.0, "glass")
		if bool(v.get("alarm", false)):
			_alarm_t = 30.0
			v["alarm"] = false
			Audio.set_ambient("car_alarm", "car_alarm", 0.7)
			game.message(Data.t("msg_car_alarm"), "danger"), "attack")


func _refuel(v: Dictionary, can: Dictionary) -> void:
	game.player.start_action(Data.t("act_refuel_vehicle"), 3.0, func() -> void:
		var room := float(v.get("fuel_max", 50.0)) - float(v.get("fuel", 0.0))
		var give := minf(room, float(can.get("fl", 0.0)))
		v["fuel"] = float(v.get("fuel", 0.0)) + give
		Interactions.set_fluid(can, "gasoline", float(can["fl"]) - give)
		game.message(Data.t("msg_refueled", [snappedf(give, 0.1)]), "good"), "push")


func _inspect(v: Dictionary) -> void:
	var tires: Array = v.get("tires", [1, 1, 1, 1])
	var worst := 1.0
	for t in tires:
		worst = minf(worst, float(t))
	game.message(Data.t("msg_vehicle_state", [int(float(v.get("engine", 0)) * 100), int(float(v.get("battery", 0)) * 100),
		snappedf(float(v.get("fuel", 0)), 0.1), int(float(v.get("body", 0)) * 100), int(worst * 100)]), "info")


func _install_battery(v: Dictionary) -> void:
	game.player.start_action(Data.t("act_install_battery"), 4.0, func() -> void:
		if game.survivor.consume("car_battery", 1) == 1:
			v["battery"] = 0.9
			game.survivor.skills.add_xp("mechanics", 6.0), "push")


func _change_tire(v: Dictionary) -> void:
	game.player.start_action(Data.t("act_change_tire"), 8.0 * (1.0 - game.survivor.skills.level("mechanics") * 0.05), func() -> void:
		var tires: Array = v.get("tires", [1, 1, 1, 1])
		var wi := 0
		for i in tires.size():
			if float(tires[i]) < float(tires[wi]):
				wi = i
		if game.survivor.consume("tire", 1) == 1:
			tires[wi] = 1.0
			v["tires"] = tires
			game.survivor.skills.add_xp("mechanics", 8.0), "push")


# --- Driving ---------------------------------------------------------------

func enter(v: Dictionary) -> void:
	driving = v
	game.player.state = "drive"
	game.player.visible = false
	game.player.flashlight_on = false
	Audio.play_at("car_door", game.player.world_pos, -4.0)
	game.message(Data.t("msg_in_vehicle"), "dim")


func exit_vehicle() -> void:
	if driving.is_empty():
		return
	var v := driving
	if absf(float(v.get("speed", 0.0))) > 1.5:
		return
	var c := Vector2(float(v["x"]), float(v["y"]))
	var hd := Vector2.from_angle(float(v["heading"]))
	var side := Vector2(-hd.y, hd.x)
	var spot := c - side * (_half(v).y + 0.5)
	if game.physics.resolve(spot, Player.RADIUS).distance_to(spot) > 0.05:
		spot = c + side * (_half(v).y + 0.5)
	v["speed"] = 0.0
	game.player.world_pos = spot
	game.player.state = "normal"
	game.player.visible = true
	driving = {}
	Audio.play_at("car_door", spot, -4.0)
	Audio.set_ambient("engine", "", 0.0)


## Tries to start the engine of the vehicle being driven.
func try_start() -> void:
	var v := driving
	if v.is_empty() or bool(v.get("running", false)):
		return
	var s := game.survivor
	var hotwire := not _has_key(v)
	if hotwire and not (s.skills.level("electrical") >= 1 and s.skills.level("mechanics") >= 1 and s.has_tag("screwdriver")):
		game.message(Data.t("msg_need_key"), "info")
		return
	var dur := 6.0 if hotwire else 1.2
	game.player.state = "normal"
	game.player.start_action(Data.t("act_hotwire") if hotwire else Data.t("act_start_engine"), dur, func() -> void:
		game.player.state = "drive"
		if float(v.get("battery", 0.0)) < 0.05 or float(v.get("fuel", 0.0)) <= 0.0 or float(v.get("engine", 0.0)) < 0.05:
			Audio.play_at("car_start_fail", Vector2(float(v["x"]), float(v["y"])))
			game.message(Data.t("msg_engine_wont_start"), "warn")
			return
		if game.rng.randf() > 0.35 + float(v["engine"]) * 0.65:
			Audio.play_at("car_start_fail", Vector2(float(v["x"]), float(v["y"])))
			game.message(Data.t("msg_engine_failed_try_again"), "info")
			return
		v["running"] = true
		Platform.unlock("first_drive")
		v["battery"] = maxf(float(v["battery"]) - 0.02, 0.0)
		if hotwire:
			s.skills.add_xp("electrical", 4.0)
		Audio.play_at("car_start", Vector2(float(v["x"]), float(v["y"])))
		game.emit_noise(Vector2(float(v["x"]), float(v["y"])), 18.0, "engine"), "idle")
	game.player.action_finished.connect(func(_l: String, _ok: bool) -> void:
		if not driving.is_empty():
			game.player.state = "drive", CONNECT_ONE_SHOT)


func update_driving(delta: float, inp: Dictionary) -> void:
	_alarm_t = maxf(_alarm_t - delta, 0.0)
	if _alarm_t > 0.0:
		_noise_t -= delta
	elif _alarm_t <= 0.0:
		Audio.set_ambient("car_alarm", "", 0.0)
	if driving.is_empty():
		return
	var v := driving
	var running := bool(v.get("running", false))
	var mv: Vector2 = inp.get("move", Vector2.ZERO)
	var throttle := -mv.y
	var steer := mv.x
	var speed := float(v.get("speed", 0.0))
	var eng := float(v.get("engine", 0.5))
	var max_v := float(Data.bal("vehicle.max_speed", 9.0)) * (0.5 + 0.5 * eng)
	var tires: Array = v.get("tires", [1, 1, 1, 1])
	var tire_f := 1.0
	for t in tires:
		tire_f = minf(tire_f, 0.4 + 0.6 * float(t))
	if running and float(v.get("fuel", 0.0)) > 0.0:
		if throttle > 0.0:
			speed = move_toward(speed, max_v * tire_f, float(Data.bal("vehicle.accel", 3.5)) * delta)
		elif throttle < 0.0:
			if speed > 0.2:
				speed = move_toward(speed, 0.0, 9.0 * delta)
			else:
				speed = move_toward(speed, -max_v * 0.35, 2.5 * delta)
		else:
			speed = move_toward(speed, 0.0, 1.6 * delta)
	else:
		speed = move_toward(speed, 0.0, 4.0 * delta)
	if bool(inp.get("run", false)):
		speed = move_toward(speed, 0.0, 12.0 * delta)
	var hd := float(v["heading"])
	if absf(speed) > 0.1:
		hd += steer * delta * clampf(absf(speed) / 3.0, 0.2, 1.0) * 1.9 * signf(speed)
	var dirv := Vector2.from_angle(hd)
	var c := Vector2(float(v["x"]), float(v["y"]))
	var nc := c + dirv * speed * delta
	# Collision: sample points along the body.
	var half := _half(v)
	var blocked := false
	for k: float in [-0.8, 0.0, 0.8]:
		var p := nc + dirv * half.x * k
		var r := half.y * 0.9
		if game.physics.resolve(p, r).distance_to(p) > 0.02:
			blocked = true
			break
	for o in _near:
		if int(o["vid"]) == int(v["vid"]):
			continue
		var oc := Vector2(float(o["x"]), float(o["y"]))
		if oc.distance_to(nc) < half.x + 1.0 and GridPhysics.push_obb(nc, half.y, oc, _half(o), float(o["heading"])).distance_to(nc) > 0.01:
			blocked = true
	if blocked:
		if absf(speed) > 3.0:
			var dmg := absf(speed) * 0.025
			v["body"] = maxf(float(v.get("body", 1.0)) - dmg, 0.0)
			v["engine"] = maxf(float(v.get("engine", 1.0)) - dmg * 0.5, 0.0)
			Audio.play_at("car_crash", c)
			game.emit_noise(c, 18.0, "crash")
			if absf(speed) > 6.0:
				game.survivor.body.inflict(["head", "torso", "neck"][game.rng.randi() % 3], "laceration", 0.3, absf(speed) * 1.5)
				game.message(Data.t("msg_crash_hurt"), "danger")
		speed = 0.0
	else:
		v["x"] = nc.x
		v["y"] = nc.y
		v["heading"] = hd
		if running:
			v["fuel"] = maxf(float(v["fuel"]) - absf(speed) * delta * float(Data.bal("vehicle.fuel_per_tile", 0.01)) - delta * 0.0008, 0.0)
			if float(v["fuel"]) <= 0.0:
				v["running"] = false
				game.message(Data.t("msg_out_of_fuel"), "warn")
	v["speed"] = speed
	# Run over zombies.
	if absf(speed) > 1.5:
		for z in game.zombies.query(nc + dirv * half.x * 0.6, 1.4):
			var dmg2 := absf(speed) * 0.35
			game.zombies.damage(z, dmg2, nc - dirv * 3.0, 1.0, "vehicle")
			v["body"] = maxf(float(v.get("body", 1.0)) - 0.01, 0.0)
			speed *= 0.85
			v["speed"] = speed
			Audio.play_at("hit_blunt", z.pos, 0.0)
	# Player rides along.
	game.player.world_pos = Vector2(float(v["x"]), float(v["y"]))
	game.player.facing = dirv
	# Noise & sound.
	if running:
		Audio.set_ambient("engine", "car_engine", 0.45 + clampf(absf(speed) / 9.0, 0.0, 0.5))
		_noise_t -= delta
		if _noise_t <= 0.0:
			_noise_t = 1.0
			game.emit_noise(c, float(Data.bal("noise.engine", 16.0)) + absf(speed) * 1.2, "engine")
	else:
		Audio.set_ambient("engine", "", 0.0)
	if bool(v.get("headlights_on", false)):
		v["battery"] = maxf(float(v.get("battery", 0.0)) - delta * 0.0005, 0.0)


func horn() -> void:
	if driving.is_empty():
		return
	Audio.play_at("car_horn", game.player.world_pos)
	game.emit_noise(game.player.world_pos, 40.0, "horn")


func toggle_headlights() -> void:
	if driving.is_empty():
		return
	driving["headlights_on"] = not bool(driving.get("headlights_on", false)) and float(driving.get("battery", 0.0)) > 0.02


## Pushes a circle out of nearby vehicles (used for the player and zombies).
func push_out(p: Vector2, r: float) -> Vector2:
	var q := p
	for v in _near:
		if not driving.is_empty() and int(v["vid"]) == int(driving["vid"]):
			continue
		var c := Vector2(float(v["x"]), float(v["y"]))
		if c.distance_to(q) > 4.0:
			continue
		q = GridPhysics.push_obb(q, r, c, _half(v), float(v["heading"]))
	return q


# --- Drawing ---------------------------------------------------------------

func update_view(delta: float) -> void:
	_near_t -= delta
	var pp := game.player.world_pos
	if _near_t <= 0.0:
		_near_t = 0.5
		_near.clear()
		for v in game.world.vehicles:
			if Vector2(float(v["x"]), float(v["y"])).distance_to(pp) < game.zombies.view_radius + 6.0:
				_near.append(v)
		var alive := {}
		for v in _near:
			alive[int(v["vid"])] = true
		for vid in _nodes.keys():
			if not alive.has(vid):
				(_nodes[vid] as Node).queue_free()
				_nodes.erase(vid)
	for v in _near:
		var vid := int(v["vid"])
		var s: Sprite2D = _nodes.get(vid)
		if s == null:
			s = Sprite2D.new()
			s.centered = false
			s.region_enabled = true
			parent.add_child(s)
			_nodes[vid] = s
		var m := _model(v)
		var frames: Array = m.get("frames", [])
		if frames.is_empty():
			continue
		var k := posmod(int(round(float(v["heading"]) / (PI / 8.0))), 16)
		var f: Dictionary = frames[mini(k, frames.size() - 1)]
		var page := int(f.get("page", 0))
		s.texture = _pages[page] if page < _pages.size() else null
		var rr: Array = f["rect"]
		s.region_rect = Rect2(rr[0], rr[1], rr[2], rr[3])
		var an: Array = f["anchor"]
		var c := Vector2(float(v["x"]), float(v["y"]))
		var sp := Iso.to_screen(c)
		var key := Iso.sort_key_actor(c) + 6.0
		s.position = Vector2(sp.x, key)
		s.offset = Vector2(-float(an[0]), sp.y - key - float(an[1]))
