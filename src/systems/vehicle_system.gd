class_name VehicleSystem
extends Node
## Vehicles: drawing the cars near the player, entering (keys, broken
## windows), starting (key or hot-wiring), driving physics with fuel use,
## wear, crash damage and running over zombies, engine noise, headlights,
## horn, alarms, trunk/glovebox storage and basic repairs.
## Vehicle state is the plain dictionary stored in [member WorldData.vehicles].
## v0.9: per-model data ([VehicleModels], vehicle_models.json) - handling,
## tank and storage of the Brazilian models, motorbikes (rider shown, thrown
## off or grabbed by zombies), the trio eletrico's sound system (a zombie
## lure) and long vehicles drawn in screen strips.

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
var _yaw := 0.0          # turn rate of the car being driven, rad/s
var _crash_cd := 0.0     # seconds before another crash can hurt
## True while the key is being turned (or the car hot-wired): the movement
## keys held to start it must not cancel that.
var starting := false
var _strips: Dictionary = {}     # vid -> Array of Sprite2D (long vehicles)
var _grab_t := 0.0               # seconds a zombie has been on the slow rider
var _grab_told := false
var _som: Array = []             # trios whose sound system is playing
var _som_scan_t := 0.0
var _som_keys: Dictionary = {}   # Audio loop keys of the trios playing now
## Screen width (px) of the strips a long vehicle is drawn in.
const STRIP_W := 32.0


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
	var model := str(v.get("model", ""))
	VehicleModels.init_record(v)
	var moto := VehicleModels.is_moto(model)
	if moto:
		v["locked"] = false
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
			out.append({"label": Data.t("brv_act_mount" if moto else "act_enter_vehicle", [name]), "fn": func() -> void: enter(v)})
			if VehicleModels.has_glovebox(model):
				out.append({"label": Data.t("act_glovebox"), "fn": func() -> void: _open_cont(v, "glove", Data.t("label_glovebox"))})
	if (not bool(v.get("locked", false)) or wreck) and VehicleModels.has_trunk(model):
		if moto:
			out.append({"label": Data.t("brv_act_bau"), "fn": func() -> void: _open_cont(v, "trunk", Data.t("brv_label_bau"))})
		else:
			out.append({"label": Data.t("act_trunk"), "fn": func() -> void: _open_cont(v, "trunk", Data.t("label_trunk"))})
	if not wreck and VehicleModels.has_sound_system(model):
		if bool(v.get("som_on", false)):
			out.append({"label": Data.t("brv_act_som_off"), "fn": func() -> void: toggle_som(v)})
		else:
			out.append({"label": Data.t("brv_act_som_on"), "fn": func() -> void: toggle_som(v)})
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
	VehicleModels.init_record(v)
	var moto := VehicleModels.is_moto(str(v.get("model", "")))
	driving = v
	_yaw = 0.0
	_grab_t = 0.0
	_grab_told = false
	game.player.state = "drive"
	# On a motorbike the rider stays in view (and within the zombies' reach).
	game.player.visible = moto and bool(VehicleModels.param(str(v["model"]), "rider_visible", true))
	game.player.flashlight_on = false
	if not moto:
		Audio.play_at("car_door", game.player.world_pos, -4.0)
	game.message(Data.t("brv_msg_on_moto" if moto else "msg_in_vehicle"), "dim")
	var brake_key := Settings.pad_label("run") if Pad.using_pad else Settings.binding_label("run")
	var classic := str(Settings.get_value("game", "drive_mode", "screen")) == "classic"
	game.message(Data.t("msg_drive_how_classic" if classic else "msg_drive_how", [brake_key]), "dim")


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
	_yaw = 0.0
	game.player.world_pos = spot
	game.player.state = "normal"
	game.player.visible = true
	driving = {}
	game.player.sort_override = NAN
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
	starting = true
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
		Audio.play_at(start_sound(str(v.get("model", ""))), Vector2(float(v["x"]), float(v["y"])))
		game.emit_noise(Vector2(float(v["x"]), float(v["y"])), 18.0, "engine"), "idle")
	game.player.action_finished.connect(func(_l: String, _ok: bool) -> void:
		starting = false
		if not driving.is_empty():
			game.player.state = "drive", CONNECT_ONE_SHOT)


## One frame of the car the player is in: controls ([method control_step]),
## movement in short steps with collisions ([method _collide]) that let the
## car slide along what it scrapes, crash damage, fuel, running over zombies
## and engine noise. [param inp] is the frame's input ({move, run}). Called
## every frame, also on foot (for car alarms).
func update_driving(delta: float, inp: Dictionary) -> void:
	_alarm_t = maxf(_alarm_t - delta, 0.0)
	if _alarm_t > 0.0:
		_noise_t -= delta
	elif _alarm_t <= 0.0:
		Audio.set_ambient("car_alarm", "", 0.0)
	_crash_cd = maxf(_crash_cd - delta, 0.0)
	_update_som(delta)
	if driving.is_empty():
		return
	var v := driving
	var model := str(v.get("model", ""))
	var moto := VehicleModels.is_moto(model)
	var p := VehicleModels.tune(drive_params(), model)
	var running := bool(v.get("running", false))
	var engine_on := running and float(v.get("fuel", 0.0)) > 0.0
	var mv: Vector2 = inp.get("move", Vector2.ZERO)
	var speed := float(v.get("speed", 0.0))
	var hd := float(v["heading"])
	var half := _half(v)
	var max_v := float(Data.bal("vehicle.max_speed", 9.0)) * (0.5 + 0.5 * float(v.get("engine", 0.5))) * _tire_factor(v)
	if VehicleModels.has_model(model):
		max_v *= VehicleModels.num(model, "speed_mult", 1.0)
	var classic := str(Settings.get_value("game", "drive_mode", "screen")) == "classic"
	var ctl := control_step(speed, _yaw, hd, mv, classic, bool(inp.get("run", false)), max_v, engine_on, half.x * 2.0, p, delta)
	speed = float(ctl["speed"])
	_yaw = float(ctl["yaw"])
	# Move in short steps; walls, props and other cars push the car back out
	# and it keeps the part of its speed that runs along what it hit.
	var c := Vector2(float(v["x"]), float(v["y"]))
	var start := c
	var steps := maxi(1, int(ceil(absf(speed) * delta / 0.2)))
	var dt := delta / float(steps)
	var impact := 0.0
	for i in steps:
		hd += _yaw * dt
		var dirv := Vector2.from_angle(hd)
		var free := c + dirv * speed * dt
		var nc := _collide(v, free, hd, half)
		var push := nc - free
		if push.length_squared() > 0.000001:
			var n := push.normalized()
			var into := -dirv.dot(n) * signf(speed)
			if into > 0.0:
				impact = maxf(impact, absf(speed) * into)
				speed *= 1.0 - into * into
				if into < 0.5:
					# Scraping along a wall: the nose comes round to run along it.
					var along := (dirv - n * dirv.dot(n)).angle()
					hd += clampf(wrapf(along - hd, -PI, PI), -float(p["align_rate"]) * dt, float(p["align_rate"]) * dt)
		c = nc
	var crash_throw := 0.0
	if impact > float(p["crash_speed"]) and _crash_cd <= 0.0:
		_crash_cd = 0.6
		var dmg := impact * 0.025
		v["body"] = maxf(float(v.get("body", 1.0)) - dmg, 0.0)
		v["engine"] = maxf(float(v.get("engine", 1.0)) - dmg * 0.5, 0.0)
		Audio.play_at("car_crash", c)
		game.emit_noise(c, 18.0, "crash")
		if impact > float(p["hurt_speed"]):
			if moto:
				# No dash on a bike: the rider goes over the bars (below).
				crash_throw = impact
			else:
				game.survivor.body.inflict(["head", "torso", "neck"][game.rng.randi() % 3], "laceration", 0.3, impact * 1.5)
				game.message(Data.t("msg_crash_hurt"), "danger")
	v["x"] = c.x
	v["y"] = c.y
	v["heading"] = wrapf(hd, -PI, PI)
	if running:
		var fuel_tile := float(Data.bal("vehicle.fuel_per_tile", 0.01))
		if VehicleModels.has_model(model):
			fuel_tile *= VehicleModels.num(model, "fuel_mult", 1.0)
		v["fuel"] = maxf(float(v["fuel"]) - c.distance_to(start) * fuel_tile - delta * 0.0008, 0.0)
		if float(v["fuel"]) <= 0.0:
			v["running"] = false
			game.message(Data.t("msg_out_of_fuel"), "warn")
	v["speed"] = speed
	var dirf := Vector2.from_angle(hd)
	# A motorbike's rider is exposed: thrown off by fast hits, grabbed when slow.
	if moto:
		if crash_throw > 0.0:
			_throw_rider(v, null, crash_throw, dirf)
			return
		if _moto_hits(v, c, dirf, half):
			return
		speed = float(v["speed"])
	# Run over zombies.
	if absf(speed) > 1.5 and not moto:
		for z in game.zombies.query(c + dirf * half.x * 0.6 * signf(speed), 1.4):
			var dmg2 := absf(speed) * 0.35
			game.zombies.damage(z, dmg2, c - dirf * 3.0 * signf(speed), 1.0, "vehicle")
			v["body"] = maxf(float(v.get("body", 1.0)) - 0.01, 0.0)
			speed *= 0.85
			v["speed"] = speed
			Audio.play_at("hit_blunt", z.pos, 0.0)
	# Player rides along (a rider sits a little behind a motorbike's centre).
	game.player.world_pos = c
	game.player.sort_override = NAN
	if moto:
		game.player.world_pos = c - dirf * VehicleModels.num(model, "rider_back", 0.25)
		# Draw the rider over the bike (the bike sorts at its centre + 6; a
		# margin of +7 still let the bike cover the rider on screen, +10 did not).
		game.player.sort_override = Iso.sort_key_actor(c) + 12.0
		_update_grab(v, c, speed, delta)
		if driving.is_empty():
			return
	game.player.facing = dirf
	# Noise & sound.
	if running:
		Audio.set_ambient("engine", engine_sound(model), 0.45 + clampf(absf(speed) / 9.0, 0.0, 0.5))
		_noise_t -= delta
		if _noise_t <= 0.0:
			_noise_t = 1.0
			var nr := float(Data.bal("noise.engine", 16.0)) + absf(speed) * 1.2
			if VehicleModels.has_model(model):
				nr *= VehicleModels.num(model, "noise_mult", 1.0)
			game.emit_noise(c, nr, "engine")
	else:
		Audio.set_ambient("engine", "", 0.0)
	if bool(v.get("headlights_on", false)):
		v["battery"] = maxf(float(v.get("battery", 0.0)) - delta * 0.0005, 0.0)


## Velocity (tiles/s, world) of the car being driven; zero on foot.
func velocity() -> Vector2:
	if driving.is_empty():
		return Vector2.ZERO
	return Vector2.from_angle(float(driving["heading"])) * float(driving.get("speed", 0.0))


func _tire_factor(v: Dictionary) -> float:
	var f := 1.0
	for t in v.get("tires", [1, 1, 1, 1]):
		f = minf(f, 0.4 + 0.6 * float(t))
	return f


## The car's centre at [param pos] pushed out of the world, the other cars
## and the survivors near it (walls win: they get the last word).
func _collide(v: Dictionary, pos: Vector2, hd: float, half: Vector2) -> Vector2:
	var c := game.physics.resolve_obb(pos, half, hd)
	var vid := int(v["vid"])
	for o in _near:
		if int(o["vid"]) == vid:
			continue
		var oc := Vector2(float(o["x"]), float(o["y"]))
		var oh := _half(o)
		if oc.distance_to(c) > half.x + oh.x + 0.5:
			continue
		c += GridPhysics.obb_mtv(c, half, hd, oc, oh, float(o["heading"]))
	if game.npcs != null:
		for n: Dictionary in game.npcs.near(c, half.x + 1.0):
			var np := NpcSystem.pos_of(n)
			c -= GridPhysics.push_obb(np, 0.3, c, half, hd) - np
	return game.physics.resolve_obb(c, half, hd)


## One step of the driver's controls, before collisions: the speed and turn
## rate ({speed, yaw}) after [param delta] s of input [param mv] for a car
## at [param speed] tiles/s turning at [param yaw] rad/s with [param heading].
## The turn rate follows what is asked smoothly (steer_rate), within what the
## car can do at that speed. [param handbrake]: the run key.
static func control_step(speed: float, yaw: float, heading: float, mv: Vector2, classic: bool, handbrake: bool,
		max_v: float, engine: bool, length: float, p: Dictionary, delta: float) -> Dictionary:
	var intent := classic_intent(mv) if classic else screen_intent(mv, heading, speed, p)
	var s := next_speed(speed, float(intent["throttle"]), float(intent["brake"]), max_v, engine, p, delta)
	if handbrake:
		s = move_toward(s, 0.0, float(p["handbrake"]) * delta)
	var want := wanted_yaw(intent, s, length, p)
	var lim := max_yaw(s, length, p)
	return {"speed": s, "yaw": clampf(lerpf(yaw, want, 1.0 - exp(-float(p["steer_rate"]) * delta)), -lim, lim)}


## Tuning of the driving model (balance.json "vehicle").
static func drive_params() -> Dictionary:
	return {
		"accel": float(Data.bal("vehicle.accel", 4.0)),
		"brake": float(Data.bal("vehicle.brake", 10.0)),
		"handbrake": float(Data.bal("vehicle.handbrake", 14.0)),
		"coast": float(Data.bal("vehicle.coast", 1.4)),
		"reverse_ratio": float(Data.bal("vehicle.reverse_ratio", 0.4)),
		"wheelbase": float(Data.bal("vehicle.wheelbase", 0.62)),
		"max_steer": deg_to_rad(float(Data.bal("vehicle.max_steer_deg", 38.0))),
		"grip": float(Data.bal("vehicle.grip", 8.5)),
		"steer_rate": float(Data.bal("vehicle.steer_rate", 12.0)),
		"aim_time": float(Data.bal("vehicle.aim_time", 0.3)),
		"reverse_angle": deg_to_rad(float(Data.bal("vehicle.reverse_angle_deg", 115.0))),
		"turn_brake": float(Data.bal("vehicle.turn_brake", 0.6)),
		"align_rate": float(Data.bal("vehicle.align_rate", 2.0)),
		"crash_speed": float(Data.bal("vehicle.crash_speed", 3.0)),
		"hurt_speed": float(Data.bal("vehicle.hurt_speed", 6.0)),
	}


## Highest turn rate (rad/s) at [param speed] tiles/s of a car [param length]
## tiles long: at low speed the front wheels' lock limits it, at high speed
## the tyres' grip. A car standing still does not turn.
static func max_yaw(speed: float, length: float, p: Dictionary) -> float:
	var v := absf(speed)
	var lock := v / maxf(length * float(p["wheelbase"]), 0.5) * tan(float(p["max_steer"]))
	return minf(lock, float(p["grip"]) / maxf(v, 0.1))


## Screen steering: [param mv] is the direction pressed on screen (keys or
## stick). The car turns towards it and drives there; pressing towards its
## back brakes it, then reverses that way. Returns {throttle -1..1, brake
## 0..1, heading_err rad (turn still wanted)}.
static func screen_intent(mv: Vector2, heading: float, speed: float, p: Dictionary) -> Dictionary:
	var out := {"throttle": 0.0, "brake": 0.0, "heading_err": 0.0}
	var mag := minf(mv.length(), 1.0)
	if mag < 0.2:
		return out
	var want := Iso.screen_dir_to_world(mv / mv.length()).angle()
	var fwd := wrapf(want - heading, -PI, PI)
	var back := wrapf(want - heading - PI, -PI, PI)
	var rev := float(p["reverse_angle"])
	var go_back := absf(fwd) > rev
	if speed > 0.5 and go_back or speed < -0.5 and absf(back) > rev:
		# Pressed against the way it rolls: stop first.
		out["brake"] = mag
		return out
	if speed < -0.5:
		go_back = true
	var err := back if go_back else fwd
	var push := mag * clampf(0.35 + 0.75 * cos(err), 0.35, 1.0)
	out["throttle"] = -push if go_back else push
	out["heading_err"] = err
	# A sharp turn at speed: brake a little so the car makes it.
	var sharp := clampf((absf(err) - deg_to_rad(50.0)) / deg_to_rad(40.0), 0.0, 1.0)
	out["brake"] = sharp * clampf((absf(speed) - 4.0) / 4.0, 0.0, 1.0) * float(p["turn_brake"])
	return out


## Classic keys: up/down are throttle and reverse, left/right steer.
static func classic_intent(mv: Vector2) -> Dictionary:
	return {"throttle": clampf(-mv.y, -1.0, 1.0), "brake": 0.0, "steer": clampf(mv.x, -1.0, 1.0)}


## Turn rate (rad/s) the driver asks for: screen steering closes the heading
## error in aim_time, classic steering asks a share of the most the car can
## turn (mirrored when reversing). Never more than [method max_yaw].
static func wanted_yaw(intent: Dictionary, speed: float, length: float, p: Dictionary) -> float:
	var lim := max_yaw(speed, length, p)
	if intent.has("steer"):
		return clampf(float(intent["steer"]) * lim * signf(speed), -lim, lim)
	return clampf(float(intent["heading_err"]) / float(p["aim_time"]), -lim, lim)


## Speed (tiles/s, negative backwards) after [param delta] s. Braking (from
## [param brake] or throttle against the way the car rolls) comes first;
## acceleration eases off towards the top speed, which a half-pressed stick
## scales down. Without the engine the car only rolls to a stop.
static func next_speed(speed: float, throttle: float, brake: float, max_v: float, engine: bool, p: Dictionary, delta: float) -> float:
	if brake > 0.0:
		return move_toward(speed, 0.0, float(p["brake"]) * brake * delta)
	if not engine or absf(throttle) < 0.01:
		return move_toward(speed, 0.0, float(p["coast"]) * (1.0 if engine else 2.5) * delta)
	var dir := signf(throttle)
	if speed * dir < -0.05:
		return move_toward(speed, 0.0, float(p["brake"]) * absf(throttle) * delta)
	var top := max_v * (1.0 if dir > 0.0 else float(p["reverse_ratio"])) * absf(throttle)
	var cur := absf(speed)
	if cur < top:
		cur = minf(cur + float(p["accel"]) * (1.0 - 0.6 * cur / maxf(max_v, 0.1)) * delta, top)
	else:
		cur = move_toward(cur, top, float(p["coast"]) * delta)
	return cur * dir


func horn() -> void:
	if driving.is_empty():
		return
	Audio.play_at("car_horn", game.player.world_pos)
	game.emit_noise(game.player.world_pos, 40.0, "horn")


func toggle_headlights() -> void:
	if driving.is_empty():
		return
	driving["headlights_on"] = not bool(driving.get("headlights_on", false)) and float(driving.get("battery", 0.0)) > 0.02


## Pushes a circle out of nearby vehicles (used for the player on foot and
## zombies; the car being driven counts too, so zombies do not stand in it).
func push_out(p: Vector2, r: float) -> Vector2:
	var q := p
	for v in _near:
		var c := Vector2(float(v["x"]), float(v["y"]))
		var h := _half(v)
		if c.distance_to(q) > maxf(4.0, h.x + r + 0.5):
			continue
		q = GridPhysics.push_obb(q, r, c, h, float(v["heading"]))
	return q


# --- Drawing ---------------------------------------------------------------

func update_view(delta: float) -> void:
	_near_t -= delta
	var pp := game.player.world_pos
	if _near_t <= 0.0:
		_near_t = 0.5
		_near.clear()
		for v in game.world.vehicles:
			if Vector2(float(v["x"]), float(v["y"])).distance_to(pp) < game.zombies.view_radius + 6.0 + maxf(_half(v).x - 2.5, 0.0):
				VehicleModels.init_record(v)
				_near.append(v)
		var alive := {}
		for v in _near:
			alive[int(v["vid"])] = true
		for vid in _nodes.keys():
			if not alive.has(vid):
				(_nodes[vid] as Node).queue_free()
				_nodes.erase(vid)
		for vid in _strips.keys():
			if not alive.has(vid):
				for n: Node in _strips[vid]:
					n.queue_free()
				_strips.erase(vid)
	for v in _near:
		var vid := int(v["vid"])
		if _half(v).x * 2.0 > VehicleModels.LONG_VEHICLE:
			_draw_strips(v)
			continue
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
		var nf := frames.size()
		var f: Dictionary = frames[posmod(int(round(float(v["heading"]) / (TAU / nf))), nf)]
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


# --- v0.9: motorbikes, the trio's sound system, long vehicles -----------------

## First of [param ids] that audio.json has as an ambient loop, else
## [param fallback] (sounds made by other workers may not exist yet).
static func ambient_or(ids: Array, fallback: String) -> String:
	var amb: Dictionary = Data.audio_meta.get("ambient", {})
	for id in ids:
		if amb.has(str(id)):
			return str(id)
	return fallback


## First of [param ids] that audio.json has as a sound effect or an ambient
## loop (what [method Audio.loop_at] and [method Audio.play_at] accept), else
## [param fallback].
static func sound_or(ids: Array, fallback: String) -> String:
	var sfx: Dictionary = Data.audio_meta.get("sfx", {})
	var amb: Dictionary = Data.audio_meta.get("ambient", {})
	for id in ids:
		if sfx.has(str(id)) or amb.has(str(id)):
			return str(id)
	return fallback


## Engine loop of [param model]: its engine_sounds (motorbikes:
## "moto_engine_loop") when audio.json has one, else the car engine.
static func engine_sound(model: String) -> String:
	return ambient_or(VehicleModels.param(model, "engine_sounds", []), "car_engine")


## Loop the trio's sound system plays ("trio_som", else the car alarm).
static func som_sound() -> String:
	return sound_or(VehicleModels.trio("sounds", ["trio_som"]), str(VehicleModels.trio("fallback_sound", "car_alarm")))


## Sound of [param model]'s engine starting: its start_sounds (motorbikes:
## "moto_start") when audio.json has one, else the car's.
static func start_sound(model: String) -> String:
	return sound_or(VehicleModels.param(model, "start_sounds", []), "car_start")


## Zombies in the way of a moving motorbike: a hit at the knock speed throws
## the rider off (returns true, the ride is over); slower hits shove the
## zombie (it may fall) and cost the bike speed. A zombie already down is
## only bumped over.
func _moto_hits(v: Dictionary, c: Vector2, dirf: Vector2, half: Vector2) -> bool:
	var model := str(v["model"])
	var speed := float(v.get("speed", 0.0))
	if absf(speed) <= 1.5:
		return false
	for z in game.zombies.query(c + dirf * half.x * 0.6 * signf(speed), VehicleModels.num(model, "hit_radius", 0.8)):
		if z.state == "dead":
			continue
		var res := VehicleModels.moto_hit(model, speed)
		if res == "throw" and z.state != "down":
			_throw_rider(v, z, speed, dirf)
			return true
		if res == "":
			break
		game.zombies.damage(z, absf(speed) * 0.3, c - dirf * 2.0 * signf(speed), VehicleModels.num(model, "push_knock_chance", 0.5), "vehicle")
		speed *= VehicleModels.num(model, "push_speed_mult", 0.55)
		v["speed"] = speed
		v["body"] = maxf(float(v.get("body", 1.0)) - 0.005, 0.0)
		Audio.play_at("hit_blunt", z.pos, -2.0)
		if absf(speed) <= 1.5:
			break
	return false


## The rider of motorbike [param v] hits zombie [param z] at [param speed]:
## the zombie goes down, the bike stalls where it is, the rider lands ahead
## of it staggering (state "hit") with a scratch or laceration somewhere
## (less with a helmet). With no zombie ([param z] null) the bike hit a wall
## or a car harder than vehicle.hurt_speed: same fall, landing on this side.
func _throw_rider(v: Dictionary, z: Zombie, speed: float, dirf: Vector2) -> void:
	var model := str(v["model"])
	var c := Vector2(float(v["x"]), float(v["y"]))
	if z != null:
		game.zombies.damage(z, absf(speed) * 0.35, c, 0.0, "vehicle")
		if z.state != "dead":
			game.zombies.knock_down(z, c)
	v["speed"] = 0.0
	v["running"] = false
	v["body"] = maxf(float(v.get("body", 1.0)) - VehicleModels.num(model, "fall_body_damage", 0.04), 0.0)
	_yaw = 0.0
	_grab_t = 0.0
	driving = {}
	game.player.sort_override = NAN
	Audio.set_ambient("engine", "", 0.0)
	Audio.play_at("car_crash", c, -4.0)
	game.emit_noise(c, 18.0, "crash")
	var pl := game.player
	var ahead := dirf * signf(speed)
	# Over the zombie; off a wall or car the rider lands back on this side.
	var fly := ahead * (1.2 if z != null else -0.5)
	var land := c + fly
	if game.physics != null and not game.physics.reach_clear(c, land):
		land = c
	pl.world_pos = game.physics.resolve(land, Player.RADIUS) if game.physics != null else land
	pl.visible = true
	pl.state = "hit"
	pl.state_t = 0.0
	pl.state_dur = VehicleModels.num(model, "knock_stagger_s", 1.2)
	pl.velocity = fly.normalized() * minf(absf(speed) * (0.5 if z != null else 0.2), 4.0)
	pl.sprite.frame_f = 0.0
	pl.sprite.finished = false
	var helmet := _wears_any(VehicleModels.param(model, "helmet_items", ["motorcycle_helmet"]))
	var parts := ["arm_l", "arm_r", "leg_l", "leg_r", "torso", "head"]
	var part: String = parts[game.rng.randi() % parts.size()]
	var wound := VehicleModels.throw_wound(model, speed, helmet)
	var sev := clampf(absf(speed) / 12.0, 0.15, 0.8)
	game.survivor.body.inflict(part, wound, sev, VehicleModels.throw_damage(model, speed, helmet))
	pl.sprite.flash(Color(1.0, 0.3, 0.25), 0.7)
	game.message(Data.t("brv_msg_moto_thrown" if z != null else "brv_msg_moto_crash"), "danger")


## True when the survivor wears one of the item ids [param ids].
func _wears_any(ids: Array) -> bool:
	for it in game.survivor.equip.values():
		if it is Dictionary and str((it as Dictionary).get("id", "")) in ids:
			return true
	return false


## Zombies grabbing the rider of a motorbike that is stopped or crawling:
## a chasing zombie next to the rider bites (a normal zombie attack) after
## grab_time, then every grab_interval, until the bike gets going again.
func _update_grab(v: Dictionary, c: Vector2, speed: float, delta: float) -> void:
	var model := str(v["model"])
	var rider := game.player.world_pos
	var best: Zombie = null
	var bd := INF
	for z in game.zombies.query(rider, VehicleModels.num(model, "grab_radius", 1.1)):
		if z.state != "chase" and z.state != "attack":
			continue
		var d := z.pos.distance_to(rider)
		if VehicleModels.can_grab(model, speed, d) and d < bd:
			bd = d
			best = z
	if best == null:
		_grab_t = 0.0
		_grab_told = false
		return
	var st := VehicleModels.grab_step(model, _grab_t, delta)
	_grab_t = float(st["t"])
	if bool(st["bite"]):
		if not _grab_told:
			_grab_told = true
			game.message(Data.t("brv_msg_moto_grabbed"), "danger")
		best.facing = (rider - best.pos).normalized()
		Combat.zombie_hit_player(game, best)


## "Ligar o som" / "Desligar o som" on the trio eletrico [param v]. Needs a
## working battery; the system then plays for a while on its own.
func toggle_som(v: Dictionary) -> void:
	if bool(v.get("som_on", false)):
		VehicleModels.som_stop(v)
		_som.erase(v)
		game.message(Data.t("brv_msg_trio_som_off"), "info")
		return
	var err := VehicleModels.som_start(v, game.clock.hours)
	if err != "":
		game.message(Data.t(err), "warn")
		return
	if not _som.has(v):
		_som.append(v)
	game.message(Data.t("brv_msg_trio_som_on"), "warn")


## Trios whose sound system plays (any loaded one, also far from the
## player): each sends a big noise every few seconds so zombies converge on
## it, plays its loop as loud as the nearest one is close, and switches
## itself off after a while or with a flat battery (see [VehicleModels]).
func _update_som(delta: float) -> void:
	_som_scan_t -= delta
	if _som_scan_t <= 0.0:
		_som_scan_t = 1.0
		_som.clear()
		for v in game.world.vehicles:
			if bool(v.get("som_on", false)):
				_som.append(v)
	if _som.is_empty() and _som_keys.is_empty():
		return
	var pp := game.player.world_pos
	var playing := {}
	for v in _som.duplicate():
		var pos := Vector2(float(v["x"]), float(v["y"]))
		var why := VehicleModels.som_tick(v, game.clock.hours)
		if why != "":
			_som.erase(v)
			if why != "off" and pos.distance_to(pp) < float(VehicleModels.trio("hear_radius", 50.0)):
				game.message(Data.t("brv_msg_trio_timeout" if why == "timeout" else "brv_msg_trio_battery"), "info")
			continue
		if VehicleModels.som_lure_due(v, delta):
			game.emit_noise(pos, float(VehicleModels.trio("lure_radius", 60.0)), "trio")
		# The music comes from the truck itself (left/right, louder up close);
		# past the hearing radius it is not played at all.
		if VehicleModels.som_volume(pos.distance_to(pp)) > 0.0:
			var key := som_loop_key(v)
			Audio.loop_at(key, som_sound(), pos, linear_to_db(clampf(float(VehicleModels.trio("volume", 1.0)), 0.0001, 1.0)))
			playing[key] = true
	for key: String in _som_keys:
		if not playing.has(key):
			Audio.stop_loop(key)
	_som_keys = playing


## Audio loop key of the sound system of the trio [param v].
static func som_loop_key(v: Dictionary) -> String:
	return "trio_%d" % int(v.get("vid", 0))


## Draws a long vehicle (the 12 m trio) as vertical screen strips, each
## sorted by the front-most point of the footprint under it, so whatever
## stands in front of one end is not drawn behind the other end.
func _draw_strips(v: Dictionary) -> void:
	var vid := int(v["vid"])
	var frames: Array = _model(v).get("frames", [])
	if frames.is_empty():
		return
	var nf := frames.size()
	var f: Dictionary = frames[posmod(int(round(float(v["heading"]) / (TAU / nf))), nf)]
	var page := int(f.get("page", 0))
	var rr: Array = f["rect"]
	var an: Array = f["anchor"]
	var c := Vector2(float(v["x"]), float(v["y"]))
	var sp := Iso.to_screen(c)
	var w := float(rr[2])
	var n := maxi(1, int(ceil(w / STRIP_W)))
	var arr: Array = _strips.get(vid, [])
	while arr.size() < n:
		var ns := Sprite2D.new()
		ns.centered = false
		ns.region_enabled = true
		parent.add_child(ns)
		arr.append(ns)
	while arr.size() > n:
		(arr.pop_back() as Node).queue_free()
	_strips[vid] = arr
	var corners := obb_corners(c, _half(v), float(v["heading"]))
	var left := sp.x - float(an[0])
	for i in n:
		var l := float(i) * STRIP_W
		var r := minf(l + STRIP_W, w)
		var s: Sprite2D = arr[i]
		s.texture = _pages[page] if page < _pages.size() else null
		s.region_rect = Rect2(float(rr[0]) + l, float(rr[1]), r - l, float(rr[3]))
		var key := Iso.sort_key_actor(strip_front(corners, (left + l) / Iso.HALF_W, (left + r) / Iso.HALF_W)) + 1.0
		s.position = Vector2(sp.x, key)
		s.offset = Vector2(-float(an[0]) + l, sp.y - key - float(an[1]))


## Corners of the footprint of a vehicle at [param c] with half size
## [param half] (length, width) facing [param heading].
static func obb_corners(c: Vector2, half: Vector2, heading: float) -> PackedVector2Array:
	var f := Vector2.from_angle(heading) * half.x
	var sd := Vector2.from_angle(heading + PI * 0.5) * half.y
	return PackedVector2Array([c + f + sd, c + f - sd, c - f - sd, c - f + sd])


## Front-most (largest x + y) point of the footprint [param poly] whose
## screen column u = x - y lies in [u0, u1]. A column beside the footprint
## (only an overhang shows there) gets the corner nearest to it.
static func strip_front(poly: PackedVector2Array, u0: float, u1: float) -> Vector2:
	var pts := _clip_u(_clip_u(poly, u0, true), u1, false)
	if pts.is_empty():
		var best := poly[0]
		var bd := INF
		var um := (u0 + u1) * 0.5
		for p in poly:
			var d := absf((p.x - p.y) - um)
			if d < bd - 0.0001 or absf(d - bd) <= 0.0001 and p.x + p.y > best.x + best.y:
				bd = d
				best = p
		return best
	var out := pts[0]
	for p in pts:
		if p.x + p.y > out.x + out.y:
			out = p
	return out


## [param poly] clipped to u = x - y >= [param u] (or <= with
## [param keep_above] false).
static func _clip_u(poly: PackedVector2Array, u: float, keep_above: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var da := (a.x - a.y) - u
		var db := (b.x - b.y) - u
		if not keep_above:
			da = -da
			db = -db
		if da >= 0.0:
			out.append(a)
		if (da >= 0.0) != (db >= 0.0):
			out.append(a + (b - a) * (da / (da - db)))
	return out
