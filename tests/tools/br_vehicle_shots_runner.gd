extends "res://tests/integration/drive_runner.gd"
## Body of br_vehicle_shots.gd; reuses drive_runner.gd's helpers.

var _out := ""


func _run() -> void:
	_backup_user_files()
	_fps = Engine.max_fps
	Engine.max_fps = 60
	_out = ProjectSettings.globalize_path("res://production/qa/evidence")
	DirAccess.make_dir_recursive_absolute(_out)
	Settings.values["game"]["tutorial"] = false
	# The pictures go to a Portuguese-speaking player: pin the language
	# rather than take the one a fresh data folder starts in.
	Settings.values["game"]["language"] = "pt_BR"
	Settings.apply_all()
	await _boot()
	game.clock.hours = 6.0  # 13:00 (the clock starts at 07:00)
	# -- --only=motos|ride|cars|trio: just that picture.
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	if only in ["", "motos"]:
		await _parked_motos()
	if only in ["", "ride"]:
		await _ridden_moto()
	if only in ["", "cars"]:
		await _cars()
	if only in ["", "trio"]:
		await _trio()
	_finish()


func _shot(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := _out.path_join(name + ".png")
	img.save_png(path)
	print("shot: ", path)


func _veh(model: String, pos: Vector2, heading: float, running: bool = false) -> Dictionary:
	var v := _car(model, pos, heading, running)
	VehicleModels.init_record(v)
	v["fuel"] = float(v["fuel_max"])
	return v


func _parked_motos() -> void:
	var r := _open(Vector2i(14, 10))
	var o := Vector2(r.position) + Vector2(4, 4)
	var vs: Array = []
	for i in 4:
		vs.append(_veh(["moto_vermelha", "moto_preta", "moto_azul", "moto_entrega"][i], o + Vector2(i * 1.15, 0.0), PI * 0.5))
	_place(o + Vector2(2.0, 2.6))
	game._zoom_i = 4
	game.vehicles._near_t = 0.0
	await _frames(40)
	_shot("v090_vehicles_ingame_motos_parked")
	for v: Dictionary in vs:
		_remove(v)


func _ridden_moto() -> void:
	var r := _open(Vector2i(30, 12))
	var a := _veh("moto_vermelha", Vector2(r.position) + Vector2(4, 6), 0.0, true)
	a["key_in"] = true
	await _drive(a)
	game._zoom_i = 4
	# Parked with the rider seated, from all eight headings (a ride along the
	# field ran into its fence and threw the rider off).
	for k in 8:
		a["heading"] = TAU * k / 8.0
		a["speed"] = 0.0
		for i in 20:
			await get_tree().process_frame
			game.zombies.despawn_within(_c(a), 30.0)
		print("ride shot %d: state %s anim %s dir %d" % [k, game.player.state, game.player.sprite.anim, game.player.sprite.dir])
		_shot("v091_moto_ridden_h%d" % k)
		if k == 1:
			_shot("v090_vehicles_ingame_moto_ridden")
	await _leave()
	_remove(a)


func _cars() -> void:
	var r := _open(Vector2i(18, 12))
	var o := Vector2(r.position) + Vector2(3, 3)
	var vs: Array = []
	for i in 3:
		vs.append(_veh(["popular_branco", "popular_vermelho", "popular_azul"][i], o + Vector2(i * 2.4, 0.0), PI * 0.5))
		vs.append(_veh(["perua_azul", "perua_laranja", "perua_creme"][i], o + Vector2(i * 2.7, 6.0), PI * 0.5))
	_place(o + Vector2(3.0, 3.2))
	game._zoom_i = 3
	game.vehicles._near_t = 0.0
	await _frames(40)
	_shot("v090_vehicles_ingame_populares_peruas")
	for v: Dictionary in vs:
		_remove(v)


func _trio() -> void:
	var r := _open(Vector2i(12, 24))
	var c := Vector2(r.get_center())
	var v := _veh("trio_eletrico", c, PI * 0.5)
	v["battery"] = 1.0
	_place(c + Vector2(2.6, 3.5))
	game._zoom_i = 2
	game.vehicles._near_t = 0.0
	await _frames(30)
	game.vehicles.toggle_som(v)
	await _frames(30)
	_shot("v090_vehicles_ingame_trio")
	# The player waits in a car behind the truck while the sound draws in
	# zombies from the open field in front of it.
	var hide := _veh("popular_azul", c + Vector2(-4.5, -3.0), PI * 0.5)
	await _drive(hide)
	var zs: Array = []
	for k in 7:
		var p := c + Vector2(15.0, -9.0 + 3.0 * k)
		if game.world.walkable(int(p.x), int(p.y)):
			zs.append(game.zombies.spawn_zombie(p))
	game._zoom_i = 0
	for i in 240:
		await get_tree().process_frame
	for z: Zombie in zs:
		print("shot: zombie %s at %s from the truck" % [z.state, str((z.pos - c).round())])
	_shot("v090_vehicles_ingame_trio_lure")
	await _leave()
	game.vehicles.toggle_som(v)
	_remove(hide)
	_remove(v)
