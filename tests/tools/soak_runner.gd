extends Node
## Exploratory soak run: uses every object type, every item action, every
## recipe and buildable, every weapon, every window, then lets three game
## days pass, drives a car, saves, loads, dies and starts a game with each
## profession. It checks a few invariants ("SOAK: BAD ...") and prints a
## "SOAK: <section>" line before each step, so a script error printed by
## the engine can be traced to what caused it.

const SEED := 777
var game: GameSession
var bad := 0


func _ready() -> void:
	_run.call_deferred()


func _say(s: String) -> void:
	print("SOAK: ", s)


func _bad(s: String) -> void:
	bad += 1
	print("SOAK: BAD ", s)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _boot(seed_v: int, profession: String = "") -> void:
	var mode: Dictionary = Data.modes.get("survivor", {})
	Router.pending_world = {"mode": "survivor", "options": (mode.get("options", {}) as Dictionary).duplicate(true), "seed": seed_v}
	Router.pending_character = {} if profession == "" else {"profession": profession}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession


## Keeps the player alive and idle between steps.
func _heal() -> void:
	var s := game.survivor
	s.survival.hunger = 10.0
	s.survival.thirst = 10.0
	s.survival.sleepiness = 10.0
	s.survival.fatigue = 0.0
	s.survival.endurance = 100.0
	s.survival.stress = 5.0
	s.survival.panic = 0.0
	s.survival.drunk = 0.0
	s.survival.wetness = 0.0
	s.survival.body_temp = 37.0
	s.body.health = 100.0
	for part: String in s.body.wounds.keys():
		(s.body.wounds[part] as Array).clear()
	s.body.zombie_infection = 0.0
	s.body.infected = false
	s.body.food_poison = 0.0
	s.body.sickness = 0.0


func _settle() -> void:
	if game.player.state == "action":
		game.player.state_t = 1.0e9
	await _frames(2)
	if game.player.state == "sleep":
		game.stop_sleep()
	if game.player.state == "action":
		game.player.cancel_action()
	if game.vehicles != null and not game.vehicles.driving.is_empty():
		game.vehicles.exit_vehicle()
	BuildSystem.cancel(game)
	game.windows.close_all()
	game.windows._hide_context()
	if game.player.state not in ["normal", "dead"]:
		game.player.state = "normal"
	_heal()
	await _frames(1)


func _check_ranges(where: String) -> void:
	var sv := game.survivor.survival
	for k in ["hunger", "thirst", "sleepiness", "fatigue", "endurance", "stress", "anxiety", "panic", "boredom", "unhappiness", "hygiene", "wetness", "drunk"]:
		var v := float(sv.get(k))
		if is_nan(v) or v < -0.001 or v > 100.001:
			_bad("%s: survival.%s = %s" % [where, k, v])
	var h := game.survivor.body.health
	if is_nan(h) or h < -0.001 or h > 100.001:
		_bad("%s: body.health = %s" % [where, h])
	for inv: Inventory in game.survivor.inventories():
		for it: Dictionary in inv.items:
			if int(it.get("n", 1)) < 1:
				_bad("%s: stack with n=%s of %s" % [where, it.get("n"), it.get("id")])
			if not Data.items.has(str(it.get("id", ""))):
				_bad("%s: unknown item %s in inventory" % [where, it.get("id")])


func _clear_inventory() -> void:
	var s := game.survivor
	s.main.items.clear()
	for slot in s.equip.keys():
		if slot != "back":
			s.equip[slot] = {}
	if s.bag() != null:
		s.bag().items.clear()


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	await _boot(SEED)
	if game == null:
		_bad("game did not start")
		get_tree().quit(1)
		return
	_say("booted at %s, %d objects, %d buildings" % [game.player.world_pos, game.world.objects.size(), game.world.buildings.size()])
	var home := game.player.world_pos
	game.zombies.despawn_within(home, 30.0)
	await _windows()
	await _objects(home)
	await _edges(home)
	await _item_actions(home)
	await _recipes(home)
	await _buildables(home)
	await _weapons(home)
	await _zombie_attack(home)
	await _vehicle(home)
	await _time_soak(home)
	await _save_load()
	await _death_and_professions()
	_say("done in %d s, %d BAD" % [(Time.get_ticks_msec() - t0) / 1000, bad])
	get_tree().quit(0)


func _windows() -> void:
	for wn: String in game.windows._wins.keys():
		_say("window %s" % wn)
		game.windows.open_window(wn)
		await _frames(3)
		game.windows.close_window(wn)
	for id: String in ["axe", "baseball_bat", "water_bottle", "canned_beans", "pistol", "nails"]:
		if Data.items.has(id):
			_say("catalog %s" % id)
			game.windows.open_catalog(id)
			await _frames(2)
	await _settle()


## One object of each type near the start (up to 3 sectors out), every option.
func _objects(home: Vector2) -> void:
	var by_type := {}
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		var t := str(o["type"])
		if not by_type.has(t):
			by_type[t] = oid
	_say("objects: %d types" % by_type.size())
	for t: String in by_type.keys():
		var oid: int = by_type[t]
		if not game.world.objects.has(oid):
			continue
		var o: Dictionary = game.world.objects[oid]
		var p := Vector2(float(o["x"]) + 0.5, float(o["y"]) + float(o.get("fh", 1)) + 0.5)
		game.player.world_pos = p
		game.player.sync()
		game.streamer.ensure_around(p)
		game.zombies.despawn_within(p, 15.0)
		var opts: Array = game.interactions.options_for({"type": "object", "oid": oid})
		for i in opts.size():
			if not game.world.objects.has(oid):
				break
			var fresh: Array = game.interactions.options_for({"type": "object", "oid": oid})
			if i >= fresh.size():
				break
			var op: Dictionary = fresh[i]
			_say("object %s #%d: %s" % [t, oid, op.get("label", "?")])
			(op["fn"] as Callable).call()
			await _settle()
			_check_ranges("object " + t)
	game.player.world_pos = home
	game.player.sync()
	game.streamer.ensure_around(home)
	await _frames(3)


## Doors, windows and fences near home: every option on a few of each.
func _edges(home: Vector2) -> void:
	var seen := {}
	var c := Vector2i(home)
	for y in range(c.y - 40, c.y + 40):
		for x in range(c.x - 40, c.x + 40):
			for side in [WorldData.Side.N, WorldData.Side.W]:
				if not game.world.has_edge(side, x, y):
					continue
				var nm := "%d:%s" % [game.world.edge_kind(side, x, y), game.world.edge_material(side, x, y)]
				var key := nm
				if seen.get(key, 0) >= 2:
					continue
				seen[key] = int(seen.get(key, 0)) + 1
				game.player.world_pos = Vector2(x + 0.5, y + 0.5)
				game.player.sync()
				var opts: Array = game.interactions._edge_options(side, x, y)
				for op: Dictionary in opts:
					_say("edge %s (%d,%d): %s" % [nm, x, y, op.get("label", "?")])
					(op["fn"] as Callable).call()
					await _settle()
	_say("edges: %s" % seen)
	game.player.world_pos = home
	game.player.sync()


## Every action of every item, each on a fresh copy in the main inventory.
func _item_actions(home: Vector2) -> void:
	game.player.world_pos = home
	game.player.sync()
	var ids: Array = Data.items.keys()
	ids.sort()
	for id: String in ids:
		_clear_inventory()
		var it := Items.make(id, 2 if Items.stack_max(id) > 1 else 1, game.clock.hours)
		game.survivor.main.items.append(it)
		var acts: Array = game.windows._item_actions(it, {"k": "main"})
		for i in acts.size():
			_clear_inventory()
			var it2 := Items.make(id, 2 if Items.stack_max(id) > 1 else 1, game.clock.hours)
			game.survivor.main.items.append(it2)
			var acts2: Array = game.windows._item_actions(it2, {"k": "main"})
			if i >= acts2.size():
				_bad("item %s: action list changed size" % id)
				break
			var a: Dictionary = acts2[i]
			_say("item %s: %s" % [id, a.get("label", "?")])
			(a["fn"] as Callable).call()
			await _settle()
			_check_ranges("item " + id)
	_clear_inventory()
	# Items on the ground near home are cleared so later steps start clean.
	var pt := game.player.tile()
	for y in range(pt.y - 1, pt.y + 2):
		for x in range(pt.x - 1, pt.x + 2):
			game.world.ground_items(x, y).clear()


func _give_for(entry: Dictionary, n: int) -> void:
	if entry.has("id"):
		game.survivor.main.items.append(Items.make(str(entry["id"]), n, game.clock.hours))
		return
	var tag := str(entry.get("tag", ""))
	for id: String in Data.items.keys():
		if tag in (Data.item(id).get("tags", []) as Array):
			for i in n:
				game.survivor.main.items.append(Items.make(id, 1, game.clock.hours))
			return
	_bad("no item has tag '%s'" % tag)


func _stations(at: Vector2i) -> void:
	for t in ["workbench", "campfire_lit"]:
		game.world.add_object({"type": t, "x": at.x + (2 if t == "workbench" else -2), "y": at.y, "solid": true, "data": {"fuel": 10.0}})


## Every recipe with its inputs, tools and skills given, at a workbench and a fire.
func _recipes(home: Vector2) -> void:
	game.player.world_pos = home
	game.player.sync()
	_stations(Vector2i(home))
	game.power_on = true
	for sk in Skills.IDS:
		game.survivor.skills.set_level(sk, 10)
	var fails := []
	for r: Dictionary in Data.recipes:
		_clear_inventory()
		game.survivor.main.capacity = 9999.0
		for e: Dictionary in r.get("inputs", []):
			_give_for(e, int(e.get("count", 1)))
		for tl in r.get("tools", []):
			_give_for({"tag": str(tl)}, 1)
		var chk := Crafting.check(game, r)
		if not bool(chk["ok"]):
			fails.append("%s (%s)" % [r.get("id"), ", ".join(PackedStringArray(chk["missing"]))])
			continue
		var before: Variant = game.survivor.stats.get("crafted", 0)
		_say("recipe %s" % r.get("id"))
		Crafting.craft(game, r)
		await _settle()
		if game.survivor.stats.get("crafted", 0) == before:
			_bad("recipe %s: crafted count did not grow" % r.get("id"))
		for o: Dictionary in r.get("outputs", []):
			if Data.items.has(str(o.get("id", ""))) and game.survivor.count_item(str(o["id"])) < 1 and not _on_ground(str(o["id"])):
				_bad("recipe %s: output %s not received" % [r.get("id"), o["id"]])
	if not fails.is_empty():
		_bad("recipes not craftable with everything given: %s" % ", ".join(PackedStringArray(fails)))
	game.survivor.main.capacity = 20.0
	_clear_inventory()


func _on_ground(id: String) -> bool:
	var pt := game.player.tile()
	for y in range(pt.y - 1, pt.y + 2):
		for x in range(pt.x - 1, pt.x + 2):
			for it: Dictionary in game.world.ground_items(x, y):
				if str(it.get("id", "")) == id:
					return true
	return false


## Every buildable at a free outdoor spot with its materials given, then dismantled.
func _buildables(home: Vector2) -> void:
	var site := _open_site(Vector2i(home), 3)
	if site.x < 0:
		_bad("no free site for building")
		return
	for b: Dictionary in Data.buildables:
		_clear_inventory()
		game.survivor.main.capacity = 9999.0
		for e: Dictionary in b.get("inputs", b.get("cost", [])):
			_give_for(e, int(e.get("count", 1)))
		for tl in b.get("tools", []):
			_give_for({"tag": str(tl)}, 1)
		game.player.world_pos = Vector2(site) + Vector2(0.5, 2.5)
		game.player.sync()
		var target := Vector2(site) + Vector2(0.5, 0.5)
		var objs := game.world.objects.size()
		_say("build %s" % b.get("id"))
		BuildSystem.begin_place(game, str(b["id"]))
		var cand := BuildSystem.update_ghost(game, target)
		BuildSystem.confirm(game, target)
		await _settle()
		var made := game.world.objects.size() != objs or BuildSystem.is_built_edge(game.world, WorldData.Side.N, site.x, site.y) \
			or BuildSystem.is_built_edge(game.world, WorldData.Side.W, site.x, site.y) or game.world.roof_at(site.x, site.y) != 0
		if not made:
			_say("build %s: nothing placed (ghost %s)" % [b.get("id"), cand])
		# Dismantle whatever is now on the site through its menu options.
		for oid: int in game.world.obj_at.get(game.world.idx(site.x, site.y), []).duplicate():
			for op: Dictionary in game.interactions.options_for({"type": "object", "oid": oid}):
				if bool(op.get("menu", false)):
					_say("dismantle %s" % b.get("id"))
					(op["fn"] as Callable).call()
					await _settle()
					break
		for side in [WorldData.Side.N, WorldData.Side.W]:
			if BuildSystem.is_built_edge(game.world, side, site.x, site.y):
				BuildSystem.dismantle_edge(game, side, site.x, site.y)
				await _settle()
		if game.world.roof_at(site.x, site.y) != 0:
			BuildSystem.dismantle_roof(game, site.x, site.y)
			await _settle()
	game.survivor.main.capacity = 20.0
	_clear_inventory()


func _open_site(from: Vector2i, r: int) -> Vector2i:
	for d in range(4, 40):
		for dy in range(-d, d + 1):
			for dx in range(-d, d + 1):
				var c := from + Vector2i(dx, dy)
				var ok := true
				for y in range(c.y - r, c.y + r + 1):
					for x in range(c.x - r, c.x + r + 1):
						if not ok:
							break
						if not game.world.walkable(x, y) or game.world.building_at(x, y) != 0 or not game.world.objects_at(x, y).is_empty() \
								or game.world.has_edge(WorldData.Side.N, x, y) or game.world.has_edge(WorldData.Side.W, x, y):
							ok = false
				if ok:
					return c
	return Vector2i(-1, -1)


## Each weapon against a zombie standing in front of the player.
func _weapons(home: Vector2) -> void:
	var site := _open_site(Vector2i(home), 3)
	game.player.world_pos = Vector2(site) + Vector2(0.5, 0.5)
	game.player.sync()
	game.player.facing = Vector2(1, 0)
	var ids: Array = Data.items.keys()
	ids.sort()
	for id: String in ids:
		var def := Data.item(id)
		if not (def.has("melee") or def.has("firearm")):
			continue
		_clear_inventory()
		game.zombies.despawn_within(game.player.world_pos, 20.0)
		var w := Items.make(id, 1, game.clock.hours)
		if def.has("firearm"):
			w["ammo"] = int(def["firearm"].get("capacity", def["firearm"].get("mag", 10)))
		game.survivor.equip_item(w, "primary")
		var z := game.zombies.spawn_zombie(game.player.world_pos + Vector2(1.0, 0.0))
		if z == null:
			_bad("weapon %s: zombie did not spawn" % id)
			continue
		var hp0 := z.hp
		_say("weapon %s" % id)
		for i in 6:
			game.player.facing = (z.pos - game.player.world_pos).normalized() if z.pos != game.player.world_pos else Vector2(1, 0)
			if def.has("firearm"):
				Combat.player_shoot(game, game.player, true)
			else:
				Combat.player_melee(game, game.player)
			await _frames(2)
			game.player.state_t = 1.0e9
			await _frames(1)
			game.player.state = "normal"
			if z.hp <= 0.0:
				break
		if z.hp >= hp0 and z.hp > 0.0:
			_say("weapon %s: no damage in 6 swings/shots (hp %.1f)" % [id, z.hp])
		await _settle()
	_clear_inventory()


## Three zombies on the player for 10 s of real time; health must stay sane.
func _zombie_attack(home: Vector2) -> void:
	game.player.world_pos = home
	game.player.sync()
	for i in 3:
		game.zombies.spawn_zombie(home + Vector2(1.5, 0).rotated(i * 2.1))
	_say("zombie attack")
	var t := Time.get_ticks_msec()
	var h0 := game.survivor.body.health
	while Time.get_ticks_msec() - t < 10000 and game.player.state != "dead":
		await _frames(1)
	_check_ranges("zombie attack")
	_say("zombie attack: health %.1f -> %.1f, %d wounds, state %s" % [h0, game.survivor.body.health, game.survivor.body.wound_count(), game.player.state])
	game.zombies.despawn_within(home, 30.0)
	if game.player.state == "dead":
		_bad("died to 3 zombies in 10 s from full health")
	await _settle()


func _vehicle(home: Vector2) -> void:
	var best := {}
	var bd := INF
	for v: Dictionary in game.world.vehicles:
		var d := Vector2(float(v["x"]), float(v["y"])).distance_to(home)
		if d < bd:
			bd = d
			best = v
	if best.is_empty():
		_say("vehicle: none")
		return
	best["locked"] = false
	best["fuel"] = 20.0
	best["key"] = true
	game.player.world_pos = Vector2(float(best["x"]), float(best["y"])) + Vector2(1.5, 0)
	game.player.sync()
	_say("vehicle enter %s" % best.get("model", "?"))
	game.vehicles.enter(best)
	await _frames(3)
	Input.action_press("move_up")
	await _frames(240)
	Input.action_release("move_up")
	Input.action_press("move_left")
	await _frames(120)
	Input.action_release("move_left")
	_say("vehicle at %s fuel %.2f" % [Vector2(float(best["x"]), float(best["y"])), float(best.get("fuel", 0))])
	await _settle()


## Three game days at high speed, indoors, fed twice a day.
func _time_soak(home: Vector2) -> void:
	game.player.world_pos = home
	game.player.sync()
	game.streamer.ensure_around(home)
	var start_h := game.clock.hours
	var weathers := {}
	_say("time soak from %.1f h" % start_h)
	while game.clock.hours - start_h < 72.0 and game.player.state != "dead":
		game.clock.advance_hours(0.25)
		await _frames(2)
		weathers[game.weather.kind] = true
		_check_ranges("time %.1f h" % (game.clock.hours - start_h))
		if fmod(game.clock.hours - start_h, 12.0) < 0.25:
			_heal()
	_say("time soak: %.1f h passed, weathers %s, state %s" % [game.clock.hours - start_h, weathers.keys(), game.player.state])
	if game.player.state == "dead":
		_bad("died during the time soak")
	await _settle()


func _save_load() -> void:
	game.slot = "soak_run"
	var ok := game.save()
	_say("save %s" % ok)
	var hours := game.clock.hours
	Router.pending_load_slot = "soak_run"
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	if game == null or absf(game.clock.hours - hours) > 0.5:
		_bad("load did not restore the session")
	await _frames(60)
	_say("loaded, state %s" % game.player.state)


func _death_and_professions() -> void:
	_say("death")
	game.survivor.body.health = 0.0
	await _frames(30)
	if game.player.state != "dead":
		_bad("health 0 did not kill the player")
	await get_tree().create_timer(5.0).timeout
	await _frames(5)
	_say("scene after death: %s" % (get_tree().current_scene.scene_file_path if get_tree().current_scene else "none"))
	if SaveManager.has_method("delete_slot"):
		SaveManager.delete_slot("soak_run")
	for p: Dictionary in Data.professions:
		_say("profession %s" % p.get("id"))
		await _boot(SEED + 1, str(p.get("id")))
		if game == null:
			_bad("profession %s: game did not start" % p.get("id"))
			continue
		await _frames(20)
		_check_ranges("profession " + str(p.get("id")))
