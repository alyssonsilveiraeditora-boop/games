class_name Interactions
extends RefCounted
## World interaction (E key / context menu) and item use. Finds what the
## player can reach, lists the possible actions for it and performs them as
## timed actions. Item consumption rules (eat, drink, read, medicate) live
## here too so the inventory UI and the hotbar share them.

const REACH := 1.45

var game: GameSession
## Hours since last crop/collector tick.
var _farm_hours := 0.0


func _init(g: GameSession) -> void:
	game = g


func _t(key: String, args: Array = []) -> String:
	return Data.t(key, args)


# --- Target discovery ------------------------------------------------------

## Returns reachable targets: [{type, pos, ...}] sorted by distance to [param focus].
func targets(focus: Vector2) -> Array:
	var p := game.player.world_pos
	var w := game.world
	var out: Array = []
	var pt := game.player.tile()
	for y in range(pt.y - 1, pt.y + 3):
		for x in range(pt.x - 1, pt.x + 3):
			if not w.in_bounds(x, y):
				continue
			for side in [WorldData.Side.N, WorldData.Side.W]:
				var kind := w.edge_kind(side, x, y)
				if not w.has_edge(side, x, y) or kind == WorldData.Kind.DOORWAY:
					continue
				# Plain walls are only targets when the player built them (dismantle).
				if kind == WorldData.Kind.WALL and not BuildSystem.is_built_edge(w, side, x, y):
					continue
				var mid := Vector2(x + 0.5, y) if side == WorldData.Side.N else Vector2(x, y + 0.5)
				# A door or window counts from either side, but not through another wall.
				if mid.distance_to(p) <= REACH and _reachable(p, mid + (p - mid).limit_length(0.05)):
					out.append({"type": "edge", "side": side, "x": x, "y": y, "kind": kind, "pos": mid})
	var seen := {}
	for y in range(pt.y - 2, pt.y + 3):
		for x in range(pt.x - 2, pt.x + 3):
			if not w.in_bounds(x, y):
				continue
			for oid in w.obj_at.get(w.idx(x, y), []):
				if seen.has(oid):
					continue
				seen[oid] = true
				var o: Dictionary = w.objects[oid]
				var r := Rect2(float(o["x"]), float(o["y"]), float(o["fw"]), float(o["fh"]))
				var cp := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
				# Just inside the prop's footprint, so a wall along its edge counts.
				var inner := Vector2(clampf(p.x, r.position.x + 0.05, r.end.x - 0.05), clampf(p.y, r.position.y + 0.05, r.end.y - 0.05))
				if cp.distance_to(p) <= REACH and _reachable(p, inner):
					out.append({"type": "object", "oid": oid, "pos": r.get_center()})
			var g: Variant = w.ground.get(w.idx(x, y))
			if g is Array and not (g as Array).is_empty() and Vector2(x + 0.5, y + 0.5).distance_to(p) <= REACH \
					and _reachable(p, Vector2(x + 0.5, y + 0.5)):
				out.append({"type": "ground", "x": x, "y": y, "pos": Vector2(x + 0.5, y + 0.5)})
	for i in w.corpses.size():
		var c: Dictionary = w.corpses[i]
		var cpos := Vector2(float(c["x"]), float(c["y"]))
		if cpos.distance_to(p) <= REACH and _reachable(p, cpos):
			out.append({"type": "corpse", "index": i, "pos": cpos})
	for y in range(pt.y - 1, pt.y + 2):
		for x in range(pt.x - 1, pt.x + 2):
			if not w.in_bounds(x, y):
				continue
			var tc := Vector2(x + 0.5, y + 0.5)
			if tc.distance_to(p) > REACH + 0.35 or not _reachable(p, tc):
				continue
			if w.fires.has(w.idx(x, y)):
				out.append({"type": "fire", "x": x, "y": y, "pos": tc})
			elif w.is_water(x, y):
				out.append({"type": "water", "x": x, "y": y, "pos": tc})
	for v in w.vehicles:
		var vpos := VehicleModels.reach_point(v, p)
		if vpos.distance_to(p) <= 2.6 and _reachable(p, vpos):
			out.append({"type": "vehicle", "vid": int(v["vid"]), "pos": vpos})
	if game.npcs != null:
		for n: Dictionary in game.npcs.near(p, 2.2):
			if not _reachable(p, NpcSystem.pos_of(n)):
				continue
			out.append({"type": "npc", "id": str(n["id"]), "pos": NpcSystem.pos_of(n)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["pos"] as Vector2).distance_squared_to(focus) < (b["pos"] as Vector2).distance_squared_to(focus))
	# Story hotspots (talk to Célia, take the envelope...) come before anything else.
	if game.story != null:
		var st: Array = game.story.targets_near(p)
		st.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (a["pos"] as Vector2).distance_squared_to(p) < (b["pos"] as Vector2).distance_squared_to(p))
		st.append_array(out)
		out = st
	# The roof over the focused tile of your own base comes last, and only
	# while you carry something to take it down with.
	var ft := Vector2i(int(floor(focus.x)), int(floor(focus.y)))
	if w.in_bounds(ft.x, ft.y) and w.roof_at(ft.x, ft.y) != 0 \
			and BuildSystem.is_player_building(w, w.building_at(ft.x, ft.y)) \
			and Vector2(ft.x + 0.5, ft.y + 0.5).distance_to(p) <= REACH + 0.5 \
			and (game.survivor.has_tag("hammer") or game.survivor.count_item("crowbar") > 0):
		out.append({"type": "roof", "x": ft.x, "y": ft.y, "pos": Vector2(ft.x + 0.5, ft.y + 0.5)})
	return out


## True when the player's hand at [param p] gets to [param q] without going
## through a wall, fence, window or closed door.
func _reachable(p: Vector2, q: Vector2) -> bool:
	return game.physics == null or game.physics.reach_clear(p, q)


## E key: performs the main action on the best target, or opens a menu
## when there are several options.
func interact_at(mouse_world: Vector2) -> void:
	if game.player.state not in ["normal"]:
		if game.player.state == "sleep":
			game.stop_sleep()
		return
	var focus := mouse_world if mouse_world.distance_to(game.player.world_pos) < 3.0 else game.player.world_pos + game.player.facing
	var ts := targets(focus)
	# Skip targets with nothing to do (a bare table in front of a counter).
	while not ts.is_empty() and options_for(ts[0]).is_empty():
		ts.remove_at(0)
	if ts.is_empty():
		game.message(_t("msg_nothing_here"), "dim")
		return
	var opts := options_for(ts[0])
	# Also offer the floor / second target when it is very close.
	if ts.size() > 1:
		for t in ts.slice(1, 3):
			if (t["pos"] as Vector2).distance_to(focus) < 1.2:
				opts.append_array(options_for(t))
	if opts.is_empty():
		return
	# Options flagged "menu" (dismantling) always ask through the menu first.
	if opts.size() == 1 and not bool((opts[0] as Dictionary).get("menu", false)):
		(opts[0]["fn"] as Callable).call()
	else:
		game.windows.show_context(opts)


## Actions available for a target: [{label, fn: Callable}].
func options_for(t: Dictionary) -> Array:
	match str(t["type"]):
		"edge":
			return _edge_options(int(t["side"]), int(t["x"]), int(t["y"]))
		"object":
			return _object_options(int(t["oid"]))
		"ground":
			var gx := int(t["x"])
			var gy := int(t["y"])
			return [{"label": _t("act_loot_ground"), "fn": func() -> void: game.windows.open_ground(gx, gy)}]
		"corpse":
			var ci := int(t["index"])
			return [{"label": _t("act_search_corpse"), "fn": func() -> void: _search_corpse(ci)}]
		"vehicle":
			return VehicleSystem.options(game, int(t["vid"]))
		"fire":
			return game.fires.options(Vector2i(int(t["x"]), int(t["y"])))
		"water":
			return Fishing.options(game, Vector2i(int(t["x"]), int(t["y"])))
		"story":
			return game.story.options_for(str(t["id"]))
		"npc":
			var nid := str(t["id"])
			var who := game.npcs.get_npc(nid)
			return [{"label": _t("act_talk", [str(who.get("name", "")), NpcSystem.role_name(who)]),
				"fn": func() -> void: game.windows.open_npc(nid)}]
		"roof":
			var rx := int(t["x"])
			var ry := int(t["y"])
			return [{"label": _t("act_dismantle_roof"), "menu": true, "fn": func() -> void: BuildSystem.dismantle_roof(game, rx, ry)}]
	return []


# --- Doors, windows, fences ------------------------------------------------

func _edge_options(side: int, x: int, y: int) -> Array:
	var w := game.world
	var key := w.edge_key(side, x, y)
	var kind := w.edge_kind(side, x, y)
	var out: Array = []
	if kind == WorldData.Kind.DOOR or kind == WorldData.Kind.GATE:
		var d: Dictionary = w.doors.get(key, {})
		var bar := int(d.get("barricade", 0))
		if bar == 0:
			if bool(d.get("open", false)):
				if not bool(d.get("broken", false)):
					out.append({"label": _t("act_close_door"), "fn": func() -> void: _toggle_door(side, x, y)})
			elif bool(d.get("locked", false)):
				out.append({"label": _t("act_try_door"), "fn": func() -> void:
					Audio.play_at("door_locked", Vector2(x, y))
					game.message(_t("msg_door_locked"), "info")})
				if game.survivor.count_item("crowbar") > 0:
					out.append({"label": _t("act_pry_door"), "fn": func() -> void: _pry_door(side, x, y)})
				out.append({"label": _t("act_kick_door"), "fn": func() -> void: _kick_door(side, x, y)})
			else:
				out.append({"label": _t("act_open_door"), "fn": func() -> void: _toggle_door(side, x, y)})
		if kind == WorldData.Kind.DOOR and not bool(d.get("open", false)) or bar > 0:
			_barricade_options(out, d, side, x, y)
	elif kind == WorldData.Kind.WINDOW:
		var wi: Dictionary = w.windows.get(key, {})
		var st := str(wi.get("state", "closed"))
		var bar2 := int(wi.get("barricade", 0))
		if bar2 == 0:
			match st:
				"closed":
					out.append({"label": _t("act_open_window"), "fn": func() -> void: _window_set(side, x, y, "open")})
					out.append({"label": _t("act_smash_window"), "fn": func() -> void: _smash_window(side, x, y)})
				"open":
					out.append({"label": _t("act_climb_window"), "fn": func() -> void: _climb(side, x, y, false)})
					out.append({"label": _t("act_close_window"), "fn": func() -> void: _window_set(side, x, y, "closed")})
				"broken":
					out.append({"label": _t("act_climb_window"), "fn": func() -> void: _climb(side, x, y, not bool(wi.get("cleared", false)))})
					if not bool(wi.get("cleared", false)):
						out.append({"label": _t("act_clear_glass"), "fn": func() -> void: _clear_glass(wi)})
		_barricade_options(out, wi, side, x, y)
	elif kind == WorldData.Kind.FENCE:
		out.append({"label": _t("act_climb_fence"), "fn": func() -> void: _climb(side, x, y, false)})
	if BuildSystem.is_built_edge(w, side, x, y):
		var label := _t("act_dismantle_wall") if kind == WorldData.Kind.WALL else _t("act_dismantle")
		out.append({"label": label, "menu": true, "fn": func() -> void: BuildSystem.dismantle_edge(game, side, x, y)})
	return out


func _cross_target(side: int, x: int, y: int) -> Vector2:
	var p := game.player.world_pos
	if side == WorldData.Side.N:
		return Vector2(x + 0.5, y + 0.55) if p.y < float(y) else Vector2(x + 0.5, y - 0.55)
	return Vector2(x + 0.55, y + 0.5) if p.x < float(x) else Vector2(x - 0.55, y + 0.5)


func _toggle_door(side: int, x: int, y: int) -> void:
	var d: Dictionary = game.world.doors.get(game.world.edge_key(side, x, y), {})
	var open := not bool(d.get("open", false))
	# Do not close a door on a zombie standing in it.
	if not open:
		var mid := Vector2(x + 0.5, y) if side == WorldData.Side.N else Vector2(x, y + 0.5)
		if not game.zombies.query(mid, 0.45).is_empty() or game.player.world_pos.distance_to(mid) < 0.3:
			return
	d["open"] = open
	Audio.play_at("door_open" if open else "door_close", Vector2(x, y), -3.0)
	game.emit_noise(Vector2(x, y), 3.0, "door")
	game.refresh_edge(side, x, y)


func _kick_door(side: int, x: int, y: int) -> void:
	var p := game.player
	p.facing = ((Vector2(x, y) - p.world_pos)).normalized()
	game.survivor.survival.use_endurance(8.0)
	var dmg := 6.0 * (1.0 + game.survivor.skills.level("strength") * 0.12)
	var res := game.damage_edge([side, x, y], dmg, p.world_pos)
	game.emit_noise(Vector2(x, y), 12.0, "kick")
	game.survivor.skills.add_xp("strength", 1.5)
	if res == "open":
		game.message(_t("msg_door_kicked_open"), "good")


func _pry_door(side: int, x: int, y: int) -> void:
	var lvl := game.survivor.skills.level("strength")
	game.player.start_action(_t("act_pry_door"), 4.0 - lvl * 0.2, func() -> void:
		var d: Dictionary = game.world.doors.get(game.world.edge_key(side, x, y), {})
		if game.rng.randf() < 0.55 + lvl * 0.05:
			d["locked"] = false
			d["open"] = true
			Audio.play_at("door_break", Vector2(x, y), -6.0)
			game.refresh_edge(side, x, y)
			game.message(_t("msg_door_pried"), "good")
		else:
			game.message(_t("msg_pry_failed"), "warn")
		game.emit_noise(Vector2(x, y), 8.0, "pry")
		game.survivor.skills.add_xp("strength", 2.0), "push")


func _window_set(side: int, x: int, y: int, st: String) -> void:
	game.player.start_action(_t("act_open_window") if st == "open" else _t("act_close_window"), 0.7, func() -> void:
		var wi: Dictionary = game.world.windows.get(game.world.edge_key(side, x, y), {})
		wi["state"] = st
		Audio.play_at("window_open", Vector2(x, y), -6.0)
		game.emit_noise(Vector2(x, y), 3.0, "window")
		game.refresh_edge(side, x, y), "push")


func _smash_window(side: int, x: int, y: int) -> void:
	game.player.start_action(_t("act_smash_window"), 0.5, func() -> void:
		game.break_window(side, x, y)
		var bare := (game.survivor.equip["primary"] as Dictionary).is_empty()
		if bare and game.survivor.equip["hands"].is_empty() and game.rng.randf() < 0.6:
			game.survivor.body.inflict(["hand_l", "hand_r"][game.rng.randi() % 2], "glass", 0.4, 3.0)
			game.message(_t("msg_cut_glass"), "danger"), "attack")


func _clear_glass(wi: Dictionary) -> void:
	game.player.start_action(_t("act_clear_glass"), 1.5, func() -> void:
		wi["cleared"] = true
		Audio.play_at("glass_break", game.player.world_pos, -14.0), "attack")


func _climb(side: int, x: int, y: int, glass: bool) -> void:
	var to := _cross_target(side, x, y)
	# Nowhere to land: a solid prop, water, or the void outside an upper floor.
	if not game.world.walkable(int(floor(to.x)), int(floor(to.y))):
		game.message(_t("msg_blocked"), "info")
		return
	game.player.climb(to)
	var fall := float(Data.bal("player.climb_fall_chance", 0.06)) * game.survivor.fx("fall_chance")
	if game.rng.randf() < fall:
		var leg: String = ["leg_l", "leg_r"][game.rng.randi() % 2]
		# A bad landing can break the leg (a splint holds it).
		var kind := "fracture" if game.rng.randf() < float(Data.bal("player.climb_fracture_chance", 0.15)) else "scratch"
		game.survivor.body.inflict(leg, kind, 0.4, float(Data.bal("player.climb_fall_damage", 6.0)))
		game.message(_t("msg_fell_climbing"), "warn")
	if glass and game.rng.randf() < 0.45 and (game.survivor.equip["hands"] as Dictionary).is_empty():
		var part: String = ["hand_l", "hand_r", "arm_l", "arm_r", "leg_l", "leg_r"][game.rng.randi() % 6]
		game.survivor.body.inflict(part, "glass", 0.5, 4.0)
		game.message(_t("msg_cut_glass"), "danger")


func _barricade_options(out: Array, d: Dictionary, side: int, x: int, y: int) -> void:
	var s := game.survivor
	var bar := int(d.get("barricade", 0))
	if bar < 4 and s.has_tag("hammer") and s.count_item("plank") > 0 and s.count_item("nails") >= 2:
		out.append({"label": _t("act_barricade"), "fn": func() -> void:
			game.player.start_action(_t("act_barricade"), 3.0 - s.skills.level("carpentry") * 0.15, func() -> void:
				if s.consume("plank", 1) < 1 or s.consume("nails", 2) < 2:
					return
				d["barricade"] = int(d.get("barricade", 0)) + 1
				d["barricade_hp"] = float(Data.bal("build.plank_hp", 12.0)) * (1.0 + s.skills.level("carpentry") * 0.1)
				Audio.play_at("barricade_hammer", game.player.world_pos, -2.0)
				game.emit_noise(game.player.world_pos, 10.0, "hammer")
				s.skills.add_xp("carpentry", 4.0)
				game.refresh_edge(side, x, y), "attack")})
	if bar > 0 and (s.has_tag("hammer") or s.count_item("crowbar") > 0):
		out.append({"label": _t("act_remove_barricade"), "fn": func() -> void:
			game.player.start_action(_t("act_remove_barricade"), 3.5, func() -> void:
				d["barricade"] = maxi(int(d.get("barricade", 0)) - 1, 0)
				if game.rng.randf() < 0.6:
					game.survivor.give(Items.make("plank"))
				game.emit_noise(game.player.world_pos, 6.0, "pry")
				game.refresh_edge(side, x, y), "attack")})


# --- Objects ---------------------------------------------------------------

func _object_options(oid: int) -> Array:
	var o: Dictionary = game.world.objects.get(oid, {})
	if o.is_empty():
		return []
	var prop := str(o.get("type", ""))
	var out: Array = []
	if o.has("cont"):
		out.append({"label": _t("act_search", [Data.t("prop_" + prop)]), "fn": func() -> void: open_object_container(oid)})
	if float(o.get("water", 0.0)) > 0.0 or (prop in BuildingGen.WATER_SOURCES and game.water_on):
		out.append({"label": _t("act_drink_from", [Data.t("prop_" + prop)]), "fn": func() -> void: _drink_source(oid)})
		if _has_empty_container():
			out.append({"label": _t("act_fill_containers"), "fn": func() -> void: _fill_from_source(oid)})
		out.append({"label": _t("act_wash"), "fn": func() -> void: _wash(oid)})
	if prop in ["bed_single", "bed_double", "bed_bunk", "hospital_bed", "sofa", "bedroll", "cot"]:
		var q := 1.0 if prop.begins_with("bed") or prop == "hospital_bed" else 0.75
		out.append({"label": _t("act_sleep"), "fn": func() -> void: game.sleep_in_bed(oid, q)})
	if prop in ["stove", "campfire_lit", "bbq"]:
		out.append({"label": _t("act_cook"), "fn": func() -> void: game.windows.open_crafting("cooking", prop)})
	if prop in ["campfire", "campfire_lit"]:
		out.append_array(BuildSystem.campfire_options(game, oid))
	if prop == "bed_built":
		out.append({"label": _t("act_sleep"), "fn": func() -> void: game.sleep_in_bed(oid, 0.85)})
	if prop in ["workbench", "workbench_built"]:
		out.append({"label": _t("act_craft"), "fn": func() -> void: game.windows.open_crafting("", prop)})
	if prop == "gas_pump":
		out.append({"label": _t("act_fill_fuel"), "fn": func() -> void: _fill_fuel(oid)})
	if prop in ["tv", "radio_set"] and game.power_on:
		out.append({"label": _t("act_watch_tv"), "fn": func() -> void: _watch_tv()})
	if o.has("crop"):
		out.append_array(Farming.options(game, oid))
	if Gathering.kind_of(prop) != "":
		out.append_array(Gathering.options(game, oid))
	if prop == "generator_placed":
		out.append_array(BuildSystem.generator_options(game, oid))
	if Stairs.is_stairs(prop):
		out.append_array(game.stairs.options(oid))
	out.append_array(BrItems.object_options(game, oid))  # v0.9: the hammock
	if prop == Payphones.PROP:
		out.append_array(game.payphones.options(oid))
	if o.get("data", {}) is Dictionary and bool((o.get("data", {}) as Dictionary).get("built", false)):
		out.append({"label": _t("act_dismantle"), "menu": true, "fn": func() -> void: BuildSystem.dismantle(game, oid)})
	return out


## Opens the loot window for an object's container (generating loot lazily).
func open_object_container(oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	if o.is_empty() or not o.has("cont"):
		return
	var cont: Dictionary = o["cont"]
	var bid := game.world.building_at(int(o["x"]), int(o["y"]))
	var where := "street"
	if bid > 0 and bid - 1 < game.world.buildings.size():
		where = LootSystem.where_for_container(str(game.world.buildings[bid - 1].get("type", "")), str(cont.get("loot", "")))
	var was_gen := bool(cont.get("gen", true))
	game.loot.ensure(cont, oid, game.clock.hours, game.clock.days_survived(), where)
	age_container(cont)
	if not was_gen:
		game.survivor.stats["items_looted"] = int(game.survivor.stats.get("items_looted", 0)) + (cont["items"] as Array).size()
	Audio.play_at("door_open" if str(o["type"]) in ["fridge", "wardrobe", "metal_locker", "cupboard"] else "loot", game.player.world_pos, -8.0)
	game.windows.open_loot(cont, Data.t("prop_" + str(o["type"])))


## Ages perishables in a container, slower while it is a powered fridge.
func age_container(cont: Dictionary) -> void:
	var cold := bool(cont.get("cold", false))
	for it in cont.get("items", []):
		if not (it as Dictionary).has("age"):
			continue
		var ch := game.cold_hours_since(float(it.get("ts", 0.0))) if cold else 0.0
		Items.age_to(it, game.clock.hours, ch)


func _search_corpse(index: int) -> void:
	if index >= game.world.corpses.size():
		return
	var c: Dictionary = game.world.corpses[index]
	game.player.start_action(_t("act_search_corpse"), 1.2, func() -> void:
		game.windows.open_loot(c["cont"], _t("label_corpse")), "idle")


# --- Water -----------------------------------------------------------------

func _source_tainted(o: Dictionary) -> bool:
	# Plumbing water is clean while the network works; stored toilet/tub water
	# and anything after shutoff counts as tainted.
	return not game.water_on or str(o.get("type", "")) in ["toilet", "well", "lake", "rain_collector"]


func _take_water(o: Dictionary, litres: float) -> float:
	if game.water_on and str(o.get("type", "")) in BuildingGen.WATER_SOURCES:
		return litres
	var have := float(o.get("water", 0.0))
	var got := minf(have, litres)
	o["water"] = have - got
	return got


func _drink_source(oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	game.player.start_action(_t("act_drink"), 2.5, func() -> void:
		var s := game.survivor
		var need := s.survival.thirst / 100.0 * 1.5
		var got := _take_water(o, maxf(need, 0.1))
		if got <= 0.0:
			game.message(_t("msg_no_water"), "info")
			return
		s.survival.thirst = maxf(s.survival.thirst - got / 1.5 * 100.0, 0.0)
		Audio.play_at("drink", game.player.world_pos, -6.0)
		if _source_tainted(o) and game.rng.randf() < float(Data.bal("water.tainted_sick_chance", 0.55)):
			s.body.food_poison = minf(s.body.food_poison + 0.35, 1.0)
			game.message(_t("msg_tainted_water"), "warn"), "idle")


func _has_empty_container() -> bool:
	for inv in game.survivor.inventories():
		for it in (inv as Inventory).items:
			if Data.item(str(it["id"])).has("fluid_container") and str(it.get("ft", "empty")) != "gasoline":
				var cap := float(Data.item(str(it["id"]))["fluid_container"].get("capacity", 1.0))
				if float(it.get("fl", 0.0)) < cap - 0.01:
					return true
	return false


func _fill_from_source(oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	game.player.start_action(_t("act_fill_containers"), 3.0, func() -> void:
		var tainted := _source_tainted(o)
		for inv in game.survivor.inventories():
			(inv as Inventory).split_containers()
		for inv in game.survivor.inventories():
			for it in (inv as Inventory).items:
				var def := Data.item(str(it["id"]))
				if not def.has("fluid_container") or str(it.get("ft", "empty")) == "gasoline":
					continue
				var cap := float(def["fluid_container"].get("capacity", 1.0))
				var room := cap - float(it.get("fl", 0.0))
				if room <= 0.01:
					continue
				var got := _take_water(o, room)
				if got <= 0.0:
					break
				var cur_t := str(it.get("ft", "empty"))
				var t2 := "tainted_water" if tainted or cur_t == "tainted_water" else "water"
				set_fluid(it, t2, float(it.get("fl", 0.0)) + got)
		Audio.play_at("drink", game.player.world_pos, -10.0)
		game.message(_t("msg_filled"), "info"), "idle")


func _wash(oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	game.player.start_action(_t("act_wash"), 4.0, func() -> void:
		var got := _take_water(o, 2.0)
		if got <= 0.0:
			game.message(_t("msg_no_water"), "info")
			return
		var s := game.survivor
		s.survival.hygiene = maxf(s.survival.hygiene - 60.0 * got / 2.0, 0.0)
		s.survival.unhappiness = maxf(s.survival.unhappiness - 4.0, 0.0)
		# Soap: cleaner, happier, and open wounds less likely to get infected.
		if s.consume("soap", 1) > 0:
			s.survival.hygiene = 0.0
			s.survival.unhappiness = maxf(s.survival.unhappiness - float(Data.bal("item_uses.soap_unhappiness", 6.0)), 0.0)
			for part: String in s.body.wounds.keys():
				for w: Dictionary in s.body.wounds[part]:
					w["infect"] = maxf(float(w.get("infect", 0.0)) - float(Data.bal("item_uses.soap_infection", 0.1)), 0.0)
			game.message(_t("msg_washed_soap"), "info")
		for slot in s.equip.keys():
			var it: Dictionary = s.equip[slot]
			if not it.is_empty():
				it.erase("bl")
		game.player.refresh_look(), "idle")


## Sets the fluid in a container item, swapping bottle ids where the data
## models full and empty bottles as different items.
static func set_fluid(it: Dictionary, kind: String, litres: float) -> void:
	var id := str(it["id"])
	if litres <= 0.001:
		kind = "empty"
		litres = 0.0
	if id in ["water_bottle", "water_bottle_tainted", "empty_bottle"] and Data.items.has("empty_bottle"):
		match kind:
			"water":
				id = "water_bottle"
			"tainted_water":
				id = "water_bottle_tainted"
			_:
				id = "empty_bottle"
	if id in ["fuel_can", "fuel_can_empty"] and Data.items.has("fuel_can_empty"):
		id = "fuel_can" if kind == "gasoline" else "fuel_can_empty"
	it["id"] = id
	it["ft"] = kind
	it["fl"] = snappedf(litres, 0.01)


func _fill_fuel(oid: int) -> void:
	if not game.power_on:
		game.message(_t("msg_pump_no_power"), "info")
		return
	var s := game.survivor
	var can: Dictionary = {}
	for inv in s.inventories():
		for it in (inv as Inventory).items:
			if str(it["id"]) in ["fuel_can_empty", "fuel_can", "plastic_jug"] and str(it.get("ft", "empty")) in ["empty", "gasoline"]:
				can = it
				break
	if can.is_empty():
		game.message(_t("msg_need_fuel_can"), "info")
		return
	game.player.start_action(_t("act_fill_fuel"), 4.0, func() -> void:
		var cap := 10.0
		var def := Data.item(str(can["id"]))
		if def.has("fluid_container"):
			cap = float(def["fluid_container"].get("capacity", 10.0))
		elif def.has("fuel"):
			cap = float(def["fuel"].get("liters", 10.0))
		set_fluid(can, "gasoline", cap)
		game.message(_t("msg_fuel_filled"), "good"), "idle")


func _watch_tv() -> void:
	game.player.start_action(_t("act_watch_tv"), 6.0, func() -> void:
		var s := game.survivor.survival
		s.boredom = maxf(s.boredom - 25.0, 0.0)
		s.unhappiness = maxf(s.unhappiness - 5.0, 0.0)
		if game.clock.days_survived_int() < 3:
			game.message(_t("msg_tv_news"), "dim")
		else:
			game.message(_t("msg_tv_static"), "dim"), "idle")


# --- Item use --------------------------------------------------------------

## Default action for an inventory item (double-click / hotbar).
func use_item(it: Dictionary) -> void:
	# v0.9 Brazilian items: their gadgets have their own default action.
	if BrItems.use_item(game, it):
		return
	var id := str(it.get("id", ""))
	var def := Data.item(id)
	var cat := str(def.get("category", "misc"))
	var s := game.survivor
	match cat:
		"food":
			eat(it, 1.0)
		"drink":
			drink_item(it)
		"fluid_container":
			if str(it.get("ft", "empty")) in ["water", "tainted_water"] and float(it.get("fl", 0.0)) > 0.0:
				drink_item(it)
			else:
				game.message(_t("msg_container_empty"), "dim")
		"medical":
			use_medical(it, "")
		"melee", "firearm":
			s.equip_item(it, "primary")
			game.player.refresh_look()
			Audio.play_at("equip", game.player.world_pos, -10.0)
		"clothing", "bag":
			equip_wear(it)
		"book":
			read(it)
		"memory":
			read_memory(it)
		"electronics":
			if Data.item_has_tag(id, "light_source"):
				s.equip_item(it, "secondary")
				game.toggle_flashlight()
			elif Data.item_has_tag(id, "radio"):
				_listen_radio(it)
		"tool":
			s.equip_item(it, "primary")
			game.player.refresh_look()
		"seed":
			game.message(_t("msg_seed_hint"), "dim")
		_:
			if id == "molotov":
				_throw_molotov(it)
			elif BuildSystem.is_placeable_item(id):
				BuildSystem.begin_place_item(game, it)
			elif Data.item(id).has("melee"):
				s.equip_item(it, "primary")
				game.player.refresh_look()
			else:
				game.message(_t("msg_cant_use", [Data.item_name(id)]), "dim")


## Lights and throws a molotov towards the mouse or controller aim (max 8 tiles).
func _throw_molotov(it: Dictionary) -> void:
	if not game.survivor.has_tag("firestarter"):
		game.message(_t("msg_need_tool", [_t("tag_firestarter")]), "info")
		return
	var from := game.player.world_pos
	var target := game.pointer_world("aim")
	if target.distance_to(from) > 8.0:
		target = from + (target - from).normalized() * 8.0
	_use_action(it, _t("act_throw"), 0.6, func() -> void:
		_consume_one(it)
		Audio.play_at("fire_ignite", from, -4.0)
		game.fires.burst(target), "attack", false)


## Equips a clothing/bag item with a short dressing action.
func equip_wear(it: Dictionary) -> void:
	game.player.start_action(_t("act_wear", [Data.item_name(str(it["id"]))]), 1.2, func() -> void:
		game.survivor.equip_item(it)
		Audio.play_at("equip", game.player.world_pos, -10.0)
		game.player.refresh_look(), "idle", true)


## Eats [param portion] (0-1) of a food item.
func eat(it: Dictionary, portion: float) -> void:
	var def := Data.item(str(it["id"]))
	var f: Dictionary = def.get("food", {})
	var s := game.survivor
	var tool := str(f.get("needs_tool", ""))
	if tool != "" and not s.has_tag(tool) and not (tool == "can_opener" and (s.has_tag("knife") or s.has_tag("sharp"))):
		game.message(_t("msg_need_tool", [_t("tag_" + tool)]), "info")
		return
	if s.survival.hunger < 3.0 and float(f.get("hunger", 0)) > 5.0:
		game.message(_t("msg_not_hungry"), "info")
		return
	Items.age_to(it, game.clock.hours, 0.0)
	_use_action(it, _t("act_eat", [Data.item_name(str(it["id"]))]), 2.5 * portion + 1.0, func() -> void:
		var fr := Items.freshness(it)
		# A unit already half eaten has only half of its food left.
		var left := 0.5 if bool(it.get("half", false)) else 1.0
		var mult := minf(portion, left)
		var hunger := float(f.get("hunger", 0)) * mult
		var thirst := float(f.get("thirst", 0)) * mult
		s.survival.hunger = clampf(s.survival.hunger - hunger, 0.0, 100.0)
		s.survival.thirst = clampf(s.survival.thirst - thirst, 0.0, 100.0)
		s.survival.eat_calories(float(f.get("calories", 0)) * mult)
		s.survival.boredom = clampf(s.survival.boredom + float(f.get("boredom", 0)) * mult, 0.0, 100.0)
		s.survival.unhappiness = clampf(s.survival.unhappiness + float(f.get("unhappiness", 0)) * mult, 0.0, 100.0)
		BrItems.after_consume(game, def, mult)  # v0.9: the item's "effects" block
		var poison := 0.0
		if bool(f.get("raw", false)):
			poison = float(Data.bal("food.raw_poison", 0.35))
		if fr == "stale":
			poison += 0.1
			s.survival.unhappiness = minf(s.survival.unhappiness + 5.0, 100.0)
		elif fr == "rotten":
			poison += float(f.get("poison_when_rotten", 0.5))
			s.survival.unhappiness = minf(s.survival.unhappiness + 15.0, 100.0)
		poison *= s.fx("food_poison")
		if poison > 0.0 and game.rng.randf() < poison:
			s.body.food_poison = minf(s.body.food_poison + 0.3 + poison * 0.4, 1.0)
			game.message(_t("msg_food_poison"), "warn")
		if str(it["id"]).begins_with("mushroom_poison"):
			s.body.food_poison = minf(s.body.food_poison + 0.8, 1.0)
		if mult < left - 0.001:
			# Ate half of a whole unit: the other half stays.
			_detach_one(it)["half"] = true
		else:
			_consume_one(it)
		Audio.play_at("eat", game.player.world_pos, -6.0), "idle", true)


func drink_item(it: Dictionary) -> void:
	var s := game.survivor
	var def := Data.item(str(it["id"]))
	_use_action(it, _t("act_drink"), 1.8, func() -> void:
		if def.has("drink"):
			var dk: Dictionary = def["drink"]
			s.survival.thirst = clampf(s.survival.thirst - float(dk.get("thirst", 20)), 0.0, 100.0)
			s.survival.eat_calories(float(dk.get("calories", 0)))
			s.survival.boredom = clampf(s.survival.boredom + float(dk.get("boredom", 0)), 0.0, 100.0)
			if str(it["id"]) in ["beer", "cachaca"]:
				s.survival.drunk = minf(s.survival.drunk + (12.0 if it["id"] == "beer" else 18.0), 100.0)
				s.survival.stress = maxf(s.survival.stress - 8.0, 0.0)
			BrItems.after_consume(game, def)  # v0.9: the item's "effects" block
			_consume_one(it)
		else:
			var have := float(it.get("fl", 0.0))
			var need := clampf(s.survival.thirst / 100.0 * 1.2, 0.1, 0.6)
			var got := minf(have, need)
			s.survival.thirst = clampf(s.survival.thirst - got / 1.2 * 100.0, 0.0, 100.0)
			if str(it.get("ft", "")) == "tainted_water" and game.rng.randf() < float(Data.bal("water.tainted_sick_chance", 0.55)):
				s.body.food_poison = minf(s.body.food_poison + 0.35, 1.0)
				game.message(_t("msg_tainted_water"), "warn")
			set_fluid(it, str(it.get("ft", "water")), have - got)
		Audio.play_at("drink", game.player.world_pos, -6.0), "idle", true)


## Starts a timed action that uses up [param it]. [param done] runs only if
## the player still carries that item when the action ends, so dropping it
## halfway does not give the effect for free.
func _use_action(it: Dictionary, label: String, dur: float, done: Callable, anim: String = "idle", keep_moving: bool = false) -> void:
	game.player.start_action(label, dur, func() -> void:
		if not game.survivor.holds(it):
			game.message(_t("msg_item_gone"), "info")
			return
		done.call(), anim, keep_moving)


## Splits one unit off the stack [param it] (into the same inventory) and
## returns it, so it can change without changing the rest of the stack. A
## single unit is returned as it is.
func _detach_one(it: Dictionary) -> Dictionary:
	if int(it.get("n", 1)) <= 1:
		return it
	var one := it.duplicate(true)
	one["n"] = 1
	it["n"] = int(it["n"]) - 1
	var inv := game.survivor.inventory_of(it)
	if inv != null:
		inv.items.append(one)
	else:
		game.survivor.main.items.append(one)
	return one


## Removes one use/unit of an item from wherever it is.
func _consume_one(it: Dictionary) -> void:
	var s := game.survivor
	if it.has("u") and int(it["u"]) > 1:
		# One use of one unit: the rest of the stack stays unopened.
		var one := _detach_one(it)
		one["u"] = int(one["u"]) - 1
		one.erase("half")
		return
	if int(it.get("n", 1)) > 1:
		it["n"] = int(it["n"]) - 1
	else:
		s.remove_instance(it)
	# Every unit used up leaves its empty container (v0.9: the 600 ml beer bottle).
	var empty := str(Data.item(str(it["id"])).get("empty_id", ""))
	if empty != "" and Data.items.has(empty):
		s.give(Items.make(empty))


## Applies a medical item. [param part] may be "" for whole-body items; the
## health window passes the selected body part.
func use_medical(it: Dictionary, part: String) -> void:
	var def := Data.item(str(it["id"]))
	var m: Dictionary = def.get("medical", {})
	var action := str(m.get("action", ""))
	var s := game.survivor
	var b := s.body
	var lvl := s.skills.level("medicine")
	match action:
		"painkiller":
			_use_action(it, _t("act_take_pills"), 1.2, func() -> void:
				b.take_painkiller(float(m.get("power", 1.0)))
				_consume_one(it), "idle", true)
			return
		"antibiotic":
			_use_action(it, _t("act_take_pills"), 1.2, func() -> void:
				b.take_antibiotic(12.0)
				_consume_one(it), "idle", true)
			return
		"vitamins", "cold_meds", "charcoal", "antidepressant", "sleeping_pill":
			_use_action(it, _t("act_take_pills"), 1.2, func() -> void:
				match action:
					"cold_meds":
						b.sickness = maxf(b.sickness - 0.3, 0.0)
					"charcoal":
						b.food_poison = maxf(b.food_poison - 0.35, 0.0)
					"antidepressant":
						s.survival.unhappiness = maxf(s.survival.unhappiness - 12.0, 0.0)
					"sleeping_pill":
						s.survival.sleepiness = minf(s.survival.sleepiness + 25.0, 100.0)
					"vitamins":
						s.survival.fatigue = maxf(s.survival.fatigue - 5.0, 0.0)
				_consume_one(it), "idle", true)
			return
	# Wound treatments need a target wound.
	if part == "":
		part = _worst_part_for(action)
		if part == "":
			game.message(_t("msg_no_wound_to_treat"), "info")
			return
	var idx := _wound_index_for(part, action)
	if idx < 0:
		game.message(_t("msg_no_wound_to_treat"), "info")
		return
	var dur := 3.0 * (1.0 - lvl * 0.06)
	_use_action(it, _t("act_treat", [Data.t("part_" + part)]), dur, func() -> void:
		var sterile := Data.item_has_tag(str(it["id"]), "sterile")
		var ok := false
		match action:
			"bandage":
				ok = b.bandage(part, idx, sterile)
			"adhesive_bandage":
				ok = b.bandage(part, idx, sterile, "adhesive")
			"rag_bandage":
				ok = b.bandage(part, idx, false, "rag")
				if Data.item_has_tag(str(it["id"]), "dirty"):
					var w: Dictionary = (b.wounds[part] as Array)[idx]
					w["infect"] = float(w.get("infect", 0.0)) + 0.15
			"disinfect":
				ok = b.disinfect(part, idx, float(m.get("power", 1.0)))
			"splint":
				ok = b.splint(part, idx)
			"suture":
				ok = b.suture(part, idx)
			"tweezers":
				ok = b.remove_embedded(part, idx)
			"first_aid_kit":
				ok = b.disinfect(part, idx, float(m.get("power", 1.0)))
				b.bandage(part, idx, true)
		if ok:
			s.skills.add_xp("medicine", 5.0)
			Audio.play_at("bandage", game.player.world_pos, -6.0)
			if action != "tweezers":
				_consume_one(it)
		else:
			game.message(_t("msg_treatment_failed"), "info"), "idle", true)


## True when [param part] has a wound that [param action] can treat.
func can_treat(part: String, action: String) -> bool:
	return _wound_index_for(part, action) >= 0


func _worst_part_for(action: String) -> String:
	var best := ""
	var best_v := -1.0
	for part in BodyHealth.PARTS:
		var i := _wound_index_for(part, action)
		if i < 0:
			continue
		var w: Dictionary = (game.survivor.body.wounds[part] as Array)[i]
		var v := float(w.get("bleed", 0.0)) * 10.0 + float(w.get("sev", 0.0))
		if v > best_v:
			best_v = v
			best = part
	return best


## Index of the first wound on [param part] that [param action] can treat (-1 none).
func _wound_index_for(part: String, action: String) -> int:
	var arr: Array = game.survivor.body.wounds.get(part, [])
	for i in arr.size():
		var w: Dictionary = arr[i]
		match action:
			"bandage", "rag_bandage", "first_aid_kit":
				# None yet, or a dirty one (2) that needs changing.
				if int(w.get("bandage", 0)) != 1:
					return i
			"adhesive_bandage":
				if int(w.get("bandage", 0)) != 1 and BodyHealth.adhesive_fits(w):
					return i
			"disinfect":
				if not bool(w.get("disinf", false)):
					return i
			"splint":
				if str(w.get("type", "")) == "fracture" and not bool(w.get("splint", false)):
					return i
			"suture":
				if str(w.get("type", "")) in ["deep", "laceration"] and not bool(w.get("suture", false)):
					return i
			"tweezers":
				if bool(w.get("embedded", false)):
					return i
	return -1


## Reads a skill book or magazine (time passes faster while reading).
func read(it: Dictionary) -> void:
	var def := Data.item(str(it["id"]))
	var bk: Dictionary = def.get("book", {})
	var s := game.survivor
	if game.clock.daylight() < 0.25 and not game.player.flashlight_on and not game.power_on:
		game.message(_t("msg_too_dark_read"), "info")
		return
	var hours := float(bk.get("read_hours", 1.0)) / s.fx("reading_speed")
	var ts := float(Data.bal("read.time_scale", 10.0))
	var real := hours / (game.clock.hours_per_second() * ts)
	game.player.start_action(_t("act_read", [Data.item_name(str(it["id"]))]), real, func() -> void:
		var skill := str(bk.get("skill", ""))
		if skill != "":
			s.skills.read_book(skill, float(bk.get("mult", 2.0)), int(bk.get("max_level", 3)))
			game.message(_t("msg_read_book", [Data.t("skill_" + skill)]), "good")
		s.survival.boredom = clampf(s.survival.boredom + float(bk.get("boredom", -10)), 0.0, 100.0)
		s.survival.stress = clampf(s.survival.stress + float(bk.get("stress", 0)), 0.0, 100.0)
		it["read"] = true
		Audio.play_at("read", game.player.world_pos, -10.0), "idle")
	game.player.action["ts"] = ts


## Opens a memory fragment in the journal and records it.
func read_memory(it: Dictionary) -> void:
	var fid := str(it.get("mem", ""))
	if fid == "":
		return
	var known: Array = game.survivor.profile.get("memories", [])
	if not fid in known:
		known.append(fid)
		game.survivor.profile["memories"] = known
		game.survivor.stats["memories"] = known.size()
		game.survivor.survival.boredom = maxf(game.survivor.survival.boredom - 10.0, 0.0)
		Events.memory_found.emit(fid)
		Platform.add_stat("memories", 1)
		game.message(_t("msg_memory_found"), "good")
		_check_arc(fid, known)
	Audio.play_at("read", game.player.world_pos, -10.0)
	game.windows.open_memory(fid)


## Completing every fragment of an arc grants its reward once.
func _check_arc(fid: String, known: Array) -> void:
	var arc_id := str(Data.memory_fragments.get(fid, {}).get("arc", ""))
	for arc: Dictionary in Data.memory_arcs:
		if str(arc.get("id", "")) != arc_id:
			continue
		for f: Dictionary in arc.get("fragments", []):
			if not (str(f["id"]) in known):
				return
		var s := game.survivor
		match str(arc.get("reward", "")):
			"mental":
				s.survival.unhappiness = maxf(s.survival.unhappiness - 30.0, 0.0)
				s.survival.stress = maxf(s.survival.stress - 20.0, 0.0)
			"skill":
				var sk := str(arc.get("reward_skill", "carpentry"))
				s.skills.add_xp(sk, 60.0)
			_:
				s.survival.boredom = 0.0
		game.message(_t("msg_arc_complete", [Data.l(arc.get("title", ""))]), "good")
		Platform.unlock("arc_complete")
		return


func _listen_radio(it: Dictionary) -> void:
	if float(it.get("bat", 0.0)) <= 0.0:
		game.message(_t("msg_battery_dead"), "info")
		return
	Audio.play_ui("radio_estatica", -8.0)
	game.player.start_action(_t("act_listen_radio"), 5.0, func() -> void:
		it["bat"] = maxf(float(it.get("bat", 0.0)) - 0.25, 0.0)
		game.survivor.survival.boredom = maxf(game.survivor.survival.boredom - 10.0, 0.0)
		var d := game.clock.days_survived_int()
		Audio.play_ui("radio_vinheta" if RadioBroadcasts.station_on_air(d) else "radio_estatica", -8.0)
		var key := RadioBroadcasts.pick(d, randf())
		game.message(_t(key, RadioBroadcasts.places(game.player.world_pos, game.world_seed)), "dim"), "idle", true)


# --- Hourly world rules ----------------------------------------------------

func on_hour() -> void:
	Farming.hourly(game)
	BuildSystem.hourly(game)


func to_save() -> Dictionary:
	return {}


func from_save(_d: Dictionary) -> void:
	pass
