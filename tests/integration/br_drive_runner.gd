extends "res://tests/integration/drive_runner.gd"
## See br_drive_run.gd. Reuses drive_runner.gd's helpers (_boot, _open, _car,
## _drive, _leave, _press...).

const BR := "BR_DRIVE"
var _noises: Array = []


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print(BR, ": PASS ", id, "  ", detail)
	else:
		failed += 1
		print(BR, ": FAIL ", id, "  ", detail)


func _run() -> void:
	_backup_user_files()
	_fps = Engine.max_fps
	Engine.max_fps = 60
	await _boot()
	Events.noise_emitted.connect(func(p: Vector2, r: float, kind: String) -> void: _noises.append([p, r, kind]))
	game.survivor.body.health = 100.0
	await _ride_moto()
	await _moto_options()
	await _drive_popular()
	await _moto_thrown_off()
	await _moto_crash()
	await _moto_grabbed()
	var trio := await _trio_lure()
	await _payphone()
	await _save_and_load(trio)
	_finish()


# --- the orelhao ---------------------------------------------------------------

## A payphone rings when the player walks by (once a day), from the phone
## itself; answering it stops the ring and plays a line.
func _payphone() -> void:
	var r := _open(Vector2i(8, 8))
	if r.size == Vector2i.ZERO:
		_check("orelhao: found open ground", false)
		return
	_place(Vector2(r.position.x + 1.5, r.position.y + 1.5))
	var oid := game.world.add_object({"type": Payphones.PROP, "x": r.position.x + 4, "y": r.position.y + 4, "solid": true})
	var pb: Dictionary = Data.balance.get("payphone", {})
	var old_chance: Variant = pb.get("chance", 0.3)
	pb["chance"] = 1.0
	_noises.clear()
	game.payphones.tick(0.5)
	var key := Payphones.loop_key(oid)
	_check("orelhao: rings when the player walks by", game.payphones.ringing.has(oid) and Audio.loop_id(key) == "orelhao_toque", Audio.loop_id(key))
	var heard := false
	for n: Array in _noises:
		heard = heard or str(n[2]) == "phone"
	_check("orelhao: zombies hear the ring", heard)
	var labels := _labels(game.interactions._object_options(oid))
	_check("orelhao: can be answered while it rings", Data.t("act_atender_orelhao") in labels, str(labels))
	game.payphones.answer(oid)
	_check("orelhao: answering stops the ring", not game.payphones.ringing.has(oid) and not Audio.has_loop(key))
	_check("orelhao: no answer option once quiet", not (Data.t("act_atender_orelhao") in _labels(game.interactions._object_options(oid))))
	game.payphones.tick(0.5)
	_check("orelhao: rings once a day", not game.payphones.ringing.has(oid))
	pb["chance"] = old_chance
	game.world.remove_object(oid)
	await _frames(2)


func _finish() -> void:
	_release()
	Engine.max_fps = _fps
	get_tree().paused = false
	print("%s: %d passed, %d failed" % [BR, passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)


func _br_car(model: String, pos: Vector2, heading: float, running: bool = true) -> Dictionary:
	var v := _car(model, pos, heading, running)
	VehicleModels.init_record(v)
	v["fuel"] = float(v["fuel_max"])
	v["key_in"] = true
	return v


func _health() -> float:
	return game.survivor.body.health


func _wounds() -> int:
	var n := 0
	for part in game.survivor.body.wounds.keys():
		n += (game.survivor.body.wounds[part] as Array).size()
	return n


# --- riding ------------------------------------------------------------------

func _ride_moto() -> void:
	var r := _open(Vector2i(30, 10))
	_check("moto: found open ground", r.size != Vector2i.ZERO)
	if r.size == Vector2i.ZERO:
		return
	var a := _br_car("moto_vermelha", Vector2(r.position) + Vector2(3, 5), 0.0)
	await _drive(a)
	_check("moto: the rider stays in view on the bike", game.player.visible and game.player.state == "drive")
	_press(Iso.world_dir_to_screen(Vector2.RIGHT))
	var t1 := 0.0
	for i in 72:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
		if i == 59:
			t1 = float(a["speed"])
	_release()
	_check("moto: the rider sits in the riding pose", game.player.sprite.anim == "ride", game.player.sprite.anim)
	# The rider is drawn over the bike from every heading.
	var over := true
	var turned := true
	var bike: Node2D = game.vehicles._nodes.get(int(a["vid"]))
	for k in 8:
		a["heading"] = TAU * k / 8.0
		await get_tree().process_frame
		if bike == null or game.player.position.y < bike.position.y + 4.0:
			over = false
		if game.player.sprite.dir != Iso.dir8_from_world(Vector2.from_angle(a["heading"])):
			turned = false
	_check("moto: the rider draws in front of the bike", over)
	_check("moto: the rider faces where the bike points", turned)
	a["heading"] = 0.0
	var on := game.player.world_pos.distance_to(_c(a)) < 0.5
	_check("moto: quick off the mark", t1 > 4.5, "%.1f tiles/s after 1 s" % t1)
	_check("moto: the rider moves with the bike", on and float(a["x"]) - (r.position.x + 3.0) > 3.0,
		"%.1f tiles" % (float(a["x"]) - (r.position.x + 3.0)))
	await _leave()
	_check("moto: getting off leaves the rider on foot", game.player.state == "normal" and game.player.visible)
	_remove(a)


func _moto_options() -> void:
	var p := game.player.world_pos
	var a := _br_car("moto_preta", p + Vector2(1.2, 0), 0.0, false)
	a["locked"] = true
	var b := _br_car("moto_entrega", p + Vector2(0, 1.4), 0.0, false)
	game.vehicles.update_view(0.0)
	var la := _labels(game.vehicles.vehicle_options(int(a["vid"])))
	var lb := _labels(game.vehicles.vehicle_options(int(b["vid"])))
	var mount := Data.t("brv_act_mount", [Data.t("vehicle_moto_preta")])
	_check("moto: ridden, never locked, no window to smash", mount in la and not Data.t("act_smash_car_window") in la
		and not Data.t("act_try_vehicle_door") in la, str(la))
	_check("moto: no glovebox or trunk", not Data.t("act_glovebox") in la and not Data.t("act_trunk") in la)
	_check("moto: the delivery bike opens its bau", Data.t("brv_act_bau") in lb and float(b["trunk"]["cap"]) == 20.0, str(lb))
	_remove(a)
	_remove(b)


func _labels(opts: Array) -> Array:
	var out: Array = []
	for o: Dictionary in opts:
		out.append(str(o["label"]))
	return out


func _drive_popular() -> void:
	var r := _open(Vector2i(30, 10))
	if r.size == Vector2i.ZERO:
		_check("popular: found open ground", false)
		return
	var a := _br_car("popular_azul", Vector2(r.position) + Vector2(3, 5), 0.0)
	await _drive(a)
	_check("popular: the driver is inside (hidden)", not game.player.visible)
	_press(Iso.world_dir_to_screen(Vector2.RIGHT))
	var top := 0.0
	for i in 150:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
		top = maxf(top, float(a["speed"]))
	_release()
	var cap := float(Data.bal("vehicle.max_speed", 9.0)) * VehicleModels.num("popular_azul", "speed_mult", 1.0)
	_check("popular: drives off", float(a["x"]) - (r.position.x + 3.0) > 6.0, "%.1f tiles" % (float(a["x"]) - (r.position.x + 3.0)))
	_check("popular: within its own top speed", top > 3.0 and top <= cap + 0.01, "top %.2f, cap %.2f" % [top, cap])
	_check("popular: 45 l tank", float(a["fuel_max"]) == 45.0)
	await _leave()
	_remove(a)


# --- the exposed rider ------------------------------------------------------------

func _moto_thrown_off() -> void:
	var r := _open(Vector2i(30, 10))
	if r.size == Vector2i.ZERO:
		_check("throw: found open ground", false)
		return
	var a := _br_car("moto_azul", Vector2(r.position) + Vector2(3, 5), 0.0)
	await _drive(a)
	var z := game.zombies.spawn_zombie(_c(a) + Vector2(13.0, 0.0))
	var h0 := _health()
	var w0 := _wounds()
	_press(Iso.world_dir_to_screen(Vector2.RIGHT))
	var hit_speed := 0.0
	for i in 240:
		hit_speed = float(a["speed"])
		await get_tree().process_frame
		if game.vehicles.driving.is_empty():
			break
	_release()
	var thrown := game.vehicles.driving.is_empty() and game.player.state == "hit"
	_check("throw: ramming a zombie at speed throws the rider off", thrown,
		"at %.1f tiles/s (knock speed %.1f), state %s" % [hit_speed, VehicleModels.num("moto_azul", "knock_speed", 0.0), game.player.state])
	_check("throw: the rider is hurt", _health() < h0 and _wounds() > w0, "health %.1f -> %.1f" % [h0, _health()])
	_check("throw: the zombie goes down", z.state in ["down", "dead"], z.state)
	_check("throw: the bike stalls where it fell", not bool(a["running"]) and absf(float(a["speed"])) < 0.01
		and game.player.world_pos.distance_to(_c(a)) > 0.8)
	game.zombies.despawn_within(_c(a), 30.0)
	for i in 90:
		await get_tree().process_frame
	_check("throw: the stagger passes", game.player.state == "normal", game.player.state)
	_remove(a)
	game.survivor.body.health = 100.0


func _moto_crash() -> void:
	var r := _open(Vector2i(30, 10))
	if r.size == Vector2i.ZERO:
		_check("crash: found open ground", false)
		return
	var a := _br_car("moto_preta", Vector2(r.position) + Vector2(3, 5), 0.0)
	var car := _br_car("popular_branco", Vector2(r.position) + Vector2(19, 5), PI * 0.5, false)
	await _drive(a)
	var h0 := _health()
	_press(Iso.world_dir_to_screen(Vector2.RIGHT))
	var top := 0.0
	for i in 240:
		top = maxf(top, float(a["speed"]))
		await get_tree().process_frame
		game.zombies.despawn_within(_c(a), 30.0)
		if game.vehicles.driving.is_empty():
			break
	_release()
	_check("crash: riding into a car at speed throws the rider off", game.vehicles.driving.is_empty()
		and game.player.state == "hit" and _health() < h0, "at %.1f tiles/s, health %.1f -> %.1f" % [top, h0, _health()])
	_check("crash: the rider lands on this side of the car", game.player.world_pos.x < float(car["x"]) - 0.8,
		"rider x %.1f, car x %.1f" % [game.player.world_pos.x, float(car["x"])])
	for i in 90:
		await get_tree().process_frame
	_remove(a)
	_remove(car)
	game.survivor.body.health = 100.0


func _moto_grabbed() -> void:
	var r := _open(Vector2i(20, 10))
	if r.size == Vector2i.ZERO:
		_check("grab: found open ground", false)
		return
	var a := _br_car("moto_vermelha", Vector2(r.position) + Vector2(6, 5), 0.0, false)
	await _drive(a)
	var z := game.zombies.spawn_zombie(game.player.world_pos + Vector2(0.0, 0.9))
	z.awareness = 1.0
	game.zombies._set_state(z, "chase")
	var h0 := _health()
	var w0 := _wounds()
	for i in 480:
		await get_tree().process_frame
		if z.state != "chase" and z.state != "attack" and z.state != "dead":
			game.zombies._set_state(z, "chase")
	_check("grab: a zombie next to a stopped rider grabs them", game.vehicles._grab_told)
	_check("grab: and bites or claws", _health() < h0 or _wounds() > w0, "health %.1f -> %.1f, wounds %d -> %d" % [h0, _health(), w0, _wounds()])
	game.zombies.despawn_within(_c(a), 30.0)
	await _leave()
	_remove(a)
	game.survivor.body.health = 100.0


# --- the trio eletrico ----------------------------------------------------------

func _trio_lure() -> Dictionary:
	var r := _open(Vector2i(24, 12))
	if r.size == Vector2i.ZERO:
		_check("trio: found open ground", false)
		return {}
	var c := Vector2(r.get_center())
	var v := _br_car("trio_eletrico", c, 0.0, false)
	v["battery"] = 1.0
	_place(c + Vector2(0, 3.0))
	game.vehicles._near_t = 0.0
	game.vehicles.update_view(0.0)
	await _frames(2)
	var strips: Array = game.vehicles._strips.get(int(v["vid"]), [])
	var keys := {}
	for s: Sprite2D in strips:
		keys[snappedf(s.position.y, 0.5)] = true
	_check("trio: 12 m truck drawn in screen strips", strips.size() > 4 and keys.size() > 2, "%d strips, %d sort keys" % [strips.size(), keys.size()])
	# Reachable from its rear end, pushes walkers out over its whole length.
	var rear := c + Vector2(-5.2, 2.2)
	_place(rear)
	var offered := false
	for t: Dictionary in game.interactions.targets(rear):
		offered = offered or (str(t["type"]) == "vehicle" and int(t["vid"]) == int(v["vid"]))
	_check("trio: usable from its rear end", offered)
	_place(c + Vector2(0, 3.0))
	var inside := c + Vector2(-5.0, 0.3)
	var out := game.vehicles.push_out(inside, 0.3)
	_check("trio: walkers are pushed out of its rear end", absf(out.y - c.y) >= 1.3 + 0.29 or absf(out.x - c.x) >= 6.0 + 0.29, str(out - c))
	var labels := _labels(game.vehicles.vehicle_options(int(v["vid"])))
	_check("trio: offers to turn the sound on", Data.t("brv_act_som_on") in labels, str(labels))
	# Zombies around, then the sound on.
	_place(c + Vector2(0, 3.0))
	var zs: Array = []
	var d0: Array = []
	for k in 6:
		var ang := TAU * k / 6.0
		var p := c + Vector2.from_angle(ang) * (22.0 + 3.0 * k)
		if not game.world.walkable(int(p.x), int(p.y)):
			continue
		var z := game.zombies.spawn_zombie(p)
		zs.append(z)
		d0.append(z.pos.distance_to(c))
	_noises.clear()
	game.vehicles.toggle_som(v)
	_check("trio: the sound turns on with a good battery", bool(v.get("som_on", false)))
	for i in 720:
		await get_tree().process_frame
	var pulses := 0
	for n: Array in _noises:
		if str(n[2]) == "trio" and (n[0] as Vector2).distance_to(c) < 0.1 and float(n[1]) >= 60.0:
			pulses += 1
	_check("trio: a big noise (60 tiles) every few seconds", pulses >= 3 and pulses <= 5, "%d pulses in 12 s" % pulses)
	# Each pulse is heard with the usual chance (1 - d/r/2), so a zombie is
	# counted when it walks towards the truck, came closer or is after the
	# player standing by it.
	var closer := 0
	for k in zs.size():
		var z: Zombie = zs[k]
		var heard := z.state == "investigate" and z.target.distance_to(c) < 9.0
		if z.state != "dead" and (heard or z.state in ["chase", "attack"] or z.pos.distance_to(c) < float(d0[k]) - 1.0):
			closer += 1
	_check("trio: zombies around converge on it", zs.size() >= 4 and closer >= zs.size() - 1, "%d of %d heading for it" % [closer, zs.size()])
	var loop_key := VehicleSystem.som_loop_key(v)
	_check("trio: its music plays from the truck", Audio.loop_id(loop_key) == "trio_som", Audio.loop_id(loop_key))
	# It stops by itself when its time is up.
	v["som_until"] = game.clock.hours - 0.001
	await _frames(3)
	_check("trio: the sound switches itself off", not bool(v.get("som_on", false)) and not Audio.has_loop(loop_key))
	game.zombies.despawn_within(c, 60.0)
	# Heavy and slow to drive.
	v["running"] = true
	await _drive(v)
	_press(Iso.world_dir_to_screen(Vector2.RIGHT))
	var top := 0.0
	for i in 150:
		await get_tree().process_frame
		game.zombies.despawn_within(_c(v), 30.0)
		top = maxf(top, float(v["speed"]))
	_release()
	_check("trio: drivable but slow", top > 1.0 and top < 5.0, "top %.1f tiles/s" % top)
	await _leave()
	return v


# --- save and load ----------------------------------------------------------------

func _save_and_load(trio: Dictionary) -> void:
	if trio.is_empty():
		_check("save: a trio to save", false)
		return
	var c := _c(trio)
	_place(c + Vector2(0, 3.0))
	var m := _br_car("moto_entrega", c + Vector2(-3.0, 3.0), 0.5, false)
	var p := _br_car("perua_creme", c + Vector2(4.0, 4.5), 0.0, false)
	trio["battery"] = 1.0
	game.vehicles.toggle_som(trio)
	var want := {int(trio["vid"]): "trio_eletrico", int(m["vid"]): "moto_entrega", int(p["vid"]): "perua_creme"}
	var until := float(trio["som_until"])
	await _frames(2)
	var saved := game.save()
	_check("save: the game saves", saved, game.slot)
	var slot := game.slot
	Router.pending_load_slot = slot
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	var found := {}
	var back := {}
	for v: Dictionary in game.world.vehicles:
		if want.has(int(v["vid"])):
			found[int(v["vid"])] = str(v["model"])
			if str(v["model"]) == "trio_eletrico":
				back = v
	_check("load: the Brazilian vehicles are still there", found == want, str(found))
	_check("load: the trio's sound is still on, until the same hour", bool(back.get("som_on", false))
		and absf(float(back.get("som_until", 0.0)) - until) < 0.001)
	for i in 120:
		await get_tree().process_frame
	_check("load: and keeps playing after loading", not back.is_empty() and bool(back.get("som_on", false))
		and Audio.loop_id(VehicleSystem.som_loop_key(back)) == VehicleSystem.som_sound(), Audio.loop_id(VehicleSystem.som_loop_key(back)) if not back.is_empty() else "no trio")
	var bike := _find(int(m["vid"]))
	_check("load: the delivery bike keeps its bau", float((bike.get("trunk", {}) as Dictionary).get("cap", 0.0)) == 20.0)
	SaveManager.delete_slot(slot)


func _find(vid: int) -> Dictionary:
	for v: Dictionary in game.world.vehicles:
		if int(v["vid"]) == vid:
			return v
	return {}
