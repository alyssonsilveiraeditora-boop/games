extends Node
## See respawn_run.gd.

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
		print("RESPAWN: PASS ", id)
	else:
		failed += 1
		print("RESPAWN: FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _boot(death_mode: String) -> void:
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	if death_mode != "":
		opts["death_mode"] = death_mode
	else:
		opts.erase("death_mode")
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	game.zombies.despawn_within(game.player.world_pos, 60.0)


func _load(slot_name: String) -> void:
	Router.pending_load_slot = slot_name
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession


func _slots() -> PackedStringArray:
	var d := DirAccess.open("user://saves")
	return d.get_directories() if d else PackedStringArray()


func _count(id: String) -> int:
	var n := 0
	for inv: Inventory in game.survivor.inventories():
		for it: Dictionary in inv.items:
			if str(it["id"]) == id:
				n += int(it.get("n", 1))
	return n


func _give_kit() -> void:
	var s := game.survivor
	s.main.add(Items.make("chips", 3))
	s.main.add(Items.make("bandage", 2))
	s.equip["primary"] = Items.make("kitchen_knife")


## A bed on a street-level building near the player with a free spot beside
## it: its object id, or -1.
func _bed_near(on_level: bool = false) -> int:
	var w := game.world
	var best := -1
	var best_d := INF
	for oid: int in w.objects.keys():
		var o: Dictionary = w.objects[oid]
		if not Respawn.is_bed(str(o.get("type", ""))):
			continue
		var t := Vector2i(int(o["x"]), int(o["y"]))
		if Levels.is_pocket_tile(t.x, t.y) != on_level:
			continue
		if Respawn.beside(game, t) == Vector2.INF:
			continue
		var d := Vector2(t).distance_to(game.player.world_pos)
		if d < best_d:
			best_d = d
			best = oid
	return best


func _stand_by(oid: int) -> void:
	var o: Dictionary = game.world.objects[oid]
	var p := Respawn.beside(game, Vector2i(int(o["x"]), int(o["y"])))
	game.player.world_pos = p
	game.player.sync()
	await _frames(2)


## Dies, waits for the respawn panel and presses Respawn. Returns whether
## the panel appeared.
func _die_and_respawn(cause: String = "bite") -> bool:
	game._die(cause)
	await _wait(float(Data.bal("respawn.overlay_delay_s", 2.5)) + 0.6)
	var ov := game._respawn_overlay
	if not is_instance_valid(ov):
		return false
	ov.respawn_button().pressed.emit()
	await _frames(3)
	return true


func _run() -> void:
	_backup_user_files()
	await _keep()
	await _drop()
	await _drop_at_start()
	await _lose()
	await _upper_floor()
	await _close_while_dead()
	await _new_game_screen()
	await _permadeath()
	_finish()


# --- keep: a bed, the panel, kept items, save/load, a destroyed bed ----------

func _keep() -> void:
	await _boot("keep")
	_give_kit()
	var chips0 := _count("chips")
	var bed := _bed_near()
	_check("a bed with a free spot is near the start", bed >= 0)
	if bed < 0:
		return
	await _stand_by(bed)
	var bo: Dictionary = game.world.objects[bed]
	var bed_t := Vector2i(int(bo["x"]), int(bo["y"]))
	game.survivor.survival.sleepiness = 60.0
	game.sleep_in_bed(bed, 1.0)
	game.stop_sleep()
	_check("sleeping in a bed sets the respawn point",
		int(game.survivor.spawn_bed.get("x", -1)) == bed_t.x and int(game.survivor.spawn_bed.get("y", -1)) == bed_t.y,
		str(game.survivor.spawn_bed))
	_check("the respawn bed shows on the map", game.survivor.spawn_bed.has("map"))
	# A sofa never becomes the respawn point.
	var sofa := -1
	for oid: int in game.world.objects.keys():
		if str((game.world.objects[oid] as Dictionary).get("type", "")) == "sofa":
			sofa = oid
			break
	if sofa >= 0:
		var before: Dictionary = game.survivor.spawn_bed.duplicate()
		game.survivor.survival.sleepiness = 10.0
		game.sleep_in_bed(sofa, 0.75)
		_check("a sofa is not a respawn point", game.survivor.spawn_bed == before)
	game.survivor.survival.sleepiness = 10.0
	game.save()
	var slot := game.slot
	# Walk away and die far from the bed.
	var far := game.world.spawn_point + Vector2(18, 6)
	game.player.world_pos = game.physics.resolve(far, Player.RADIUS)
	game.player.sync()
	await _frames(2)
	game.survivor.body.inflict("arm_l", "bite", 1.0, 10.0, 1.0)
	game.survivor.survival.hunger = 90.0
	# Zombies waiting in the bedroom must not get a free kill on respawn.
	var bed_c := Vector2(bed_t) + Vector2(0.5, 0.5)
	for i in 3:
		game.zombies.spawn_zombie(game.physics.resolve(bed_c + Vector2(2.0 + i, 1.0), 0.3))
	var waiting := 0
	for z in game.zombies.zombies:
		if z.pos.distance_to(bed_c) < 8.0:
			waiting += 1
	var shown := await _die_and_respawn()
	_check("the respawn panel appears after death", shown)
	_check("dying in a respawn mode keeps the save", slot in _slots(), slot)
	_check("respawning brings the survivor back", not game._dead and game.player.state == "normal" and not game.survivor.body.is_dead(),
		"dead %s state %s" % [game._dead, game.player.state])
	_check("respawn restores health and cures the bite", game.survivor.body.health >= 99.9 and game.survivor.body.zombie_infection == 0.0 and not game.survivor.body.infected,
		"hp %.1f zinf %.2f" % [game.survivor.body.health, game.survivor.body.zombie_infection])
	_check("respawn resets hunger", game.survivor.survival.hunger <= 25.0, "%.1f" % game.survivor.survival.hunger)
	_check("keep mode keeps the inventory", _count("chips") == chips0 and str((game.survivor.equip["primary"] as Dictionary).get("id", "")) == "kitchen_knife",
		"chips %d of %d" % [_count("chips"), chips0])
	var dist := game.player.world_pos.distance_to(Vector2(bed_t) + Vector2(0.5, 0.5))
	_check("the survivor wakes up beside the bed", dist < 3.0 and game.world.building_at(game.player.tile().x, game.player.tile().y) == game.world.building_at(bed_t.x, bed_t.y),
		"%.2f tiles away" % dist)
	var close := 0
	for z in game.zombies.zombies:
		if z.state != "dead" and z.pos.distance_to(game.player.world_pos) < float(Data.bal("respawn.clear_radius", 10.0)) - 0.5:
			close += 1
	_check("no zombie waits at the respawn spot", close == 0 and waiting > 0, "%d near, %d placed before" % [close, waiting])
	_check("the death is counted", int(game.survivor.stats.get("deaths", 0)) == 1)
	# Save, load: the bed and the rule are still there.
	game.save()
	await _load(slot)
	_check("the respawn bed survives save and load", int(game.survivor.spawn_bed.get("x", -1)) == bed_t.x)
	_check("the death rule survives save and load", Respawn.mode_of(game.options) == "keep", str(game.options.get("death_mode", "")))
	# The bed is destroyed: back to the world spawn, and the bed is forgotten.
	game.streamer.ensure_around(Vector2(bed_t))
	var gone := -1
	for oid: Variant in game.world.obj_at.get(game.world.idx(bed_t.x, bed_t.y), []):
		if Respawn.is_bed(str((game.world.objects.get(int(oid), {}) as Dictionary).get("type", ""))):
			gone = int(oid)
	if gone >= 0:
		game.world.remove_object(gone)
	game.zombies.despawn_within(game.world.spawn_point, 30.0)
	await _die_and_respawn("fire")
	var to_spawn := game.player.world_pos.distance_to(game.world.spawn_point)
	_check("a destroyed bed sends you to the start", gone >= 0 and to_spawn < 2.0, "removed %d, %.2f from spawn" % [gone, to_spawn])
	_check("a destroyed bed is forgotten", game.survivor.spawn_bed.is_empty())


# --- drop: items on the ground where you fell, marked, picked up ----------------

func _drop() -> void:
	await _boot("drop")
	_give_kit()
	# Die away from the start, where a bedless survivor wakes up.
	game.player.world_pos = game.physics.resolve(game.world.spawn_point + Vector2(14, 8), Player.RADIUS)
	game.player.sync()
	await _frames(2)
	var t := game.player.tile()
	var before := game.world.ground_items(t.x, t.y).size()
	await _die_and_respawn()
	var ground: Array = game.world.ground_items(t.x, t.y)
	var ids: Array = []
	for it: Dictionary in ground:
		ids.append(str(it["id"]))
	_check("drop mode leaves the items where you died", "chips" in ids and "kitchen_knife" in ids, str(ids))
	_check("drop mode respawns with nothing", _count("chips") == 0 and (game.survivor.equip["primary"] as Dictionary).is_empty())
	_check("drop mode marks the spot", int(game.survivor.death_spot.get("x", -1)) == t.x and game.survivor.death_spot.has("map"),
		str(game.survivor.death_spot))
	_check("without a bed you wake up at the start", game.player.world_pos.distance_to(game.world.spawn_point) < 2.0)
	# Away from the spot the skull stays on the map.
	await _frames(10)
	_check("the skull stays while you are away", not game.survivor.death_spot.is_empty())
	# Run past it (1.5 tiles to the side, without stopping or picking
	# anything up): the skull goes, the items stay.
	var c := Vector2(t) + Vector2(0.5, 0.5)
	var path_y := 1.5
	for i in 12:
		game.player.world_pos = c + Vector2(-3.0 + i * 0.55, path_y)
		game.player.sync()
		await _frames(1)
	_check("the skull goes as soon as you pass by", game.survivor.death_spot.is_empty(), str(game.survivor.death_spot))
	_check("passing by leaves the items on the ground", game.world.ground_items(t.x, t.y).size() == ground.size() and ground.size() > 0,
		"%d on the ground" % game.world.ground_items(t.x, t.y).size())
	_check("the ground had nothing before", before == 0, str(before))


func _drop_at_start() -> void:
	await _boot("drop")
	_give_kit()
	await _die_and_respawn()
	_check("waking up on your own items needs no skull", game.survivor.death_spot.is_empty() and _count("chips") == 0,
		str(game.survivor.death_spot))


# --- lose: everything is gone ------------------------------------------------

func _lose() -> void:
	await _boot("lose")
	_give_kit()
	var t := game.player.tile()
	var before := game.world.ground_items(t.x, t.y).size()
	await _die_and_respawn()
	_check("lose mode empties the inventory", _count("chips") == 0 and _count("bandage") == 0 and (game.survivor.equip["primary"] as Dictionary).is_empty())
	_check("lose mode leaves nothing on the ground", game.world.ground_items(t.x, t.y).size() == before)
	_check("lose mode leaves no mark", game.survivor.death_spot.is_empty())


# --- a bed upstairs ---------------------------------------------------------------

func _upper_floor() -> void:
	await _boot("keep")
	# The nearest stairs up that lead somewhere.
	var stairs := -1
	var best := INF
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if str(o.get("type", "")) != "stairs_up" or Levels.is_pocket_tile(int(o["x"]), int(o["y"])):
			continue
		if game.stairs.destination(o).is_empty():
			continue
		var d := Vector2(int(o["x"]), int(o["y"])).distance_to(game.player.world_pos)
		if d < best:
			best = d
			stairs = oid
	if stairs < 0:
		_check("a bed upstairs is a respawn point", false, "no stairs near the start")
		return
	game.stairs.travel(stairs)
	await _frames(3)
	var level := game.player_level()
	var bed := _bed_near(true)
	if bed < 0:
		# Climb once more (an office floor may have no bed).
		for oid: int in game.world.objects.keys():
			var o2: Dictionary = game.world.objects[oid]
			if str(o2.get("type", "")) == "stairs_up" and Levels.is_pocket_tile(int(o2["x"]), int(o2["y"])) \
					and o2["x"] is int and Vector2(int(o2["x"]), int(o2["y"])).distance_to(game.player.world_pos) < 30.0:
				game.stairs.travel(oid)
				await _frames(3)
				bed = _bed_near(true)
				break
	if bed < 0:
		_check("a bed upstairs is a respawn point", false, "no bed on level %d" % level)
		return
	await _stand_by(bed)
	var bo: Dictionary = game.world.objects[bed]
	var bed_t := Vector2i(int(bo["x"]), int(bo["y"]))
	var up_level := game.player_level()
	game.survivor.survival.sleepiness = 10.0
	game.sleep_in_bed(bed, 1.0)
	# Back down to the street, then die there.
	game.player.world_pos = game.physics.resolve(game.world.spawn_point, Player.RADIUS)
	game.player.sync()
	game.streamer.ensure_around(game.player.world_pos)
	await _frames(3)
	await _die_and_respawn()
	var dist := game.player.world_pos.distance_to(Vector2(bed_t) + Vector2(0.5, 0.5))
	_check("a bed upstairs is a respawn point", game.player_level() == up_level and up_level > 0 and dist < 3.0,
		"level %d (bed on %d), %.2f tiles away" % [game.player_level(), up_level, dist])


# --- closing the window while dead ---------------------------------------------

func _close_while_dead() -> void:
	await _boot("keep")
	game.save()
	var slot := game.slot
	game._die("bite")
	await _frames(2)
	game._notification(NOTIFICATION_WM_CLOSE_REQUEST)
	await _frames(2)
	_check("closing the window while dead respawns and saves", not game._dead and slot in _slots())
	await _load(slot)
	_check("the reloaded survivor is alive", not game.survivor.body.is_dead() and game.survivor.body.health >= 99.9,
		"hp %.1f" % game.survivor.body.health)


# --- the choice on the new game screen ----------------------------------------------

func _new_game_screen() -> void:
	Router.pending_world = {}
	get_tree().change_scene_to_file("res://src/scenes/new_game.tscn")
	await _frames(4)
	var ng := get_tree().current_scene
	_check("a new game starts with permanent death", str(ng._merged_options().get("death_mode", "")) == "permadeath")
	_check("the new game screen lists every death rule", ng._death_pick.item_count == Respawn.MODES.size(), str(ng._death_pick.item_count))
	ng._death_pick.select(2)
	ng._death_pick.item_selected.emit(2)
	for id: String in ["survivor", "apocalypse", "builder", "sandbox"]:
		ng._select(id)
		if str(ng._merged_options().get("death_mode", "")) != "drop":
			_check("the death rule applies to every mode", false, id)
			return
	_check("the death rule applies to every mode", true)
	_check("the choice shows its description", ng._death_desc.text != "")


# --- permanent death (and saves without the option) ----------------------------------

func _permadeath() -> void:
	await _boot("")
	game.save()
	var slot := game.slot
	game._die("bite")
	await _wait(float(Data.bal("respawn.overlay_delay_s", 2.5)) + 0.6)
	_check("permanent death shows no respawn panel", not is_instance_valid(game._respawn_overlay))
	_check("permanent death deletes the save", not slot in _slots(), slot)
	await _wait(2.0)
	_check("permanent death goes to the death screen", get_tree().current_scene != null and get_tree().current_scene.scene_file_path.ends_with("death_screen.tscn"),
		get_tree().current_scene.scene_file_path if get_tree().current_scene else "none")


# --- user files ---------------------------------------------------------------------

func _backup_user_files() -> void:
	_records = FileAccess.get_file_as_string("user://records.json") if FileAccess.file_exists("user://records.json") else ""
	_platform = FileAccess.get_file_as_string("user://platform.json") if FileAccess.file_exists("user://platform.json") else ""
	_settings = FileAccess.get_file_as_string(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else ""
	_slots_before = _slots()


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
	print("RESPAWN: %d passed, %d failed" % [passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)
