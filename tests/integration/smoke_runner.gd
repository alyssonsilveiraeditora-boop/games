extends Node
## Body of the headless smoke test (see smoke_run.gd). Lives in a Node so it
## compiles after the autoload singletons exist.

const SEED := 12345

var checks: Array = []
var game: GameSession


func _ready() -> void:
	await get_tree().process_frame
	await _run()


## Lowest bottom edge of any visible leaf widget under [param root].
func _content_bottom(root: Control) -> float:
	var bottom := root.get_global_rect().position.y
	for c: Node in root.find_children("*", "Control", true, false):
		var cc := c as Control
		if cc.is_visible_in_tree() and cc.get_child_count() == 0 and not (cc is ScrollBar) \
				and not (cc is Container) and cc.size.y > 0.0:
			var end := cc.get_global_rect().end.y
			# A list counts down to its last row, not its own (maybe tall) box.
			if cc is ItemList and (cc as ItemList).item_count > 0:
				var il := cc as ItemList
				end = minf(end, cc.global_position.y + il.get_item_rect(il.item_count - 1).end.y
					+ il.get_theme_stylebox(&"panel").get_minimum_size().y)
			bottom = maxf(bottom, end)
	return bottom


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
	_check("world is sectored and huge", game.world.w == WorldData.SIZE and game.world.sectors.size() >= 9,
		"%d tiles wide, %d sectors loaded" % [game.world.w, game.world.sectors.size()])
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

	# Item catalog: its key opens it with every item listed; typing in the
	# search stops the character walking; a pinned recipe shows on the HUD.
	var key_ev := InputEventAction.new()
	key_ev.action = "catalog"
	key_ev.pressed = true
	Input.parse_input_event(key_ev)
	await _frames(3)
	var cat_win: Control = game.windows._wins["catalog"]
	_check("catalog opens with its key", cat_win.visible)
	game.windows.open_catalog("plank")
	await _frames(2)
	var lists := cat_win.find_children("*", "ItemList", true, false)
	_check("catalog lists every item", lists.size() == 1 and (lists[0] as ItemList).item_count == Catalog.search("").size(),
		"%d lists" % lists.size())
	var edits := cat_win.find_children("*", "LineEdit", true, false)
	if not edits.is_empty():
		(edits[0] as LineEdit).grab_focus()
		await _frames(1)
		_check("no walking while typing a search", not game.windows.allows_movement())
		(edits[0] as LineEdit).release_focus()
	s.pinned = "r:" + str((Catalog.sources("plank")[0] as Dictionary)["id"])
	await get_tree().create_timer(0.4).timeout
	_check("pinned recipe shows on the HUD", game.hud.goal_panel.visible, s.pinned)
	s.pinned = ""
	game.windows.close_all()
	await _frames(2)

	# Windows end right under their content (the player's report: a tall
	# empty band under the Health list). Measured as the gap between the
	# lowest visible widget and the window's bottom edge.
	for wn: String in ["health", "inventory", "skills", "journal"]:
		game.windows.open_window(wn)
		await _frames(4)
		var w: Control = game.windows._wins[wn]
		var gap := w.get_global_rect().end.y - _content_bottom(w)
		_check("%s window has no empty band at the bottom" % wn, gap < 40.0 and w.modulate.a == 1.0,
			"%.0f px under the content" % gap)
		game.windows.close_all()
		await _frames(2)
	game.pause_menu.visible = true
	game.pause_menu._on_settings()
	await _frames(4)
	var sps := game.pause_menu.find_children("*", "SettingsPanel", true, false)
	if sps.is_empty():
		_check("settings panel opens from the pause menu", false)
	else:
		var sp := sps[0] as SettingsPanel
		sp.show_tab(0)
		await _frames(4)
		var tabs: TabContainer = sp.find_children("*", "TabContainer", true, false)[0]
		var sgap := tabs.get_global_rect().end.y - _content_bottom(tabs)
		_check("settings ends under the Display tab content", sgap < 40.0, "%.0f px under the content" % sgap)
		sp.close()
	game.pause_menu.visible = false
	await _frames(2)

	# Controller: the left stick walks; Y opens the inventory and the stick
	# then drives the cursor instead of the character; B closes it; D-pad
	# right equips the next weapon on the hotbar, skipping food; L3 toggles
	# sneaking; Back opens the menu of windows.
	# Walk back left, the way the first walk came (the right may be a wall).
	var pad_start := game.player.world_pos
	_pad_axis(JOY_AXIS_LEFT_X, -1.0)
	await get_tree().create_timer(0.6).timeout
	_pad_axis(JOY_AXIS_LEFT_X, 0.0)
	_check("controller stick walks", Pad.using_pad and game.player.world_pos.distance_to(pad_start) > 0.3,
		"%.2f tiles, using_pad=%s" % [game.player.world_pos.distance_to(pad_start), Pad.using_pad])
	await _pad_button(JOY_BUTTON_Y)
	await _frames(3)
	var inv_win: Control = game.windows._wins["inventory"]
	_check("controller Y opens the inventory with a cursor", inv_win.visible and Pad.cursor_active)
	var still := game.player.world_pos
	_pad_axis(JOY_AXIS_LEFT_X, 1.0)
	await get_tree().create_timer(0.3).timeout
	_pad_axis(JOY_AXIS_LEFT_X, 0.0)
	_check("in menus the stick moves the cursor, not the character", game.player.world_pos.distance_to(still) < 0.05,
		"%.2f tiles" % game.player.world_pos.distance_to(still))
	await _pad_button(JOY_BUTTON_B)
	await _frames(3)
	_check("controller B closes the window", not game.windows.blocks_input() and not Pad.cursor_active)
	var bat_p := Items.make("baseball_bat", 1, game.clock.hours)
	s.main.add(bat_p)
	s.main.add(Items.make("chips", 1, game.clock.hours))
	var old_bar := s.hotbar.duplicate()
	s.hotbar = ["chips", "", "baseball_bat", "", "", "", "", "", ""]
	s.unequip("primary")
	await _pad_button(JOY_BUTTON_DPAD_RIGHT)
	await _frames(3)
	var eq: Dictionary = s.equip["primary"]
	_check("D-pad right equips the next hotbar weapon, skipping food", not eq.is_empty() and str(eq["id"]) == "baseball_bat"
		and s.main.items.any(func(x: Dictionary) -> bool: return str(x["id"]) == "chips"), str(eq.get("id", "")))
	s.unequip("primary")
	s.hotbar = old_bar
	await _pad_button(JOY_BUTTON_LEFT_STICK)
	await _frames(3)
	_check("L3 toggles sneaking", game.player.sneaking)
	await _pad_button(JOY_BUTTON_LEFT_STICK)
	await _frames(3)
	_check("L3 again stops sneaking", not game.player.sneaking)
	await _pad_button(JOY_BUTTON_BACK)
	await _frames(3)
	_check("Back opens the controller menu", game.windows._ctx.visible and game.windows._ctx_box.get_child_count() >= 9,
		"%d entries" % game.windows._ctx_box.get_child_count())
	game.windows.close_all()
	await _frames(2)
	Pad._set_using(false)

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
	# give() may merge it into a held stack: eat what is actually held.
	for held: Dictionary in s.main.items:
		if str(held["id"]) == "chips":
			food = held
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
	# The town lake lies in the south-east sector of the town; load it first.
	var lake := Vector2(WorldData.TOWN_SECTOR * WorldData.SECTOR) + Vector2(152, 150)
	game.player.world_pos = lake
	game.player.sync()
	game.streamer.ensure_around(lake)
	var water := _find_water()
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

	# Gathering (v0.4): fell a tree with an axe next to the player. Timed jobs
	# run game time faster (craft.time_scale), so the clock must move by about
	# the job's length (regression: the action time scale was never applied).
	game.zombies.despawn_within(game.player.world_pos, 20.0)
	var pt0 := game.player.tile()
	var spot := Vector2i(-1, -1)
	for r in range(1, 12):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := pt0 + Vector2i(dx, dy)
				if spot.x < 0 and game.world.walkable(c.x, c.y) and game.world.walkable(c.x - 1, c.y) \
						and (game.world.obj_at.get(game.world.idx(c.x, c.y), []) as Array).is_empty() \
						and game.world.can_step(c.x - 1, c.y, 1, 0):
					spot = c
	_check("found a spot for a tree", spot.x >= 0)
	if spot.x >= 0:
		var tree := game.world.add_object({"type": "tree_pine", "x": spot.x, "y": spot.y})
		game.player.world_pos = Vector2(spot.x - 0.5, spot.y + 0.5)
		game.player.sync()
		s.give(Items.make("axe", 1, game.clock.hours))
		var opts: Array = game.interactions.options_for({"type": "object", "oid": tree})
		var labels := []
		for o: Dictionary in opts:
			labels.append(str(o["label"]))
		_check("tree offers chopping", Data.t("act_chop_tree") in labels, ", ".join(PackedStringArray(labels)))
		game.clock.day_length_minutes = 15.0
		var h0 := game.clock.hours
		var logs0 := s.count_item("log") + _ground_count(spot, "log")
		Gathering.chop(game, tree)
		var waited := 0.0
		while game.player.state == "action" and waited < 15.0:
			await get_tree().create_timer(0.25).timeout
			waited += 0.25
		var job_h := Gathering.job_hours(float(Data.bal("gather.chop_minutes", 50.0)), "axe", s.skills.level("strength"))
		var stump := false
		for oid in game.world.obj_at.get(game.world.idx(spot.x, spot.y), []):
			stump = stump or str(game.world.objects[oid]["type"]) == "tree_stump"
		var logs1 := s.count_item("log") + _ground_count(game.player.tile(), "log")
		_check("chopping fells the tree into a stump and logs", stump and not game.world.objects.has(tree) and logs1 > logs0,
			"stump=%s logs %d -> %d" % [stump, logs0, logs1])
		_check("timed jobs speed up game time", game.clock.hours - h0 >= job_h * 0.8,
			"%.2f h passed for a %.2f h job (%.1f s real)" % [game.clock.hours - h0, job_h, waited])
		game.clock.day_length_minutes = float(game.options.get("day_length_minutes", 60.0))

	# HUD body (v0.7): treat a scratch with an adhesive strip and a bite with
	# a bandage through the real item use; the HUD body shows each on its part.
	var bh := s.body
	bh.inflict("hand_r", "scratch", 0.2, 0.5)
	bh.inflict("arm_l", "bite", 0.5, 0.5)
	s.main.add(Items.make("adhesive_bandage", 2))
	s.main.add(Items.make("bandage", 1))
	game.interactions.use_medical(s.main.find("adhesive_bandage"), "arm_l")
	_check("an adhesive strip is refused on a bite", game.player.state != "action" and
		int(bh.wounds["arm_l"][0].get("bandage", 0)) == 0)
	for pair: Array in [["adhesive_bandage", "hand_r"], ["bandage", "arm_l"]]:
		game.interactions.use_medical(s.main.find(str(pair[0])), str(pair[1]))
		var w8 := 0.0
		while game.player.state == "action" and w8 < 10.0:
			await get_tree().create_timer(0.1).timeout
			w8 += 0.1
	_check("the strip went on the right hand", str(bh.wounds["hand_r"][0].get("band_kind", "")) == "adhesive",
		str(bh.wounds["hand_r"]))
	_check("the bandage went on the left arm", str(bh.wounds["arm_l"][0].get("band_kind", "")) == "gauze",
		str(bh.wounds["arm_l"]))
	_check("one strip was used", s.main.count_of("adhesive_bandage") == 1, str(s.main.count_of("adhesive_bandage")))
	await _frames(30)
	var hud_lines: PackedStringArray = []
	for l in game.hud.body_lines.get_children():
		hud_lines.append((l as Label).text)
	_check("the HUD lists both dressed parts", hud_lines.size() >= 2 and
		BodyDiagram.part_line("hand_r", bh.wounds["hand_r"]) in hud_lines and
		BodyDiagram.part_line("arm_l", bh.wounds["arm_l"]) in hud_lines, " | ".join(hud_lines))
	_check("the HUD body is drawn bottom-right", game.hud.body_view.is_visible_in_tree() and
		game.hud.body_view.get_global_rect().end.x > get_viewport().get_visible_rect().size.x * 0.85,
		str(game.hud.body_view.get_global_rect()))
	bh.reset()

	# Own base (v0.4): through the real placement flow, build a log wall and a
	# plank roof against it, then stand under the roof: that tile must count
	# as indoors (shelter) and be part of a player base.
	var site := _open_site(game.player.tile(), 1)
	_check("found open ground for a base", site.x >= 0)
	if site.x >= 0:
		game.player.world_pos = Vector2(site.x + 0.5, site.y + 1.5)
		game.player.sync()
		game.zombies.despawn_within(game.player.world_pos, 25.0)
		s.skills.set_level("carpentry", 2)
		for id: String in ["hammer", "axe"]:
			if not s.has_tag(id):
				s.main.add(Items.make(id, 1, game.clock.hours))
		s.consume("log", s.count_item("log"))
		# Added straight to the main inventory: carrying limits are not under test here.
		for pair: Array in [["log", 3], ["plank", 2], ["nails", 4]]:
			s.main.add(Items.make(str(pair[0]), int(pair[1]), game.clock.hours))
		game.clock.day_length_minutes = 5.0
		BuildSystem.begin_place(game, "wall_log")
		# Mouse just inside the north edge of the site tile.
		BuildSystem.confirm(game, Vector2(site.x + 0.5, site.y + 0.08))
		var waited2 := 0.0
		while game.player.state == "action" and waited2 < 10.0:
			await get_tree().create_timer(0.25).timeout
			waited2 += 0.25
		var wall_ok := game.world.edge_material(WorldData.Side.N, site.x, site.y) == "log_built"
		_check("log wall built through placement", wall_ok and s.count_item("log") == 0,
			"edge=%s logs left=%d" % [game.world.edge_material(WorldData.Side.N, site.x, site.y), s.count_item("log")])
		BuildSystem.begin_place(game, "roof_wood")
		BuildSystem.confirm(game, Vector2(site.x + 0.5, site.y + 0.5))
		waited2 = 0.0
		while game.player.state == "action" and waited2 < 10.0:
			await get_tree().create_timer(0.25).timeout
			waited2 += 0.25
		var bid := game.world.building_at(site.x, site.y)
		_check("roof built and tile joined a player base", game.world.roof_at(site.x, site.y) != 0
			and BuildSystem.is_player_building(game.world, bid), "roof=%d bid=%d" % [game.world.roof_at(site.x, site.y), bid])
		game.player.world_pos = Vector2(site.x + 0.5, site.y + 0.5)
		game.player.sync()
		# The renderer re-checks which building the player is in every 0.1 s.
		await get_tree().create_timer(0.5).timeout
		var pt2 := game.player.tile()
		_check("standing under your own roof counts as indoors",
			game.world.building_at(pt2.x, pt2.y) != 0 and game.world.roof_at(pt2.x, pt2.y) != 0 and game.renderer.player_building() == bid,
			"renderer bid %d" % game.renderer.player_building())
		var t_opts: Array = game.interactions.options_for({"type": "edge", "side": WorldData.Side.N, "x": site.x, "y": site.y})
		var has_dis := false
		for o: Dictionary in t_opts:
			has_dis = has_dis or (bool(o.get("menu", false)) and str(o["label"]) == Data.t("act_dismantle_wall"))
		_check("built wall offers dismantling through the menu", has_dis)
		game.clock.day_length_minutes = float(game.options.get("day_length_minutes", 60.0))

	# Safe-zone survivors: go to the west zone, talk, trade, run a mission.
	var trader := game.npcs.get_npc("z0_trader")
	_check("safe zones have survivors", game.npcs.npcs.size() == 2 * Data.npcs["role_order"].size() and not trader.is_empty(),
		str(game.npcs.npcs.size()))
	if not trader.is_empty():
		var hs := Vector2i(int(trader["home"][0]), int(trader["home"][1]))
		var hc := Vector2((hs.x + 0.5) * WorldData.SECTOR, (hs.y + 0.5) * WorldData.SECTOR)
		game.player.world_pos = hc
		game.player.sync()
		game.streamer.ensure_around(hc)
		await _frames(45)
		var tp := NpcSystem.pos_of(trader)
		_check("survivor takes a spot in its zone", WorldData.sector_key(int(tp.x), int(tp.y)) == hs
			and game.world.walkable(int(tp.x), int(tp.y)), "%s in %s" % [tp, hs])
		game.player.world_pos = game.npcs.push_out(tp + Vector2(0.0, 1.0), 0.3)
		game.player.sync()
		await _frames(20)
		_check("survivor is drawn next to the player", game.npcs._nodes.has("z0_trader"))
		var talk: Callable
		for tg: Dictionary in game.interactions.targets(tp):
			if str(tg.get("type", "")) == "npc" and str(tg.get("id", "")) == "z0_trader":
				var ops := game.interactions.options_for(tg)
				if not ops.is_empty():
					talk = (ops[0] as Dictionary)["fn"]
		_check("survivor offers to talk", talk.is_valid())
		if talk.is_valid():
			talk.call()
		await _frames(2)
		var npc_win: Control = game.windows._wins["npc"]
		_check("talking opens the trade window", npc_win.visible and (game.windows._bodies["npc"] as Control).get_child_count() > 0
			and not (trader["stock"] as Array).is_empty(), "%d stock stacks" % (trader["stock"] as Array).size())
		# Trade: take one unit of the first stock item, pay with trauma kits.
		game.npcs.ensure_stock(trader)
		var want: Dictionary = trader["stock"][0] if not (trader["stock"] as Array).is_empty() else {"id": "none"}
		var want_id := str(want["id"])
		var have_before := s.count_item(want_id)
		var take := [{"it": want, "n": 1}]
		# Lines point at the stacks the player really holds (the inventory
		# stores copies), exactly as the trade window builds them.
		s.give(Items.make("trauma_kit", 3, game.clock.hours))
		var give: Array = []
		for it: Dictionary in game.npcs.player_goods():
			if str(it["id"]) == "trauma_kit" and give.is_empty():
				give.append({"it": it, "n": 0})
		while not give.is_empty() and not Trade.is_fair(give, take) and int(give[0]["n"]) < int(give[0]["it"].get("n", 1)):
			give[0]["n"] = int(give[0]["n"]) + 1
		var unfair := game.npcs.trade(trader, [], take)
		var traded := game.npcs.trade(trader, give, take)
		_check("a fair trade swaps items, an unfair one is refused", not unfair and traded
			and s.count_item(want_id) == have_before + 1 and int(s.stats.get("trades", 0)) == 1,
			"%s: %d -> %d, unfair=%s traded=%s, %d vs %d points" % [want_id, have_before, s.count_item(want_id),
			unfair, traded, Trade.give_total(give), Trade.take_total(take)])
		# Mission: whatever the trader asks for, do it and hand it in.
		trader["next_mission"] = 0.0
		game.npcs.ensure_mission(trader)
		var m: Dictionary = trader["mission"]
		game.npcs.accept_mission(trader)
		match str(m.get("type", "")):
			"fetch":
				s.give(Items.make(str(m["id"]), int(m["n"]), game.clock.hours))
			"kill":
				s.stats["kills"] = int(s.stats.get("kills", 0)) + int(m["n"])
			"visit":
				NpcMissions.note_building(m, str(m["btype"]))
		var reward: Array = m.get("reward", [])
		var r_id := str((reward[0] as Dictionary)["id"]) if not reward.is_empty() else ""
		var r_before := s.count_item(r_id) if r_id != "" else 0
		var handed := game.npcs.complete_mission(trader)
		_check("a finished mission pays its reward", handed and int(trader["done"]) == 1 and trader["mission"].is_empty()
			and (r_id == "" or s.count_item(r_id) > r_before or not game.world.ground_items(game.player.tile().x, game.player.tile().y).is_empty()),
			"%s mission, reward %s" % [str(m.get("type", "")), r_id])
		game.player.world_pos = tp + Vector2(6.0, 0.0)
		game.player.sync()
		await _frames(3)
		_check("walking away closes the trade window", not npc_win.visible)
	game.player.world_pos = start
	game.player.sync()
	game.streamer.ensure_around(start)
	await _frames(5)

	# Survival keeps ticking without errors for a few seconds of game time.
	await _frames(240)
	_check("player alive after smoke run", game.player.state != "dead", game.player.state)

	# Endless map: walk (teleport in steps) six sectors east and back.
	game.player.world_pos = start
	game.player.sync()
	game.streamer.ensure_around(start)
	await _frames(3)
	var gen_before := game.world.generated.size()
	var home := start
	var far_end := start + Vector2(6 * WorldData.SECTOR, 0)
	var t_walk := Time.get_ticks_msec()
	var worst_frame := 0.0
	for i in 61:
		var p := home.lerp(far_end, float(i) / 60.0)
		game.player.world_pos = p
		game.player.sync()
		var tf := Time.get_ticks_usec()
		await _frames(1)
		worst_frame = maxf(worst_frame, (Time.get_ticks_usec() - tf) / 1000.0)
	game.streamer.ensure_around(far_end)
	await _frames(5)
	var new_sectors := game.world.generated.size() - gen_before
	_check("walking far generates new sectors", new_sectors >= 9, "%d new sectors, %d loaded, %d ms, worst frame %.0f ms, sync gens %d" % [
		new_sectors, game.world.sectors.size(), Time.get_ticks_msec() - t_walk, worst_frame, int(game.streamer.stats["sync_generated"])])
	var here := WorldData.sector_key(int(far_end.x), int(far_end.y))
	_check("player stands on a loaded sector", game.world.is_sector_loaded(here) and game.world.in_bounds(int(far_end.x), int(far_end.y)))
	var near_z := game.zombies.zombies.size()
	_check("new sectors have zombies", near_z > 0, "%d zombies in memory" % near_z)
	var types := {}
	for bd: Dictionary in game.world.buildings:
		types[str(bd["type"])] = true
	_check("new building types exist", types.size() > 12, ", ".join(PackedStringArray(types.keys())))
	# Persistence: an item dropped here survives the sector being unloaded.
	var drop_t := Vector2i(int(far_end.x), int(far_end.y))
	var marker := Items.make("nails", 7, game.clock.hours)
	game.world.drop_item(drop_t.x, drop_t.y, marker)
	game.player.world_pos = home
	game.player.sync()
	game.streamer.ensure_around(home)
	for k: Vector2i in game.world.sectors.keys():
		if maxi(absi(k.x - here.x), absi(k.y - here.y)) <= 1:
			game.streamer.unload(k)
	await _frames(3)
	_check("far sector unloaded into cold storage", not game.world.is_sector_loaded(here) and game.world.is_cold(here),
		"%d loaded, %d cold" % [game.world.sectors.size(), game.world.cold.size()])
	game.player.world_pos = far_end
	game.player.sync()
	game.streamer.ensure_around(far_end)
	var back: Array = game.world.ground_items(drop_t.x, drop_t.y)
	var kept := false
	for it: Dictionary in back:
		if str(it.get("id", "")) == "nails" and int(it.get("n", it.get("count", 0))) == int(marker.get("n", marker.get("count", 0))):
			kept = true
	_check("dropped item persists across unload", kept, str(back))
	game.player.world_pos = home
	game.player.sync()
	game.streamer.ensure_around(home)
	await _frames(5)

	# Floors: climb the stairs of a building with an upper floor, then save
	# while upstairs (checked again after loading).
	var tall := _building_with_floors(start)
	_check("buildings with floors exist near the town", not tall.is_empty())
	var upstairs := Vector2.ZERO
	if not tall.is_empty():
		var rc: Array = tall["rect"]
		var core := Vector2i(int(rc[0]) + int(tall["stair"][0]), int(rc[1]) + int(tall["stair"][1]))
		game.player.world_pos = Vector2(Levels.landing(core, 0)) + Vector2(0.5, 0.55)
		game.player.sync()
		game.streamer.ensure_around(game.player.world_pos)
		await _frames(3)
		var up_oid := _near_prop("stairs_up")
		_check("stairs up stand on the street floor", up_oid >= 0 and not game.stairs.options(up_oid).is_empty())
		var went := up_oid >= 0 and game.stairs.travel(up_oid)
		await _frames(5)
		var pt := game.player.tile()
		var on_floor := game.world.building_info(game.world.building_at(pt.x, pt.y))
		_check("climbing leads to the first floor of the same building", went and game.player_level() == 1
			and Levels.is_pocket_tile(pt.x, pt.y) and int(on_floor.get("base", -1)) == int(tall["id"])
			and game.world.walkable(pt.x, pt.y), "level %d at %s" % [game.player_level(), pt])
		_check("HUD shows the floor", game.hud.level_label.visible and game.hud.level_label.text == Levels.level_name(1),
			game.hud.level_label.text)
		var mp := game.map_pos()
		_check("map shows you over the building", Rect2(float(rc[0]) - 1.0, float(rc[1]) - 1.0, float(rc[2]) + 2.0, float(rc[3]) + 2.0).has_point(mp), str(mp))
		var marked := false
		for k: Vector2i in game.world.explored.keys():
			marked = marked or Levels.is_pocket_key(k)
		_check("upper floors stay off the explored map", not marked)
		var down_oid := _near_prop("stairs_down")
		var back_down := down_oid >= 0 and game.stairs.travel(down_oid)
		await _frames(3)
		_check("coming down returns to the street floor", back_down and game.player_level() == 0
			and game.world.building_at(game.player.tile().x, game.player.tile().y) == int(tall["id"]))
		game.stairs.travel(_near_prop("stairs_up"))
		await _frames(3)
		upstairs = game.player.world_pos

	# Save, then load into a fresh session.
	var saved := game.save()
	_check("save succeeds", saved, game.slot)
	var slot := game.slot
	var hours := game.clock.hours
	var world_size := Vector2i(game.world.w, game.world.h)
	var n_buildings := game.world.buildings.size()
	var n_objects := game.world.objects.size()
	var n_generated := game.world.generated.size()
	var n_pockets := game.world.pockets.size()
	var tall_id := int(tall.get("id", -1))
	Router.pending_load_slot = slot
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(5)
	game = get_tree().current_scene as GameSession
	_check("load restores session", game != null and absf(game.clock.hours - hours) < 0.5, "%.2f vs %.2f" % [game.clock.hours if game else -1.0, hours])
	if game:
		# The streamer may unload surplus sectors right after loading, so
		# compare loaded + cold (every generated sector must still exist).
		var cold_n := game.world.cold.size() + game.world.cold_raw.size() + game.streamer.staged_count()
		var stored := game.world.sectors.size() + cold_n
		_check("load restores world", Vector2i(game.world.w, game.world.h) == world_size
			and game.world.buildings.size() == n_buildings and game.world.generated.size() == n_generated and stored == n_generated,
			"%d/%d buildings, %d/%d generated, %d loaded + %d cold, objects %d (saved with %d)" % [game.world.buildings.size(), n_buildings,
			game.world.generated.size(), n_generated, game.world.sectors.size(), cold_n, game.world.objects.size(), n_objects])
		var tr2 := game.npcs.get_npc("z0_trader")
		if upstairs != Vector2.ZERO:
			var here_slot := Levels.slot_of(WorldData.sector_key(game.player.tile().x, game.player.tile().y))
			var n_after := game.world.pockets.size()
			_check("load keeps which floor is where", n_after == n_pockets and n_pockets > 0
				and game.world.pocket_for(tall_id, 1) == here_slot, "%d/%d floors, slot %d" % [n_after, n_pockets, here_slot])
			_check("load keeps you upstairs", game.player_level() == 1 and game.player.world_pos.distance_to(upstairs) < 0.5
				and game.world.walkable(game.player.tile().x, game.player.tile().y), "level %d at %s" % [game.player_level(), game.player.world_pos])
			var d_oid := _near_prop("stairs_down")
			_check("stairs still lead down after loading", d_oid >= 0 and game.stairs.travel(d_oid) and game.player_level() == 0)
		_check("load keeps survivors and their missions", not tr2.is_empty() and int(tr2.get("done", 0)) == 1
			and int(game.survivor.stats.get("missions", 0)) == 1, str(tr2.get("done", -1)))
	await _frames(60)
	_check("loaded session runs", game != null and game.player.state != "dead")
	SaveManager.delete_slot(slot)
	_finish()


## Nearest street building with a floor above to [param from], searching
## the sectors around it. {} if none within 4 sectors.
func _building_with_floors(from: Vector2) -> Dictionary:
	var c := WorldData.sector_key(int(from.x), int(from.y))
	for r in 5:
		var best := {}
		var bd := INF
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) == r:
					game.streamer.ensure_around(Vector2(WorldData.sector_rect(c + Vector2i(dx, dy)).get_center()))
		for b: Dictionary in game.world.buildings:
			if b.has("level") or int(b.get("floors", 0)) < 1:
				continue
			var rc: Array = b["rect"]
			var d := Vector2(float(rc[0]), float(rc[1])).distance_to(from)
			if d < bd and game.world.is_sector_loaded(WorldData.sector_key(int(rc[0]), int(rc[1]))):
				bd = d
				best = b
		if not best.is_empty():
			return best
	return {}


## Id of the nearest [param kind] stairs prop within 4 tiles of the player, or -1.
func _near_prop(kind: String) -> int:
	var p := game.player.world_pos
	var best := -1
	var bd := 4.0
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if str(o["type"]) != kind:
			continue
		var d := Vector2(float(o["x"]) + 0.5, float(o["y"]) + 1.0).distance_to(p)
		if d < bd:
			bd = d
			best = oid
	return best


## A tile near [param from] with a free (2r+1)^2 block around it: walkable
## (no solid objects), outdoors, no edges. (-1, -1) if none within 40 tiles.
func _pad_axis(axis: JoyAxis, value: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = 0
	ev.axis = axis
	ev.axis_value = value
	Input.parse_input_event(ev)


func _pad_button(button: JoyButton) -> void:
	for pressed in [true, false]:
		var ev := InputEventJoypadButton.new()
		ev.device = 0
		ev.button_index = button
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(1)


func _open_site(from: Vector2i, r: int) -> Vector2i:
	var w := game.world
	for rad in range(0, 40):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dy)) != rad:
					continue
				var c := from + Vector2i(dx, dy)
				var ok := true
				for yy in range(c.y - r, c.y + r + 1):
					for xx in range(c.x - r, c.x + r + 1):
						if not ok:
							break
						ok = w.walkable(xx, yy) and w.building_at(xx, yy) == 0 and w.roof_at(xx, yy) == 0 \
							and not w.has_edge(WorldData.Side.N, xx, yy) and not w.has_edge(WorldData.Side.W, xx, yy)
				if ok:
					return c
	return Vector2i(-1, -1)


## Count of item [param id] lying on the ground at and around [param t].
func _ground_count(t: Vector2i, id: String) -> int:
	var n := 0
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			for it: Dictionary in game.world.ground_items(t.x + dx, t.y + dy):
				if str(it["id"]) == id:
					n += int(it.get("n", 1))
	return n


func _find_water() -> Vector2i:
	for k: Vector2i in game.world.sectors.keys():
		var r := WorldData.sector_rect(k)
		for y in range(r.position.y, r.end.y - 2):
			for x in range(r.position.x, r.end.x):
				if game.world.is_water(x, y) and not game.world.is_water(x, y + 1) and game.world.can_step(x, y + 2, 0, -1):
					return Vector2i(x, y)
	return Vector2i(-1, -1)


func _finish() -> void:
	var failed := 0
	for c: Array in checks:
		if not bool(c[1]):
			failed += 1
	print("smoke_run: %d checks, %d failed" % [checks.size(), failed])
	get_tree().quit(1 if failed > 0 else 0)
