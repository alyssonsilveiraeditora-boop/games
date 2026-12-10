class_name Crafting
extends RefCounted
## Recipe and construction requirement checks shared by crafting and
## building. Inputs are {"id": item, "count"} or {"tag": tag, "count"};
## tools are tags that must be carried (not consumed); stations are nearby
## world objects ("fire", "stove", "workbench").

## Count of an input entry available to the survivor.
static func have_input(s: Survivor, e: Dictionary) -> int:
	if e.has("id"):
		return s.count_item(str(e["id"]), true)
	return s.count_tag(str(e.get("tag", "")))


## Returns {"ok": bool, "missing": [String labels]} for a recipe/buildable.
static func check(game: GameSession, r: Dictionary, cost_mult: float = 1.0, station_prop: String = "") -> Dictionary:
	var s := game.survivor
	var missing: Array = []
	for e in r.get("inputs", []):
		var need := ceili(float(e.get("count", 1)) * cost_mult)
		if have_input(s, e) < need:
			var nm := Data.item_name(str(e["id"])) if e.has("id") else Data.t("tag_" + str(e.get("tag", "")))
			missing.append("%s ×%d" % [nm, need])
	for t in r.get("tools", []):
		if not s.has_tag(str(t)) and not (str(t) == "sharp" and s.has_tag("knife")):
			missing.append(Data.t("tag_" + str(t)))
	var sk: Dictionary = r.get("skills", {})
	for k in sk.keys():
		if s.skills.level(k) < int(sk[k]):
			missing.append("%s %d" % [Data.t("skill_" + str(k)), int(sk[k])])
	var st := str(r.get("station", ""))
	if st != "" and not station_near(game, st, station_prop):
		missing.append(Data.t("station_" + st))
	return {"ok": missing.is_empty(), "missing": missing}


## True if a working station of [param kind] is within reach.
static func station_near(game: GameSession, kind: String, hint_prop: String = "") -> bool:
	var w := game.world
	var pt := game.player.tile()
	for y in range(pt.y - 2, pt.y + 3):
		for x in range(pt.x - 2, pt.x + 3):
			if not w.in_bounds(x, y):
				continue
			for oid in w.obj_at.get(w.idx(x, y), []):
				var o: Dictionary = w.objects[oid]
				var t := str(o.get("type", ""))
				var data: Dictionary = o.get("data", {}) if o.get("data", {}) is Dictionary else {}
				match kind:
					"fire":
						if t == "campfire_lit" or (t == "stove" and (game.power_on or BuildSystem.generator_power(game, Vector2(x, y)))):
							return true
					"stove":
						if t == "stove" and (game.power_on or BuildSystem.generator_power(game, Vector2(x, y))):
							return true
						if t == "campfire_lit":
							return true
					"workbench":
						if t in ["workbench", "workbench_built"]:
							return true
	return false


## Consumes the inputs of [param r]. Returns false if something ran out.
static func consume_inputs(game: GameSession, r: Dictionary, cost_mult: float = 1.0) -> bool:
	var s := game.survivor
	for e in r.get("inputs", []):
		var need := ceili(float(e.get("count", 1)) * cost_mult)
		var got := 0
		if e.has("id"):
			got = s.consume(str(e["id"]), need, true)
		else:
			got = s.consume_tag(str(e.get("tag", "")), need)
		if got < need:
			return false
	return true


## Crafts [param r] as a timed action (game minutes pass faster while working).
static func craft(game: GameSession, r: Dictionary, station_prop: String = "") -> void:
	var chk := check(game, r, 1.0, station_prop)
	if not bool(chk["ok"]):
		game.message(Data.t("msg_missing", [", ".join(PackedStringArray(chk["missing"]))]), "info")
		return
	var ts := float(Data.bal("craft.time_scale", 10.0))
	var hours := float(r.get("minutes", 10)) / 60.0 / game.survivor.fx("craft_speed")
	var real := maxf(hours / (game.clock.hours_per_second() * ts), 1.0)
	game.player.start_action(Data.l(r.get("name", {})), real, func() -> void:
		# Check everything again before taking anything: something may have
		# been dropped or used meanwhile, and a failed craft must cost nothing.
		if not bool(check(game, r, 1.0, station_prop)["ok"]) or not consume_inputs(game, r):
			game.message(Data.t("msg_craft_failed"), "warn")
			return
		for o in r.get("outputs", []):
			var id := str(o.get("id", ""))
			if not Data.items.has(id):
				continue
			var it := Items.make(id, int(o.get("count", 1)), game.clock.hours)
			if not game.survivor.give(it):
				game.world.drop_item(game.player.tile().x, game.player.tile().y, it)
				game.renderer.refresh_tile(game.player.tile())
		var xp: Dictionary = r.get("xp", {})
		for k in xp.keys():
			game.survivor.skills.add_xp(str(k), float(xp[k]))
		game.survivor.stats["crafted"] = int(game.survivor.stats.get("crafted", 0)) + 1
		Platform.add_stat("crafted", 1)
		Audio.play_at("craft", game.player.world_pos, -8.0)
		game.message(Data.t("msg_crafted", [Data.l(r.get("name", {}))]), "good"), "idle")
	game.player.action["ts"] = ts
