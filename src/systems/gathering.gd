class_name Gathering
extends RefCounted
## Gathering raw materials from nature.
##
## - Trees: an item tagged "axe" fells them for logs and branches and leaves a
##   stump; a stump can be cut for firewood to clear the ground.
## - Rocks (small): a "pickaxe" breaks them for several stones; by hand you
##   only pick up one or two. Either way the rock is used up.
## - Boulders (2x2): need a pickaxe and give stone several times before they
##   are gone.
## - Trees and bushes: branches by hand, once a day per plant.
## - Bushes: searched for wild food (berries, mushrooms, herbs, worms) with
##   the loot table of the area, once per forage cooldown.
##
## The static world helpers (harvest_tree, mine, pick_branches, ...) only touch
## [WorldData] and a [RandomNumberGenerator], so they are unit-tested on their
## own; the GameSession glue below runs them as timed actions with tool wear,
## stamina, noise and XP. Every number comes from balance.json "gather.*".

## Trees that can be felled; tree_coqueiro (the coconut palm of the Brazilian
## regions) also drops coconuts ("gather.tree_extra").
const TREES := ["tree_pine", "tree_oak", "tree_birch", "tree_dead", "tree_coqueiro"]
const BUSHES := ["bush"]
const ROCK := "rock"
const BOULDER := "boulder"
const STUMP := "tree_stump"
## Areas whose bushes use the woodland forage table; anywhere else uses the field one.
const FOREST_ZONES := [WorldData.Zone.FOREST, WorldData.Zone.PARK]


static func _bal(key: String, def: Variant) -> Variant:
	return Data.bal("gather." + key, def)


static func _range(key: String, def: Array, rng: RandomNumberGenerator) -> int:
	var r: Variant = _bal(key, def)
	if not r is Array or (r as Array).size() < 2:
		r = def
	return rng.randi_range(int(r[0]), int(r[1]))


## What kind of natural resource [param prop] is: "tree", "bush", "rock",
## "boulder", "stump" or "" when it is none.
static func kind_of(prop: String) -> String:
	if prop in TREES:
		return "tree"
	if prop in BUSHES:
		return "bush"
	match prop:
		ROCK:
			return "rock"
		BOULDER:
			return "boulder"
		STUMP:
			return "stump"
	return ""


## Fells tree [param oid]: removes it, leaves a walkable stump on its tile and
## returns the yield {"log": n, "branch": m}, plus the tree's own extra items
## from "gather.tree_extra" (a coconut palm: {"coco": n}). Returns {} if it is
## not a tree.
static func harvest_tree(w: WorldData, oid: int, rng: RandomNumberGenerator) -> Dictionary:
	var o: Dictionary = w.objects.get(oid, {})
	var prop := str(o.get("type", ""))
	if kind_of(prop) != "tree":
		return {}
	var logs_def: Dictionary = _bal("tree_logs", {})
	var lr: Array = logs_def.get(prop, [2, 3])
	var out := {"log": rng.randi_range(int(lr[0]), int(lr[1])),
		"branch": _range("tree_branches", [2, 4], rng)}
	var extra: Dictionary = (_bal("tree_extra", {}) as Dictionary).get(prop, {})
	var ids := extra.keys()
	ids.sort()
	for id: String in ids:
		var r: Array = extra[id]
		out[id] = rng.randi_range(int(r[0]), int(r[1]))
	var x := int(o["x"])
	var y := int(o["y"])
	w.remove_object(oid)
	w.add_object({"type": STUMP, "x": x, "y": y, "solid": false, "data": {"from": prop}})
	return out


## Cuts stump [param oid] away for firewood. Returns {"firewood": n} or {}.
static func clear_stump(w: WorldData, oid: int, rng: RandomNumberGenerator) -> Dictionary:
	var o: Dictionary = w.objects.get(oid, {})
	if str(o.get("type", "")) != STUMP:
		return {}
	w.remove_object(oid)
	return {"firewood": _range("stump_firewood", [2, 3], rng)}


## Stone left in boulder [param o] (initialised lazily from balance).
static func charges(o: Dictionary) -> int:
	var data: Dictionary = o.get("data", {})
	return int(data.get("charges", int(_bal("boulder_charges", 4))))


## Breaks stone off rock or boulder [param oid]. A small rock always gives
## stone (more with a pickaxe) and disappears; a boulder needs a pickaxe and
## loses one charge per use, disappearing at zero.
## Returns {"stone": n, "depleted": bool}, or {} when nothing can be taken.
static func mine(w: WorldData, oid: int, rng: RandomNumberGenerator, pickaxe: bool) -> Dictionary:
	var o: Dictionary = w.objects.get(oid, {})
	match kind_of(str(o.get("type", ""))):
		"rock":
			var n := _range("rock_stones", [3, 5], rng) if pickaxe else _range("rock_hand_stones", [1, 2], rng)
			w.remove_object(oid)
			return {"stone": n, "depleted": true}
		"boulder":
			if not pickaxe:
				return {}
			var left := charges(o) - 1
			var n := _range("boulder_stones", [4, 6], rng)
			if left <= 0:
				w.remove_object(oid)
				return {"stone": n, "depleted": true}
			if not o.get("data") is Dictionary:
				o["data"] = {}
			(o["data"] as Dictionary)["charges"] = left
			return {"stone": n, "depleted": false}
	return {}


## True when the tree or bush [param o] has branches to pick at game time [param hours].
static func can_pick_branches(o: Dictionary, hours: float) -> bool:
	var k := kind_of(str(o.get("type", "")))
	if k != "tree" and k != "bush":
		return false
	var data: Dictionary = o.get("data", {}) if o.get("data") is Dictionary else {}
	if not data.has("br"):
		return true
	return hours - float(data["br"]) >= float(_bal("hand_branch_cooldown_h", 24.0))


## Picks branches from tree/bush [param oid] by hand; returns how many (0 when
## it was picked too recently). Remembers the time on the object.
static func pick_branches(w: WorldData, oid: int, rng: RandomNumberGenerator, hours: float) -> int:
	var o: Dictionary = w.objects.get(oid, {})
	if not can_pick_branches(o, hours):
		return 0
	if not o.get("data") is Dictionary:
		o["data"] = {}
	(o["data"] as Dictionary)["br"] = hours
	return _range("hand_branches", [1, 2], rng)


## Loot table searched when foraging in [enum WorldData.Zone] [param zone].
static func forage_table(zone: int) -> String:
	return "forage_forest" if zone in FOREST_ZONES else "forage_field"


## True when bush [param o] can be searched for food at game time [param hours].
static func can_forage(o: Dictionary, hours: float) -> bool:
	if kind_of(str(o.get("type", ""))) != "bush":
		return false
	var data: Dictionary = o.get("data", {}) if o.get("data") is Dictionary else {}
	if not data.has("fg"):
		return true
	return hours - float(data["fg"]) >= float(_bal("forage_cooldown_h", 48.0))


## Remembers on bush [param oid] that it was searched at [param hours].
static func mark_foraged(w: WorldData, oid: int, hours: float) -> void:
	var o: Dictionary = w.objects.get(oid, {})
	if o.is_empty():
		return
	if not o.get("data") is Dictionary:
		o["data"] = {}
	(o["data"] as Dictionary)["fg"] = hours


## Time multiplier of [param item_id] as a gathering tool (stone tools are slower).
static func tool_factor(item_id: String) -> float:
	var slow: Dictionary = _bal("tool_slow", {})
	return float(slow.get(item_id, 1.0))


## Game hours one gathering job takes: [param minutes] scaled by the tool and
## shortened by [param level] of the trained skill.
static func job_hours(minutes: float, item_id: String, level: int) -> float:
	var speed := clampf(1.0 - float(_bal("skill_speed", 0.05)) * level, 0.4, 1.0)
	return minutes / 60.0 * tool_factor(item_id) * speed


## Wears [param tool] by one gathering job. Returns true when it broke.
static func wear_tool(tool: Dictionary) -> bool:
	var dur := 0.0
	var d := Data.item(str(tool.get("id", "")))
	if d.get("melee") is Dictionary:
		dur = float((d["melee"] as Dictionary).get("durability", 0))
	if dur <= 0.0:
		return false
	tool["c"] = float(tool.get("c", 1.0)) - float(_bal("tool_wear_hits", 6.0)) / dur
	return float(tool["c"]) <= 0.0


# --- GameSession glue -------------------------------------------------------

## Interaction options for nature object [param oid] (merged by Interactions).
static func options(game: GameSession, oid: int) -> Array:
	var o: Dictionary = game.world.objects.get(oid, {})
	var s := game.survivor
	var out: Array = []
	match kind_of(str(o.get("type", ""))):
		"tree":
			if s.has_tag("axe"):
				out.append({"label": Data.t("act_chop_tree"), "fn": func() -> void: chop(game, oid)})
			else:
				out.append({"label": Data.t("act_chop_tree_need"), "disabled": true,
					"fn": func() -> void: game.message(Data.t("msg_need_tool", [Data.t("tag_axe")]), "info")})
			if can_pick_branches(o, game.clock.hours):
				out.append({"label": Data.t("act_gather_branches"), "fn": func() -> void: gather_branches(game, oid)})
		"bush":
			if can_forage(o, game.clock.hours):
				out.append({"label": Data.t("act_forage"), "fn": func() -> void: forage(game, oid)})
			if can_pick_branches(o, game.clock.hours):
				out.append({"label": Data.t("act_gather_branches"), "fn": func() -> void: gather_branches(game, oid)})
		"stump":
			if s.has_tag("axe"):
				out.append({"label": Data.t("act_clear_stump"), "fn": func() -> void: cut_stump(game, oid)})
		"rock":
			if s.has_tag("pickaxe"):
				out.append({"label": Data.t("act_mine_rock"), "fn": func() -> void: mine_action(game, oid)})
			out.append({"label": Data.t("act_pick_stones"), "fn": func() -> void: pick_stones(game, oid)})
		"boulder":
			if s.has_tag("pickaxe"):
				out.append({"label": Data.t("act_mine_rock"), "fn": func() -> void: mine_action(game, oid)})
			else:
				out.append({"label": Data.t("act_mine_rock_need"), "disabled": true,
					"fn": func() -> void: game.message(Data.t("msg_need_tool", [Data.t("tag_pickaxe")]), "info")})
	return out


## Runs a gathering job: faces the object, waits [param hours] of game time
## (sped up like crafting) and then calls [param done] if the object is still there.
static func _job(game: GameSession, oid: int, label: String, hours: float, anim: String, done: Callable) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	if o.is_empty():
		return
	var ts := float(Data.bal("craft.time_scale", 10.0))
	var real := maxf(hours / (game.clock.hours_per_second() * ts), 1.5)
	var c := Vector2(float(o["x"]) + float(o.get("fw", 1)) * 0.5, float(o["y"]) + float(o.get("fh", 1)) * 0.5)
	game.player.facing = (c - game.player.world_pos).normalized()
	game.player.start_action(label, real, func() -> void:
		if not game.world.objects.has(oid):
			return
		done.call(), anim)
	game.player.action["ts"] = ts


## Gives [param counts] {item_id: n} to the player; what does not fit is dropped at their feet.
static func _give(game: GameSession, counts: Dictionary) -> void:
	var pt := game.player.tile()
	var dropped := false
	for id in counts.keys():
		var n := int(counts[id])
		if n <= 0:
			continue
		# One at a time, so whatever fits is carried and only the rest is dropped.
		var left := n
		while left > 0 and game.survivor.give(Items.make(str(id), 1, game.clock.hours)):
			left -= 1
		if left > 0:
			game.world.drop_item(pt.x, pt.y, Items.make(str(id), left, game.clock.hours))
			dropped = true
	if dropped:
		game.renderer.refresh_tile(pt)
		game.message(Data.t("msg_dropped_heavy"), "info")


static func _xp(game: GameSession, key: String) -> void:
	var xp: Dictionary = _bal(key, {})
	for k in xp.keys():
		if not str(k).begins_with("_"):
			game.survivor.skills.add_xp(str(k), float(xp[k]))


## Applies stamina, noise and tool wear for one tool job.
static func _effort(game: GameSession, tool: Dictionary, stamina_key: String, noise_key: String, sound: String) -> void:
	var s := game.survivor
	s.survival.use_endurance(float(_bal(stamina_key, 15.0)))
	game.emit_noise(game.player.world_pos, float(_bal(noise_key, 12.0)), "chop")
	Audio.play_at(sound, game.player.world_pos, -3.0)
	if wear_tool(tool):
		s.remove_instance(tool)
		Audio.play_at("weapon_break", game.player.world_pos)
		game.message(Data.t("msg_weapon_broke", [Data.item_name(str(tool["id"]))]), "warn")


static func _refresh(game: GameSession, x: int, y: int, fw: int = 1, fh: int = 1) -> void:
	for yy in range(y, y + fh):
		for xx in range(x, x + fw):
			game.nav.update_tile(xx, yy)
	game.renderer.refresh_tile(Vector2i(x, y))


## Fells tree [param oid] with the best axe the player carries.
static func chop(game: GameSession, oid: int) -> void:
	var s := game.survivor
	var tool := s.find_tag("axe")
	if tool.is_empty():
		game.message(Data.t("msg_need_tool", [Data.t("tag_axe")]), "info")
		return
	var hours := job_hours(float(_bal("chop_minutes", 50.0)), str(tool["id"]), s.skills.level("strength"))
	Audio.play_at("hit_blade", game.player.world_pos, -4.0)
	_job(game, oid, Data.t("act_chopping"), hours, "attack", func() -> void:
		var o: Dictionary = game.world.objects[oid]
		var x := int(o["x"])
		var y := int(o["y"])
		var got := harvest_tree(game.world, oid, game.rng)
		if got.is_empty():
			return
		_refresh(game, x, y)
		_effort(game, tool, "stamina_chop", "noise_chop", "saw_wood")
		_give(game, got)
		_xp(game, "xp_chop")
		s.stats["trees"] = int(s.stats.get("trees", 0)) + 1
		game.message(Data.t("msg_tree_felled", [int(got["log"]), int(got["branch"])]), "good")
		if int(got.get("coco", 0)) > 0:
			game.message(Data.t("msg_cocos_fell", [int(got["coco"])]), "good"))


## Cuts a stump away for firewood (clears the tile for building).
static func cut_stump(game: GameSession, oid: int) -> void:
	var s := game.survivor
	var tool := s.find_tag("axe")
	if tool.is_empty():
		return
	var hours := job_hours(float(_bal("stump_minutes", 20.0)), str(tool["id"]), s.skills.level("strength"))
	_job(game, oid, Data.t("act_clear_stump"), hours, "attack", func() -> void:
		var o: Dictionary = game.world.objects[oid]
		var x := int(o["x"])
		var y := int(o["y"])
		var got := clear_stump(game.world, oid, game.rng)
		if got.is_empty():
			return
		_refresh(game, x, y)
		_effort(game, tool, "stamina_chop", "noise_chop", "hit_blade")
		_give(game, got)
		_xp(game, "xp_hand")
		game.message(Data.t("msg_stump_cleared", [int(got["firewood"])]), "good"))


## Breaks stone off a rock or boulder with the best pickaxe carried.
static func mine_action(game: GameSession, oid: int) -> void:
	var s := game.survivor
	var tool := s.find_tag("pickaxe")
	if tool.is_empty():
		game.message(Data.t("msg_need_tool", [Data.t("tag_pickaxe")]), "info")
		return
	var hours := job_hours(float(_bal("mine_minutes", 35.0)), str(tool["id"]), s.skills.level("strength"))
	Audio.play_at("hit_blunt", game.player.world_pos, -4.0)
	_job(game, oid, Data.t("act_mining"), hours, "attack", func() -> void:
		var o: Dictionary = game.world.objects[oid]
		var x := int(o["x"])
		var y := int(o["y"])
		var fw := int(o.get("fw", 1))
		var fh := int(o.get("fh", 1))
		var got := mine(game.world, oid, game.rng, true)
		if got.is_empty():
			return
		if bool(got["depleted"]):
			_refresh(game, x, y, fw, fh)
		_effort(game, tool, "stamina_mine", "noise_mine", "hit_blunt")
		_give(game, {"stone": int(got["stone"])})
		_xp(game, "xp_mine")
		var msg := "msg_rock_depleted" if bool(got["depleted"]) else "msg_rock_mined"
		game.message(Data.t(msg, [int(got["stone"])]), "good"))


## Picks loose stones off a small rock by hand.
static func pick_stones(game: GameSession, oid: int) -> void:
	var hours := float(_bal("stone_minutes", 6.0)) / 60.0
	_job(game, oid, Data.t("act_pick_stones"), hours, "push", func() -> void:
		var o: Dictionary = game.world.objects[oid]
		var x := int(o["x"])
		var y := int(o["y"])
		var got := mine(game.world, oid, game.rng, false)
		if got.is_empty():
			return
		_refresh(game, x, y)
		Audio.play_at("pickup", game.player.world_pos, -6.0)
		_give(game, {"stone": int(got["stone"])})
		_xp(game, "xp_hand")
		game.message(Data.t("msg_rock_depleted", [int(got["stone"])]), "good"))


## Snaps branches off a tree or bush by hand.
static func gather_branches(game: GameSession, oid: int) -> void:
	var hours := float(_bal("branch_minutes", 8.0)) / 60.0
	_job(game, oid, Data.t("act_gather_branches"), hours, "push", func() -> void:
		var n := pick_branches(game.world, oid, game.rng, game.clock.hours)
		if n <= 0:
			game.message(Data.t("msg_no_branches"), "dim")
			return
		game.emit_noise(game.player.world_pos, float(_bal("noise_hand", 3.0)), "rustle")
		Audio.play_at("pickup", game.player.world_pos, -6.0)
		_give(game, {"branch": n})
		_xp(game, "xp_hand")
		game.message(Data.t("msg_branches_gathered", [n]), "good"))


## Searches a bush for wild food with the forage table of its area.
static func forage(game: GameSession, oid: int) -> void:
	var hours := float(_bal("forage_minutes", 15.0)) / 60.0
	_job(game, oid, Data.t("act_forage"), hours, "push", func() -> void:
		var o: Dictionary = game.world.objects[oid]
		if not can_forage(o, game.clock.hours):
			game.message(Data.t("msg_forage_nothing"), "dim")
			return
		mark_foraged(game.world, oid, game.clock.hours)
		var zone := game.world.zone_at(int(o["x"]), int(o["y"]))
		var got := game.loot.roll_table(forage_table(zone), oid * 13 + int(game.clock.hours), game.clock.hours)
		game.emit_noise(game.player.world_pos, float(_bal("noise_hand", 3.0)), "rustle")
		_xp(game, "xp_forage")
		if got.is_empty():
			game.message(Data.t("msg_forage_nothing"), "dim")
			return
		var counts := {}
		var names: PackedStringArray = []
		for it: Dictionary in got:
			counts[str(it["id"])] = int(counts.get(str(it["id"]), 0)) + int(it.get("n", 1))
		for id: String in counts.keys():
			names.append("%s ×%d" % [Data.item_name(id), int(counts[id])])
		Audio.play_at("pickup", game.player.world_pos, -6.0)
		_give(game, counts)
		game.message(Data.t("msg_forage_found", [", ".join(names)]), "good"))
