class_name BuildSystem
extends RefCounted
## Player construction: placement mode (ghost preview on the mouse tile or
## edge), validation, timed building with materials/tools/skills from
## buildables.json, dismantling, plus the hourly rules of built things
## (rain collectors fill, campfires burn fuel, generators burn petrol and
## make noise, snares catch game, spike pits hurt zombies).
## Placement state lives in [member GameSession.placing].

const PLACEABLE_ITEMS := {"campfire_kit": "campfire", "rain_barrel_kit": "rain_collector", "trap_kit": "trap_snare", "generator": "generator_item"}
## Building record type of the player's own base (roofed tiles they built).
const BASE_TYPE := "player_base"
const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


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
	if kind == "roof":
		cand["cells"] = [Vector2i(tx, ty)]
		cand["ok"] = near and can_roof(w, tx, ty) and roof_supported(w, tx, ty, int(Data.bal("build.roof_span", 3)))
	elif kind == "edge":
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
				if not w.in_bounds(xx, yy) or w.solid_at(xx, yy) != 0 or w.is_water(xx, yy):
					ok = false
					continue
				if kind == "object" and not w.obj_at.get(w.idx(xx, yy), []).is_empty():
					ok = false
				if bool(b.get("needs_soil", false)):
					var fl := w.floor_name_at(xx, yy)
					if not GroundStyle.is_soft(fl):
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
		var roof_hint := str(cand.get("kind", "")) == "roof" and game.world.in_bounds(int(cand["x"]), int(cand["y"])) \
			and can_roof(game.world, int(cand["x"]), int(cand["y"]))
		game.message(Data.t("msg_roof_needs_support", [int(Data.bal("build.roof_span", 3))]) if roof_hint else Data.t("msg_cant_place"), "info")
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
					"data": {"built": true, "bid": "generator", "on": false, "fuel": float(item.get("fl", 0.0)),
						"cond": float(item.get("cond", 1.0))}})
				game.world.objects[oid]["type"] = "generator_placed"
				# It is solid: zombies have to path around it.
				game.nav.update_tile(int(cand["x"]), int(cand["y"]))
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
		if not bool(Crafting.check(game, b, cost_mult(game))["ok"]) or not Crafting.consume_inputs(game, b, cost_mult(game)):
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
			create_edge(w, b, side, x, y)
			game.refresh_edge(side, x, y)
		"floor":
			w.set_floor(x, y, floor_for(b, game.rng.randi()))
			game.renderer.refresh_tile(Vector2i(x, y))
		"roof":
			place_roof(w, x, y, str(b.get("roof", "roof_planks")))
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


# --- Own base: walls, doors, windows, floors, roofs -------------------------

## Builds edge buildable [param b] on edge ([param side], [param x], [param y]).
## Doors and windows take the material of a built wall beside them, so a door
## in a stone wall gets a stone frame. Doors, gates and windows remember the
## buildable they came from ("bid") and that they were built.
static func create_edge(w: WorldData, b: Dictionary, side: int, x: int, y: int) -> void:
	var mat := str(b.get("material", "plank_built"))
	var bid := str(b.get("id", ""))
	match str(b.get("edge_kind", "wall")):
		"wall":
			w.set_edge(side, x, y, mat, WorldData.Kind.WALL)
		"door":
			w.add_door(side, x, y, adjacent_built_material(w, side, x, y, mat), str(b.get("style", "plank")), false, float(b.get("hp", 60)))
			_mark_built(w.doors, w.edge_key(side, x, y), bid)
		"window":
			w.add_window(side, x, y, adjacent_built_material(w, side, x, y, mat), float(b.get("hp", 12)))
			_mark_built(w.windows, w.edge_key(side, x, y), bid)
		"fence":
			w.set_edge(side, x, y, mat, WorldData.Kind.FENCE)
		"gate":
			w.add_door(side, x, y, mat, str(b.get("style", "wood")), false, float(b.get("hp", 30)))
			w.set_edge(side, x, y, mat, WorldData.Kind.GATE)
			_mark_built(w.doors, w.edge_key(side, x, y), bid)


static func _mark_built(d: Dictionary, key: int, bid: String) -> void:
	if d.has(key):
		(d[key] as Dictionary)["built"] = true
		(d[key] as Dictionary)["bid"] = bid


## Material of a player-built wall next to the edge on the same line (so
## doors and windows match it), or [param fallback].
static func adjacent_built_material(w: WorldData, side: int, x: int, y: int, fallback: String) -> String:
	var nbs := [Vector2i(x - 1, y), Vector2i(x + 1, y)] if side == WorldData.Side.N else [Vector2i(x, y - 1), Vector2i(x, y + 1)]
	for n: Vector2i in nbs:
		if w.has_edge(side, n.x, n.y) and w.edge_kind(side, n.x, n.y) == WorldData.Kind.WALL:
			var m := w.edge_material(side, n.x, n.y)
			if m.ends_with("_built"):
				return m
	return fallback


## Floor tile name for floor buildable [param b]: "variants" > 1 picks one of
## name_0 .. name_(n-1) with [param roll].
static func floor_for(b: Dictionary, roll: int) -> String:
	var name := str(b.get("floor", "floor_plank_0"))
	var n := int(b.get("variants", 1))
	if n > 1 and name.ends_with("_0"):
		return name.trim_suffix("_0") + "_%d" % posmod(roll, n)
	return name


## True when the edge was built by the player, so it can be dismantled.
static func is_built_edge(w: WorldData, side: int, x: int, y: int) -> bool:
	if not w.has_edge(side, x, y):
		return false
	if w.edge_material(side, x, y).ends_with("_built"):
		return true
	var k := w.edge_key(side, x, y)
	return bool((w.doors.get(k, {}) as Dictionary).get("built", false)) or bool((w.windows.get(k, {}) as Dictionary).get("built", false))


## Buildable an edge came from (doors/windows remember it; walls and fences
## are found by material and kind), or {}.
static func edge_buildable(w: WorldData, side: int, x: int, y: int) -> Dictionary:
	var k := w.edge_key(side, x, y)
	for d: Dictionary in [w.doors.get(k, {}), w.windows.get(k, {})]:
		if d.has("bid"):
			return Data.buildables_by_id.get(str(d["bid"]), {})
	var mat := w.edge_material(side, x, y)
	var kind: String = {WorldData.Kind.WALL: "wall", WorldData.Kind.FENCE: "fence", WorldData.Kind.GATE: "gate",
		WorldData.Kind.DOOR: "door", WorldData.Kind.WINDOW: "window"}.get(w.edge_kind(side, x, y), "")
	for b: Dictionary in Data.buildables:
		if str(b.get("kind", "")) == "edge" and str(b.get("material", "")) == mat and str(b.get("edge_kind", "")) == kind:
			return b
	return {}


## True when building record [param bid] is part of the player's own base.
static func is_player_building(w: WorldData, bid: int) -> bool:
	return bid > 0 and str(w.building_info(bid).get("type", "")) == BASE_TYPE


## True when any of the four edges around tile ([param x], [param y]) is set.
static func tile_has_edge(w: WorldData, x: int, y: int) -> bool:
	return w.has_edge(WorldData.Side.N, x, y) or w.has_edge(WorldData.Side.W, x, y) \
		or w.has_edge(WorldData.Side.N, x, y + 1) or w.has_edge(WorldData.Side.W, x + 1, y)


## True when a roof may go on the tile: loaded, dry, not roofed yet and not
## inside a generated building.
static func can_roof(w: WorldData, x: int, y: int) -> bool:
	if not w.in_bounds(x, y) or w.is_water(x, y) or w.roof_at(x, y) != 0:
		return false
	var bid := w.building_at(x, y)
	return bid == 0 or is_player_building(w, bid)


## Roof support: the tile touches a wall/door/window/fence edge, or is joined
## through built roof tiles to one that does at most [param span] tiles away.
static func roof_supported(w: WorldData, x: int, y: int, span: int) -> bool:
	if tile_has_edge(w, x, y):
		return true
	var seen := {Vector2i(x, y): 0}
	var q: Array = [Vector2i(x, y)]
	while not q.is_empty():
		var c: Vector2i = q.pop_front()
		var d := int(seen[c])
		if d >= span:
			continue
		for dv: Vector2i in DIRS:
			var n := c + dv
			if seen.has(n) or w.roof_at(n.x, n.y) == 0 or not is_player_building(w, w.building_at(n.x, n.y)):
				continue
			seen[n] = d + 1
			if tile_has_edge(w, n.x, n.y):
				return true
			q.append(n)
	return false


## Roofs the tile with [param roof_name] and makes it part of the player's
## base: it joins the base of a roofed neighbour (merging two bases it
## bridges) or starts a new one. Returns the base's building id.
static func place_roof(w: WorldData, x: int, y: int, roof_name: String) -> int:
	var bid := 0
	var others: Array = []
	for dv: Vector2i in DIRS:
		var n := Vector2i(x, y) + dv
		var nb := w.building_at(n.x, n.y)
		if w.roof_at(n.x, n.y) == 0 or not is_player_building(w, nb):
			continue
		if bid == 0:
			bid = nb
		elif nb != bid and nb not in others:
			others.append(nb)
	if bid == 0:
		bid = w.add_building(BASE_TYPE, Rect2i(x, y, 1, 1), {"player": true})
	w.set_roof(x, y, roof_name)
	w.set_building(x, y, bid)
	_grow_base(w, bid, Rect2i(x, y, 1, 1))
	for o: int in others:
		var r: Array = w.building_info(o).get("rect", [])
		if r.size() < 4:
			continue
		var rr := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
		for yy in range(rr.position.y, rr.end.y):
			for xx in range(rr.position.x, rr.end.x):
				if w.building_at(xx, yy) == o:
					w.set_building(xx, yy, bid)
		_grow_base(w, bid, rr)
		(w.building_info(o) as Dictionary)["rect"] = []
		(w.building_info(o) as Dictionary)["merged_into"] = bid
	return bid


static func _grow_base(w: WorldData, bid: int, add: Rect2i) -> void:
	var b := w.building_info(bid)
	var r: Array = b.get("rect", [])
	var cur := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])) if r.size() >= 4 else add
	cur = cur.merge(add)
	b["rect"] = [cur.position.x, cur.position.y, cur.size.x, cur.size.y]


## Takes the built roof off a tile: open sky again and no longer part of the
## base. Returns the removed roof name ("" if there was no player roof).
static func remove_roof(w: WorldData, x: int, y: int) -> String:
	if w.roof_at(x, y) == 0 or not is_player_building(w, w.building_at(x, y)):
		return ""
	var name := w.roof_name_at(x, y)
	w.set_roof(x, y, "")
	w.set_building(x, y, 0)
	return name


## Buildable a roof name came from, or {}.
static func roof_buildable(roof_name: String) -> Dictionary:
	for b: Dictionary in Data.buildables:
		if str(b.get("kind", "")) == "roof" and str(b.get("roof", "")) == roof_name:
			return b
	return {}


## Items given back for dismantling buildable [param b]: a share of each input item.
static func refund(b: Dictionary, share: float) -> Dictionary:
	var out := {}
	for e: Dictionary in b.get("inputs", []):
		if e.has("id"):
			var n := int(floor(float(e.get("count", 1)) * share))
			if n > 0:
				out[str(e["id"])] = n
	return out


static func _can_dismantle(game: GameSession) -> bool:
	if game.survivor.has_tag("hammer") or game.survivor.count_item("crowbar") > 0:
		return true
	game.message(Data.t("msg_need_tool", [Data.t("tag_hammer")]), "info")
	return false


static func _drop_refund(game: GameSession, items: Dictionary) -> void:
	var pt := game.player.tile()
	for id in items.keys():
		game.world.drop_item(pt.x, pt.y, Items.make(str(id), int(items[id]), game.clock.hours))
	game.renderer.refresh_tile(pt)


## Takes down a player-built wall, door, window, fence or gate.
static func dismantle_edge(game: GameSession, side: int, x: int, y: int) -> void:
	if not is_built_edge(game.world, side, x, y) or not _can_dismantle(game):
		return
	game.player.start_action(Data.t("act_dismantle"), float(Data.bal("build.dismantle_seconds", 3.0)), func() -> void:
		var w := game.world
		if not is_built_edge(w, side, x, y):
			return
		var b := edge_buildable(w, side, x, y)
		w.set_edge(side, x, y, "")
		_drop_refund(game, refund(b, float(Data.bal("build.dismantle_refund", 0.5))))
		game.refresh_edge(side, x, y)
		if side == WorldData.Side.W:
			game.nav.update_tile(x - 1, y)
		else:
			game.nav.update_tile(x, y - 1)
		game.emit_noise(game.player.world_pos, 7.0, "hammer"), "attack")


## Takes the player-built roof off tile ([param x], [param y]).
static func dismantle_roof(game: GameSession, x: int, y: int) -> void:
	if not _can_dismantle(game):
		return
	game.player.start_action(Data.t("act_dismantle_roof"), float(Data.bal("build.dismantle_seconds", 3.0)), func() -> void:
		var name := remove_roof(game.world, x, y)
		if name == "":
			return
		_drop_refund(game, refund(roof_buildable(name), float(Data.bal("build.dismantle_refund", 0.5))))
		game.renderer.refresh_tile(Vector2i(x, y))
		game.emit_noise(game.player.world_pos, 7.0, "hammer"), "attack")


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
			# The fuel in the tank and the wear go with it.
			var gen := Items.make("generator")
			gen["fl"] = float(data.get("fuel", 0.0))
			gen["cond"] = float(data.get("cond", 1.0))
			game.world.drop_item(int(o["x"]), int(o["y"]), gen)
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
		if not on and float(data.get("cond", 1.0)) <= 0.0:
			game.message(Data.t("msg_generator_broken"), "info")
			return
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
	var cond := float(data.get("cond", 1.0))
	var s := game.survivor
	for part in ["generator_parts", "spark_plug"]:
		if cond < 0.999 and s.count_item(part) > 0:
			out.append({"label": Data.t("act_repair_generator", [Data.item_name(part)]), "fn": func() -> void:
				game.player.start_action(Data.t("act_repair_generator", [Data.item_name(part)]), 6.0, func() -> void:
					if s.consume(part, 1) < 1:
						return
					var gain := 1.0 if part == "generator_parts" else float(Data.bal("build.spark_plug_repair", 0.35))
					data["cond"] = minf(float(data.get("cond", 1.0)) + gain, 1.0)
					s.skills.add_xp("electrical", 6.0)
					game.message(Data.t("msg_generator_repaired", [roundi(float(data["cond"]) * 100.0)]), "info"))})
	out.append({"label": Data.t("act_inspect"), "fn": func() -> void:
		game.message(Data.t("msg_generator_fuel", [snappedf(float(data.get("fuel", 0.0)), 0.1)]), "info")
		game.message(Data.t("msg_generator_cond", [roundi(float(data.get("cond", 1.0)) * 100.0)]), "info")})
	return out


## True if a running generator powers the point (radius in tiles).
static func generator_power(game: GameSession, p: Vector2) -> bool:
	for g in game.generators:
		var o: Dictionary = game.world.objects.get(int(g), {})
		if o.is_empty():
			continue
		var data: Dictionary = o.get("data", {})
		if bool(data.get("on", false)) and float(data.get("fuel", 0.0)) > 0.0 and float(data.get("cond", 1.0)) > 0.0 and Vector2(float(o["x"]), float(o["y"])).distance_to(p) < float(Data.bal("build.generator_radius", 14.0)):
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
			var roofed := w.roof_at(int(o["x"]), int(o["y"])) != 0
			if not roofed:
				o["water"] = minf(float(o.get("water", 0.0)) + game.weather.rain * 6.0, float(d.get("water_cap", 60.0)))
		elif t == "campfire_lit":
			d["fuel"] = float(d.get("fuel", 0.0)) - 1.0
			if game.weather.rain > 0.6 and w.roof_at(int(o["x"]), int(o["y"])) == 0:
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
				d["cond"] = maxf(float(d.get("cond", 1.0)) - float(Data.bal("build.generator_wear_per_hour", 0.004)), 0.0)
				game.emit_noise(Vector2(float(o["x"]), float(o["y"])), float(Data.bal("noise.generator", 22.0)), "generator")
				if float(d["cond"]) <= 0.0:
					d["on"] = false
					game.message(Data.t("msg_generator_broke"), "warn")
				if float(d["fuel"]) <= 0.0:
					d["on"] = false
		elif str(d.get("trap", "")) == "snare" and not bool(d.get("caught", false)):
			var z := int(w.zone_at(int(o["x"]), int(o["y"])))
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
