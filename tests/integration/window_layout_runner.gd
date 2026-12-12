extends Node
## See window_layout_run.gd.

const SEED := 7070
const SUB := "WINDOWS"
var game: GameSession
var failed := 0
var passed := 0
var _settings := ""
var _records := ""


func _ready() -> void:
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print(SUB, ": PASS ", id, "  ", detail)
	else:
		failed += 1
		print(SUB, ": FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	_settings = FileAccess.get_file_as_string(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else ""
	_records = FileAccess.get_file_as_string("user://records.json") if FileAccess.file_exists("user://records.json") else ""
	Settings.values["windows"] = {}
	# The sizes below depend on the text shown: pin the language rather than
	# take the one saved on this machine (a fresh folder starts in the OS
	# language, and the first recipe's details are taller in English).
	Settings.values["game"]["language"] = "pt_BR"
	Settings.apply_all()
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(8)
	game = get_tree().current_scene as GameSession
	game.zombies.despawn_within(game.player.world_pos, 80.0)
	await _resizes_by_the_corner()
	await _remembers_after_closing()
	await _never_smaller_than_content()
	await _moves_by_the_title()
	await _left_edge_moves_the_left_side()
	await _double_click_resets()
	await _map_grows_with_the_window()
	await _new_session_keeps_the_layout()
	_finish()


func _win(n: String) -> Control:
	return game.windows._wins[n]


func _open(n: String) -> void:
	game.windows.close_all()
	await _frames(2)
	game.windows.open_window(n)
	await _frames(4)


## Presses the left button at [param from], drags to [param to] in a few
## steps and releases there: real mouse events through the viewport.
func _drag(from: Vector2, to: Vector2, double := false) -> void:
	var vp := get_viewport()
	vp.warp_mouse(get_tree().root.get_final_transform() * from)
	var mv := InputEventMouseMotion.new()
	mv.position = from
	mv.global_position = from
	_send(mv)
	await _frames(1)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.double_click = double
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	down.position = from
	down.global_position = from
	_send(down)
	await _frames(1)
	var steps := 6
	var last := from
	for i in range(1, steps + 1):
		var p := from.lerp(to, float(i) / steps)
		var m := InputEventMouseMotion.new()
		m.position = p
		m.global_position = p
		m.relative = p - last
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		last = p
		vp.warp_mouse(get_tree().root.get_final_transform() * p)
		_send(m)
		await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = to
	up.global_position = to
	_send(up)
	await _frames(4)


## Pushes [param e] as the OS would: its position is in window pixels, which
## differ from the game's when the window is scaled (a headless run is).
func _send(e: InputEvent) -> void:
	var xf := get_tree().root.get_final_transform()
	if e is InputEventMouse:
		var m := e as InputEventMouse
		m.position = xf * m.position
		m.global_position = m.position
		if e is InputEventMouseMotion:
			(e as InputEventMouseMotion).relative = xf.basis_xform((e as InputEventMouseMotion).relative)
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _corner(w: Control) -> Vector2:
	return w.global_position + w.size - Vector2(5.0, 5.0)


func _title_point(w: Control) -> Vector2:
	return w.global_position + Vector2(60.0, 26.0)


## The tallest list or scroll area in window [param w].
func _list_height(w: Control) -> float:
	var h := 0.0
	for c: Node in w.find_children("*", "Control", true, false):
		if (c is ItemList or c is ScrollContainer) and (c as Control).is_visible_in_tree():
			h = maxf(h, (c as Control).size.y)
	return h


func _resizes_by_the_corner() -> void:
	await _open("crafting")
	var w := _win("crafting")
	var before := w.size
	var list_before := _list_height(w)
	# smaller first, so there is room on screen to grow afterwards
	await _drag(_corner(w), _corner(w) - Vector2(120.0, 160.0))
	var smaller := w.size
	# Narrower than the recipe list plus its detail pane it cannot go.
	var mn := w.get_combined_minimum_size()
	_check("dragging the corner in makes the window shorter", smaller.y < before.y - 100.0
		and smaller.x >= mn.x - 1.0 and smaller.x <= before.x, "%s -> %s (min width %.0f)" % [before, smaller, mn.x])
	_check("the list shrinks with the window and scrolls", _list_height(w) < list_before - 100.0,
		"%.0f -> %.0f px" % [list_before, _list_height(w)])
	await _drag(_corner(w), _corner(w) + Vector2(80.0, 60.0))
	_check("dragging the corner out makes it bigger again", w.size.x > smaller.x + 60.0 and w.size.y > smaller.y + 40.0,
		"%s -> %s" % [smaller, w.size])


func _remembers_after_closing() -> void:
	var w := _win("crafting")
	var rect := Rect2(w.position, w.size)
	await _open("health")
	await _open("crafting")
	var again := Rect2(w.position, w.size)
	_check("closing and opening keeps the size and place", again.position.distance_to(rect.position) < 2.0
		and again.size.distance_to(rect.size) < 2.0, "%s vs %s" % [rect, again])


func _never_smaller_than_content() -> void:
	await _open("health")
	var w := _win("health")
	await _drag(_corner(w), w.global_position + Vector2(20.0, 20.0))
	var mn := w.get_combined_minimum_size()
	_check("a window cannot be squeezed below its content", w.size.x >= mn.x - 1.0 and w.size.y >= mn.y - 1.0
		and w.size.x > 150.0, "%s (min %s)" % [w.size, mn])
	var top := w.position.y
	var ok_inside := w.position.x >= 0.0 and w.position.y >= 0.0 \
		and w.position.x + w.size.x <= game.windows._root.size.x + 1.0
	_check("the window stays on screen", ok_inside and top >= 0.0, str(Rect2(w.position, w.size)))


func _moves_by_the_title() -> void:
	await _open("skills")
	var w := _win("skills")
	var p := w.position
	await _drag(_title_point(w), _title_point(w) + Vector2(140.0, 70.0))
	_check("dragging the title moves the window", w.position.distance_to(p + Vector2(140.0, 70.0)) < 3.0,
		"%s -> %s" % [p, w.position])
	var moved := w.position
	await _open("inventory")
	await _open("skills")
	_check("a moved window opens where it was left", w.position.distance_to(moved) < 2.0, "%s vs %s" % [moved, w.position])
	_check("moving does not change the size", game.windows.user_size("skills") == Vector2.ZERO)


func _left_edge_moves_the_left_side() -> void:
	await _open("journal")
	var w := _win("journal")
	var r := Rect2(w.position, w.size)
	var edge := w.global_position + Vector2(4.0, w.size.y * 0.5)
	await _drag(edge, edge - Vector2(100.0, 0.0))
	_check("dragging the left edge widens to the left, right side stays",
		absf(w.position.x - (r.position.x - 100.0)) < 3.0 and absf(w.position.x + w.size.x - r.end.x) < 3.0,
		"%s -> %s" % [r, Rect2(w.position, w.size)])


func _double_click_resets() -> void:
	await _open("crafting")
	var w := _win("crafting")
	var t := _title_point(w)
	await _drag(t, t, true)
	await _frames(4)
	_check("double-clicking the title resets the size", game.windows.user_size("crafting") == Vector2.ZERO
		and not game.windows._layout.has("crafting"), str(game.windows._layout.get("crafting", {})))


func _map_grows_with_the_window() -> void:
	await _open("map")
	var w := _win("map")
	var cv: Control = game.windows._map_canvas
	var before := cv.size
	await _drag(_corner(w), _corner(w) - Vector2(300.0, 200.0))
	_check("the map canvas shrinks with its window", cv.size.x < before.x - 200.0 and cv.size.y < before.y - 120.0,
		"%s -> %s" % [before, cv.size])
	game.windows.close_all()
	await _frames(2)


func _new_session_keeps_the_layout() -> void:
	var saved: Dictionary = (Settings.values.get("windows", {}) as Dictionary).duplicate(true)
	var cfg := ConfigFile.new()
	var on_disk := cfg.load(Settings.PATH) == OK and cfg.has_section_key("windows", "skills")
	_check("the layout is written to the settings file", on_disk, str(saved.keys()))
	# A fresh session reads it back.
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	await _frames(8)
	game = get_tree().current_scene as GameSession
	await _open("skills")
	var want := Vector2(float(saved["skills"]["x"]), float(saved["skills"]["y"]))
	_check("a new session opens windows where they were left", _win("skills").position.distance_to(want) < 2.0,
		"%s vs %s" % [want, _win("skills").position])


func _finish() -> void:
	print("%s: %d passed, %d failed" % [SUB, passed, failed])
	for p: Array in [[Settings.PATH, _settings], ["user://records.json", _records]]:
		if str(p[1]) == "":
			if FileAccess.file_exists(str(p[0])):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(str(p[0])))
		else:
			var f := FileAccess.open(str(p[0]), FileAccess.WRITE)
			f.store_string(str(p[1]))
	get_tree().quit(1 if failed > 0 else 0)
