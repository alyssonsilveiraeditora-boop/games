extends Node
## Body of the headless smoke test (see smoke_run.gd). Lives in a Node so it
## compiles after the autoload singletons exist.

const SEED := 12345

var checks: Array = []
var game: GameSession


func _ready() -> void:
	await get_tree().process_frame
	await _run()


func _check(name: String, ok: bool, detail: String = "") -> void:
	checks.append([name, ok, detail])
	print(("PASS " if ok else "FAIL ") + name + ("" if detail == "" else "  (" + detail + ")"))


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var mode: Dictionary = Data.modes.get("survivor", {})
	Router.pending_world = {"mode": "survivor", "options": (mode.get("options", {}) as Dictionary).duplicate(true), "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	_check("data loaded", Data.load_errors.is_empty(), ", ".join(Data.load_errors))
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(5)
	game = get_tree().current_scene as GameSession
	_check("game scene running", game != null)
	if game == null:
		_finish()
		return
	print("  world %dx%d, buildings %d, zombies %d, boot %d ms" % [game.world.w, game.world.h,
		game.world.buildings.size(), game.zombies.zombies.size() if "zombies" in game.zombies else -1, Time.get_ticks_msec() - t0])
	_check("world has buildings", game.world.buildings.size() >= 6, str(game.world.buildings.size()))
	var start := game.player.world_pos
	# Walk right for ~1.5 s.
	Input.action_press("move_right")
	await get_tree().create_timer(1.0).timeout
	Input.action_release("move_right")
	var moved := game.player.world_pos.distance_to(start)
	_check("player moves with input", moved > 0.5, "%.2f tiles" % moved)
	_check("clock advances", game.clock.hours > 0.0, "%.3f h" % game.clock.hours)

	# Inventory window: open, put an item on the ground, pick it back up.
	game.windows.toggle("inventory")
	await _frames(2)
	_check("inventory window opens", game.windows.blocks_input())
	var s := game.survivor
	var before := s.main.items.size()
	_check("starting items present", before > 0, str(before))
	if before > 0:
		var it: Dictionary = s.main.items[0]
		var pt := game.player.tile()
		var ok_drop := game.windows._move(it, {"k": "main"}, {"k": "ground", "x": pt.x, "y": pt.y})
		_check("drop item to ground", ok_drop and game.world.ground_items(pt.x, pt.y).has(it))
		var ok_take := game.windows._take(it, {"k": "ground", "x": pt.x, "y": pt.y})
		_check("pick item up again", ok_take and s.main.items.has(it))
	game.windows.close_all()
	await _frames(2)
	_check("windows close", not game.windows.blocks_input())

	# Open a real container and loot it.
	var cont_oid := -1
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if o.has("cont") and o["cont"] is Dictionary and str(o.get("type", "")) in ["fridge", "shelf", "cupboard", "counter", "dresser", "wardrobe", "store_shelf"]:
			cont_oid = oid
			break
	_check("found a container", cont_oid >= 0)
	if cont_oid >= 0:
		var o2: Dictionary = game.world.objects[cont_oid]
		game.player.world_pos = Vector2(float(o2["x"]) + 0.5, float(o2["y"]) + 1.5)
		game.player.sync()
		game.interactions.open_object_container(cont_oid)
		await _frames(2)
		var cont: Dictionary = o2["cont"]
		_check("container generated loot", bool(cont.get("gen", false)), "%d items" % (cont.get("items", []) as Array).size())
		var n_before := s.main.items.size() + (s.bag().items.size() if s.bag() else 0)
		game.windows._take_all()
		var n_after := s.main.items.size() + (s.bag().items.size() if s.bag() else 0)
		_check("take all moves items", (cont.get("items", []) as Array).is_empty() or n_after > n_before, "%d -> %d" % [n_before, n_after])
		game.windows.close_all()

	# Eat: hunger goes down after the timed action. Isolated: back home, no
	# zombies nearby (an attack correctly interrupts eating).
	game.player.world_pos = start
	game.player.sync()
	game.zombies.despawn_within(start, 25.0)
	s.survival.hunger = 60.0
	var food := Items.make("chips", 1, game.clock.hours)
	s.give(food)
	var finished: Array = []
	game.player.action_finished.connect(func(label: String, ok: bool) -> void: finished.append([label, ok, game.player.state]))
	var hp_before := game.survivor.body.health
	game.interactions.eat(food, 1.0)
	var st_after := game.player.state
	await get_tree().create_timer(1.0).timeout
	# Timed actions run on real seconds (3.5 s for a full portion).
	await get_tree().create_timer(4.5).timeout
	_check("eating reduces hunger", s.survival.hunger < 60.0, "%.1f; state after eat=%s; finished=%s; hp %.1f->%.1f; zombies near=%d" % [
		s.survival.hunger, st_after, str(finished), hp_before, game.survivor.body.health, game.zombies.query(game.player.world_pos, 3.0).size()])

	# Combat: spawn a zombie next to the player and hit it until it dies.
	var zp := game.player.world_pos + Vector2(0.8, 0.0)
	var z: Zombie = game.zombies.spawn_zombie(zp, "civilian")
	_check("zombie spawned", z != null)
	if z:
		var bat := Items.make("baseball_bat", 1, game.clock.hours)
		if Data.items.has("baseball_bat"):
			s.give(bat)
			s.equip_item(bat, "primary")
		var killed := false
		for i in 12:
			game.zombies.damage(z, 3.0, game.player.world_pos, 0.0, "baseball_bat")
			if z.hp <= 0.0:
				killed = true
				break
		_check("zombie can be killed", killed, "kills=%d" % int(s.stats.get("kills", 0)))
	await _frames(30)

	# Fire: a building fire starts, burns out and leaves ash.
	game.rng.seed = 4242
	var far_bid := 0
	for bd: Dictionary in game.world.buildings:
		var r: Array = bd["rect"]
		var c := Vector2(float(r[0]) + float(r[2]) * 0.5, float(r[1]) + float(r[3]) * 0.5)
		if c.distance_to(game.player.world_pos) > 30.0:
			far_bid = int(bd["id"])
			break
	var lit := game.fires.ignite_building(far_bid)
	_check("building fire ignites", lit and game.fires.count() > 0, "bid %d, %d tiles" % [far_bid, game.fires.count()])
	var first_tile := -1
	for k: int in game.world.fires.keys():
		first_tile = k
		break
	var peak := game.fires.count()
	for i in 12:
		game.fires.update_world(0.5)
		peak = maxi(peak, game.fires.count())
	_check("fire spreads", peak > 1, "peak %d tiles" % peak)
	for i in 80:
		game.fires.update_world(1.0)
	var fx := first_tile % game.world.w
	var fy := first_tile / game.world.w
	_check("fire burns out", not game.fires.is_burning(fx, fy), "%d still burning" % game.fires.count())
	_check("burnt floor becomes ash", game.world.floor_name_at(fx, fy) == FireSystem.ASH_FLOOR, game.world.floor_name_at(fx, fy))
	game.world.fires.clear()

	# Fishing: stand next to water with a rod and cast.
	var water := Vector2i(-1, -1)
	for y in range(2, game.world.h - 2):
		for x in range(2, game.world.w - 2):
			if game.world.is_water(x, y) and not game.world.is_water(x, y + 1) and game.world.can_step(x, y + 2, 0, -1):
				water = Vector2i(x, y)
				break
		if water.x >= 0:
			break
	_check("map has fishable water", water.x >= 0)
	if water.x >= 0:
		game.player.world_pos = Vector2(water.x + 0.5, water.y + 1.5)
		game.player.sync()
		var rod := Items.make("fishing_rod", 1, game.clock.hours)
		s.give(rod)
		var opts: Array = game.interactions.options_for({"type": "water", "x": water.x, "y": water.y})
		_check("water offers fishing", opts.size() == 1 and not bool((opts[0] as Dictionary).get("disabled", false)))
		game.clock.day_length_minutes = 15.0
		var xp_before := float(s.skills.data["fishing"]["xp"]) + s.skills.level("fishing") * 1000.0
		Fishing.cast(game, water)
		await get_tree().create_timer(2.5).timeout
		var xp_after := float(s.skills.data["fishing"]["xp"]) + s.skills.level("fishing") * 1000.0
		_check("casting trains fishing", xp_after > xp_before, "%.1f -> %.1f" % [xp_before, xp_after])
		game.clock.day_length_minutes = float(game.options.get("day_length_minutes", 60.0))

	# Survival keeps ticking without errors for a few seconds of game time.
	await _frames(240)
	_check("player alive after smoke run", game.player.state != "dead", game.player.state)

	# Save, then load into a fresh session.
	var saved := game.save()
	_check("save succeeds", saved, game.slot)
	var slot := game.slot
	var hours := game.clock.hours
	var world_size := Vector2i(game.world.w, game.world.h)
	var n_buildings := game.world.buildings.size()
	var n_objects := game.world.objects.size()
	Router.pending_load_slot = slot
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(5)
	game = get_tree().current_scene as GameSession
	_check("load restores session", game != null and absf(game.clock.hours - hours) < 0.5, "%.2f vs %.2f" % [game.clock.hours if game else -1.0, hours])
	if game:
		_check("load restores world", Vector2i(game.world.w, game.world.h) == world_size
			and game.world.buildings.size() == n_buildings and game.world.objects.size() == n_objects,
			"%dx%d, %d buildings, %d objects" % [game.world.w, game.world.h, game.world.buildings.size(), game.world.objects.size()])
	await _frames(60)
	_check("loaded session runs", game != null and game.player.state != "dead")
	SaveManager.delete_slot(slot)
	_finish()


func _finish() -> void:
	var failed := 0
	for c: Array in checks:
		if not bool(c[1]):
			failed += 1
	print("smoke_run: %d checks, %d failed" % [checks.size(), failed])
	get_tree().quit(1 if failed > 0 else 0)
