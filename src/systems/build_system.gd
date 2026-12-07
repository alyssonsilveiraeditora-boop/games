class_name BuildSystem
extends RefCounted
## Player construction: placement mode (ghost preview on the mouse tile or
## edge), validation, timed building with materials/tools/skills from
## buildables.json, dismantling, plus the hourly rules of built things
## (rain collectors fill, campfires burn fuel, generators burn petrol and
## make noise, snares catch game, spike pits hurt zombies).
## Placement state lives in [member GameSession.placing].

const PLACEABLE_ITEMS := {"campfire_kit": "campfire", "rain_barrel_kit": "rain_collector", "trap_kit": "trap_snare", "generator": "generator_item"}


static func is_placeable_item(id: String) -> bool:
	return PLACEABLE_ITEMS.has(id)


static func cost_mult(game: GameSession) -> float:
	return float(game.options.get("build_cost_mult", 1.0))


## Enters placement mode for buildable [param bid].
static func begin_place(game: GameSession, bid: String) -> void:
	var b: Dictionary = Data.buildables_by_id.get(bid, {})
	if b.is_empty():
		return
	game.placing = {"bid": bid, "rot": 0, "item": {}}
	game.windows.close_all()
	game.message(Data.t("msg_place_hint"), "dim")


## Placement of a kit item (campfire kit, rain barrel kit, generator...).
static func begin_place_item(game: GameSession, it: Dictionary) -> void:
	var target := str(PLACEABLE_ITEMS.get(str(it["id"]), ""))
	if target == "generator_item":
		game.placing = {"bid": "", "prop": "generator", "rot": 0, "item": it}
	else:
		game.placing = {"bid": target, "rot": 0, "item": it}
	game.windows.close_all()
	game.message(Data.t("msg_place_hint"), "dim")


static func cancel(game: GameSession) -> void:
	game.placing = {}
	game.fx.ghost = {}


## Updates the ghost and returns the candidate {"kind", "side", "x", "y", "cells", "ok"}.
static func update_ghost(game: GameSession, mouse_world: Vector2) -> Dictionary:
	var pl := game.placing
	var b: Dictionary = Data.buildables_by_id.get(str(pl.get("bid", "")), {})
	var kind := str(b.get("kind", "object"))
	var tx := int(floor(mouse_world.x))
	var ty := int(floor(mouse_world.y))
	var cand := {"kind": kind, "x": tx, "y": ty, "cells": [], "ok": false}
	var w := game.world
	var near := mouse_world.distance_to(game.player.world_pos) < 4.5
	if kind == "edge":
		var fx := mouse_world.x - tx
		var fy := mouse_world.y - ty
		var d := {"n": fy, "s": 1.0 - fy, "w": fx, "e": 1.0 - fx}
		var best := "n"
		for k in d.keys():
			if float(d[k]) < float(d[best]):
				best = k
		var side := WorldData.Side.N
		var ex := tx
		var ey := ty
		match best:
			"s":
				ey += 1
			"w":
				side = WorldData.Side.W
			"e":
				side = WorldData.Side.W
				ex += 1
		cand["side"] = side
		cand["x"] = ex
		cand["y"] = ey
		cand["cells"] = [Vector2i(ex, ey)] if side == WorldData.Side.N else [Vector2i(ex, ey)]
		cand["ok"] = near and w.in_bounds(ex, ey) and not w.has_edge(side, ex, ey)
	else:
		var prop := str(pl.get("prop", b.get("prop", "")))
		var f := Vector2i(1, 1)
		var pf: Array = BuildingGen.PROP_FOOT.get(prop, [1, 1])
		f = Vector2i(pf[0], pf[1]) if int(pl.get("rot", 0)) % 2 == 0 else Vector2i(pf[1], pf[0])
		var ok := near
		var cells: Array = []
		for yy in range(ty, ty + f.y):
			for xx in range(tx, tx + f.x):
				cells.append(Vector2i(xx, yy))
				if not w.in_bounds(xx, yy) or w.solid[w.idx(xx, yy)] != 0 or w.is_water(xx, yy):
					ok = false
					continue
				if kind == "object" and not w.obj_at.get(w.idx(xx, yy), []).is_empty():
					ok = false
				if bool(b.get("needs_soil", false)):
					var fl := w.floor_name_at(xx, yy)
					if not (fl.begins_with("grass") or fl.begins_with("dirt") or fl.begins_with("soil") or fl.begins_with("forest") or fl.begins_with("mud")):
						ok = false
				var pt := game.player.tile()
				if Vector2i(xx, yy) == pt and bool(b.get("solid", true)):
					ok = false
		cand["cells"] = cells
		cand["f"] = f
		cand["ok"] = ok
	game.fx.ghost = {"cells": cand["cells"], "ok": cand["ok"]}
	return cand


## Confirms placement at the current ghost.
static func confirm(game: GameSession, mouse_world: Vector2) -> void:
	var cand := update_ghost(game, mouse_world)
	if not bool(cand["ok"]):
		game.message(Data.t("msg_cant_place"), "info")
		return
	var pl := game.placing.duplicate()
	var item: Dictionary = pl.get("item", {})
	var b: Dictionary = Data.buildables_by_id.get(str(pl.get("bid", "")), {})
	if not item.is_empty():
		# Kits: placing consumes the kit only.
		game.player.start_action(Data.t("act_place"), 2.0, func() -> void:
			game.survivor.remove_instance(item)
			if str(pl.get("prop", "")) == "generator":
				var oid := game.world.add_object({"type": "generator", "x": cand["x"], "y": cand["y"], "solid": true,
					"data": {"built": true, "bid": "generator", "on": false, "fuel": float(item.get("fl", 0.0))}})
				game.world.objects[oid]["type"] = "generator_placed"
			else:
				_create(game, b, cand)
			game.renderer.refresh_tile(Vector2i(int(cand["x"]), int(cand["y"]))), "push")
		cancel(game)
		return
	var chk := Crafting.check(game, b, cost_mult(game))
	if not bool(chk["ok"]):
		game.message(Data.t("msg_missing", [", ".join(PackedStringArray(chk["missing"]))]), "info")
		return
	var ts := float(Data.bal("craft.time_scale", 10.0))
	var lvl := game.survivor.skills.level("construction")
	var hours := float(b.get("minutes", 30)) / 60.0 * (1.0 - lvl * 0.04)
	var real := maxf(hours / (game.clock.hours_per_second() * ts), 1.5)
	game.player.facing = (Vector2(float(cand["x"]) + 0.5, float(cand["y"]) + 0.5) - game.player.world_pos).normalized()
	game.player.start_action(Data.l(b.get("name", {})), real, func() -> void:
		var again := update_ghost(game, mouse_world)
		if not bool(again["ok"]) and str(b.get("kind", "")) != "edge":
			game.message(Data.t("msg_cant_place"), "info")
			return
		if not Crafting.consume_inputs(game, b, cost_mult(game)):
			game.message(Data.t("msg_craft_failed"), "warn")
			return
		_create(game, b, cand)
		var xp: Dictionary = b.get("xp", {})
		for k in xp.keys():
			game.survivor.skills.add_xp(str(k), float(xp[k]))
		game.survivor.stats["built"] = int(game.survivor.stats.get("built", 0)) + 1
		Events.construction_built.emit(str(b.get("id", "")))
		Platform.add_stat("built", 1)
		Audio.play_at("build", game.player.world_pos, -4.0)
		game.emit_noise(game.player.world_pos, 10.0, "hammer"), "attack")
	game.player.action["ts"] = ts
	game.emit_noise(game.player.world_pos, 10.0, "hammer")
	cancel(game)


static func _create(game: GameSession, b: Dictionary, cand: Dictionary) -> void:
	var w := game.world
	var x := int(cand["x"])
	var y := int(cand["y"])
	match str(b.get("kind", "object")):
		"edge":
			var side := int(cand["side"])
			var mat := str(b.get("material", "plank"))
			match str(b.get("edge_kind", "wall")):
				"wall":
					w.set_edge(side, x, y, mat, WorldData.Kind.WALL)
				"door":
					w.add_door(side, x, y, mat, str(b.get("style", "plank")), false, float(b.get("hp", 60)))
				"fence":
					w.set_edge(side, x, y, mat, WorldData.Kind.FENCE)
				"gate":
					w.add_door(side, x, y, mat, str(b.get("style", "wood")), false, float(b.get("hp", 30)))
					w.set_edge(side, x, y, mat, WorldData.Kind.GATE)
			game.refresh_edge(side, x, y)
		"floor":
			w.set_floor(x, y, str(b.get("floor", "floor_plank_0")))
			game.renderer.refresh_tile(Vector2i(x, y))
		_:
			var prop := str(b.get("prop", ""))
			var f: Vector2i = cand.get("f", Vector2i(1, 1))
			var def := {"type": prop, "x": x, "y": y, "rot": 0, "fw": f.x, "fh": f.y,
				"solid": bool(b.get("solid", true)), "data": {"built": true, "bid": str(b.get("id", "")), "hp": float(b.get("hp", 30))}}
			if b.has("container"):
				def["cont"] = {"loot": "", "gen": true, "items": [], "cap": float(b["container"]), "cold": false}
			if b.has("water_cap"):
				def["water"] = 0.0
				(def["data"] as Dictionary)["water_cap"] = float(b["water_cap"])
			if str(b.get("trap", "")) != "":
				(def["data"] as Dictionary)["trap"] = str(b["trap"])
			var oid := w.add_object(def)
			if prop == "campfire":
				(w.objects[oid]["data"] as Dictionary)["fuel"] = 0.0
			for c in cand.get("cells", []):
				game.nav.update_tile((c as Vector2i).x, (c as Vector2i).y)
			game.renderer.refresh_tile(Vector2i(x, y))


## Removes a player-built object, returning part of its materials.
static func dismantle(game: GameSession, oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	if o.is_empty():
		return
	if not game.survivor.has_tag("hammer") and game.survivor.count_item("crowbar") == 0:
		game.message(Data.t("msg_need_tool", [Data.t("tag_hammer")]), "info")
		return
	game.player.start_action(Data.t("act_dismantle"), 3.0, func() -> void:
		var data: Dictionary = o.get("data", {})
		var b: Dictionary = Data.buildables_by_id.get(str(data.get("bid", "")), {})
		for e in b.get("inputs", []):
			if e.has("id") and str(e["id"]) in ["plank", "log", "stone", "branch"]:
				var n := int(floor(float(e.get("count", 1)) * 0.5))
				if n > 0:
					game.world.drop_item(int(o["x"]), int(o["y"]), Items.make(str(e["id"]), n))
		if o.has("cont"):
			for it in (o["cont"] as Dictionary).get("items", []):
				game.world.drop_item(int(o["x"]), int(o["y"]), it)
		if str(data.get("bid", "")) == "generator":
			game.world.drop_item(int(o["x"]), int(o["y"]), Items.make("generator"))
		game.world.remove_object(oid)
		game.nav.update_tile(int(o["x"]), int(o["y"]))
		game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"])))
		game.emit_noise(game.player.world_pos, 7.0, "hammer"), "attack")


# --- Campfire / generator --------------------------------------------------

## Extra options for campfires (light, add fuel) — merged by Interactions.
static func campfire_options(game: GameSession, oid: int) -> Array:
	var o: Dictionary = game.world.objects.get(oid, {})
	var data: Dictionary = o.get("data", {})
	var out: Array = []
	var s := game.survivor
	if s.count_tag("fuel_source") > 0 or s.count_item("log") > 0 or s.count_item("plank") > 0 or s.count_item("branch") > 0:
		out.append({"label": Data.t("act_add_fuel"), "fn": func() -> void:
			for id in ["log", "plank", "branch", "newspaper"]:
				if s.consume(id, 1) == 1:
					data["fuel"] = float(data.get("fuel", 0.0)) + {"log": 4.0, "plank": 2.0, "branch": 1.0, "newspaper": 0.3}[id]
					return
			if s.consume_tag("fuel_source", 1) == 1:
				data["fuel"] = float(data.get("fuel", 0.0)) + 1.0})
	if str(o["type"]) == "campfire" and float(data.get("fuel", 0.0)) > 0.0 and (s.has_tag("firestarter") or s.has_tag("lighter")):
		out.append({"label": Data.t("act_light_fire"), "fn": func() -> void:
			game.player.start_action(Data.t("act_light_fire"), 2.0, func() -> void:
				o["type"] = "campfire_lit"
				data["lit"] = true
				Audio.play_at("fire_ignite", game.player.world_pos)
				game.survivor.skills.add_xp("survival", 2.0)
				game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"]))), "push")})
	if str(o["type"]) == "campfire_lit":
		out.append({"label": Data.t("act_put_out_fire"), "fn": func() -> void:
			o["type"] = "campfire"
			data["lit"] = false
			game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"])))})
	return out


static func generator_options(game: GameSession, oid: int) -> Array:
	var o: Dictionary = game.world.objects.get(oid, {})
	var data: Dictionary = o.get("data", {})
	var out: Array = []
	var on := bool(data.get("on", false))
	out.append({"label": Data.t("act_generator_off" if on else "act_generator_on"), "fn": func() -> void:
		if not on and float(data.get("fuel", 0.0)) <= 0.0:
			game.message(Data.t("msg_generator_no_fuel"), "info")
			return
		data["on"] = not on
		Audio.play_at("car_start" if not on else "click", game.player.world_pos)
		game.message(Data.t("msg_generator_on" if not on else "msg_generator_off"), "info")})
	var can: Dictionary = {}
	for inv in game.survivor.inventories():
		for it in (inv as Inventory).items:
			if str(it.get("ft", "")) == "gasoline" and float(it.get("fl", 0.0)) > 0.0:
				can = it
	if not can.is_empty():
		out.append({"label": Data.t("act_refuel_generator"), "fn": func() -> void:
			var room := 10.0 - float(data.get("fuel", 0.0))
			var give := minf(room, float(can.get("fl", 0.0)))
			data["fuel"] = float(data.get("fuel", 0.0)) + give
			Interactions.set_fluid(can, "gasoline", float(can["fl"]) - give)})
	out.append({"label": Data.t("act_inspect"), "fn": func() -> void:
		game.message(Data.t("msg_generator_fuel", [snappedf(float(data.get("fuel", 0.0)), 0.1)]), "info")})
	return out


## True if a running generator powers the point (radius in tiles).
static func generator_power(game: GameSession, p: Vector2) -> bool:
	for g in game.generators:
		var o: Dictionary = game.world.objects.get(int(g), {})
		if o.is_empty():
			continue
		var data: Dictionary = o.get("data", {})
		if bool(data.get("on", false)) and float(data.get("fuel", 0.0)) > 0.0 and Vector2(float(o["x"]), float(o["y"])).distance_to(p) < float(Data.bal("build.generator_radius", 14.0)):
			return true
	return false


# --- Hourly rules ----------------------------------------------------------

static func hourly(game: GameSession) -> void:
	var w := game.world
	game.generators.clear()
	for oid in w.objects.keys():
		var o: Dictionary = w.objects[oid]
		var data: Variant = o.get("data")
		if not data is Dictionary:
			continue
		var d: Dictionary = data
		var t := str(o.get("type", ""))
		if t == "rain_collector" and game.weather.rain > 0.05:
			var roofed := w.roof[w.idx(int(o["x"]), int(o["y"]))] != 0
			if not roofed:
				o["water"] = minf(float(o.get("water", 0.0)) + game.weather.rain * 6.0, float(d.get("water_cap", 60.0)))
		elif t == "campfire_lit":
			d["fuel"] = float(d.get("fuel", 0.0)) - 1.0
			if game.weather.rain > 0.6 and w.roof[w.idx(int(o["x"]), int(o["y"]))] == 0:
				d["fuel"] = float(d["fuel"]) - 1.0
			if float(d["fuel"]) <= 0.0:
				d["fuel"] = 0.0
				d["lit"] = false
				o["type"] = "campfire"
				game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"])))
		elif t == "generator_placed":
			game.generators.append(oid)
			if bool(d.get("on", false)):
				d["fuel"] = maxf(float(d.get("fuel", 0.0)) - float(Data.bal("build.generator_fuel_per_hour", 0.4)), 0.0)
				game.emit_noise(Vector2(float(o["x"]), float(o["y"])), float(Data.bal("noise.generator", 22.0)), "generator")
				if float(d["fuel"]) <= 0.0:
					d["on"] = false
		elif str(d.get("trap", "")) == "snare" and not bool(d.get("caught", false)):
			var z := int(w.zone[w.idx(int(o["x"]), int(o["y"]))])
			var chance := 0.04 if z in [WorldData.Zone.FOREST, WorldData.Zone.FARM, WorldData.Zone.PARK] else 0.008
			if game.clock.is_night():
				chance *= 2.0
			if game.rng.randf() < chance * (1.0 + game.survivor.skills.level("survival") * 0.1):
				d["caught"] = true
				if not o.has("cont"):
					o["cont"] = {"loot": "", "gen": true, "items": [], "cap": 5.0, "cold": false}
				((o["cont"] as Dictionary)["items"] as Array).append(Items.make("raw_meat", 1, game.clock.hours))
				d["caught"] = false


## Spike pits damage zombies standing on them (called a few times a second).
static func tick_traps(game: GameSession) -> void:
	var w := game.world
	for z in game.zombies.query(game.player.world_pos, game.zombies.active_radius):
		var t := z.tile()
		for oid in w.obj_at.get(w.idx(t.x, t.y), []):
			var o: Dictionary = w.objects[oid]
			var data: Variant = o.get("data")
			if data is Dictionary and str((data as Dictionary).get("trap", "")) == "spike":
				var d: Dictionary = data
				game.zombies.damage(z, 0.8, z.pos + Vector2(0.1, 0.1), 0.8, "trap")
				d["hp"] = float(d.get("hp", 6.0)) - 1.0
				if float(d["hp"]) <= 0.0:
					w.remove_object(oid)
					game.renderer.refresh_tile(t)
				break
