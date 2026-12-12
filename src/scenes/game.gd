class_name GameSession
extends Node2D
## The running game. Owns the world, every simulation system and the
## in-game UI, wires input to the player, and handles save/load, utilities
## shutoff, sleeping and death. Other systems receive this node and use its
## small public API (emit_noise, message, splatter, damage_edge...).

signal world_message(text: String, kind: String)

const ZOOMS := [0.75, 1.0, 1.5, 2.0, 3.0]

var world: WorldData
var renderer: WorldRenderer
var physics: GridPhysics
var nav: NavGrid
## Loads, unloads and generates the sectors of the endless world around the player.
var streamer: SectorStreamer
var clock: GameClock
var weather: Weather
var survivor: Survivor
var player: Player
var zombies: ZombieManager
var loot: LootSystem
var interactions: Interactions
## Taking the stairs between the levels of a building.
var stairs: Stairs
var payphones: Payphones
var director: EventDirector
var vehicles: VehicleSystem
## Survivors in the safe zones (trade and missions).
var npcs: NpcSystem
var fires: FireSystem
## The story mode's chapter script (null in the open world).
var story: StoryDirector
## The story mode's screens: dialogue, objectives, chapter cards, endings.
var story_ui: StoryUI
## Build placement state (see [BuildSystem]); empty when not placing.
var placing: Dictionary = {}
## How restful the current sleep is (1 bed, less for a sofa or a bedroll).
var sleep_quality := 1.0
## Object ids of placed generators (refreshed hourly).
var generators: Array = []
var rng := RandomNumberGenerator.new()

var options: Dictionary = {}
var mode_id := "survivor"
var world_seed := 0
var slot := ""
var power_on := true
var water_on := true
var power_off_day := 14
var water_off_day := 14
var power_off_hours := -1.0

var camera: Camera2D
var fx: FXLayer
var corpse_view: CorpseView
var lighting: LightingOverlay
var weather_fx: WeatherFX
var hud: HUD
var windows: GameWindows
var pause_menu: Control

var _zoom_i := 2
var _attack_held := false
var _attack_click := false
var _queued: Dictionary = {}
## Sneaking switched on by the controller (L3 toggles it, holding a key does not).
var _pad_sneak := false
## Where the player aimed this frame (world), for the camera.
var _aim_world := Vector2.ZERO
## Where the camera looks ahead of a moving car (world offset, eased).
var _cam_lead := Vector2.ZERO
var _autosave_t := 0.0
var _hour_t := 0.0
var _dead := false
## The "You died" panel while waiting to respawn (death modes that respawn).
var _respawn_overlay: RespawnOverlay
## Layer above the HUD for modal panels (pause menu, respawn panel).
var _ui_layer: CanvasLayer
var _sleep_hours := 0.0
var _ended := false
var _stats_t := 0.0
var started_real_time := 0.0
var _music_calm_t := 0.0
var _start_cd := 0.0
var _trap_t := 0.0
## Building the player last walked into (its name is shown once per visit).
var _last_bid := 0
## Special region the player was last in: "", "safezone", "military" or
## "br:<role>@<bairro or beach>" inside a Brazilian region.
var _last_region := ""
var _music_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	rng.randomize()
	if Router.pending_load_slot != "":
		if not _load(Router.pending_load_slot):
			push_error("GameSession: failed to load " + Router.pending_load_slot + "; starting new game")
			_new_game(Router.pending_world, Router.pending_character)
	else:
		_new_game(Router.pending_world, Router.pending_character)
	_build_scene()
	started_real_time = Time.get_ticks_msec() / 1000.0
	if Router.pending_load_slot == "" and story != null:
		save()
		story_checkpoint()
	elif Router.pending_load_slot == "":
		save()
		message(Data.t("msg_welcome", [str(survivor.profile.get("name", ""))]), "info")
		if bool(Settings.get_value("game", "tutorial")):
			hud.show_tutorial()
	Router.pending_load_slot = ""
	Audio.play_music("")
	_update_ambient()


# --- Setup -----------------------------------------------------------------

func _new_game(world_opts: Dictionary, char_opts: Dictionary) -> void:
	mode_id = str(world_opts.get("mode", "survivor"))
	var mode: Dictionary = Data.modes.get(mode_id, Data.modes.get("survivor", {}))
	options = (mode.get("options", {}) as Dictionary).duplicate(true)
	var over: Dictionary = world_opts.get("options", {})
	for k in over.keys():
		options[k] = over[k]
	if mode_id == "story":
		_new_story_game(world_opts, char_opts)
		return
	world_seed = int(world_opts.get("seed", 0))
	if world_seed == 0:
		world_seed = rng.randi_range(1, 2147483646)
	rng.seed = world_seed
	world = WorldData.new()
	clock = GameClock.new(float(options.get("day_length_minutes", 60.0)))
	clock.set_start_month(int(options.get("start_month", 3)))
	weather = Weather.new(rng)
	weather.intensity = float(options.get("weather_extremes", 1.0))
	survivor = Survivor.new(rng)
	var copts := char_opts.duplicate(true)
	if str(copts.get("name", "")) == "":
		copts["name"] = "Sobrevivente"
	survivor.create(copts)
	survivor.skills.global_mult *= float(options.get("xp_mult", 1.0))
	survivor.survival.needs_mult = float(options.get("needs_mult", 1.0))
	_start_kit(str(options.get("start_kit", "basic")))
	var pr: Array = options.get("power_off_days", [7, 21])
	var wr: Array = options.get("water_off_days", [7, 21])
	power_off_day = rng.randi_range(int(pr[0]), int(pr[1]))
	water_off_day = rng.randi_range(int(wr[0]), int(wr[1]))
	loot = LootSystem.new(world_seed, float(options.get("loot_mult", 1.0)))
	slot = SaveManager.new_slot_name()
	_make_systems()
	npcs.npcs = NpcSystem.roster(world_seed)
	streamer = SectorStreamer.new(self, world, world_seed)
	streamer.create_town()
	player.setup(self, survivor, world.spawn_point)
	streamer.ensure_around(world.spawn_point)


## The story mode: one chapter on the Vale do Turvo map ([StoryData]).
## [param world_opts] holds "chapter" and, for every chapter after the
## first, the "carry" of the one before: {flags, clues, survivor, slot}.
## Each chapter is a fresh world on the same map (the same seed), so
## doors, loot and bodies start over while the story goes on.
func _new_story_game(world_opts: Dictionary, char_opts: Dictionary) -> void:
	var chapter_id := str(world_opts.get("chapter", "prologue"))
	var carry: Dictionary = world_opts.get("carry", {})
	var ch := StoryData.chapter(chapter_id)
	var st: Dictionary = ch.get("start", {})
	options["zombie_density"] = float(st.get("zombies", options.get("zombie_density", 0.0)))
	world_seed = int(StoryData.map_plan().get("seed", 20040221))
	rng.seed = world_seed
	world = WorldData.new()
	clock = GameClock.new(float(options.get("day_length_minutes", 60.0)))
	weather = Weather.new(rng)
	weather.intensity = float(options.get("weather_extremes", 1.0))
	survivor = Survivor.new(rng)
	if carry.has("survivor"):
		survivor.from_dict(carry["survivor"])
	else:
		var copts := char_opts.duplicate(true)
		if str(copts.get("name", "")) == "":
			copts["name"] = "Sobrevivente"
		survivor.create(copts)
		survivor.main.items.clear()
	survivor.survival.needs_mult = float(options.get("needs_mult", 1.0))
	power_off_day = 1 << 30
	water_off_day = 1 << 30
	loot = LootSystem.new(world_seed, float(options.get("loot_mult", 1.0)))
	slot = str(carry.get("slot", "")) if str(carry.get("slot", "")) != "" else "story_%d" % int(Time.get_unix_time_from_system())
	_make_systems()
	streamer = SectorStreamer.new(self, world, world_seed)
	streamer.story_map = true
	var spawn := StoryData.place_pos(str(st.get("place", "")))
	if not is_finite(spawn.x):
		spawn = Vector2(StoryData.sector_rect().get_center() * WorldData.SECTOR)
	world.spawn_point = spawn
	player.setup(self, survivor, spawn)
	streamer.ensure_around(spawn)
	player.world_pos = physics.resolve(spawn, Player.RADIUS)
	_make_story()
	StoryProfile.chapter_started(chapter_id, carry)
	story.start_chapter(chapter_id, carry)


func _make_story() -> void:
	story = StoryDirector.new()
	story.name = "Story"
	add_child(story)
	story.setup(self)
	story.chapter_finished.connect(_on_story_chapter_finished)
	story.ending_reached.connect(_on_story_ending)


func _start_kit(kit: String) -> void:
	match kit:
		"none":
			survivor.main.items.clear()
		"builder":
			# A hiking backpack carries the building materials, so the kit
			# does not start the character overloaded.
			if Data.items.has("backpack_hiking"):
				survivor.equip_item(Items.make("backpack_hiking"))
			var into := survivor.bag() if survivor.bag() != null else survivor.main
			for pair in [["hammer", 1], ["nails", 40], ["plank", 6], ["saw", 1], ["canned_beans", 3], ["water_bottle", 2]]:
				if Data.items.has(pair[0]):
					var inv: Inventory = survivor.main if str(pair[0]) == "hammer" else into
					inv.add(Items.make(str(pair[0]), int(pair[1])))
		_:
			for id in ["kitchen_knife", "bandage"]:
				if Data.items.has(id):
					survivor.main.add(Items.make(id))


func _make_systems() -> void:
	# The world art is HD (Data.hd_meta): smooth filtering with mipmaps for
	# everything in the world. HUD and windows are CanvasLayers: unaffected.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	physics = GridPhysics.new(world)
	nav = NavGrid.new(world)
	nav.rebuild()
	renderer = WorldRenderer.new()
	renderer.name = "World"
	add_child(renderer)
	renderer.setup(world)
	interactions = Interactions.new(self)
	stairs = Stairs.new(self)
	payphones = Payphones.new(self)
	director = EventDirector.new(self)
	zombies = ZombieManager.new()
	zombies.name = "Zombies"
	add_child(zombies)
	zombies.setup(self, renderer.entities)
	npcs = NpcSystem.new()
	npcs.name = "Survivors"
	add_child(npcs)
	npcs.setup(self, renderer.entities)
	player = Player.new()
	player.name = "Player"
	renderer.entities.add_child(player)
	vehicles = VehicleSystem.new()
	vehicles.name = "Vehicles"
	add_child(vehicles)
	vehicles.setup(self, renderer.entities)
	fires = FireSystem.new()
	fires.name = "Fires"
	add_child(fires)
	fires.setup(self, renderer.entities)


func _build_scene() -> void:
	fx = FXLayer.new()
	fx.name = "FX"
	fx.z_index = 5
	add_child(fx)
	fx.setup(self)
	corpse_view = CorpseView.new()
	corpse_view.setup(self, renderer.entities)
	add_child(corpse_view)
	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 9.0
	add_child(camera)
	camera.make_current()
	_zoom_i = clampi(int(Settings.get_value("game", "zoom_index") if Settings.get_value("game", "zoom_index") != null else 2), 0, ZOOMS.size() - 1)
	camera.zoom = Vector2.ONE * float(ZOOMS[_zoom_i])
	camera.position = Iso.to_screen(player.world_pos) + Vector2(0, -24)
	camera.reset_smoothing()
	lighting = LightingOverlay.new()
	add_child(lighting)
	lighting.setup(self)
	weather_fx = WeatherFX.new()
	add_child(weather_fx)
	weather_fx.setup(self)
	hud = HUD.new()
	add_child(hud)
	hud.setup(self)
	windows = GameWindows.new()
	add_child(windows)
	windows.setup(self)
	var pl := CanvasLayer.new()
	pl.layer = 20
	pl.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(pl)
	_ui_layer = pl
	if story != null:
		var sl := CanvasLayer.new()
		sl.layer = 12
		add_child(sl)
		story_ui = StoryUI.new()
		sl.add_child(story_ui)
		story_ui.setup(self)
	pause_menu = PauseMenu.new()
	pl.add_child(pause_menu)
	pause_menu.visible = false
	pause_menu.resume_requested.connect(_on_resume)
	pause_menu.save_requested.connect(func() -> void:
		if save():
			message(Data.t("msg_saved"), "info"))
	pause_menu.quit_to_menu_requested.connect(func() -> void:
		save()
		Router.go("menu"))
	pause_menu.quit_game_requested.connect(func() -> void:
		save()
		get_tree().quit())
	clock.hour_changed.connect(_on_hour)
	clock.day_changed.connect(_on_day)
	weather.lightning.connect(func() -> void:
		weather_fx.lightning()
		Audio.play_ui("thunder", -4.0))
	player.action_finished.connect(func(label: String, ok: bool) -> void: hud.refresh_action())
	_check_utilities(true)
	renderer.update_view(player.world_pos, 0.0)
	for i in 40:
		renderer.update_view(player.world_pos, 0.016)


# --- Main loop -------------------------------------------------------------

func _process(delta: float) -> void:
	if _ended:
		return
	delta = minf(delta, 0.1)
	if story != null:
		story.update(delta)
		if _ended:
			return
		if story.is_frozen():
			_frozen_frame(delta)
			return
	# Timed jobs (crafting, building, gathering, fishing, reading) run game
	# time faster while they last; their scale is stored on the action.
	if player.state != "sleep":
		clock.time_scale = float(player.action.get("ts", 1.0)) if player.state == "action" else 1.0
	var dh := clock.advance_real(delta)
	var inp := _gather_input()
	if player.state == "drive":
		# R, or pressing any direction while the engine is off, turns the key.
		if bool(_queued.get("reload", false)) or (inp["move"] as Vector2).length() > 0.5 and not bool(vehicles.driving.get("running", false)) and _start_cd <= 0.0:
			_start_cd = 3.0
			vehicles.try_start()
		vehicles.update_driving(delta, inp)
	else:
		vehicles.update_driving(delta, {})
	_start_cd = maxf(_start_cd - delta, 0.0)
	if not placing.is_empty():
		inp["attack"] = false
		BuildSystem.update_ghost(self, pointer_world("place"))
	# Holding a direction to start the car must not cancel the key turn.
	player.update(delta, inp if not vehicles.starting else _without_move(inp))
	if player.state != "drive":
		player.world_pos = npcs.push_out(vehicles.push_out(player.world_pos, Player.RADIUS), Player.RADIUS)
		player.sync()
	streamer.update(player.world_pos, delta)
	_attack_click = false
	_queued.clear()
	zombies.update(delta)
	npcs.update(delta)
	if story != null:
		story.cast.update(delta)
	fires.update_world(dh)
	fires.update_view(delta)
	vehicles.update_view(delta)
	_trap_t -= delta
	if _trap_t <= 0.0:
		_trap_t = 0.5
		var et := player.tile()
		if not Levels.is_pocket_tile(et.x, et.y):
			world.mark_explored(et.x, et.y, int(Data.bal("map.explore_radius", 14)))
		if story == null:
			_announce_region()
		BuildSystem.tick_traps(self)
		BrItems.tick(self)  # v0.9: gas cylinders lying near a fire blow up
		payphones.tick(0.5)
	_check_death_spot()
	_update_survival(delta, dh)
	weather.update(dh, clock)
	renderer.wind_strength = weather.wind
	renderer.set_player(player.world_pos)
	renderer.update_view(player.world_pos, delta)
	_announce_building()
	_update_camera(delta)
	_update_listener()
	corpse_view.update_view(delta)
	fx.update_fx(delta)
	lighting.update_overlay(delta)
	weather_fx.update_fx(delta)
	hud.update_hud(delta)
	windows.update_windows(delta)
	_update_sleep(dh)
	_music_t += delta
	if _music_t >= 3.0:
		_music_t = 0.0
		_update_music()
		_update_ambient()
	_autosave_t += dh
	var every := float(Settings.get_value("game", "autosave_hours"))
	if every > 0.0 and _autosave_t >= every and player.state != "dead":
		_autosave_t = 0.0
		save()
		message(Data.t("msg_autosaved"), "dim")


## One frame while the story holds the world (dialogue, a choice, a title
## card): the clock, zombies and people stop; the player stands; the view,
## the HUD and the windows go on.
func _frozen_frame(delta: float) -> void:
	player.update(delta, {"move": Vector2.ZERO, "mouse_world": player.world_pos + player.facing})
	vehicles.update_driving(delta, {})
	story.cast.update_view(delta)
	renderer.set_player(player.world_pos)
	renderer.update_view(player.world_pos, delta)
	_update_camera(delta)
	_update_listener()
	corpse_view.update_view(delta)
	fx.update_fx(delta)
	lighting.update_overlay(delta)
	weather_fx.update_fx(delta)
	hud.update_hud(delta)
	windows.update_windows(delta)
	_attack_click = false
	_queued.clear()


func _without_move(inp: Dictionary) -> Dictionary:
	var out := inp.duplicate()
	out["move"] = Vector2.ZERO
	return out


## True when the movement keys walk along the streets (setting
## game.move_keys "grid", the default; see [method Iso.street_keys_to_screen])
## rather than across the screen. The controller's stick always points on
## screen, and the classic steering reads the keys as throttle and wheel.
func keys_follow_streets() -> bool:
	if Pad.using_pad:
		return false
	if not vehicles.driving.is_empty() and str(Settings.get_value("game", "drive_mode", "screen")) == "classic":
		return false
	return str(Settings.get_value("game", "move_keys", "grid")) == "grid"


func _gather_input() -> Dictionary:
	var ui_block := windows.blocks_input() or pause_menu.visible
	var mv := Vector2.ZERO
	# With a controller in a menu the left stick moves the cursor instead.
	if (not ui_block or windows.allows_movement()) and not Pad.cursor_active:
		mv = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		if keys_follow_streets():
			mv = Iso.street_keys_to_screen(mv)
	var mouse := pointer_world("aim")
	_aim_world = mouse
	var run := Input.is_action_pressed("run")
	if run:
		_pad_sneak = false
	var attack := false
	if not ui_block:
		# Melee weapons and automatic firearms keep attacking while the button
		# is held; other firearms fire once per click.
		attack = _attack_click or (_attack_held and (not survivor.is_firearm_equipped() or survivor.is_automatic_equipped()))
	return {
		"move": mv,
		"run": run,
		"sneak": Input.is_action_pressed("sneak") or _pad_sneak,
		"aim": Input.is_action_pressed("aim") and not ui_block,
		"attack": attack,
		"push": bool(_queued.get("push", false)),
		"dodge": bool(_queued.get("dodge", false)),
		"reload": bool(_queued.get("reload", false)),
		"mouse_world": mouse,
	}


func _input(event: InputEvent) -> void:
	if event.is_action_released("attack"):
		_attack_held = false


func _unhandled_input(event: InputEvent) -> void:
	# Also during the few seconds between death and the death screen: there is
	# nothing left to save or pause.
	if _ended or _dead:
		return
	# Esc always backs out of windows and building, even with pause moved to another key.
	var esc := event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo \
		and (event as InputEventKey).physical_keycode == KEY_ESCAPE
	if esc and not event.is_action_pressed("pause") and (not placing.is_empty() or windows.blocks_input()):
		if not placing.is_empty():
			BuildSystem.cancel(self)
		else:
			windows.close_top()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("pause"):
		if not placing.is_empty():
			BuildSystem.cancel(self)
			get_viewport().set_input_as_handled()
			return
		if windows.close_top():
			get_viewport().set_input_as_handled()
			return
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if pause_menu.visible or player.state == "dead":
		return
	if not placing.is_empty():
		if event.is_action_pressed("attack"):
			BuildSystem.confirm(self, pointer_world("place"))
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("aim"):
			BuildSystem.cancel(self)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("reload"):
			placing["rot"] = (int(placing.get("rot", 0)) + 1) % 4
			return
	if player.state == "drive":
		if event.is_action_pressed("interact"):
			vehicles.exit_vehicle()
		elif event.is_action_pressed("push"):
			vehicles.horn()
		elif event.is_action_pressed("flashlight"):
			vehicles.toggle_headlights()
		elif event.is_action_pressed("reload"):
			_queued["reload"] = true
		elif event.is_action_pressed("inventory"):
			windows.toggle("inventory")
		elif event.is_action_pressed("map"):
			windows.toggle("map")
		elif event.is_action_pressed("zoom_in"):
			_set_zoom(_zoom_i + 1)
		elif event.is_action_pressed("zoom_out"):
			_set_zoom(_zoom_i - 1)
		elif event.is_action_pressed("zoom_cycle"):
			_set_zoom((_zoom_i + 1) % ZOOMS.size())
		elif event.is_action_pressed("pad_menu"):
			open_pad_menu()
		return
	if event.is_action_pressed("attack"):
		_attack_held = true
		_attack_click = true
	elif event.is_action_pressed("push"):
		_queued["push"] = true
	elif event.is_action_pressed("dodge"):
		_queued["dodge"] = true
	elif event.is_action_pressed("reload"):
		_queued["reload"] = true
	elif event.is_action_pressed("interact"):
		var focus := pointer_world("use")
		if Pad.using_pad:
			# Context menus open at the cursor: put it on the target.
			Pad.warp_to(get_viewport().get_canvas_transform() * Iso.to_screen(focus))
		interactions.interact_at(focus)
	elif event.is_action_pressed("inventory"):
		windows.toggle("inventory")
	elif event.is_action_pressed("health"):
		windows.toggle("health")
	elif event.is_action_pressed("skills"):
		windows.toggle("skills")
	elif event.is_action_pressed("map"):
		windows.toggle("map")
	elif event.is_action_pressed("build"):
		windows.toggle("build")
	elif event.is_action_pressed("crafting"):
		windows.toggle("crafting")
	elif event.is_action_pressed("journal"):
		windows.toggle("journal")
	elif event.is_action_pressed("catalog"):
		windows.toggle("catalog")
	elif event.is_action_pressed("flashlight"):
		toggle_flashlight()
	elif event.is_action_pressed("quick_save"):
		if save():
			message(Data.t("msg_saved"), "info")
	elif event.is_action_pressed("zoom_in"):
		_set_zoom(_zoom_i + 1)
	elif event.is_action_pressed("zoom_out"):
		_set_zoom(_zoom_i - 1)
	elif event.is_action_pressed("screenshot"):
		_screenshot()
	elif event.is_action_pressed("sneak_toggle"):
		_pad_sneak = not _pad_sneak
	elif event.is_action_pressed("zoom_cycle"):
		_set_zoom((_zoom_i + 1) % ZOOMS.size())
	elif event.is_action_pressed("hotbar_next"):
		cycle_hotbar(1)
	elif event.is_action_pressed("hotbar_prev"):
		cycle_hotbar(-1)
	elif event.is_action_pressed("pad_menu"):
		open_pad_menu()
	else:
		for i in 9:
			if event.is_action_pressed("hotbar_%d" % (i + 1)):
				use_hotbar(i)
				break
	if event is InputEventMouseButton or event is InputEventKey:
		pass


func _toggle_pause() -> void:
	var p := not pause_menu.visible
	pause_menu.visible = p
	get_tree().paused = p
	if p:
		Audio.play_ui("ui_click")


func _on_resume() -> void:
	pause_menu.visible = false
	get_tree().paused = false


## Logs entering or leaving a safe zone, and entering a military base.
func _announce_region() -> void:
	var k := WorldData.sector_key(int(player.world_pos.x), int(player.world_pos.y))
	var region := ""
	if SectorGen.safe_zone_index(k) >= 0:
		region = "safezone"
	elif SectorGen.is_military(k, world_seed):
		region = "military"
	else:
		var role := BrRegions.role_at(k, world_seed)
		if role != "":
			region = "br:%s@%s" % [role, _br_region_name(k, role)]
	if region == _last_region:
		return
	if region.begins_with("br:"):
		var parts := region.substr(3).split("@")
		message(Data.t("msg_enter_bairro", [parts[1], Data.t("rg_" + parts[0])]), "info")
	elif region != "":
		message(Data.t("msg_enter_" + region), "good" if region == "safezone" else "warn")
	elif _last_region == "safezone":
		message(Data.t("msg_leave_safezone"), "warn")
	_last_region = region


## Brazilian region role (see [BrRegions]) where the player is, or "".
func player_br_role() -> String:
	if not _last_region.begins_with("br:"):
		return ""
	return _last_region.substr(3).get_slice("@", 0)


## Name of the bairro or beach of sector [param k] with region [param role].
func _br_region_name(k: Vector2i, role: String) -> String:
	if role == BrRegions.ORLA:
		return BrRegions.ORLA_NAMES[BrRegions.orla_index(k)]
	return BrRegions.bairro_name(BrRegions.bairro_origin(k, world_seed), world_seed)


## Logs the name of the building the player has just walked into.
func _announce_building() -> void:
	var bid := renderer.player_building()
	if bid == 0 or bid == _last_bid:
		return
	_last_bid = bid
	var info := world.building_info(bid)
	var bt := str(info.get("type", ""))
	# Levels above and below the street are announced by the stairs.
	if info.has("level"):
		return
	if Data.strings.has("bt_" + bt):
		message(Data.t("msg_enter_building", [Data.t("bt_" + bt)]), "dim")


func _set_zoom(i: int) -> void:
	_zoom_i = clampi(i, 0, ZOOMS.size() - 1)
	Settings.set_value("game", "zoom_index", _zoom_i)


## Where the player is on the map: their own position on the street, or
## the stairs of their building when they are on another level.
func map_pos() -> Vector2:
	var t := player.tile()
	if not Levels.is_pocket_tile(t.x, t.y):
		return player.world_pos
	var info := world.building_info(world.building_at(t.x, t.y))
	var base := world.building_info(int(info.get("base", 0)))
	if base.is_empty():
		return player.world_pos
	var r: Array = base["rect"]
	var st: Array = base.get("stair", [0, 0])
	return Vector2(float(r[0]) + float(st[0]) + 1.0, float(r[1]) + float(st[1]) + 1.5)


## Level the player is on: 0 on the street, 1, 2... upstairs, -1 below.
func player_level() -> int:
	var t := player.tile()
	return world.level_at(t.x, t.y)


## Puts the camera on the player at once (after a jump such as the stairs).
func snap_camera() -> void:
	if camera == null:
		return
	camera.position = Iso.to_screen(player.world_pos, player.height) + Vector2(0, -28)
	camera.reset_smoothing()


func _update_camera(delta: float) -> void:
	var target := Iso.to_screen(player.world_pos, player.height) + Vector2(0, -28)
	# The camera looks a little ahead of where the player is going (further
	# in a car, and more at speed), easing in and out so stopping does not
	# jerk the view.
	var lead := player.velocity * float(Data.bal("player.camera_lead", 0.22))
	if player.state == "drive":
		lead = vehicles.velocity() * float(Data.bal("vehicle.camera_lead", 0.35))
	_cam_lead = _cam_lead.lerp(lead, minf(delta * 2.5, 1.0))
	target += Iso.to_screen(_cam_lead)
	if player.aiming:
		var mp := Iso.to_screen(_aim_world) if Pad.using_pad else get_global_mouse_position()
		target = target.lerp(mp, 0.25)
	camera.position = target
	var z := float(ZOOMS[_zoom_i])
	camera.zoom = camera.zoom.lerp(Vector2.ONE * z, minf(delta * 10.0, 1.0))


func _update_listener() -> void:
	Audio.listener_world = player.world_pos


func _screenshot() -> void:
	var dir := "user://screenshots/"
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + "deadcity_%d.png" % int(Time.get_unix_time_from_system())
	get_viewport().get_texture().get_image().save_png(path)
	message(Data.t("msg_screenshot"), "dim")


# --- Survival / body -------------------------------------------------------

func _update_survival(delta: float, dh: float) -> void:
	if player.state == "dead":
		return
	var s := survivor
	var pt := player.tile()
	var indoors := world.building_at(pt.x, pt.y) != 0 and world.roof_at(pt.x, pt.y) != 0
	var air := weather.temperature(clock)
	if indoors:
		air = lerpf(air, 19.0 if power_on else 16.0, 0.55)
	# Survival.update matches these names (see its doc comment).
	var activity := "idle"
	if player.state == "sleep":
		activity = "sleep"
	elif vehicles != null and not vehicles.driving.is_empty():
		activity = "drive"
	elif player.moving and player.running:
		activity = "run"
	elif player.state in ["attack", "push", "dodge", "climb"]:
		activity = "fight"
	elif player.moving and player.sneaking:
		activity = "sneak"
	elif player.moving:
		activity = "walk"
	var threats := 0
	var nearest := 99.0
	for z in zombies.query(player.world_pos, 12.0):
		if z.state in ["chase", "attack", "bash"]:
			threats += 1
			nearest = minf(nearest, z.pos.distance_to(player.world_pos))
	var ctx := {
		"activity": activity, "indoors": indoors, "air_temp": air, "insulation": s.insulation(),
		"raining": weather.rain if not indoors else 0.0, "rain_protect": _rain_protection(),
		"threats": threats, "threat_dist": nearest, "heard_threat": threats > 0,
		"night": clock.is_night(), "safe_base": indoors and threats == 0, "pain": s.body.pain(),
		"carrying_ratio": s.encumbrance(), "sleeping": player.state == "sleep",
		"sleep_quality": sleep_quality,
	}
	s.survival.update(dh, ctx)
	var cause := s.body.update(dh, {"hunger": s.survival.hunger, "thirst": s.survival.thirst,
		"body_temp": s.survival.body_temp, "wetness": s.survival.wetness, "sleeping": player.state == "sleep"})
	if s.body.is_dead():
		_die(cause if cause != "" else s.body.last_damage_cause)


func _rain_protection() -> float:
	var p := 0.0
	for slot_name in ["torso_outer", "head"]:
		var it: Dictionary = survivor.equip[slot_name]
		if not it.is_empty():
			p += float(Data.item(str(it["id"])).get("clothing", {}).get("wind", 0.0)) * 0.6
	if survivor.find_tag("umbrella").size() > 0:
		p += 0.6
	return clampf(p, 0.0, 0.95)


func _on_hour(hour: int) -> void:
	# Spoilage of carried food.
	for inv in survivor.inventories():
		for it in (inv as Inventory).items:
			Items.age_to(it, clock.hours, 0.0)
	# Electronics drain (flashlight).
	if player.flashlight_on:
		var fl := survivor.find_tag("light_source")
		if not fl.is_empty() and fl.has("bat"):
			fl["bat"] = maxf(float(fl["bat"]) - 1.0, 0.0)
			if float(fl["bat"]) <= 0.0:
				player.flashlight_on = false
				message(Data.t("msg_flashlight_dead"), "warn")
	interactions.on_hour()
	if story == null:
		director.hourly()
	Events.hour_passed.emit(hour)
	_update_ambient()


func _on_day(day: int) -> void:
	_check_utilities(false)
	Events.day_passed.emit(day)
	Platform.set_stat_max("days_survived_max", day)
	if day >= 1:
		Platform.add_stat("days_total", 1)
	if story == null:
		director.daily(day)


func _check_utilities(initial: bool) -> void:
	# In the story the chapters switch the power and the water (set_utilities).
	if story != null:
		if initial:
			Events.utilities_changed.emit(power_on, water_on)
		return
	var day := clock.days_survived_int()
	var p := day < power_off_day
	var w := day < water_off_day
	if p != power_on or w != water_on or initial:
		var changed := (p != power_on or w != water_on) and not initial
		if power_on and not p:
			power_off_hours = clock.hours
			if not initial:
				message(Data.t("msg_power_off"), "warn")
				Audio.play_ui("power_down")
				Platform.unlock("lights_out")
		if water_on and not w and not initial:
			message(Data.t("msg_water_off"), "warn")
		power_on = p
		water_on = w
		if not p and power_off_hours < 0.0:
			power_off_hours = float(power_off_day) * 24.0
		if changed or initial:
			Events.utilities_changed.emit(power_on, water_on)


## Hours the fridges have been powered for an item stamped at [param ts].
func cold_hours_since(ts: float) -> float:
	var end := clock.hours if power_on else power_off_hours
	return maxf(end - ts, 0.0)


func _update_ambient() -> void:
	var night := clock.is_night()
	var pt := player.tile() if player else Vector2i.ZERO
	var indoors := world.building_at(pt.x, pt.y) != 0 and world.roof_at(pt.x, pt.y) != 0
	if weather.rain > 0.1:
		var rid := "rain" if weather.rain < 0.7 else "heavy_rain"
		Audio.set_ambient("weather", rid, lerpf(0.25, 0.85, weather.rain) * (0.45 if indoors else 1.0))
	else:
		Audio.set_ambient("weather", "", 0.0)
	var base := "indoor" if indoors else ("night" if night else ("wind" if weather.wind > 0.55 else "day"))
	if not indoors:
		base = RegionMusic.ambient(player_br_role(), Data.audio_meta.get("ambient", {}), base)
	Audio.set_ambient("base", base, 0.35 if indoors else 0.55)
	if not power_on and clock.days_survived_int() >= power_off_day:
		Audio.set_ambient("hum", "", 0.0)


## Picks background music from the situation (called every few seconds).
func _update_music() -> void:
	# The story picks its own music for a scene.
	if story != null and story.state.music != "":
		return
	var threats := 0
	for z in zombies.query(player.world_pos, 14.0):
		if z.state in ["chase", "attack"]:
			threats += 1
	var have: Dictionary = Data.audio_meta.get("music", {})
	if threats >= 3:
		Audio.play_music(RegionMusic.tension(player_br_role(), have, "tension_loop"), 1.5)
		_music_calm_t = 0.0
		return
	_music_calm_t += 3.0
	if _music_calm_t > 45.0:
		if rng.randf() < 0.08:
			var calm := "explore_night" if clock.is_night() else "explore_day"
			Audio.play_music(RegionMusic.pick(player_br_role(), clock.is_night(), rng.randf(), have, calm), 4.0)
			_music_calm_t = -240.0
		elif _music_calm_t > 0.0 and _music_calm_t < 60.0:
			Audio.play_music("", 6.0)


# --- Sleep -----------------------------------------------------------------

## Starts sleeping. [param quality] 0.5 (floor) to 1.0 (bed).
func start_sleep(quality: float) -> void:
	if survivor.survival.sleepiness < 25.0:
		message(Data.t("msg_not_tired"), "info")
		return
	for z in zombies.query(player.world_pos, 10.0):
		if z.state in ["chase", "attack", "bash"]:
			message(Data.t("msg_cant_sleep_danger"), "warn")
			return
	player.state = "sleep"
	player.state_t = 0.0
	_sleep_hours = 0.0
	# Quality is how restful the bed is: a sofa restores less per hour slept.
	sleep_quality = quality
	clock.time_scale = float(Data.bal("sleep.time_scale", 45.0))
	hud.set_sleeping(true)


func _update_sleep(dh: float) -> void:
	if player.state != "sleep":
		return
	_sleep_hours += dh
	survivor.stats["hours_slept"] = float(survivor.stats.get("hours_slept", 0.0)) + dh
	var wake := survivor.survival.sleepiness <= 2.0 or _sleep_hours > 12.0
	for z in zombies.query(player.world_pos, 7.0):
		if z.state in ["chase", "attack", "bash"]:
			wake = true
			message(Data.t("msg_woken"), "danger")
			break
	if survivor.survival.hunger > 85.0 or survivor.survival.thirst > 85.0 or survivor.body.pain() > 70.0:
		wake = true
	if wake:
		stop_sleep()


func stop_sleep() -> void:
	if player.state == "sleep":
		player.state = "normal"
	clock.time_scale = 1.0
	hud.set_sleeping(false)


# --- Shared API ------------------------------------------------------------

## Broadcasts a noise that zombies can hear (radius in tiles).
func emit_noise(p: Vector2, radius: float, kind: String) -> void:
	Events.noise_emitted.emit(p, radius, kind)
	if radius >= 12.0:
		fx.noise_ring(p, radius)


## Shows a message in the HUD log. kind: info, warn, danger, dim, good.
func message(text: String, kind: String = "info") -> void:
	world_message.emit(text, kind)
	if hud:
		hud.log_message(text, kind)


## Blood decal(s) around [param p].
func splatter(p: Vector2, amount: int) -> void:
	if not bool(Settings.get_value("graphics", "blood")):
		return
	for i in amount:
		var q := p + Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4))
		var t := Vector2i(int(floor(q.x)), int(floor(q.y)))
		if world.in_bounds(t.x, t.y):
			world.add_decal(t.x, t.y, "blood", rng.randi() % 6)
			renderer.refresh_floor(t)


func muzzle_flash(p: Vector2) -> void:
	fx.flash(p)
	lighting.add_flash(p, 0.09)


func tracer(a: Vector2, b: Vector2) -> void:
	fx.tracer(a, b)


## Damage to a door/window/barricade on [param edge] ([side, x, y]).
## Returns "climb" when the edge became passable by climbing, "open" when it
## is now open, "" otherwise.
func damage_edge(edge: Array, dmg: float, from: Vector2) -> String:
	var side: int = edge[0]
	var x: int = edge[1]
	var y: int = edge[2]
	var key := world.edge_key(side, x, y)
	var kind := world.edge_kind(side, x, y)
	emit_noise(Vector2(x, y), float(Data.bal("zombie.bash_noise", 9.0)), "bang")
	var res := ""
	if kind == WorldData.Kind.WINDOW:
		var wi: Dictionary = world.windows.get(key, {})
		if int(wi.get("barricade", 0)) > 0:
			res = _damage_barricade(wi, dmg, Vector2(x, y))
		elif str(wi.get("state", "closed")) == "closed":
			wi["hp"] = float(wi.get("hp", 12.0)) - dmg * 4.0
			Audio.play_at("glass_hit", Vector2(x, y), -4.0)
			if float(wi["hp"]) <= 0.0:
				break_window(side, x, y)
				res = "climb"
		else:
			res = "climb"
	elif kind == WorldData.Kind.DOOR or kind == WorldData.Kind.GATE:
		var d: Dictionary = world.doors.get(key, {})
		if int(d.get("barricade", 0)) > 0:
			res = _damage_barricade(d, dmg, Vector2(x, y))
		else:
			d["hp"] = float(d.get("hp", 60.0)) - dmg
			Audio.play_at("door_bang", Vector2(x, y), -2.0)
			if float(d["hp"]) <= 0.0:
				d["open"] = true
				d["broken"] = true
				d["locked"] = false
				Audio.play_at("door_break", Vector2(x, y))
				emit_noise(Vector2(x, y), 14.0, "break")
				res = "open"
	elif kind == WorldData.Kind.FENCE:
		res = "climb"
	if res != "":
		refresh_edge(side, x, y)
	return res


func _damage_barricade(d: Dictionary, dmg: float, p: Vector2) -> String:
	d["barricade_hp"] = float(d.get("barricade_hp", 12.0)) - dmg
	Audio.play_at("wood_hit", p, -3.0)
	if float(d["barricade_hp"]) <= 0.0:
		d["barricade"] = maxi(int(d.get("barricade", 0)) - 1, 0)
		d["barricade_hp"] = float(Data.bal("build.plank_hp", 12.0))
		Audio.play_at("wood_break", p)
		return "changed"
	return ""


func break_window(side: int, x: int, y: int) -> void:
	var wi: Dictionary = world.windows.get(world.edge_key(side, x, y), {})
	wi["state"] = "broken"
	Audio.play_at("glass_break", Vector2(x, y))
	emit_noise(Vector2(x, y), float(Data.bal("noise.glass", 14.0)), "glass")
	world.add_decal(x, y, "glass", 0)
	if side == WorldData.Side.N:
		world.add_decal(x, y - 1, "glass", 0)
	else:
		world.add_decal(x - 1, y, "glass", 0)
	refresh_edge(side, x, y)


## Re-renders and re-navs an edge after its state changed.
func refresh_edge(side: int, x: int, y: int) -> void:
	renderer.refresh_tile(Vector2i(x, y))
	nav.update_tile(x, y)
	Events.world_changed.emit(Vector2i(x, y))


func on_zombie_killed(z: Zombie, weapon_id: String) -> void:
	survivor.stats["kills"] = int(survivor.stats.get("kills", 0)) + 1
	var table := "zombie_pockets"
	if z.outfit == "police":
		table = "zombie_police"
	elif z.outfit in ["doctor", "nurse"]:
		table = "zombie_doctor"
	elif z.outfit == "soldier":
		table = "zombie_soldier"
	var items := loot.roll_table(table, z.zid * 7919, clock.hours)
	world.corpses.append({"x": z.pos.x, "y": z.pos.y, "seed": z.seed, "outfit": z.outfit, "gore": z.gore,
		"dir": Iso.dir8_from_world(z.facing), "t": clock.hours, "cont": {"loot": "", "gen": true, "items": items, "cap": 10.0, "cold": false}})
	Audio.play_at("zombie_die", z.pos, -4.0)
	Events.zombie_killed.emit(z.pos, weapon_id)
	Platform.add_stat("kills", 1)
	survivor.survival.stress = maxf(survivor.survival.stress - 0.5, 0.0)


## Visual range (tiles) of the player for drawing actors.
func player_sight_range() -> float:
	var day := clock.daylight()
	var night := float(Data.bal("player.sight_night", 7.0)) * survivor.fx("night_vision")
	var base := lerpf(night, float(Data.bal("player.sight_day", 22.0)), day)
	base *= lerpf(0.5, 1.0, weather.visibility())
	base *= survivor.fx("vision_range") * float(survivor.survival.modifiers(survivor.body)["vision"])
	if player.flashlight_on:
		base = maxf(base, 13.0)
	return base


## Distance (tiles) at which the player hears a moving zombie even when it is
## out of sight or behind a wall (the hearing_range trait scales it).
func player_hearing_range() -> float:
	return float(Data.bal("player.hearing_range", 5.0)) * survivor.fx("hearing_range")


## True when the player has line of sight to [param p] (and it is in the
## vision cone unless very close).
func player_can_see(p: Vector2) -> bool:
	var to := p - player.world_pos
	var d := to.length()
	if d < 1.6:
		return true
	if bool(Settings.get_value("graphics", "vision_cone")):
		var ang := absf(player.facing.angle_to(to))
		var half := deg_to_rad(float(Data.bal("player.vision_cone_deg", 150.0)) * 0.5)
		if ang > half and d > 3.0:
			return false
	return physics.line_of_sight(player.world_pos, p)


func toggle_flashlight() -> void:
	var fl := survivor.find_tag("light_source")
	if fl.is_empty():
		message(Data.t("msg_no_flashlight"), "info")
		player.flashlight_on = false
		return
	if fl.has("bat") and float(fl["bat"]) <= 0.0:
		message(Data.t("msg_flashlight_dead"), "warn")
		player.flashlight_on = false
		return
	player.flashlight_on = not player.flashlight_on
	Audio.play_at("click", player.world_pos, -10.0)


## World point the player is pointing at. With the mouse it is the cursor.
## With a controller it depends on [param mode]: "aim" follows the right
## stick (aim assist on an idle stick, if enabled), "place" follows the stick
## without assist (building), and "use" stays within reach for interacting.
func pointer_world(mode: String) -> Vector2:
	if not Pad.using_pad or player == null:
		return Iso.to_world(get_global_mouse_position())
	var stick := Pad.aim_vector()
	if mode == "use":
		return PadAim.focus_point(player.world_pos, player.facing, stick)
	var near: Array = []
	var assist := mode == "aim" and bool(Settings.get_value("gamepad", "aim_assist", true))
	if assist and stick == Vector2.ZERO:
		for z: Zombie in zombies.query(player.world_pos, PadAim.ASSIST_RANGE):
			near.append(z.pos)
	return PadAim.aim_point(player.world_pos, player.facing, stick, near, assist)


## True while a menu, window or the pause screen is open: the controller
## then moves the mouse cursor instead of the character (see the Pad autoload).
func pad_ui_mode() -> bool:
	if windows == null or pause_menu == null or player == null:
		return true
	return _ended or player.state == "dead" or pause_menu.visible or windows.blocks_input()


## Equips the next (+1) or previous (-1) weapon or tool on the hotbar, for
## controllers (D-pad left/right). Food, medicine and other usable items are
## skipped so cycling never eats or uses anything.
func cycle_hotbar(step: int) -> void:
	var bar: Array = []
	for id in survivor.hotbar:
		var cat := str(Data.item(str(id)).get("category", "")) if str(id) != "" else ""
		bar.append(str(id) if cat in ["melee", "firearm"] else "")
	var cur: Dictionary = survivor.equip["primary"]
	var from := bar.find(str(cur["id"])) if not cur.is_empty() else -1
	if from < 0:
		from = -1 if step > 0 else 0
	var i := PadAim.next_slot(bar, from, step)
	if i >= 0:
		use_hotbar(i)


## Controller menu (Back/View button): every window the keyboard opens with a
## key, plus quick save.
func open_pad_menu() -> void:
	var opts: Array = []
	for w in ["inventory", "crafting", "build", "health", "skills", "map", "journal", "catalog"]:
		var win: String = w
		opts.append({"label": Data.t("action." + win), "fn": func() -> void: windows.toggle(win)})
	opts.append({"label": Data.t("action.quick_save"), "fn": func() -> void:
		if save():
			message(Data.t("msg_saved"), "info")})
	Pad.warp_to(get_viewport().get_visible_rect().size * 0.5)
	windows.show_context(opts)


## Uses/equips the item assigned to hotbar slot [param i].
func use_hotbar(i: int) -> void:
	var id := str(survivor.hotbar[i]) if i < survivor.hotbar.size() else ""
	if id == "":
		return
	var cur: Dictionary = survivor.equip["primary"]
	if not cur.is_empty() and str(cur["id"]) == id:
		survivor.unequip("primary")
		player.refresh_look()
		return
	for inv in survivor.inventories():
		var it: Dictionary = (inv as Inventory).find(id)
		if not it.is_empty():
			interactions.use_item(it)
			return
	message(Data.t("msg_hotbar_missing", [Data.item_name(id)]), "dim")


# --- Death -----------------------------------------------------------------

func _die(cause: String) -> void:
	if _dead:
		return
	_dead = true
	stop_sleep()
	if not vehicles.driving.is_empty():
		# Out of the car first, so the body (and any dropped items) lie beside it.
		vehicles.driving["speed"] = 0.0
		vehicles.exit_vehicle()
	player.die()
	var c := cause
	if c in ["scratch", "laceration", "bite", "deep", "bullet", "glass"]:
		c = "bleeding"
	elif c == "burn":
		c = "fire"
	if c == "":
		c = "unknown"
	Audio.play_ui("death", -2.0)
	Events.player_died.emit(c)
	if story != null:
		_story_died(c)
		return
	if Respawn.enabled(options):
		_die_and_wait(c)
		return
	var s := survivor
	var skills := {}
	for sk in Skills.IDS:
		skills[sk] = s.skills.level(sk)
	var date: Array = clock.date()
	var run := {
		"name": str(s.profile.get("name", "")), "profession": str(s.profile.get("profession", "")),
		"mode": mode_id, "days": snappedf(clock.days_survived(), 0.01),
		"hours": int(fmod(clock.hours, 24.0)), "kills": int(s.stats.get("kills", 0)),
		"distance_km": snappedf(float(s.stats.get("distance", 0.0)) / 1000.0, 0.01),
		"skills": skills, "built": int(s.stats.get("built", 0)), "crafted": int(s.stats.get("crafted", 0)),
		"memories": int(s.stats.get("memories", 0)), "cause": c,
		"date_string": "%02d/%02d/%d" % [int(date[2]), int(date[1]), int(date[0])],
	}
	SaveManager.record_run(run)  # fills run["new_best"]; returns the records
	var rec := SaveManager.load_records()
	run["best_days"] = rec.get("best_days", 0.0)
	run["best_kills"] = rec.get("best_kills", 0)
	Router.last_run = run
	# Permadeath: the save slot is removed.
	SaveManager.delete_slot(slot)
	message(Data.t("msg_you_died"), "danger")
	var t := get_tree().create_timer(4.0)
	t.timeout.connect(func() -> void:
		_ended = true
		Router.go("death"))


## Death in a mode that respawns: the run goes on. The inventory rule is
## applied where the survivor fell, then the "You died" panel waits for the
## player to respawn.
func _die_and_wait(cause: String) -> void:
	survivor.stats["deaths"] = int(survivor.stats.get("deaths", 0)) + 1
	Respawn.on_death(self, player.tile(), map_pos())
	message(Data.t("msg_you_died"), "danger")
	var t := get_tree().create_timer(float(Data.bal("respawn.overlay_delay_s", 2.5)))
	t.timeout.connect(func() -> void: _show_respawn_overlay(cause))


func _show_respawn_overlay(cause: String) -> void:
	if not _dead or _ended or is_instance_valid(_respawn_overlay):
		return
	_respawn_overlay = RespawnOverlay.new()
	_respawn_overlay.setup(cause, not survivor.spawn_bed.is_empty(), Respawn.mode_of(options))
	_ui_layer.add_child(_respawn_overlay)
	_respawn_overlay.respawn_requested.connect(respawn)
	_respawn_overlay.quit_requested.connect(func() -> void:
		respawn()
		_ended = true
		Router.go("menu"))


## Brings the survivor back after a death (death modes other than
## permadeath): full health and fresh needs, at the last bed slept in or
## the world spawn, then saves. Does nothing while alive.
func respawn() -> void:
	if not _dead or not Respawn.enabled(options):
		return
	if is_instance_valid(_respawn_overlay):
		_respawn_overlay.queue_free()
	_respawn_overlay = null
	Respawn.revive(survivor)
	var sp := Respawn.find_spawn(self)
	var pos: Vector2 = sp["pos"]
	player.world_pos = pos
	player.revive()
	player.sync()
	streamer.ensure_around(pos)
	zombies.despawn_within(pos, float(Data.bal("respawn.clear_radius", 10.0)))
	snap_camera()
	_dead = false
	if bool(sp["lost_bed"]):
		message(Data.t("msg_bed_missing"), "warn")
	message(Data.t("msg_respawned_bed" if bool(sp["bed"]) else "msg_respawned_start"), "good")
	# Waking up right on the spot (no bed, died at the start) needs no skull.
	_check_death_spot()
	if not survivor.death_spot.is_empty():
		message(Data.t("msg_items_left"), "info")
	save()


## Sleeps in bed object [param oid]; a bed (not a sofa) also becomes the
## respawn point.
func sleep_in_bed(oid: int, quality: float) -> void:
	if Respawn.set_bed(self, oid) and Respawn.enabled(options):
		message(Data.t("msg_spawn_set"), "good")
	start_sleep(quality)


## Takes the skull off the map as soon as the survivor passes by the spot
## (checked every frame, so running or driving past still counts). What
## was left there stays on the ground.
func _check_death_spot() -> void:
	var ds := survivor.death_spot
	if ds.is_empty() or _dead:
		return
	var c := Vector2(int(ds.get("x", 0)), int(ds.get("y", 0))) + Vector2(0.5, 0.5)
	if player.world_pos.distance_to(c) <= float(Data.bal("respawn.death_spot_clear_dist", 2.0)):
		survivor.death_spot = {}


# --- Story mode ------------------------------------------------------------

## Switches the town's power and water (story chapters: the city goes dark
## on the 11th of March, the water stays on until the end).
func set_utilities(p: bool, w: bool) -> void:
	if power_on and not p:
		power_off_hours = clock.hours
	elif p:
		power_off_hours = -1.0
	var changed := p != power_on or w != water_on
	power_on = p
	water_on = w
	if changed:
		Events.utilities_changed.emit(power_on, water_on)


## Moves the player to [param p] (a story cut), with any followers.
func story_teleport(p: Vector2) -> void:
	if not vehicles.driving.is_empty():
		vehicles.driving["speed"] = 0.0
		vehicles.exit_vehicle()
	streamer.ensure_around(p)
	player.world_pos = physics.resolve(p, Player.RADIUS)
	player.sync()
	snap_camera()
	if story != null:
		story.cast.on_teleport(player.world_pos)


## After the story changed the date and hour: the light, sounds and music follow.
func on_story_time_jump() -> void:
	_update_ambient()
	_music_calm_t = 0.0


## [param n] fires within [param r] tiles of [param p] (the hospital falls, the city burns).
func story_fires(p: Vector2, r: float, n: int) -> void:
	for i in n:
		var q := p + Vector2.from_angle(rng.randf() * TAU) * r * sqrt(rng.randf())
		fires.ignite(Vector2i(int(floor(q.x)), int(floor(q.y))), -1.0, true)


## Stores the current state as the chapter's checkpoint (dying goes back here).
func story_checkpoint() -> void:
	if story == null or _dead:
		return
	if streamer != null:
		streamer.flush_staged()
	save()
	SaveManager.save_checkpoint(slot, SaveManager.load_game(slot))


## Goes back to the last checkpoint (after dying, or when the chapter
## script says so: seen by the soldiers, a protected person died...).
func story_retry() -> void:
	var cp := SaveManager.load_checkpoint(slot)
	if cp.is_empty():
		push_warning("GameSession: no story checkpoint in %s" % slot)
		return
	SaveManager.save_game(slot, cp, _save_meta())
	_ended = true
	Router.pending_load_slot = slot
	Router.go("game")


func _story_died(cause: String) -> void:
	message(Data.t("msg_you_died"), "danger")
	var t := get_tree().create_timer(float(Data.bal("story.death_screen_delay_s", 2.0)))
	t.timeout.connect(func() -> void:
		if is_instance_valid(story_ui):
			story_ui.show_death(cause))


func _on_story_chapter_finished(id: String) -> void:
	var next := StoryData.next_chapter(id)
	StoryProfile.chapter_done(id)
	var carry := story.carry()
	carry["survivor"] = survivor.to_dict()
	carry["slot"] = slot
	if next == "":
		# The last chapter always ends with an ending; this is only a safety net.
		_on_story_ending(StoryLogic.ending(story.state.flags))
		return
	story_ui.show_chapter_done(id, func() -> void: start_story_chapter(next, carry))


## Leaves this chapter's world and starts chapter [param id] with [param carry].
func start_story_chapter(id: String, carry: Dictionary) -> void:
	Router.pending_world = {"mode": "story", "chapter": id, "carry": carry}
	Router.pending_load_slot = ""
	_ended = true
	Router.go("game")


func _on_story_ending(kind: String) -> void:
	StoryProfile.ending_seen(kind)
	# The story is over: its save no longer continues anywhere, and the
	# world stops (the ending screens run on their own).
	SaveManager.delete_slot(slot)
	_ended = true
	story_ui.show_ending(kind, story.state.flags)


# --- Save / load -----------------------------------------------------------

func save() -> bool:
	if _dead:
		return false
	if streamer != null:
		streamer.flush_staged()
	var state := {
		"mode": mode_id, "options": options, "seed": world_seed,
		"world": world.to_dict(), "clock": clock.to_dict(), "weather": weather.to_dict(),
		"survivor": survivor.to_dict(), "zombies": zombies.to_save(), "loot": loot.to_save(),
		"player": {"x": player.world_pos.x, "y": player.world_pos.y, "fx": player.facing.x, "fy": player.facing.y,
			"flash": player.flashlight_on},
		"util": {"power_day": power_off_day, "water_day": water_off_day, "power_off_hours": power_off_hours},
		"events": director.to_save(),
		"interactions": interactions.to_save(),
		"npcs": npcs.to_save(),
	}
	if story != null:
		state["story"] = story.to_save()
		state["util"]["power_on"] = power_on
		state["util"]["water_on"] = water_on
	var ok := SaveManager.save_game(slot, state, _save_meta())
	if not ok:
		message(Data.t("msg_save_failed"), "danger")
	return ok


func _save_meta() -> Dictionary:
	var meta := {"name": str(survivor.profile.get("name", "")), "profession": str(survivor.profile.get("profession", "")),
		"days": snappedf(clock.days_survived(), 0.1), "mode": mode_id, "kills": int(survivor.stats.get("kills", 0))}
	if story != null:
		meta["chapter"] = story.state.chapter
		meta["chapter_title"] = str(story.chapter.get("title", ""))
	return meta


func _load(slot_name: String) -> bool:
	var st := SaveManager.load_game(slot_name)
	if st.is_empty():
		return false
	slot = slot_name
	mode_id = str(st.get("mode", "survivor"))
	options = st.get("options", {})
	world_seed = int(st.get("seed", 1))
	rng.seed = world_seed ^ int(Time.get_ticks_usec())
	world = WorldData.from_dict(st.get("world", {}))
	if world == null:
		push_warning("GameSession: save %s uses the old fixed-map format" % slot_name)
		return false
	clock = GameClock.new(float(options.get("day_length_minutes", 60.0)))
	clock.from_dict(st.get("clock", {}))
	weather = Weather.new(rng)
	weather.from_dict(st.get("weather", {}))
	weather.intensity = float(options.get("weather_extremes", 1.0))
	survivor = Survivor.new(rng)
	survivor.from_dict(st.get("survivor", {}))
	survivor.survival.needs_mult = float(options.get("needs_mult", 1.0))
	loot = LootSystem.new(world_seed, float(options.get("loot_mult", 1.0)))
	loot.from_save(st.get("loot", {}))
	var u: Dictionary = st.get("util", {})
	power_off_day = int(u.get("power_day", 14))
	water_off_day = int(u.get("water_day", 14))
	power_off_hours = float(u.get("power_off_hours", -1.0))
	_make_systems()
	npcs.from_save(st.get("npcs", {}), world_seed)
	streamer = SectorStreamer.new(self, world, world_seed)
	streamer.story_map = mode_id == "story"
	zombies.from_save(st.get("zombies", {}))
	var pd: Dictionary = st.get("player", {})
	player.setup(self, survivor, Vector2(float(pd.get("x", world.spawn_point.x)), float(pd.get("y", world.spawn_point.y))))
	streamer.ensure_around(player.world_pos)
	player.facing = Vector2(float(pd.get("fx", 0.7)), float(pd.get("fy", 0.7))).normalized()
	player.flashlight_on = bool(pd.get("flash", false))
	director.from_save(st.get("events", {}))
	interactions.from_save(st.get("interactions", {}))
	power_on = clock.days_survived_int() < power_off_day
	water_on = clock.days_survived_int() < water_off_day
	if mode_id == "story":
		power_on = bool(u.get("power_on", true))
		water_on = bool(u.get("water_on", true))
		_make_story()
		story.from_save(st.get("story", {}))
	return true


func _exit_tree() -> void:
	if streamer != null:
		streamer.shutdown()
	# Positional loops (trio, motorbike, orelhao) belong to this world.
	Audio.stop_all_loops()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and not _dead and not _ended and world != null:
		save()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and _dead and not _ended and world != null and story != null:
		# Closing the window while dead in the story: continue from the checkpoint.
		var cp := SaveManager.load_checkpoint(slot)
		if not cp.is_empty():
			SaveManager.save_game(slot, cp, _save_meta())
	elif what == NOTIFICATION_WM_CLOSE_REQUEST and _dead and not _ended and world != null and Respawn.enabled(options):
		# Closing the window while dead must not undo the death: respawn
		# (which saves) first.
		respawn()
