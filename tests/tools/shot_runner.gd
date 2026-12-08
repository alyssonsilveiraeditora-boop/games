extends Node
## Body of shot_game.gd: starts a fixed-seed run and captures screens.

const SEED := 12345


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return def


func _ready() -> void:
	var out := _arg("out", "production/qa/evidence")
	var hour := float(_arg("hour", "-1"))
	var wins := _arg("windows", "")
	var prefix := _arg("prefix", "game")
	if not out.begins_with("/"):
		out = ProjectSettings.globalize_path("res://" + out)
	DirAccess.make_dir_recursive_absolute(out)
	var mode: Dictionary = Data.modes.get("survivor", {})
	Router.pending_world = {"mode": "survivor", "options": (mode.get("options", {}) as Dictionary).duplicate(true), "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	Settings.values["game"]["tutorial"] = false
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await get_tree().create_timer(0.5).timeout
	var game := get_tree().current_scene as GameSession
	if game == null:
		push_error("shot: no game")
		get_tree().quit(1)
		return
	if hour >= 0.0:
		game.clock.hours = hour
	var zoom := int(_arg("zoom", "-1"))
	if zoom >= 0:
		game._zoom_i = clampi(zoom, 0, GameSession.ZOOMS.size() - 1)
	# --give=a,b,c: equip the first item, carry the rest.
	var give := _arg("give", "")
	for id in give.split(",", false):
		var it := Items.make(id)
		if (game.survivor.equip["primary"] as Dictionary).is_empty():
			game.survivor.equip_item(it, "primary")
		else:
			game.survivor.main.add(it)
	if give != "":
		game.player.refresh_look()
	var goto := _arg("goto", "")
	if goto != "" and not _goto(game, goto):
		push_error("shot: no %s found" % goto)
	var at := _arg("at", "")
	if at != "":
		var parts := at.split(",")
		var p := Vector2(float(parts[0]), float(parts[1]))
		game.streamer.ensure_around(p)
		var t := Vector2i(p)
		while not game.world.walkable(t.x, t.y) and t.x < int(p.x) + 64:
			t.x += 1
		game.player.world_pos = Vector2(t) + Vector2(0.5, 0.5)
		game.player.sync()
		game.streamer.ensure_around(game.player.world_pos)
		game.zombies.despawn_within(game.player.world_pos, 10.0)
	# --gather=tree|rock|boulder: walk up to the nearest one, show its menu,
	# do the job with the equipped tool and capture before/during/after.
	var gather := _arg("gather", "")
	if gather != "":
		await _gather(game, gather, out, prefix)
	var explore := int(_arg("explore", "0"))
	if explore > 0:
		_explore(game, explore)
	await get_tree().create_timer(2.5).timeout
	_save(out, prefix + "_world")
	for w in wins.split(",", false):
		if w == "loot":
			for oid: int in game.world.objects.keys():
				var o: Dictionary = game.world.objects[oid]
				if o.has("cont") and o["cont"] is Dictionary and game.player.world_pos.distance_to(Vector2(float(o["x"]), float(o["y"]))) < 12.0:
					game.player.world_pos = Vector2(float(o["x"]) + 0.5, float(o["y"]) + 1.5)
					game.player.sync()
					game.interactions.open_object_container(oid)
					break
		else:
			game.windows.toggle(w)
		await get_tree().create_timer(0.6).timeout
		_save(out, prefix + "_" + w)
		game.windows.close_all()
		await get_tree().create_timer(0.2).timeout
	if game.slot != "":
		SaveManager.delete_slot(game.slot)
	get_tree().quit(0)


## Moves the player into the nearest building of [param btype], loading
## sectors ring by ring around the town until one exists.
func _goto(game: GameSession, btype: String) -> bool:
	var c := WorldData.TOWN_SECTOR
	for r in 8:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var k := c + Vector2i(dx, dy)
				game.streamer.ensure_around(Vector2(WorldData.sector_rect(k).get_center()))
				for b: Dictionary in game.world.buildings:
					if str(b.get("type", "")) != btype:
						continue
					var rc: Array = b["rect"]
					var rect := Rect2i(int(rc[0]), int(rc[1]), int(rc[2]), int(rc[3]))
					if not game.world.is_sector_loaded(WorldData.sector_key(rect.position.x, rect.position.y)):
						continue
					var spot := _inside(game.world, rect)
					if spot == Vector2i(-1, -1):
						continue
					game.player.world_pos = Vector2(spot) + Vector2(0.5, 0.5)
					game.player.sync()
					game.streamer.ensure_around(game.player.world_pos)
					game.zombies.despawn_within(game.player.world_pos, 10.0)
					print("shot: %s at %s" % [btype, spot])
					return true
	return false


## Finds the nearest [param kind] (Gathering.kind_of) around the player, stands
## next to it and runs the gathering job, saving screenshots along the way.
func _gather(game: GameSession, kind: String, out: String, prefix: String) -> void:
	var best := _find_kind(game, kind)
	var ring := 0
	var home := WorldData.sector_key(int(game.player.world_pos.x), int(game.player.world_pos.y))
	while best < 0 and ring < 5:
		ring += 1
		for dy in range(-ring, ring + 1):
			for dx in range(-ring, ring + 1):
				if maxi(absi(dx), absi(dy)) == ring:
					game.streamer.ensure_around(Vector2(WorldData.sector_rect(home + Vector2i(dx, dy)).get_center()))
		best = _find_kind(game, kind)
	if best < 0:
		push_error("shot: no %s nearby" % kind)
		return
	await _do_gather(game, kind, best, out, prefix)


## Nearest object of gathering [param kind] with open ground in front of it
## (south side, outside buildings), or -1.
func _find_kind(game: GameSession, kind: String) -> int:
	var best := -1
	var best_d := INF
	var w := game.world
	for oid: int in w.objects.keys():
		var o: Dictionary = w.objects[oid]
		if Gathering.kind_of(str(o["type"])) != kind:
			continue
		var x := int(o["x"])
		var y := int(o["y"]) + int(o.get("fh", 1))
		if not w.walkable(x, y) or not w.walkable(x + 1, y) or not w.walkable(x, y + 1) \
				or w.building_at(x, y) != 0 or w.building_at(x, y + 1) != 0:
			continue
		var d := Vector2(x, y).distance_to(game.player.world_pos)
		if d < best_d:
			best_d = d
			best = oid
	return best


func _do_gather(game: GameSession, kind: String, best: int, out: String, prefix: String) -> void:
	var w := game.world
	var o: Dictionary = w.objects[best]
	game.player.world_pos = Vector2(float(o["x"]) + 0.5, float(o["y"]) + float(o.get("fh", 1)) + 0.45)
	game.player.sync()
	game.streamer.ensure_around(game.player.world_pos)
	game.zombies.despawn_within(game.player.world_pos, 16.0)
	print("shot: %s %s at %s,%s" % [kind, o["type"], o["x"], o["y"]])
	await get_tree().create_timer(2.0).timeout
	game.windows.show_context(game.interactions.options_for({"type": "object", "oid": best}))
	await get_tree().create_timer(0.6).timeout
	_save(out, prefix + "_menu")
	game.windows.close_all()
	match kind:
		"tree":
			Gathering.chop(game, best)
		"stump":
			Gathering.cut_stump(game, best)
		"bush":
			Gathering.gather_branches(game, best)
		_:
			Gathering.mine_action(game, best)
	await get_tree().create_timer(0.9).timeout
	_save(out, prefix + "_working")
	var t := 0.0
	while game.player.state == "action" and t < 30.0:
		await get_tree().create_timer(0.25).timeout
		t += 0.25
	await get_tree().create_timer(0.8).timeout
	_save(out, prefix + "_done")
	game.windows.toggle("inventory")
	await get_tree().create_timer(0.6).timeout
	_save(out, prefix + "_inventory")
	game.windows.close_all()


## A walkable tile near the centre of [param rect], or (-1, -1).
func _inside(w: WorldData, rect: Rect2i) -> Vector2i:
	var cen := rect.get_center()
	for rad in 6:
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				var t := cen + Vector2i(dx, dy)
				if rect.has_point(t) and w.walkable(t.x, t.y):
					return t
	return Vector2i(-1, -1)


## Loads and reveals [param radius] sectors around the town on the map.
func _explore(game: GameSession, radius: int) -> void:
	var c := WorldData.TOWN_SECTOR
	var home := game.player.world_pos
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var k := c + Vector2i(dx, dy)
			var cen := WorldData.sector_rect(k).get_center()
			game.streamer.ensure_around(Vector2(cen))
			for oy in [-24, 0, 24]:
				for ox in [-24, 0, 24]:
					game.world.mark_explored(cen.x + ox, cen.y + oy, 22)
			for kk: Vector2i in game.world.sectors.keys():
				if maxi(absi(kk.x - k.x), absi(kk.y - k.y)) > 1:
					game.streamer.unload(kk)
	game.player.world_pos = home
	game.player.sync()
	game.streamer.ensure_around(home)


func _save(out: String, name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := out.path_join(name + ".png")
	img.save_png(path)
	print("shot: ", path)
