extends Node
## See story_menu_run.gd.

const PROFILE := "user://story_profile_menu_test.json"
const SHOT := "res://production/qa/evidence/story_menu_chapters.png"
var failed := 0
var passed := 0


func _ready() -> void:
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print("STORYMENU: PASS ", id, "  ", detail)
	else:
		failed += 1
		print("STORYMENU: FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _scene_path() -> String:
	var s := get_tree().current_scene
	return s.scene_file_path if s != null else ""


func _find(n: Node, pred: Callable) -> Array:
	var out: Array = []
	if pred.call(n):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find(c, pred))
	return out


func _panel() -> StoryPanel:
	var ps := _find(get_tree().root, func(x: Node) -> bool: return x is StoryPanel)
	return ps[0] if not ps.is_empty() else null


func _buttons(root: Node, text: String) -> Array:
	return _find(root, func(x: Node) -> bool: return x is Button and (x as Button).text.to_lower() == text.to_lower() and (x as Button).is_visible_in_tree())


func _open_menu_panel() -> StoryPanel:
	Router.go("menu")
	await _frames(10)
	var entry := _buttons(get_tree().current_scene, Data.t("menu.story"))
	_check("menu_has_story_entry", entry.size() == 1, _scene_path())
	if entry.is_empty():
		return null
	(entry[0] as Button).pressed.emit()
	await _frames(6)
	return _panel()


func _run() -> void:
	StoryProfile.path = PROFILE
	if FileAccess.file_exists(PROFILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE))
	var shots := "--shots" in OS.get_cmdline_user_args()

	# A new player: only the prologue can be played.
	var p := await _open_menu_panel()
	_check("panel_opens", p != null)
	if p != null:
		var n := StoryData.chapter_ids().size()
		var plays := _buttons(p, Data.t("story_menu_play"))
		var locked := _find(p, func(x: Node) -> bool: return x is Label and (x as Label).text == Data.t("story_menu_locked"))
		_check("one_chapter_open", plays.size() == 1, "%d play buttons" % plays.size())
		_check("others_locked", locked.size() == n - 1, "%d locked of %d" % [locked.size(), n])
		await _frames(4)
		_check("play_has_focus", get_viewport().gui_get_focus_owner() == plays[0], str(get_viewport().gui_get_focus_owner()))
		var scs := _find(p, func(x: Node) -> bool: return x is ScrollContainer)
		_check("list_at_top", not scs.is_empty() and (scs[0] as ScrollContainer).scroll_vertical == 0)
		if shots:
			get_viewport().get_texture().get_image().save_png(SHOT)
			print("STORYMENU: shot ", SHOT)
		(plays[0] as Button).pressed.emit()
		await _frames(10)
		_check("prologue_goes_to_creation", _scene_path().ends_with("character_creation.tscn"), _scene_path())
		_check("pending_story_prologue", str(Router.pending_world.get("mode", "")) == "story" and str(Router.pending_world.get("chapter", "")) == "prologue", str(Router.pending_world))
		var back := _buttons(get_tree().current_scene, Data.t("common.back"))
		if back.is_empty():
			back = _find(get_tree().current_scene, func(x: Node) -> bool: return x is Button and (x as Button).text.to_lower().contains(Data.t("common.back").to_lower()))
		_check("creation_has_back", not back.is_empty())
		if not back.is_empty():
			(back[0] as Button).pressed.emit()
			await _frames(10)
			_check("back_returns_to_menu", _scene_path().ends_with("main_menu.tscn"), _scene_path())

	# After the prologue: chapter 1 opens and starts the game in chapter 1.
	var s := Survivor.new(RandomNumberGenerator.new())
	s.create({"name": "Teste"})
	var carry := {"survivor": s.to_dict(), "flags": StoryLogic.START_FLAGS.duplicate(true), "clues": []}
	StoryProfile.chapter_done("prologue")
	StoryProfile.chapter_started("ch1", carry)
	p = await _open_menu_panel()
	if p != null:
		var plays := _buttons(p, Data.t("story_menu_play"))
		var replays := _buttons(p, Data.t("story_menu_replay"))
		_check("prologue_replayable", replays.size() == 1, "%d" % replays.size())
		_check("ch1_open", plays.size() == 1, "%d" % plays.size())
		if not plays.is_empty():
			p.play("ch1")
			await _frames(30)
			var g := get_tree().current_scene as GameSession
			_check("ch1_game_started", g != null and g.story != null and g.story.state.chapter == "ch1", _scene_path())
			_check("ch1_keeps_name", g != null and str(g.survivor.profile.get("name", "")) == "Teste")
			if shots and g != null:
				await _frames(240)
				get_viewport().get_texture().get_image().save_png("res://production/qa/evidence/story_ch1_start.png")
				print("STORYMENU: shot ch1 start")
			if g != null:
				# Save, then "Continue" from the menu: back in chapter 1, same step.
				var step := int(g.story.state.step)
				var slot := g.slot
				_check("story_saves", g.save(), slot)
				var meta: Array = SaveManager.list_slots()
				_check("story_save_listed", not meta.is_empty() and str((meta[0] as Dictionary).get("slot", "")) == slot)
				Router.continue_game(slot)
				await _frames(30)
				var g2 := get_tree().current_scene as GameSession
				_check("story_continue_loads", g2 != null and g2 != g and g2.story != null and g2.story.state.chapter == "ch1" and int(g2.story.state.step) == step,
					"%s step %s" % [_scene_path(), str(g2.story.state.step) if g2 != null and g2.story != null else "?"])
				SaveManager.delete_slot(slot)

	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROFILE))
	print("STORYMENU: %d passed, %d failed" % [passed, failed])
	get_tree().quit(1 if failed > 0 else 0)
