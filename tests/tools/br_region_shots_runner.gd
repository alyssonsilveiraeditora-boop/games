extends "res://tests/integration/drive_runner.gd"
## Body of br_region_shots.gd; reuses drive_runner.gd's boot and placement.

var _out := ""


func _run() -> void:
	_backup_user_files()
	_fps = Engine.max_fps
	Engine.max_fps = 60
	_out = ProjectSettings.globalize_path("res://production/qa/evidence")
	DirAccess.make_dir_recursive_absolute(_out)
	Settings.values["game"]["tutorial"] = false
	Settings.values["game"]["language"] = "pt_BR"
	Settings.apply_all()
	await _boot()
	game.clock.hours = 6.0  # 13:00 (the clock starts at 07:00)
	game.weather.set_kind("clear")
	var only := _opt("only")
	var o := BrRegions.FIRST
	# [name, sector, landmark types (the nearest to the sector's centre wins), role expected]
	var regions := [
		["comercio", o, ["toldo_padaria", "toldo_boteco"], "comercio"],
		["carnaval", o + Vector2i(1, 0), ["@trio"], "carnaval"],
		["feira", o + Vector2i(2, 0), ["feira_frutas", "caixotes_frutas"], "feira"],
		["metro", o + Vector2i(1, 1), ["cobertura_estacao", "placa_estacao", "placa_metro"], "metro"],
		["favela", o + Vector2i(1, 2), ["escada_laje", "caixa_dagua_suporte", "varal", "caixa_dagua"], "favela"],
	]
	for r: Array in regions:
		if only != "" and only != str(r[0]):
			continue
		var k: Vector2i = r[1]
		print("shot: %s sector %s role '%s' (bairro %s)" % [r[0], k, BrRegions.role_at(k, SEED), BrRegions.bairro_name(o, SEED)])
		await _region(str(r[0]), Rect2i(k * SectorGen.S, Vector2i(SectorGen.S, SectorGen.S)), r[2])
	if only in ["", "orla"]:
		var c := BrRegions.orla_center(0)
		var rect := Rect2i(Vector2i(0, int(c.y) - 48), Vector2i(SectorGen.S * 3, 96))
		print("shot: orla around %s (%s)" % [c, BrRegions.ORLA_NAMES[0]])
		await _region("orla", rect, ["quiosque_praia", "quiosque_sape"], c)
	_finish()


func _opt(name: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return ""


## Loads [param rect], finds the landmark nearest its centre (or
## [param centre]), stands the player on a free outdoor tile just in front of
## it and takes a wide and a close picture.
func _region(name: String, rect: Rect2i, types: Array, centre := Vector2(-1, -1)) -> void:
	var mid := Vector2(rect.get_center()) if centre.x < 0 else centre
	_place(mid)
	await _frames(4)
	var focus := _landmark(rect, types, mid)
	if focus.x < 0:
		print("shot: %s: no landmark of %s found, using the centre" % [name, types])
		focus = mid
	else:
		print("shot: %s landmark at %s" % [name, focus])
	var stand := _free_tile_near(focus + Vector2(2.5, 2.5))
	_place(stand)
	if name == "carnaval":
		_costumed_crowd(focus, 10)
	for z: Array in [["wide", 1], ["close", 3]]:
		game._zoom_i = int(z[1])
		await _frames(70)
		_shot("v090_regiao_%s_%s" % [name, z[0]])


func _landmark(rect: Rect2i, types: Array, mid: Vector2) -> Vector2:
	var best := Vector2(-1, -1)
	var best_d := INF
	if types.has("@trio"):
		for v: Dictionary in game.world.vehicles:
			var p := _c(v)
			if str(v.get("model", "")) == "trio_eletrico" and rect.has_point(Vector2i(p)) and p.distance_to(mid) < best_d:
				best = p
				best_d = p.distance_to(mid)
		return best
	# A landmark the camera sees from the front (nothing built below it on
	# screen) wins over a nearer one seen from behind.
	var seen := Vector2(-1, -1)
	var seen_d := INF
	for oid in game.world.objects:
		var ob: Dictionary = game.world.objects[oid]
		if not types.has(str(ob.get("type", ""))):
			continue
		var p := Vector2(float(ob["x"]) + 0.5, float(ob["y"]) + 0.5)
		if not rect.has_point(Vector2i(p)):
			continue
		var d := p.distance_to(mid)
		if d < best_d:
			best = p
			best_d = d
		if d < seen_d and _clear_view(int(ob["x"]) + 1, int(ob["y"]) + 1):
			seen = p
			seen_d = d
	return seen if seen.x >= 0 else best


## The nearest walkable tile outside any building with a clear view from the
## camera, searching outwards.
func _free_tile_near(p: Vector2) -> Vector2:
	var t := Vector2i(p)
	for r in 12:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var x := t.x + dx
				var y := t.y + dy
				if game.world.walkable(x, y) and _clear_view(x, y):
					return Vector2(x + 0.5, y + 0.5)
	return p


## True when no building stands on the tile or between it and the camera
## (the tiles below it on screen), so the picture shows the player.
func _clear_view(x: int, y: int) -> bool:
	for dy in 4:
		for dx in 4:
			if game.world.building_at(x + dx, y + dy) != 0:
				return false
	return true


## A few zombies in carnival costumes a little way off, as the sector's own
## crowd would be before it notices the player.
func _costumed_crowd(around: Vector2, n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2004
	for i in n:
		var ang := TAU * float(i) / float(n) + rng.randf_range(-0.3, 0.3)
		var zp := _free_tile_near(around + Vector2(cos(ang), sin(ang)) * rng.randf_range(5.0, 9.0))
		game.zombies.spawn_zombie(zp, Appearance.carnival_outfit(rng))


func _shot(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := _out.path_join(name + ".png")
	img.save_png(path)
	print("shot: ", path, " ", img.get_size())
