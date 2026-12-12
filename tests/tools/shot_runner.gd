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
	var world_opts: Dictionary = (mode.get("options", {}) as Dictionary).duplicate(true)
	# --death=keep|drop|lose: play with that death rule (see _death_shots).
	var death := _arg("death", "")
	if death != "":
		world_opts["death_mode"] = death
	Router.pending_world = {"mode": "survivor", "options": world_opts, "seed": SEED}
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
	# --wounds=demo: a sample of wounds and dressings for the HUD body.
	if _arg("wounds", "") == "demo":
		var b := game.survivor.body
		b.inflict("arm_l", "bite", 0.6, 4.0)
		b.bandage("arm_l", 0, true)
		b.inflict("leg_r", "laceration", 0.5, 3.0)
		b.inflict("hand_r", "scratch", 0.2, 1.0)
		b.bandage("hand_r", 0, true, "adhesive")
		b.inflict("abdomen", "scratch", 0.3, 1.0)
		b.bandage("abdomen", 0, true, "adhesive")
		b.inflict("leg_l", "fracture", 0.7, 6.0)
		b.splint("leg_l", 0)
		b.inflict("head", "laceration", 0.4, 2.0)
		b.bandage("head", 0, false, "rag")
		b.inflict("arm_r", "deep", 0.6, 4.0)
		b.suture("arm_r", 0)
		b.inflict("foot_l", "scratch", 0.3, 1.0)
		b.wounds["foot_l"][0]["infect"] = 0.6
		b.wounds["foot_l"][0]["bleed"] = 0.0
		b.inflict("torso", "laceration", 0.5, 3.0)
		b.bandage("torso", 0, false)
		b.wounds["torso"][0]["band_age"] = 30.0
	var pin := _arg("pin", "")
	if pin != "":
		game.survivor.pinned = pin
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
	# --gather=tree|rock|boulder|bush|forage: walk up to the nearest one, show its menu,
	# do the job with the equipped tool and capture before/during/after.
	var gather := _arg("gather", "")
	if gather != "":
		await _gather(game, gather, out, prefix)
	# --base=log|stone: build a small cabin next to the player with the build
	# system's own helpers and capture it from outside and inside.
	var base := _arg("base", "")
	if base != "":
		await _base(game, base, out, prefix)
	# --npc=<id> (e.g. z0_trader): stand next to that safe-zone survivor;
	# after the world shot, capture its trade tab (with a few items picked)
	# and its mission tab.
	var npc_id := _arg("npc", "")
	if npc_id != "":
		await _npc_go(game, npc_id)
	# --levels=<building type>: go to the nearest building of that type with
	# floors (or a basement), capture its stairs, then climb to every floor
	# and go down to the basement, capturing each (and an outside view).
	var levels_type := _arg("levels", "")
	if levels_type != "":
		await _levels(game, levels_type, out, prefix)
	var explore := int(_arg("explore", "0"))
	if explore > 0:
		_explore(game, explore)
	# --colorblind=protan|deutan|tritan: turn the colour filter on (not saved).
	var cb := _arg("colorblind", "")
	if cb != "":
		Settings.values["access"]["colorblind"] = cb
		Access.apply()
	# --pad: play as if on a controller (hidden cursor, controller hints).
	if _arg("pad", "") != "":
		Pad._set_using(true)
	await get_tree().create_timer(2.5).timeout
	_save(out, prefix + "_world")
	if death != "":
		await _death_shots(game, out, prefix)
	# --padmenu: the controller's window menu (Back button).
	if _arg("padmenu", "") != "":
		game.open_pad_menu()
		await get_tree().create_timer(0.6).timeout
		_save(out, prefix + "_padmenu")
		game.windows.close_all()
	# --settings=<tab>,<tab>: the settings panel on those tabs (0 Display .. 4 Game),
	# scrolled to the end (--scroll=end) or the top.
	for tab in _arg("settings", "").split(",", false):
		game.pause_menu.visible = true
		game.pause_menu._on_settings()
		await get_tree().create_timer(0.4).timeout
		var panels := game.pause_menu.find_children("*", "SettingsPanel", true, false)
		if panels.is_empty():
			push_error("shot: no settings panel")
			break
		var sp := panels[0] as SettingsPanel
		sp.show_tab(int(tab))
		await get_tree().create_timer(0.3).timeout
		var sv := _arg("scroll", "")
		if sv != "":
			for sc: ScrollContainer in sp.find_children("*", "ScrollContainer", true, false):
				if sc.is_visible_in_tree():
					sc.scroll_vertical = 100000 if sv == "end" else int(sv)
		await get_tree().create_timer(0.4).timeout
		_save(out, prefix + "_settings_" + tab)
		sp.close()
		game.pause_menu.visible = false
		await get_tree().create_timer(0.3).timeout
	if npc_id != "":
		await _npc_shots(game, npc_id, out, prefix)
	# --dress=store: wear one found piece per slot, rolled from the clothing
	# store tables (designs from the wardrobe "finds").
	# --dress-tables=a,b: roll from those tables instead (e.g. carnaval_fantasias).
	if _arg("dress", "") == "store":
		var ls := LootSystem.new(int(_arg("dress-seed", "3")), 1.0)
		var got := {}
		for t in _arg("dress-tables", "clothing_rack,shoe_rack,accessory_rack").split(",", false):
			for s in 40:
				for it: Dictionary in ls.roll_table(t, s, 0.0):
					var slot := Items.wear_slot(str(it["id"]))
					if it.has("look") and slot != "" and slot != "back" and slot != "secondary" and not got.has(slot) \
							and (_arg("dress-slots", "") == "" or slot in _arg("dress-slots", "").split(",")):
						got[slot] = it
		for slot: String in got:
			game.survivor.equip_item(got[slot])
			print("shot: wearing %s (%s)" % [Items.label(got[slot]), slot])
		game.player.refresh_look()
		await get_tree().create_timer(0.8).timeout
		_save(out, prefix + "_dressed")
	# --carnaval=N: N zombies in carnival costumes (Appearance.carnival_outfit,
	# v0.9) around the player, captured as they turn towards them.
	var ncarn := int(_arg("carnaval", "0"))
	if ncarn > 0:
		var crng := RandomNumberGenerator.new()
		crng.seed = int(_arg("carnaval-seed", "2004"))
		game.zombies.despawn_within(game.player.world_pos, 30.0)
		for i in ncarn:
			var ang := TAU * float(i) / float(ncarn) + crng.randf_range(-0.2, 0.2)
			var zp := game.player.world_pos + Vector2(cos(ang), sin(ang)) * crng.randf_range(2.2, 4.5)
			var key := Appearance.carnival_outfit(crng)
			game.zombies.spawn_zombie(game.physics.resolve(zp, 0.3), key)
			print("shot: carnival zombie ", key)
		await get_tree().create_timer(float(_arg("carnaval-wait", "0.6"))).timeout
		_save(out, prefix + "_carnaval")
	# --layout=name:x:y:w:h;...: windows placed and sized as a player would
	# (w = 0 keeps the natural size). Not written to the settings file.
	for spec in _arg("layout", "").split(";", false):
		var f := spec.split(":")
		game.windows._layout[f[0]] = {"x": float(f[1]), "y": float(f[2]), "w": float(f[3]), "h": float(f[4])}
	# --keep-open=1: leave each window open, so the last shot shows them all.
	var keep_open := _arg("keep-open", "") == "1"
	for w in wins.split(",", false):
		# loot or loot:<table>: open the nearest container (of that table).
		if w.begins_with("loot"):
			var want_t := w.get_slice(":", 1) if w.contains(":") else ""
			for oid: int in game.world.objects.keys():
				var o: Dictionary = game.world.objects[oid]
				if o.has("cont") and o["cont"] is Dictionary and (want_t == "" or str(o["cont"].get("loot", "")) == want_t) \
						and game.player.world_pos.distance_to(Vector2(float(o["x"]), float(o["y"]))) < 12.0:
					game.player.world_pos = Vector2(float(o["x"]) + 0.5, float(o["y"]) + 1.5)
					game.player.sync()
					game.interactions.open_object_container(oid)
					break
		else:
			game.windows.toggle(w)
		await get_tree().create_timer(0.6).timeout
		_save(out, prefix + "_" + w.replace(":", "_"))
		if not keep_open:
			game.windows.close_all()
		await get_tree().create_timer(0.2).timeout
	# Catalog pages: --catalog=item,item (optionally --search=text, --pin=r:recipe_id).
	for cid in _arg("catalog", "").split(",", false):
		game.windows._cat_query = _arg("search", "")
		game.windows.open_catalog(cid)
		await get_tree().create_timer(0.6).timeout
		_save(out, prefix + "_catalog_" + cid)
		game.windows.close_all()
		await get_tree().create_timer(0.2).timeout
	if game.slot != "":
		SaveManager.delete_slot(game.slot)
	get_tree().quit(0)


func _npc_go(game: GameSession, id: String) -> void:
	var n := game.npcs.get_npc(id)
	if n.is_empty():
		push_error("shot: no survivor %s" % id)
		return
	var hc := Vector2((float(n["home"][0]) + 0.5) * WorldData.SECTOR, (float(n["home"][1]) + 0.5) * WorldData.SECTOR)
	game.player.world_pos = hc
	game.player.sync()
	game.streamer.ensure_around(hc)
	await get_tree().create_timer(1.0).timeout
	var tp := NpcSystem.pos_of(n)
	var spot := tp + Vector2(0.0, 1.2)
	for d: Vector2 in [Vector2(0, 1.2), Vector2(1.2, 0), Vector2(-1.2, 0), Vector2(0, -1.2), Vector2(1.2, 1.2)]:
		if game.world.walkable(int(tp.x + d.x), int(tp.y + d.y)):
			spot = tp + d
			break
	game.player.world_pos = spot
	game.player.sync()
	game.zombies.despawn_within(spot, 14.0)
	# Face the survivor so the "Talk" hint shows for them.
	game.player.facing = (tp - spot).normalized()
	await get_tree().create_timer(0.3).timeout
	Input.warp_mouse(game.get_viewport().get_canvas_transform() * Iso.to_screen(tp))


func _npc_shots(game: GameSession, id: String, out: String, prefix: String) -> void:
	var n := game.npcs.get_npc(id)
	if n.is_empty():
		return
	game.windows.open_npc(id)
	await get_tree().create_timer(0.3).timeout
	# Pick two things to give and the first stock stack to take.
	var ui := game.windows._npc_ui
	var goods := game.npcs.player_goods()
	for i in mini(2, goods.size()):
		ui._pick(ui.give, goods[i], true)
	if not (n["stock"] as Array).is_empty():
		ui._pick(ui.take, n["stock"][0], false)
	await get_tree().create_timer(0.6).timeout
	_save(out, prefix + "_npc_trade")
	ui.tab = "mission"
	game.windows._rebuild("npc")
	await get_tree().create_timer(0.5).timeout
	_save(out, prefix + "_npc_mission")
	if not (n["mission"] as Dictionary).is_empty():
		game.npcs.accept_mission(n)
		game.windows._rebuild("npc")
		await get_tree().create_timer(0.5).timeout
		_save(out, prefix + "_npc_mission_taken")
	game.windows.close_all()
	await get_tree().create_timer(0.2).timeout


## Moves the player into the nearest building of [param btype], loading
## sectors ring by ring around the town until one exists.
func _find_levels(game: GameSession, btype: String) -> Dictionary:
	var c := WorldData.TOWN_SECTOR
	for r in 10:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var k := c + Vector2i(dx, dy)
				game.streamer.ensure_around(Vector2(WorldData.sector_rect(k).get_center()))
				for b: Dictionary in game.world.buildings:
					if b.has("level") or not b.has("stair") or (btype != "any" and str(b.get("type", "")) != btype):
						continue
					var rc: Array = b["rect"]
					if game.world.is_sector_loaded(WorldData.sector_key(int(rc[0]), int(rc[1]))):
						return b
	return {}


func _stair_obj(game: GameSession, kind: String) -> int:
	var p := game.player.world_pos
	var best := -1
	var bd := INF
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if str(o["type"]) != kind:
			continue
		var d := Vector2(float(o["x"]) + 0.5, float(o["y"]) + 1.0).distance_to(p)
		if d < bd:
			bd = d
			best = oid
	return best if bd < 4.0 else -1


func _levels(game: GameSession, btype: String, out: String, prefix: String) -> void:
	var b := _find_levels(game, btype)
	if b.is_empty():
		push_error("shot: no %s with floors" % btype)
		return
	var rc: Array = b["rect"]
	print("shot: %s floors=%d basement=%s at %s" % [b["type"], int(b.get("floors", 0)), b.get("basement", false), rc])
	# Outside view, a few tiles south of the building.
	var outside := Vector2(float(rc[0]) + float(rc[2]) * 0.5, float(rc[1]) + float(rc[3]) + 4.0)
	game.player.world_pos = outside
	game.player.sync()
	game.streamer.ensure_around(outside)
	game.zombies.despawn_within(outside, 12.0)
	game.snap_camera()
	await get_tree().create_timer(1.5).timeout
	_save(out, prefix + "_outside")
	var core := Vector2i(int(rc[0]) + int(b["stair"][0]), int(rc[1]) + int(b["stair"][1]))
	game.player.world_pos = Vector2(Levels.landing(core, 0)) + Vector2(0.5, 0.55)
	game.player.sync()
	game.zombies.despawn_within(game.player.world_pos, 6.0)
	game.snap_camera()
	await get_tree().create_timer(1.2).timeout
	_save(out, prefix + "_level_0")
	for i in int(b.get("floors", 0)):
		var oid := _stair_obj(game, "stairs_up")
		if oid < 0 or not game.stairs.travel(oid):
			push_error("shot: no way up")
			return
		game.zombies.despawn_within(game.player.world_pos, 4.0)
		await get_tree().create_timer(1.2).timeout
		_save(out, prefix + "_level_%d" % (i + 1))
	if bool(b.get("basement", false)):
		for i in int(b.get("floors", 0)) + 1:
			var oid2 := _stair_obj(game, "stairs_down")
			if oid2 < 0 or not game.stairs.travel(oid2):
				push_error("shot: no way down")
				return
		game.zombies.despawn_within(game.player.world_pos, 4.0)
		await get_tree().create_timer(1.2).timeout
		_save(out, prefix + "_level_b")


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
		if Gathering.kind_of(str(o["type"])) != ("bush" if kind == "forage" else kind):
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
		"forage":
			Gathering.forage(game, best)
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


## Builds a 5x4 cabin of [param style] ("log" or "stone") on open ground near
## the player: walls, a door and windows matched to the wall, a floor, a roof
## and some furniture, through the same BuildSystem helpers the build menu
## runs. Saves "_base_out" (roof on), "_base_in" (roof hidden) and "_base_menu"
## (the build window).
func _base(game: GameSession, style: String, out: String, prefix: String) -> void:
	var w := game.world
	var size := Vector2i(5, 4)
	var lot := _clear_lot(game, size + Vector2i(6, 6))
	if lot == Vector2i(-1, -1):
		push_error("shot: no open ground for a base")
		return
	var p := lot + Vector2i(3, 3)
	var wall: Dictionary = Data.buildables_by_id["wall_" + style]
	var door: Dictionary = Data.buildables_by_id["door_metal" if style == "stone" else "door_plank"]
	var win: Dictionary = Data.buildables_by_id["window_built"]
	var flr: Dictionary = Data.buildables_by_id["floor_stone" if style == "log" else "floor_plank"]
	var roof := "roof_metal" if style == "stone" else "roof_planks"
	var roof_b := "roof_metal" if style == "stone" else "roof_wood"
	var door_at := Vector2i(p.x + 2, p.y + size.y)
	var wins := [Vector2i(p.x + size.x, p.y + 1), Vector2i(p.x + 1, p.y + size.y), Vector2i(p.x + 3, p.y)]
	var edges: Array = []
	for x in range(p.x, p.x + size.x):
		edges.append([WorldData.Side.N, x, p.y])
		edges.append([WorldData.Side.N, x, p.y + size.y])
	for y in range(p.y, p.y + size.y):
		edges.append([WorldData.Side.W, p.x, y])
		edges.append([WorldData.Side.W, p.x + size.x, y])
	for e: Array in edges:
		var at := Vector2i(int(e[1]), int(e[2]))
		if at == door_at or at in wins:
			continue
		BuildSystem.create_edge(w, wall, int(e[0]), at.x, at.y)
		game.refresh_edge(int(e[0]), at.x, at.y)
	BuildSystem.create_edge(w, door, WorldData.Side.N, door_at.x, door_at.y)
	game.refresh_edge(WorldData.Side.N, door_at.x, door_at.y)
	for i in wins.size():
		var wt: Vector2i = wins[i]
		var side := WorldData.Side.W if i == 0 else WorldData.Side.N
		BuildSystem.create_edge(w, win, side, wt.x, wt.y)
		game.refresh_edge(side, wt.x, wt.y)
	for y in range(p.y, p.y + size.y):
		for x in range(p.x, p.x + size.x):
			w.set_floor(x, y, BuildSystem.floor_for(flr, x * 7 + y * 13))
			BuildSystem.place_roof(w, x, y, roof)
			game.renderer.refresh_tile(Vector2i(x, y))
	var furniture := [["bed_built", p + Vector2i(0, 0), Vector2i(1, 2)], ["crate_built", p + Vector2i(4, 0), Vector2i(1, 1)],
		["workbench_built", p + Vector2i(4, 3), Vector2i(1, 1)], ["table_built", p + Vector2i(2, 1), Vector2i(1, 1)],
		["chair_built", p + Vector2i(1, 1), Vector2i(1, 1)]]
	for f: Array in furniture:
		var t: Vector2i = f[1]
		var foot: Vector2i = f[2]
		var cells: Array = []
		for yy in range(t.y, t.y + foot.y):
			for xx in range(t.x, t.x + foot.x):
				cells.append(Vector2i(xx, yy))
		BuildSystem._create(game, Data.buildables_by_id[str(f[0])], {"x": t.x, "y": t.y, "cells": cells, "f": foot})
	var bid := w.building_at(p.x, p.y)
	print("shot: %s cabin at %s, base id %d (%s)" % [style, p, bid, w.buildings.back().get("type", "")])
	var front := Vector2(p) + Vector2(float(size.x) + 1.0, float(size.y) + 1.0)
	game.player.world_pos = front
	game.player.sync()
	game.streamer.ensure_around(game.player.world_pos)
	game.zombies.despawn_within(game.player.world_pos, 20.0)
	await get_tree().create_timer(2.0).timeout
	_save(out, prefix + "_base_out")
	game.player.world_pos = Vector2(door_at) + Vector2(0.5, -0.6)
	game.player.sync()
	await get_tree().create_timer(1.5).timeout
	_save(out, prefix + "_base_in")
	game.player.world_pos = front
	game.player.sync()
	game.windows._build_sel = roof_b
	game.windows.toggle("build")
	await get_tree().create_timer(0.8).timeout
	_save(out, prefix + "_base_menu")
	game.windows.close_all()


## Top-left of a [param size] block near the player that is walkable, outside
## any building, without walls and objects, or (-1, -1).
func _clear_lot(game: GameSession, size: Vector2i) -> Vector2i:
	var w := game.world
	var from := game.player.tile()
	for rad in range(0, 48):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dy)) != rad:
					continue
				var c := from + Vector2i(dx, dy)
				var ok := true
				for yy in range(c.y, c.y + size.y):
					for xx in range(c.x, c.x + size.x):
						if not ok:
							break
						ok = w.walkable(xx, yy) and w.building_at(xx, yy) == 0 and w.roof_at(xx, yy) == 0 \
							and not w.has_edge(WorldData.Side.N, xx, yy) and not w.has_edge(WorldData.Side.W, xx, yy) \
							and w.obj_at.get(w.idx(xx, yy), []).is_empty() and not w.is_water(xx, yy)
				if ok:
					return c
	return Vector2i(-1, -1)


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


## --death: sleep in the nearest bed (respawn point), walk off, die and
## capture the "You died" panel, then respawn and capture the room and the
## map with the bed and death markers.
func _death_shots(game: GameSession, out: String, prefix: String) -> void:
	var bed := -1
	var best := INF
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		var t := Vector2i(int(o["x"]), int(o["y"]))
		if not Respawn.is_bed(str(o.get("type", ""))) or Levels.is_pocket_tile(t.x, t.y):
			continue
		var d := Vector2(t).distance_to(game.player.world_pos)
		if d < best and Respawn.beside(game, t) != Vector2.INF:
			best = d
			bed = oid
	if bed >= 0:
		var bo: Dictionary = game.world.objects[bed]
		game.player.world_pos = Respawn.beside(game, Vector2i(int(bo["x"]), int(bo["y"])))
		game.player.sync()
		game.survivor.survival.sleepiness = 10.0
		game.sleep_in_bed(bed, 1.0)
	var far := game.physics.resolve(game.world.spawn_point + Vector2(float(_arg("death-dx", "16")), float(_arg("death-dy", "10"))), Player.RADIUS)
	game.player.world_pos = far
	game.player.sync()
	game.streamer.ensure_around(far)
	game.snap_camera()
	game.zombies.despawn_within(far, 40.0)
	await get_tree().create_timer(1.0).timeout
	game._die("bite")
	await get_tree().create_timer(float(Data.bal("respawn.overlay_delay_s", 2.5)) + 1.0).timeout
	_save(out, prefix + "_death_panel")
	if is_instance_valid(game._respawn_overlay):
		game._respawn_overlay.respawn_button().pressed.emit()
	await get_tree().create_timer(2.0).timeout
	_save(out, prefix + "_respawned")
	game.windows.toggle("map")
	await get_tree().create_timer(1.0).timeout
	_save(out, prefix + "_death_map")
	game.windows.close_all()


func _save(out: String, name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := out.path_join(name + ".png")
	img.save_png(path)
	print("shot: ", path)
