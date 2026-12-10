class_name Farming
extends RefCounted
## Crops on farm plots: planting seeds, watering (by hand or rain), growth
## through four visual stages over in-game days, drought damage and harvest.
## Crop state lives on the world object: o["crop"] = {type, stage, age (hours
## since planting), water 0-1, health 0-1}.

const YIELD := {"tomato": [3, 6], "potato": [3, 7], "cabbage": [1, 2], "carrot": [3, 6], "corn": [2, 4], "strawberry": [3, 8]}


static func _grow_days(crop: String) -> float:
	return float(Data.bal("farming.days_" + crop, {"tomato": 9.0, "potato": 10.0, "cabbage": 8.0, "carrot": 8.0, "corn": 12.0, "strawberry": 9.0}.get(crop, 9.0)))


## Context-menu options for a farm plot or crop object.
static func options(game: GameSession, oid: int) -> Array:
	var o: Dictionary = game.world.objects.get(oid, {})
	var out: Array = []
	var s := game.survivor
	if str(o.get("type", "")) == "farm_plot" and not o.has("crop"):
		for inv in s.inventories():
			for it in (inv as Inventory).items:
				var def := Data.item(str(it["id"]))
				if def.has("seed"):
					var crop := str(def["seed"].get("crop", ""))
					var seed_it: Dictionary = it
					out.append({"label": Data.t("act_plant", [Data.item_name(str(it["id"]))]), "fn": func() -> void: plant(game, oid, crop, seed_it)})
		return out
	if not o.has("crop"):
		return out
	var c: Dictionary = o["crop"]
	if int(c.get("stage", 0)) >= 3:
		out.append({"label": Data.t("act_harvest"), "fn": func() -> void: harvest(game, oid)})
	elif float(c.get("health", 1.0)) <= 0.0:
		out.append({"label": Data.t("act_clear_dead_crop"), "fn": func() -> void: clear(game, oid)})
	if _water_item(s).size() > 0 and float(c.get("water", 0.0)) < 0.95:
		out.append({"label": Data.t("act_water_crop"), "fn": func() -> void: water(game, oid)})
	out.append({"label": Data.t("act_inspect_crop"), "fn": func() -> void:
		game.message(Data.t("msg_crop_state", [Data.item_name(str(c.get("type", ""))), int(c.get("stage", 0)) + 1,
			int(float(c.get("water", 0.0)) * 100.0), int(float(c.get("health", 1.0)) * 100.0)]), "info")})
	return out


static func _water_item(s: Survivor) -> Dictionary:
	for inv in s.inventories():
		for it in (inv as Inventory).items:
			if str(it.get("ft", "")) in ["water", "tainted_water"] and float(it.get("fl", 0.0)) >= 0.5:
				return it
	return {}


static func plant(game: GameSession, oid: int, crop: String, seed_it: Dictionary) -> void:
	game.player.start_action(Data.t("act_plant", [Data.item_name("seeds_" + crop)]), 2.0, func() -> void:
		var o: Dictionary = game.world.objects.get(oid, {})
		if o.is_empty() or o.has("crop"):
			return
		if int(seed_it.get("n", 1)) > 1:
			seed_it["n"] = int(seed_it["n"]) - 1
		else:
			game.survivor.remove_instance(seed_it)
		o["crop"] = {"type": crop, "stage": 0, "age": 0.0, "water": 0.5, "health": 1.0}
		o["type"] = "crop_%s_0" % crop
		game.survivor.skills.add_xp("farming", 3.0)
		game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"]))), "push")


static func water(game: GameSession, oid: int) -> void:
	var it := _water_item(game.survivor)
	if it.is_empty():
		return
	game.player.start_action(Data.t("act_water_crop"), 1.5, func() -> void:
		var o: Dictionary = game.world.objects.get(oid, {})
		if not o.has("crop"):
			return
		Interactions.set_fluid(it, str(it.get("ft", "water")), float(it.get("fl", 0.0)) - 0.5)
		(o["crop"] as Dictionary)["water"] = 1.0
		game.survivor.skills.add_xp("farming", 1.0), "push")


static func harvest(game: GameSession, oid: int) -> void:
	game.player.start_action(Data.t("act_harvest"), 2.5, func() -> void:
		var o: Dictionary = game.world.objects.get(oid, {})
		if not o.has("crop"):
			return
		var c: Dictionary = o["crop"]
		var crop := str(c.get("type", ""))
		var y: Array = YIELD.get(crop, [1, 3])
		var lvl := game.survivor.skills.level("farming")
		var n := int(round(game.rng.randi_range(int(y[0]), int(y[1])) * float(c.get("health", 1.0)) * (1.0 + lvl * 0.08)))
		if Data.items.has(crop) and n > 0:
			if not game.survivor.give(Items.make(crop, n, game.clock.hours)):
				game.world.drop_item(int(o["x"]), int(o["y"]), Items.make(crop, n, game.clock.hours))
		if game.rng.randf() < 0.35 + lvl * 0.05 and Data.items.has("seeds_" + crop):
			game.survivor.give(Items.make("seeds_" + crop))
		o.erase("crop")
		o["type"] = "farm_plot"
		game.survivor.skills.add_xp("farming", 8.0)
		game.message(Data.t("msg_harvested", [Data.item_name(crop), n]), "good")
		Platform.unlock("first_harvest")
		game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"]))), "push")


static func clear(game: GameSession, oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	o.erase("crop")
	o["type"] = "farm_plot"
	game.renderer.refresh_tile(Vector2i(int(o["x"]), int(o["y"])))


## Grows the crops in [param objs] for [param hours] spent in an unloaded
## sector (average conditions: no drought damage, moderate growth).
static func catch_up(objs: Array, hours: float) -> void:
	if hours <= 0.0:
		return
	for o: Dictionary in objs:
		if not o.has("crop"):
			continue
		var c: Dictionary = o["crop"]
		if bool(c.get("wild", false)) and int(c.get("stage", 0)) >= 3:
			continue
		# A dead crop stays dead while you are away.
		if float(c.get("health", 1.0)) <= 0.0:
			continue
		c["age"] = float(c.get("age", 0.0)) + hours * float(Data.bal("farming.catch_up_growth", 0.6))
		c["water"] = 0.4
		var stage := clampi(int(float(c["age"]) / (_grow_days(str(c["type"])) * 24.0) * 3.0), 0, 3)
		c["stage"] = stage
		o["type"] = "crop_%s_%d" % [str(c["type"]), stage]


## Advances every crop by one game hour.
static func hourly(game: GameSession) -> void:
	var rain := game.weather.rain
	var season := game.clock.season()
	var temp := game.weather.temperature(game.clock)
	var season_mult := 1.0
	if season == "winter":
		season_mult = 0.35
	elif season == "autumn":
		season_mult = 0.8
	var changed: Array = []
	for oid in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if not o.has("crop"):
			continue
		var c: Dictionary = o["crop"]
		if bool(c.get("wild", false)) and int(c.get("stage", 0)) >= 3:
			continue
		var wtr := float(c.get("water", 0.5))
		wtr = clampf(wtr + rain * 0.25 - 0.012 * (1.4 if temp > 28.0 else 1.0), 0.0, 1.0)
		c["water"] = wtr
		var health := float(c.get("health", 1.0))
		if wtr < 0.1:
			health -= 0.01
		if temp < 2.0:
			health -= 0.03
		c["health"] = clampf(health, 0.0, 1.0)
		if health <= 0.0:
			continue
		var growth := season_mult * (0.4 + 0.6 * clampf(wtr * 1.5, 0.0, 1.0))
		c["age"] = float(c.get("age", 0.0)) + growth
		var stage := clampi(int(float(c["age"]) / (_grow_days(str(c["type"])) * 24.0) * 3.0), 0, 3)
		if stage != int(c.get("stage", 0)):
			c["stage"] = stage
			o["type"] = "crop_%s_%d" % [str(c["type"]), stage]
			changed.append(Vector2i(int(o["x"]), int(o["y"])))
	for t in changed:
		if game.renderer.is_loaded(t):
			game.renderer.refresh_tile(t)
