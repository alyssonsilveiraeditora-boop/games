extends Node
## Loads a save made by an older version, walks into new sectors and climbs
## the stairs of a new building with floors. Prints "compat:" lines.
var game: GameSession


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var slot := "compat_old"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--slot="):
			slot = a.substr(7)
	Router.pending_load_slot = slot
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	for i in 5:
		await get_tree().process_frame
	game = get_tree().current_scene as GameSession
	print("compat: loaded=", game != null and game.player != null, " buildings=", game.world.buildings.size(), " pockets=", game.world.pockets.size())
	var old_ids := {}
	for b: Dictionary in game.world.buildings:
		old_ids[int(b["id"])] = int(b.get("floors", 0))
	var start := game.player.world_pos
	var tall := {}
	for i in 1200:
		var p := start + Vector2(0.0, float(i) * 1.5)
		game.player.world_pos = p
		game.player.sync()
		if i % 40 == 0:
			game.streamer.ensure_around(p)
			for b: Dictionary in game.world.buildings:
				if not old_ids.has(int(b["id"])) and int(b.get("floors", 0)) > 0 and not b.has("level"):
					tall = b
			if not tall.is_empty():
				break
		await get_tree().process_frame
	var old_with_floors := 0
	for id: int in old_ids:
		old_with_floors += 1 if old_ids[id] > 0 else 0
	print("compat: old buildings with floors=", old_with_floors, " new tall building=", tall.get("type", "none"), " floors=", tall.get("floors", 0))
	if not tall.is_empty():
		var rc: Array = tall["rect"]
		var core := Vector2i(int(rc[0]) + int(tall["stair"][0]), int(rc[1]) + int(tall["stair"][1]))
		game.player.world_pos = Vector2(Levels.landing(core, 0)) + Vector2(0.5, 0.55)
		game.player.sync()
		game.streamer.ensure_around(game.player.world_pos)
		await get_tree().process_frame
		var oid := -1
		for o_id: int in game.world.objects.keys():
			var o: Dictionary = game.world.objects[o_id]
			if str(o["type"]) == "stairs_up" and Vector2(float(o["x"]) + 0.5, float(o["y"]) + 1.0).distance_to(game.player.world_pos) < 4.0:
				oid = o_id
		var ok := oid >= 0 and game.stairs.travel(oid)
		for i in 3:
			await get_tree().process_frame
		print("compat: climbed=", ok, " level=", game.player_level(), " walkable=", game.world.walkable(game.player.tile().x, game.player.tile().y))
		game.slot = slot + "_new"
		print("compat: resaved=", game.save())
	for i in 30:
		await get_tree().process_frame
	print("compat: alive=", game.player.state != "dead")
	get_tree().quit(0)
