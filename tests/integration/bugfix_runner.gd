extends Node
## See bugfix_run.gd. Every check is named after its number in
## production/qa/bug-hunt-2026-12-10.md. The run backs up and restores the
## player's records.json and platform.json, and deletes the save slots it
## creates, so it leaves the user data folder as it found it.

const SEED := 4242
var game: GameSession
var failed := 0
var passed := 0
var _records := ""
var _settings := ""
var _platform := ""
var _slots_before: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print("BUGFIX: PASS ", id)
	else:
		failed += 1
		print("BUGFIX: FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _boot(options: Dictionary = {}, character: Dictionary = {}, mode_id: String = "survivor") -> void:
	var mode: Dictionary = Data.modes.get(mode_id, {})
	var opts: Dictionary = (mode.get("options", {}) as Dictionary).duplicate(true)
	for k in options.keys():
		opts[k] = options[k]
	Router.pending_world = {"mode": mode_id, "options": opts, "seed": SEED}
	Router.pending_character = character
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession


func _load(slot_name: String) -> void:
	Router.pending_load_slot = slot_name
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession


## Finishes the player's current timed action.
func _finish_action() -> void:
	if game.player.state == "action":
		game.player.state_t = 1.0e9
	await _frames(3)


func _reset_needs() -> void:
	var sv := game.survivor.survival
	sv.hunger = 50.0
	sv.thirst = 50.0
	sv.fatigue = 50.0
	sv.sleepiness = 20.0
	sv.boredom = 50.0
	sv.wetness = 0.0
	sv.endurance = 100.0


## A walkable outdoor tile near the spawn with nothing built within 4 tiles.
func _open_spot() -> Vector2i:
	var w := game.world
	var c := Vector2i(w.spawn_point)
	for r in range(4, 60, 2):
		for dy in range(-r, r + 1, 2):
			for dx in range(-r, r + 1, 2):
				var t := c + Vector2i(dx, dy)
				if _clear_around(t, 4):
					return t
	return c


func _clear_around(t: Vector2i, rad: int) -> bool:
	var w := game.world
	for y in range(t.y - rad, t.y + rad + 1):
		for x in range(t.x - rad, t.x + rad + 1):
			if not w.in_bounds(x, y) or w.building_at(x, y) != 0:
				return false
			if not (w.obj_at.get(w.idx(x, y), []) as Array).is_empty():
				return false
	return game.physics.is_walkable(t.x, t.y) if game.physics.has_method("is_walkable") else true


func _place_player(t: Vector2i) -> void:
	game.player.world_pos = Vector2(t) + Vector2(0.5, 0.5)
	game.player.position = game.player.world_pos


func _count_id(id: String) -> int:
	var s := game.survivor
	var n := 0
	for slot: String in s.equip.keys():
		var e: Dictionary = s.equip[slot]
		if str(e.get("id", "")) == id:
			n += 1
	for it: Dictionary in s.main.items:
		if str(it["id"]) == id:
			n += int(it.get("n", 1))
	return n


func _run() -> void:
	_backup_user_files()
	await _boot()
	await _graves()
	await _medios()
	await _menores()
	await _death()
	_finish()


# --- Graves (1-9) ------------------------------------------------------------

func _graves() -> void:
	var s := game.survivor
	# 1. Campfire and workbench ask for a fire / a workbench nearby.
	var spot := _open_spot()
	_place_player(spot)
	await _frames(1)
	for id in ["campfire", "workbench_built"]:
		var chk := Crafting.check(game, Data.buildables_by_id[id])
		var station_missing := false
		for m: String in chk["missing"]:
			if m == Data.t("station_fire") or m == Data.t("station_workbench"):
				station_missing = true
		_check("01 %s needs no station to be built" % id, not station_missing, str(chk["missing"]))

	# 2. Dragging a bag from the ground onto the body duplicates it.
	var bag := Items.make("backpack_school")
	bag["inv"] = [Items.make("canned_beans", 3)]
	var t := game.player.tile()
	game.world.drop_item(t.x, t.y, bag)
	var bags_before := _count_id("backpack_school")
	game.windows._move(bag, {"k": "ground", "x": t.x, "y": t.y}, {"k": "equip", "slot": "back"})
	await _finish_action()
	var on_ground := 0
	for g: Dictionary in game.world.ground_items(t.x, t.y):
		if str(g["id"]) == "backpack_school":
			on_ground += 1
	var bags_after := _count_id("backpack_school") + on_ground
	var worn: Dictionary = s.equip["back"]
	var beans := 0
	for inv: Inventory in s.inventories():
		for it: Dictionary in inv.items:
			if str(it["id"]) == "canned_beans":
				beans += int(it.get("n", 1))
	_check("02 wearing a bag from the ground does not copy it",
		bags_after == bags_before + 1 and str(worn.get("id", "")) == "backpack_school" and beans == 3,
		"bags %d -> %d, worn %s, beans %d" % [bags_before, bags_after, worn.get("id", ""), beans])
	s.unequip("back")
	for it: Dictionary in s.main.items.duplicate():
		if str(it["id"]) in ["backpack_school", "canned_beans"]:
			s.main.remove(it)

	# 3. Dropping the food during the action still applies it.
	_reset_needs()
	for it: Dictionary in s.main.items.duplicate():
		if str(it["id"]) == "chips":
			s.main.remove(it)
	var chips := Items.make("chips")
	s.main.items.append(chips)
	game.interactions.eat(chips, 1.0)
	s.remove_instance(chips)
	game.world.drop_item(t.x, t.y, chips)
	await _finish_action()
	_check("03 food dropped mid-action is not eaten", s.survival.hunger > 49.0,
		"hunger 50 -> %.1f" % s.survival.hunger)
	var gi := game.world.ground_items(t.x, t.y)
	for i in range(gi.size() - 1, -1, -1):
		if is_same(gi[i], chips):
			gi.remove_at(i)

	# 4. Activity never reaches the needs: running must tire, resting must not.
	_reset_needs()
	game.player.state = "normal"
	game.player.moving = true
	game.player.running = true
	game._update_survival(0.0, 1.0)
	var run_fatigue := s.survival.fatigue
	_reset_needs()
	game.player.moving = false
	game.player.running = false
	game._update_survival(0.0, 1.0)
	var idle_fatigue := s.survival.fatigue
	_check("04 running tires and resting recovers", run_fatigue > 50.0 and idle_fatigue < 50.0,
		"run %.2f idle %.2f (from 50)" % [run_fatigue, idle_fatigue])

	# 5. A rain remnant keeps the player wet forever.
	_reset_needs()
	s.survival.update(1.0, {"activity": "idle", "indoors": false, "raining": 0.0004, "air_temp": 20.0})
	_check("05 a dry sky does not wet the player", s.survival.wetness <= 0.0, "wetness %.1f" % s.survival.wetness)
	var wx := Weather.new(RandomNumberGenerator.new())
	wx.rain = 1.0
	wx._target_rain = 0.0
	wx._next_change = 1000.0
	var clk := GameClock.new(60.0)
	for i in 300:
		wx.update(0.1, clk)
	_check("05 rain reaches zero once it stops", wx.rain == 0.0, "rain " + str(wx.rain))

	# 6. Loading compounds trait XP multipliers and drops the mode's multiplier.
	var sv := Survivor.new()
	sv.create({"profession": "unemployed", "traits": ["green_fingers", "quick_study"]})
	sv.skills.global_mult *= 1.5
	var m_farm := sv.skills.xp_multiplier("farming")
	var m_other := sv.skills.xp_multiplier("carpentry")
	var d: Dictionary = JSON.parse_string(JSON.stringify(sv.to_dict()))
	for i in 2:
		var sv2 := Survivor.new()
		sv2.from_dict(d)
		d = JSON.parse_string(JSON.stringify(sv2.to_dict()))
	var sv3 := Survivor.new()
	sv3.from_dict(d)
	_check("06 XP multipliers survive two loads", is_equal_approx(sv3.skills.xp_multiplier("farming"), m_farm)
		and is_equal_approx(sv3.skills.xp_multiplier("carpentry"), m_other),
		"farming %.2f -> %.2f, carpentry %.2f -> %.2f" % [m_farm, sv3.skills.xp_multiplier("farming"),
			m_other, sv3.skills.xp_multiplier("carpentry")])

	# 7. Fire destroys stairs.
	_check("07 stairs do not burn", "stairs_up" in FireSystem.FIREPROOF and "stairs_down" in FireSystem.FIREPROOF)

	# 9. The pad stops while the game is paused.
	get_tree().paused = true
	var pad_runs := Pad.can_process()
	get_tree().paused = false
	_check("09 the controller keeps working in the pause menu", pad_runs)



# --- Medios (10-25) ------------------------------------------------------------

func _medios() -> void:
	var s := game.survivor
	var t := game.player.tile()

	# 10. "Eat half" eats the whole item.
	_reset_needs()
	for it: Dictionary in s.main.items.duplicate():
		if str(it["id"]) == "chips":
			s.main.remove(it)
	var chips := Items.make("chips")
	s.main.items.append(chips)
	game.interactions.eat(chips, 0.5)
	await _finish_action()
	var left := 0
	for it: Dictionary in s.main.items:
		if str(it["id"]) == "chips":
			left += 1
	_check("10 eating half keeps the other half", left == 1 and s.survival.hunger < 50.0, "chips left %d, hunger %.1f" % [left, s.survival.hunger])

	# 11 and 12. Sprinting barely tires; the endurance trait counts twice.
	var drops := []
	for cost in [1.0, 1.25]:
		_reset_needs()
		s.survival.rates["endurance_cost"] = cost
		s.effects["endurance_cost"] = cost
		_place_player(_open_spot())
		await _frames(2)
		var e0 := s.survival.endurance
		var t0 := Time.get_ticks_usec()
		Input.action_press("move_right")
		Input.action_press("run")
		await _frames(60)
		Input.action_release("run")
		Input.action_release("move_right")
		var secs := float(Time.get_ticks_usec() - t0) / 1.0e6
		# Endurance lost per second of sprinting.
		drops.append((e0 - s.survival.endurance) / maxf(secs, 0.001))
	s.survival.rates.erase("endurance_cost")
	s.effects.erase("endurance_cost")
	var cost := float(Data.bal("player.run_endurance_per_s", 3.2))
	_check("11 sprinting uses endurance", float(drops[0]) > cost * 0.8, "-%.2f per second (cost %.1f)" % [float(drops[0]), cost])
	_check("12 the endurance trait counts once", float(drops[1]) > float(drops[0]) * 1.1 and float(drops[1]) < float(drops[0]) * 1.4,
		"plain -%.2f, x1.25 trait -%.2f" % [float(drops[0]), float(drops[1])])

	# 13. A dirty bandage cannot be replaced.
	s.body.inflict("arm_l", "scratch", 0.3, 1.0)
	var arr: Array = s.body.wounds["arm_l"]
	(arr.back() as Dictionary)["bandage"] = 2
	_check("13 a dirty bandage can be changed", game.interactions._wound_index_for("arm_l", "bandage") >= 0)
	arr.clear()

	# 14. Night vision and hearing traits do nothing.
	var night0 := 0.0
	var night1 := 0.0
	var hour := game.clock.hours
	for i in 24:
		if game.clock.daylight() <= 0.01:
			break
		game.clock.hours += 1.0
	night0 = game.player_sight_range()
	s.effects["night_vision"] = 1.35
	night1 = game.player_sight_range()
	s.effects.erase("night_vision")
	game.clock.hours = hour
	var hear0: float = game.call("player_hearing_range") if game.has_method("player_hearing_range") else 0.0
	s.effects["hearing_range"] = 1.3
	var hear1: float = game.call("player_hearing_range") if game.has_method("player_hearing_range") else 0.0
	s.effects.erase("hearing_range")
	_check("14 night owl sees further at night", night1 > night0 + 0.5, "%.1f -> %.1f" % [night0, night1])
	_check("14 sharp ears hear further", hear1 > hear0 and hear0 > 0.0, "%.1f -> %.1f" % [hear0, hear1])

	# 15. Stacked bottles share one water level.
	var inv := Inventory.new([], 100.0)
	inv.add(Items.make("water_bottle", 4))
	var litres := 0.0
	for it: Dictionary in inv.items:
		litres += float(it.get("fl", 0.0)) * int(it.get("n", 1))
	var cap := float(Data.item("water_bottle")["fluid_container"]["capacity"])
	_check("15 each bottle keeps its own water", inv.items.size() == 4 and is_equal_approx(litres, cap * 4.0),
		"%d stacks, %.2f L" % [inv.items.size(), litres])
	var oversized: PackedStringArray = []
	for table: String in Data.loot_tables.keys():
		for salt in 12:
			for it: Dictionary in game.loot.roll_table(table, salt, 0.0, 3.0):
				if int(it.get("n", 1)) > Items.stack_max(str(it["id"])):
					oversized.append("%s×%d" % [it["id"], int(it["n"])])
	_check("15 loot never stacks bottles or devices", oversized.is_empty(), ", ".join(oversized.slice(0, 6)))

	# 16. Partly used items count as full.
	for it: Dictionary in s.main.items.duplicate():
		if str(it["id"]) in ["water_bottle_tainted", "purification_tablets"]:
			s.main.remove(it)
	var dirty := Items.make("water_bottle_tainted")
	dirty["fl"] = 0.05
	s.main.items.append(dirty)
	s.main.add(Items.make("purification_tablets"))
	var pur := Crafting.check(game, Data.recipes_by_id["purify_water_tablets"])
	var part := Items.make("water_bottle")
	part["fl"] = 0.1
	var v_part := Trade.item_value(part, 1)
	var v_full := Trade.item_value(Items.make("water_bottle"), 1)
	_check("16 a nearly empty bottle cannot be purified as a full one", not bool(pur["ok"]), str(pur["missing"]))
	_check("16 a nearly empty bottle is worth less", v_part < v_full * 0.5, "%.1f vs %.1f" % [v_part, v_full])
	s.main.remove(dirty)

	# 17. Hand bags do nothing.
	var duffel := Items.make("duffel_bag")
	s.main.items.append(duffel)
	s.equip_item(duffel)
	_check("17 a hand bag carries things", s.bag() != null and not is_same(s.equip["primary"], duffel),
		"bag %s, in %s" % [s.bag() != null, "primary" if is_same(s.equip["primary"], duffel) else "other"])
	s.unequip("secondary")
	s.unequip("primary")
	for it: Dictionary in s.main.items.duplicate():
		if str(it["id"]) == "duffel_bag":
			s.main.remove(it)

	# 18 and 20. The void and water: walking and zombie lines.
	var w := game.world
	var spot := _open_spot()
	var old_name := w.floor_name_at(spot.x + 2, spot.y)
	w.set_floor(spot.x + 2, spot.y, PocketGen.VOID)
	w._sync_water()
	var on_void := Vector2(spot.x + 2.5, spot.y + 0.5)
	var pushed := game.physics.resolve(on_void, Player.RADIUS).distance_to(on_void)
	_check("18 nobody can stand on the void", pushed > 0.3, "pushed %.2f" % pushed)
	w.set_floor(spot.x + 2, spot.y, "water_0")
	w._sync_water()
	var across := game.physics.walkable_line(Vector2(spot) + Vector2(0.5, 0.5), Vector2(spot.x + 4.5, spot.y + 0.5))
	_check("20 a straight line across water is not walkable", not across)
	w.set_floor(spot.x + 2, spot.y, str(old_name))
	w._sync_water()

	# 19. Zombies steer to tile corners.
	var nav_pt := Vector2(10.5, 20.5)
	var step: Vector2 = game.zombies.call("path_step", nav_pt) if game.zombies.has_method("path_step") else Vector2(-1, -1)
	_check("19 zombies steer to tile centres", step == nav_pt, str(step))

	# 21. Wandering zombies head for (0, 0).
	var bad := 0
	var wanderers := 0
	for i in 60:
		var z: Zombie = game.zombies.spawn_zombie(Vector2(spot) + Vector2(0.5, 0.5))
		if z.state == "wander":
			wanderers += 1
			if z.target.distance_to(z.pos) > 10.0:
				bad += 1
		game.zombies.zombies.erase(z)
	_check("21 new wanderers wander nearby", wanderers > 0 and bad == 0, "%d of %d head far away" % [bad, wanderers])

	# 22. Items with no use.
	var useless: PackedStringArray = []
	var has_uses := ClassDB.class_exists("ItemUses") or ResourceLoader.exists("res://src/systems/item_uses.gd")
	if has_uses:
		var uses: GDScript = load("res://src/systems/item_uses.gd")
		s.main.add(Items.make("lighter"))
		s.main.add(Items.make("battery"))
		s.main.add(Items.make("sewing_kit"))
		for id in ["cigarettes", "town_map", "pen", "noise_maker", "tin_can_alarm"]:
			if (uses.call("options", game, Items.make(id)) as Array).is_empty():
				useless.append(id)
		var torn := Items.make("jeans")
		torn["c"] = 0.4
		if (uses.call("options", game, torn) as Array).is_empty():
			useless.append("sewing_kit")
		var flash := Items.make("flashlight")
		flash["bat"] = 0.0
		if (uses.call("options", game, flash) as Array).is_empty():
			useless.append("battery")
	_check("22 every flagged item has a use", has_uses and useless.is_empty(), ", ".join(useless))

	# 23. Graphics quality does nothing.
	var before_vd := int(Settings.get_value("graphics", "view_distance", 3))
	if Settings.has_method("apply_quality"):
		Settings.call("apply_quality", "low")
	var low_vd := int(Settings.get_value("graphics", "view_distance", 3))
	_check("23 low quality lowers the view distance", low_vd < 3, "view distance %d" % low_vd)
	Settings.set_value("graphics", "view_distance", before_vd)

	# 24. Key conflicts the warning misses.
	var defaults_clean := (Settings.call("binding_conflicts") as Array).is_empty() if Settings.has_method("binding_conflicts") else false
	var tab := InputEventKey.new()
	tab.physical_keycode = KEY_TAB
	Settings.rebind("dodge", tab)
	var found := false
	if Settings.has_method("binding_conflicts"):
		for c: Array in Settings.call("binding_conflicts"):
			if "dodge" in c[1] and "inventory" in c[1]:
				found = true
	_check("24 the default keys have no conflicts", defaults_clean)
	_check("24 Tab on dodge and inventory is reported", found)
	Settings.reset_bindings()


# 8 and 25. The death screen gets the records instead of the run, and a
# death by fire reads "Unknown" (runs last: it ends the game).

# --- Menores (26-44) ---------------------------------------------------------

func _menores() -> void:
	var s := game.survivor
	var spot := _open_spot()
	_place_player(spot)
	await _frames(2)

	# 26. A broken gun still fires.
	var gun := Items.make("pistol_9mm") if Data.items.has("pistol_9mm") else {}
	if not gun.is_empty():
		s.equip["primary"] = gun
		gun["c"] = 0.0
		gun["ammo"] = 5
		game.player._fire_cd = 0.0
		game.player._try_shoot({})
		_check("26 a broken gun does not fire", int(gun["ammo"]) == 5, "ammo %d" % int(gun["ammo"]))
		s.equip["primary"] = {}
	else:
		_check("26 a broken gun does not fire", false, "no pistol item")

	# 27. Respawn counts game time, so sleeping (fast time) counts.
	var zm = game.zombies
	var old_scale: float = game.clock.time_scale
	zm._respawn_t = 0.0
	game.clock.time_scale = 1.0
	zm._respawn(0.0001)
	var slow: float = zm._respawn_t
	zm._respawn_t = 0.0
	game.clock.time_scale = 60.0
	zm._respawn(0.0001)
	var fast: float = zm._respawn_t
	game.clock.time_scale = old_scale
	zm._respawn_t = 0.0
	_check("27 respawn follows fast time", fast > slow * 30.0, "%s vs %s" % [str(fast), str(slow)])

	# 28. Being dragged down with infection off never infects.
	var old_opt = game.options.get("bite_infection", 0.9)
	game.options["bite_infection"] = 0.0
	# Drive the real drag-down path on a stand-in body so the player lives.
	var real_body = s.body
	var infected := false
	for i in 10:
		s.body = BodyHealth.new()
		s.body.inflict("neck", "bite", 1.0, 30.0, float(game.options.get("bite_infection", 0.9)))
		infected = infected or s.body.infected or s.body.zombie_infection > 0.0
	s.body = real_body
	var src28 := FileAccess.get_file_as_string("res://src/systems/combat.gd")
	_check("28 drag-down uses the infection option", not infected and src28.count("\"bite\", 1.0, 30.0, 0.9") == 0)
	game.options["bite_infection"] = old_opt

	# 29. Indoors, the air temperature is what the caller says (no hidden 20 °C).
	var sv := Survival.new()
	sv.body_temp = 37.0
	for i in 40:
		sv.update(0.5, {"activity": "idle", "indoors": true, "air_temp": -5.0, "insulation": 0.0, "wind_protect": 1.0})
	_check("29 a cold house without power is cold", sv.body_temp < 36.5, "body %.2f °C" % sv.body_temp)

	# 30. The builder kit does not start overloaded.
	var real_sv = game.survivor
	var fresh := Survivor.new()
	fresh.setup(real_sv.profile.duplicate(true)) if fresh.has_method("setup") else null
	game.survivor = fresh
	game._start_kit("builder")
	var cw := fresh.carried_weight()
	var lim := fresh.carry_limit()
	game.survivor = real_sv
	_check("30 the builder kit is not overloaded", cw <= lim, "%.1f of %.1f kg (player limit %.1f)" % [cw, lim, real_sv.carry_limit()])

	# 31. A bed rests better than a sofa.
	var a := Survival.new()
	var b := Survival.new()
	a.sleepiness = 80.0
	b.sleepiness = 80.0
	for i in 4:
		a.update(0.5, {"activity": "sleep", "sleeping": true, "indoors": true, "air_temp": 20.0, "sleep_quality": 1.0})
		b.update(0.5, {"activity": "sleep", "sleeping": true, "indoors": true, "air_temp": 20.0, "sleep_quality": 0.5})
	_check("31 bed and sofa differ", a.sleepiness < b.sleepiness - 1.0, "%.1f vs %.1f" % [a.sleepiness, b.sleepiness])

	# 32. Weak disinfectant does not count as full disinfection.
	var bh := BodyHealth.new()
	bh.inflict("arm_l", "scratch", 1.0, 0.0, 0.0)
	var ok32 = bh.callv("disinfect", ["arm_l", 0, 0.3])
	var w32: Array = bh.wounds.get("arm_l", [])
	var flagged := not w32.is_empty() and bool(w32[0].get("disinf", false))
	_check("32 herbs do not fully disinfect", not flagged, "ok %s" % str(ok32))

	# 33. Unopened multi-use food stacks.
	var m1 := Items.make("crackers")
	var m2 := Items.make("crackers")
	_check("33 unopened multi-use items stack", Items.can_stack(m1, m2))

	# 34. A fresh battery shows 100 %, not 800 %.
	var torch := Items.make("flashlight") if Data.items.has("flashlight") else {}
	var tip := game.windows._item_tooltip(torch) if not torch.is_empty() else ""
	_check("34 battery shows a real percentage", tip.find("800") < 0 and tip.find("100") >= 0, tip.replace("\n", " | "))

	# 36. Half an item weighs half.
	var full := Items.make("chips")
	var half := Items.make("chips")
	half["half"] = true
	_check("36 half an item weighs half", Items.weight(half) < Items.weight(full) * 0.75, "%.3f vs %.3f" % [Items.weight(half), Items.weight(full)])

	# 37. A dead crop stays dead after a long absence.
	var crop_obj := {"crop": {"id": "potato", "age": 1.0, "stage": 0, "health": 0.0, "water": 0.0}}
	Farming.catch_up([crop_obj], 500.0)
	_check("37 a dead crop does not regrow", float(crop_obj["crop"]["age"]) == 1.0, str(crop_obj["crop"]))

	# 35. A recipe whose inputs vanish mid-craft costs nothing.
	var r35: Dictionary = {}
	for r: Dictionary in Data.recipes:
		var ins: Array = r.get("inputs", [])
		if r.get("station", "") == "" and r.get("tools", []).is_empty() and ins.size() >= 2 \
				and ins.all(func(e: Dictionary) -> bool: return e.has("id")) and r.get("skills", {}).values().all(func(v) -> bool: return int(v) == 0):
			r35 = r
			break
	if not r35.is_empty():
		for e in r35.get("inputs", []):
			if e.has("id"):
				s.main.add(Items.make(str(e["id"]), int(e.get("count", 1))))
		var first: Dictionary = r35["inputs"][0]
		Crafting.craft(game, r35)
		s.consume(str(first["id"]), s.count_item(str(first["id"])))
		var before := 0
		for e in r35.get("inputs", []):
			if e.has("id") and str(e["id"]) != str(first["id"]):
				before += s.count_item(str(e["id"]))
		await _finish_action()
		var after := 0
		for e in r35.get("inputs", []):
			if e.has("id") and str(e["id"]) != str(first["id"]):
				after += s.count_item(str(e["id"]))
		_check("35 a failed craft costs nothing", after == before, "%s: %d -> %d" % [str(r35.get("id", "")), before, after])
	else:
		_check("35 a failed craft costs nothing", false, "no simple recipe")

	# 38/39. A placed generator blocks zombies; taking it back keeps the fuel.
	var gt := spot + Vector2i(2, 0)
	var gen := Items.make("generator")
	gen["fl"] = 7.5
	s.main.add(gen)
	game.placing = {"bid": "", "prop": "generator", "rot": 0, "item": gen}
	BuildSystem.confirm(game, Vector2(gt) + Vector2(0.5, 0.5))
	await _finish_action()
	var goid := -1
	for oid in game.world.objects:
		var o: Dictionary = game.world.objects[oid]
		if str(o.get("type", "")) == "generator_placed" and int(o["x"]) == gt.x and int(o["y"]) == gt.y:
			goid = oid
	game.nav.flush()
	_check("38 a placed generator blocks zombies", goid >= 0 and not game.nav._walkable(gt.x, gt.y), "oid %d" % goid)
	if goid >= 0:
		s.main.add(Items.make("hammer"))
		BuildSystem.dismantle(game, goid)
		await _finish_action()
		var fl := -1.0
		for it: Dictionary in game.world.ground_items(gt.x, gt.y):
			if str(it["id"]) == "generator":
				fl = float(it.get("fl", 0.0))
		_check("39 dismantling keeps the fuel", is_equal_approx(fl, 7.5), "fuel %.1f" % fl)
	else:
		_check("39 dismantling keeps the fuel", false, "not placed")

	# 41. Changing language updates open window titles.
	_check("41 windows can refresh their texts", game.windows.has_method("refresh_labels"))

	# 42. The tutorial names controller buttons on a controller.
	var was := Pad.using_pad
	Pad.using_pad = true
	var key := str(game.hud.call("_tut_key", "interact"))
	Pad.using_pad = was
	var kb := OS.get_keycode_string(InputMap.action_get_events("interact")[0].physical_keycode) if not InputMap.action_get_events("interact").is_empty() else "E"
	_check("42 tutorial shows pad buttons", key != "" and key != kb and key != "E", key)

	# 43. No "saved" message when nothing was saved.
	var got := []
	var cb := func(t: String, _k: String) -> void: got.append(t)
	game.world_message.connect(cb)
	game._dead = true
	game.open_pad_menu()
	var pressed := false
	for c in game.windows._ctx_box.get_children():
		if c is Button and (c as Button).text == Data.t("action.quick_save"):
			(c as Button).pressed.emit()
			pressed = true
	game._dead = false
	game.world_message.disconnect(cb)
	_check("43 no 'saved' when nothing was saved", pressed and not got.has(Data.t("msg_saved")), str(got))

	# 44. Every empty equipment slot has its own short label.
	var shorts := {}
	for sl in ["primary", "secondary", "back", "head", "torso", "torso_outer", "legs", "feet", "hands"]:
		shorts[Data.t("slot_short_" + sl)] = true
	_check("44 slot labels are unique", shorts.size() == 9, str(shorts.keys()))


func _death() -> void:
	_reset_needs()
	game._die("burn")
	var lr: Dictionary = Router.last_run
	_check("08 the death screen gets the run", lr.has("days") and lr.has("kills"), str(lr.keys()))
	_check("25 a death by fire says fire", str(lr.get("cause", "")) == "fire", str(lr.get("cause", "")))


# --- Housekeeping --------------------------------------------------------------

func _backup_user_files() -> void:
	_records = FileAccess.get_file_as_string("user://records.json") if FileAccess.file_exists("user://records.json") else ""
	_platform = FileAccess.get_file_as_string("user://platform.json") if FileAccess.file_exists("user://platform.json") else ""
	_settings = FileAccess.get_file_as_string(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else ""
	_slots_before = _slots()


func _slots() -> PackedStringArray:
	var d := DirAccess.open("user://saves")
	return d.get_directories() if d else PackedStringArray()


func _restore_user_files() -> void:
	for p: Array in [["user://records.json", _records], ["user://platform.json", _platform], [Settings.PATH, _settings]]:
		if str(p[1]) == "":
			if FileAccess.file_exists(str(p[0])):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(str(p[0])))
		else:
			var f := FileAccess.open(str(p[0]), FileAccess.WRITE)
			f.store_string(str(p[1]))
	for sl in _slots():
		if not sl in _slots_before:
			SaveManager.delete_slot(sl)


func _finish() -> void:
	get_tree().paused = false
	print("BUGFIX: %d passed, %d failed" % [passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)
