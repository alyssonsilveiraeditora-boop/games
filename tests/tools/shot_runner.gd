extends Node
## Body of shot_game.gd: starts a fixed-seed run and captures screens.

const SEED := 12345


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return def


func _ready() -> void:
	var out := _arg("out", "production/qa/evidence")
	var hour := float(_arg("hour", "-1"))
	var wins := _arg("windows", "")
	var prefix := _arg("prefix", "game")
	if not out.begins_with("/"):
		out = ProjectSettings.globalize_path("res://" + out)
	DirAccess.make_dir_recursive_absolute(out)
	var mode: Dictionary = Data.modes.get("survivor", {})
	Router.pending_world = {"mode": "survivor", "options": (mode.get("options", {}) as Dictionary).duplicate(true), "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	Settings.values["game"]["tutorial"] = false
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await get_tree().create_timer(0.5).timeout
	var game := get_tree().current_scene as GameSession
	if game == null:
		push_error("shot: no game")
		get_tree().quit(1)
		return
	if hour >= 0.0:
		game.clock.hours = hour
	await get_tree().create_timer(2.5).timeout
	_save(out, prefix + "_world")
	for w in wins.split(",", false):
		if w == "loot":
			for oid: int in game.world.objects.keys():
				var o: Dictionary = game.world.objects[oid]
				if o.has("cont") and o["cont"] is Dictionary and game.player.world_pos.distance_to(Vector2(float(o["x"]), float(o["y"]))) < 12.0:
					game.player.world_pos = Vector2(float(o["x"]) + 0.5, float(o["y"]) + 1.5)
					game.player.sync()
					game.interactions.open_object_container(oid)
					break
		else:
			game.windows.toggle(w)
		await get_tree().create_timer(0.6).timeout
		_save(out, prefix + "_" + w)
		game.windows.close_all()
		await get_tree().create_timer(0.2).timeout
	if game.slot != "":
		SaveManager.delete_slot(game.slot)
	get_tree().quit(0)


func _save(out: String, name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var path := out.path_join(name + ".png")
	img.save_png(path)
	print("shot: ", path)
