class_name ItemUses
## Item actions that are not eating, drinking, medicine, reading or wearing:
## smoking, sewing clothes, changing batteries, playing a tape, reading the
## town map, marking the map, climbing down a sheet rope, the noise maker
## and the tin can alarm. [method options] lists the ones that apply to an
## item; the inventory menu shows them. Values live in balance.json
## ("item_uses").


static func _b(key: String, def: float) -> float:
	return float(Data.bal("item_uses." + key, def))


## Context-menu entries ({label, fn}) for [param it].
static func options(game: GameSession, it: Dictionary) -> Array:
	var out: Array = []
	var s := game.survivor
	var id := str(it.get("id", ""))
	var def := Data.item(id)
	match id:
		"cigarettes":
			out.append({"label": Data.t("ctx_smoke"), "fn": func() -> void: smoke(game, it)})
		"town_map":
			out.append({"label": Data.t("ctx_read_map"), "fn": func() -> void: read_town_map(game)})
		"pen":
			out.append({"label": Data.t("ctx_mark_map"), "fn": func() -> void: mark_map(game)})
		"sheet_rope":
			if game.player_level() > 0:
				out.append({"label": Data.t("ctx_rope_down"), "fn": func() -> void: rope_down(game, it)})
		"noise_maker":
			out.append({"label": Data.t("ctx_throw_noise_maker"), "fn": func() -> void: throw_noise_maker(game, it)})
		"tin_can_alarm":
			out.append({"label": Data.t("ctx_set_alarm"), "fn": func() -> void: set_alarm(game, it)})
		"cassette_blank":
			if not _radio(s).is_empty():
				out.append({"label": Data.t("ctx_play_tape"), "fn": func() -> void: play_tape(game)})
	if def.has("electronics") and s.count_item("battery") > 0 and id != "battery" \
			and float(it.get("bat", 0.0)) < float(def["electronics"].get("battery_hours", 8.0)) - 0.01:
		out.append({"label": Data.t("ctx_change_battery"), "fn": func() -> void: change_battery(game, it)})
	if def.has("clothing") and s.has_tag("sewing") and float(it.get("c", 1.0)) < 0.999:
		out.append({"label": Data.t("ctx_sew"), "fn": func() -> void: sew(game, it)})
	# v0.9 Brazilian items: rojão, apito, pandeiro, botijão, rede, filtro de barro, coco.
	out.append_array(BrItems.options(game, it))
	return out


## A carried radio with charge left ({} when none).
static func _radio(s: Survivor) -> Dictionary:
	for inv in s.inventories():
		for r in (inv as Inventory).items:
			if Data.item_has_tag(str(r["id"]), "radio") and float(r.get("bat", 0.0)) > 0.0:
				return r
	return {}


static func smoke(game: GameSession, it: Dictionary) -> void:
	var s := game.survivor
	if not s.has_tag("firestarter"):
		game.message(Data.t("msg_need_tool", [Data.t("tag_firestarter")]), "info")
		return
	game.player.start_action(Data.t("act_smoke"), 3.0, func() -> void:
		if not s.holds(it):
			return
		s.survival.stress = maxf(s.survival.stress - _b("smoke_stress", 15.0), 0.0)
		s.survival.panic = maxf(s.survival.panic - _b("smoke_panic", 10.0), 0.0)
		s.survival.unhappiness = maxf(s.survival.unhappiness - _b("smoke_unhappiness", 5.0), 0.0)
		# A pack holds twenty: count them down on one pack.
		var one := it
		if int(it.get("n", 1)) > 1:
			it["n"] = int(it["n"]) - 1
			one = it.duplicate(true)
			one["n"] = 1
			one.erase("u")
			s.main.items.append(one)
		one["u"] = int(one.get("u", int(_b("cigarettes_per_pack", 20.0)))) - 1
		if int(one["u"]) <= 0:
			s.remove_instance(one), "idle", true)


## Sewing kit: mends a piece of clothing a little each time.
static func sew(game: GameSession, it: Dictionary) -> void:
	var s := game.survivor
	var kit := s.find_tag("sewing")
	game.player.start_action(Data.t("act_sew", [Data.item_name(str(it["id"]))]), 5.0, func() -> void:
		if kit.is_empty() or not s.holds(it):
			return
		it["c"] = minf(float(it.get("c", 1.0)) + _b("sew_repair", 0.25), 1.0)
		var dur := maxf(float(Data.item(str(kit["id"])).get("tool", {}).get("durability", 60)), 1.0)
		kit["c"] = float(kit.get("c", 1.0)) - 1.0 / dur
		if float(kit["c"]) <= 0.0:
			s.remove_instance(kit)
			game.message(Data.t("msg_tool_used_up", [Data.item_name(str(kit["id"]))]), "info")
		game.message(Data.t("msg_sewn", [roundi(float(it["c"]) * 100.0)]), "info"), "idle", true)


static func change_battery(game: GameSession, it: Dictionary) -> void:
	var s := game.survivor
	game.player.start_action(Data.t("act_change_battery"), 1.5, func() -> void:
		if not s.holds(it) or s.consume("battery", 1) < 1:
			return
		it["bat"] = float(Data.item(str(it["id"])).get("electronics", {}).get("battery_hours", 8.0))
		game.message(Data.t("msg_battery_changed", [Data.item_name(str(it["id"]))]), "info"), "idle", true)


static func play_tape(game: GameSession) -> void:
	var s := game.survivor
	game.player.start_action(Data.t("act_play_tape"), 5.0, func() -> void:
		var radio := _radio(s)
		if radio.is_empty():
			return
		radio["bat"] = maxf(float(radio["bat"]) - 0.25, 0.0)
		s.survival.boredom = maxf(s.survival.boredom - _b("tape_boredom", 25.0), 0.0)
		s.survival.unhappiness = maxf(s.survival.unhappiness - _b("tape_unhappiness", 8.0), 0.0)
		game.message(Data.t("msg_tape_%d" % (game.rng.randi() % 3)), "dim"), "idle", true)


## Town map: the military sites show on the map from now on.
static func read_town_map(game: GameSession) -> void:
	game.player.start_action(Data.t("act_read_map"), 3.0, func() -> void:
		game.survivor.knows_map = true
		game.message(Data.t("msg_map_read"), "info"), "idle", true)


## Pen: marks the player's position on the map (the oldest mark goes past the limit).
static func mark_map(game: GameSession) -> void:
	var s := game.survivor
	s.marks.append([snappedf(game.map_pos().x, 0.1), snappedf(game.map_pos().y, 0.1)])
	while s.marks.size() > int(_b("max_marks", 30.0)):
		s.marks.pop_front()
	game.message(Data.t("msg_map_marked"), "info")


## Sheet rope: from the first floor, out of a window and down to the street
## beside the building. Higher floors are too high.
static func rope_down(game: GameSession, it: Dictionary) -> void:
	if game.player_level() != 1:
		game.message(Data.t("msg_rope_too_high"), "info")
		return
	game.player.start_action(Data.t("act_rope_down"), 4.0, func() -> void:
		var s := game.survivor
		if not s.holds(it):
			return
		var t := game.player.tile()
		var info := game.world.building_info(game.world.building_at(t.x, t.y))
		var spot := street_spot_beside(game, int(info.get("base", 0)))
		if spot == Vector2(-1, -1):
			game.message(Data.t("msg_blocked"), "info")
			return
		s.remove_instance(it)
		var land := Vector2i(int(spot.x), int(spot.y))
		game.world.drop_item(land.x, land.y, it)
		game.player.world_pos = spot
		game.player.sync()
		game.snap_camera()
		game.renderer.refresh_tile(land)
		game.message(Data.t("msg_rope_down"), "info"), "idle", false)


## A walkable street tile just outside building [param base] (the side
## nearest its middle first), or (-1, -1).
static func street_spot_beside(game: GameSession, base: int) -> Vector2:
	var g := game.world.building_info(base)
	if g.is_empty():
		return Vector2(-1, -1)
	var r: Array = g["rect"]
	var rect := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
	var mid := rect.get_center()
	game.streamer.ensure_around(Vector2(mid))
	var best := Vector2(-1, -1)
	var best_d := INF
	for x in range(rect.position.x - 1, rect.end.x + 1):
		for y in [rect.position.y - 1, rect.end.y]:
			best = _closer(game, Vector2i(x, y), mid, best, best_d)
			best_d = best.distance_to(Vector2(mid)) if best.x >= 0.0 else INF
	for y in range(rect.position.y, rect.end.y):
		for x in [rect.position.x - 1, rect.end.x]:
			best = _closer(game, Vector2i(x, y), mid, best, best_d)
			best_d = best.distance_to(Vector2(mid)) if best.x >= 0.0 else INF
	return best


static func _closer(game: GameSession, t: Vector2i, mid: Vector2i, best: Vector2, best_d: float) -> Vector2:
	var w := game.world
	if not w.walkable(t.x, t.y) or w.building_at(t.x, t.y) != 0:
		return best
	var p := Vector2(t) + Vector2(0.5, 0.5)
	return p if p.distance_to(Vector2(mid)) < best_d else best


## Noise maker: thrown towards the pointer; rings for a while where it lands.
static func throw_noise_maker(game: GameSession, it: Dictionary) -> void:
	if float(it.get("bat", 0.0)) <= 0.0:
		game.message(Data.t("msg_flashlight_dead"), "info")
		return
	var from := game.player.world_pos
	var target := game.pointer_world("aim")
	if target.distance_to(from) > 8.0:
		target = from + (target - from).normalized() * 8.0
	game.player.start_action(Data.t("act_throw"), 0.6, func() -> void:
		var s := game.survivor
		if not s.holds(it):
			return
		s.remove_instance(it)
		it["bat"] = maxf(float(it["bat"]) - 0.25, 0.0)
		var land := Vector2i(int(floor(target.x)), int(floor(target.y)))
		if not game.world.walkable(land.x, land.y):
			land = game.player.tile()
		game.world.drop_item(land.x, land.y, it)
		game.renderer.refresh_tile(land)
		_ring(game, Vector2(land) + Vector2(0.5, 0.5), int(_b("noise_maker_rings", 10.0))), "attack", false)


static func _ring(game: GameSession, at: Vector2, left: int) -> void:
	if left <= 0 or not is_instance_valid(game) or not game.is_inside_tree():
		return
	game.emit_noise(at, _b("noise_maker_radius", 24.0), "alarm")
	Audio.play_at("click", at, -2.0)
	game.get_tree().create_timer(_b("noise_maker_every_s", 2.0)).timeout.connect(func() -> void:
		_ring(game, at, left - 1))


## Tin can alarm: set on the floor of the tile the player stands on; a
## zombie that walks into it rattles the cans (see [method check_alarm]).
static func set_alarm(game: GameSession, it: Dictionary) -> void:
	var s := game.survivor
	if not s.holds(it):
		return
	s.remove_instance(it)
	it["armed"] = true
	var t := game.player.tile()
	game.world.drop_item(t.x, t.y, it)
	game.renderer.refresh_tile(t)
	game.message(Data.t("msg_alarm_set"), "info")


## Called for a zombie on tile [param t]: rattles an armed alarm there (at most
## once a game hour per alarm). True when it rang.
static func check_alarm(game: GameSession, t: Vector2i) -> bool:
	for g in game.world.ground_items(t.x, t.y):
		if str(g.get("id", "")) == "tin_can_alarm" and bool(g.get("armed", false)) \
				and game.clock.hours - float(g.get("rang", -99.0)) >= 1.0:
			g["rang"] = game.clock.hours
			var p := Vector2(t) + Vector2(0.5, 0.5)
			game.emit_noise(p, _b("alarm_radius", 10.0), "alarm")
			if p.distance_to(game.player.world_pos) < _b("alarm_heard", 30.0):
				game.message(Data.t("msg_alarm_rattle"), "warn")
			return true
	return false
