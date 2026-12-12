extends "res://tests/integration/story_runner.gd"
## Walks the Vale do Turvo in a story game (chapter 3, daytime) and takes a
## picture at each spot of a list, to judge how full the map looks.
## Started by story_tour.gd. Spots: -- --spots=sx,sy,x,y;sx,sy,x,y...
## (map-local sector and tile); the default list covers every district.

const SPOTS := [[4, 2, 32, 32], [6, 1, 32, 32], [5, 1, 32, 20], [6, 3, 32, 50], [4, 4, 32, 10],
	[1, 6, 32, 32], [6, 8, 32, 32], [6, 9, 32, 32], [2, 4, 32, 32], [7, 6, 32, 32],
	[5, 8, 20, 32], [8, 10, 32, 32]]


func _run() -> void:
	_slots_before = _slots()
	_profile = FileAccess.get_file_as_string(StoryProfile.PATH) if FileAccess.file_exists(StoryProfile.PATH) else ""
	var spots: Array = SPOTS
	var out := "story_tour"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--spots="):
			spots = []
			for s in a.substr(8).split(";"):
				var v := s.split(",")
				spots.append([int(v[0]), int(v[1]), int(v[2]), int(v[3])])
		elif a.begins_with("--out="):
			out = a.substr(6)
	await _start("ch3", {})
	await _frames(30)
	if "--say" in OS.get_cmdline_user_args():
		# Picture of the dialogue box (and the say view the UI reads).
		while game.story.is_frozen():
			game.story.advance()
			game.story.skip()
			await _frames(2)
		game.story._push_front([{"say": [["quim", "story_chat_none"], ["player", "story_chat_none"]]}])
		game.story._touch()
		game.story._run_queue()
		await _frames(20)
		print("TOUR: view say=", game.story.view()["say"], " panel visible=", game.story_ui._say_panel.visible, " rect=", game.story_ui._say_panel.get_global_rect(), " ui rect=", game.story_ui.get_global_rect())
		await _shot("story_tour_say")
		_cleanup()
		get_tree().quit(0)
		return
	game.clock.hours = 6.0
	game._zoom_i = 1
	for s: Array in spots:
		var p := Vector2(StoryData.tile_of([s[0], s[1]], [s[2], s[3]])) + Vector2(0.5, 0.5)
		_go(p)
		game.zombies.despawn_within(p, 40.0)
		await _frames(40)
		await _shot("%s_%d_%d_%d_%d" % [out, s[0], s[1], s[2], s[3]])
	_cleanup()
	get_tree().quit(0)


## Tour pictures go to the folder given by -- --dir= (default: the user data folder).
func _shot(name: String) -> void:
	await _frames(3)
	var dir := OS.get_user_data_dir()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.substr(6)
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	print("TOUR: shot ", name)
