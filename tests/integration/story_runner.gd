extends Node
## See story_run.gd.

const SHOT_DIR := "res://production/qa/evidence/"
## Seconds of game time an autopilot may spend on one chapter.
const CHAPTER_LIMIT_S := 420.0

var game: GameSession
var failed := 0
var passed := 0
var shots := false
var _shot_n := 0
var _shot_prefix := ""
var _shot_budget := 0
var _profile := ""
var _slots_before: PackedStringArray = []
## Autopilot policy: choice id -> option index; "assist" keeps protected
## people alive by clearing zombies around them.
var _choices: Dictionary = {}
var _assist := true
var _seen_say := {}
var deaths := 0


var _chat_pending := ""
var _ui_checked := false
var _chat_t := 0.0


func _ready() -> void:
	shots = "--shots" in OS.get_cmdline_user_args()
	Events.player_died.connect(func(c: String) -> void: print("STORY: player died: ", c))
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print("STORY: PASS ", id)
	else:
		failed += 1
		print("STORY: FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _slots() -> PackedStringArray:
	var d := DirAccess.open("user://saves")
	return d.get_directories() if d else PackedStringArray()


func _run() -> void:
	_slots_before = _slots()
	_profile = FileAccess.get_file_as_string(StoryProfile.PATH) if FileAccess.file_exists(StoryProfile.PATH) else ""
	Engine.time_scale = 1.0 if shots else 3.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--speed="):
			Engine.time_scale = float(arg.substr(8))

	if "--ch7" in OS.get_cmdline_user_args():
		await _run_ch7_only()
		return
	# Route A: keep the envelope, help Célia and hold the pharmacy.
	_choices = {"envelope": 0, "quem": 0}
	_assist = true
	await _start("prologue", {})
	_shot_prefix = "story_pro_"
	_shot_budget = 9 if shots else 0
	await _pilot()
	_check("prologue_finished", game.story.state.finished, "step %d" % game.story.state.step)
	var f := game.story.state.flags
	_check("prologue_envelope_kept", StoryLogic.truthy(f.get("envelope_kept", false)) and StoryLogic.truthy(f.get("envelope_jornal", false)), str(f))
	_check("prologue_clue", "quadro_lp7" in game.story.state.clues, str(game.story.state.clues))
	_check("prologue_luana_alive", game.story.cast_alive("luana"))
	# The chapter-done screen leads into chapter 1 with what the prologue left.
	await _wait_overlay()
	_check("chapter_done_screen", game.story_ui.has_overlay())
	if shots:
		await _shot("story_pro_done")
	await _press_overlay()
	await _wait_game()
	_check("ch1_started", game != null and game.story != null and game.story.state.chapter == "ch1")
	_check("carry_flags", StoryLogic.truthy(game.story.state.flags.get("envelope_kept", false)))
	_check("carry_clues", "quadro_lp7" in game.story.state.clues)
	_shot_prefix = "story_c1_"
	_shot_budget = 10 if shots else 0
	_seen_say.clear()
	_chat_pending = "ch1"
	await _pilot()
	f = game.story.state.flags
	_check("ch1_celia_finished", game.story.state.finished, "step %s" % _step_id())
	_check("ch1_celia_chose", str(f.get("chose", "")) == "celia", str(f.get("chose", "")))
	_check("ch1_celia_alive", game.story.cast_alive("celia") and StoryLogic.truthy(f.get("celia_alive", false)))
	_check("ch1_clue", "ficha_gilmar" in game.story.state.clues)
	_check("ch1_plan_lab_celia", str(StoryLogic.cure_plan(f)["lab"]) == "celia")

	# Route A goes on through every chapter to the good ending.
	_choices = {"envelope": 0, "quem": 0, "cofre": 0, "jeito": 0}
	for ch: String in ["ch2", "ch3", "ch4", "ch5", "ch6", "ch7"]:
		await _wait_overlay()
		_check(ch + "_done_screen_before", game.story_ui.has_overlay())
		await _press_overlay()
		await _wait_game()
		_check(ch + "_started", game.story.state.chapter == ch, game.story.state.chapter)
		_shot_prefix = "story_%s_" % ch
		_shot_budget = 5 if shots else 0
		_seen_say.clear()
		_chat_pending = ch
		await _pilot()
		f = game.story.state.flags
		_check(ch + "_finished", game.story.state.finished, "step %s" % _step_id())
		match ch:
			"ch2":
				_check("ch2_tonho_alive", StoryLogic.truthy(f.get("tonho_alive", false)), str(f))
				_check("ch2_marta_alive", StoryLogic.truthy(f.get("marta_alive", false)), str(f))
			"ch3":
				_check("ch3_eta_and_substation", StoryLogic.truthy(f.get("eta_ok", false)) and StoryLogic.truthy(f.get("substation_ok", false)), str(f))
				_check("ch3_clues", "conversa_frigorifico" in game.story.state.clues and "laudo_eta" in game.story.state.clues)
			"ch4":
				_check("ch4_pop_copy", StoryLogic.truthy(f.get("pop_copia", false)))
				_check("ch4_clue", "fitas_rubens" in game.story.state.clues)
			"ch5":
				_check("ch5_formula", StoryLogic.truthy(f.get("formula", false)), str(f))
				_check("ch5_radio", StoryLogic.truthy(f.get("radio_ok", false)), str(f))
				_check("ch5_deadline_0500", str(StoryLogic.cure_plan(f)["deadline"]) == "05:00")
			"ch6":
				_check("ch6_drums", int(StoryLogic._num(f.get("drums", 0))) >= 1, str(f))
				_check("ch6_dose_tested", StoryLogic.truthy(f.get("dose_ok", false)) and StoryLogic.truthy(f.get("test_ok", false)), str(f))
				_check("ch6_good_still_possible", bool(StoryLogic.cure_plan(f)["possible"]), str(StoryLogic.cure_plan(f)))
			"ch7":
				_check("ch7_good_ending", str(f.get("ending", "")) == "good" and StoryLogic.truthy(f.get("cure_spread", false)), str(f))
				await _wait_overlay()
				_check("ch7_ending_screen", game.story_ui.has_overlay())
				if shots:
					await _shot("story_ch7_ending_good")

	if not shots:
		# Route B: give the envelope away, then stay with Marta.
		_choices = {"envelope": 1, "quem": 1}
		await _start("prologue", {})
		await _pilot()
		f = game.story.state.flags
		_check("prologue_b_finished", game.story.state.finished)
		_check("prologue_b_envelope_given", not StoryLogic.truthy(f.get("envelope_kept", false)) and StoryLogic.truthy(f.get("envelope_given", false)))
		_check("prologue_b_no_envelope", not game.story.has_item("story_envelope", 1))
		var carry := game.story.carry()
		await _start("ch1", carry)
		await _pilot()
		f = game.story.state.flags
		_check("ch1_marta_finished", game.story.state.finished, "step %s" % _step_id())
		_check("ch1_marta_celia_dead", not StoryLogic.truthy(f.get("celia_alive", true)))
		_check("ch1_marta_plan_lab", str(StoryLogic.cure_plan(f)["lab"]) == "marta")

		# Route C: help Célia but let the pharmacy fall (no assist).
		_choices = {"envelope": 0, "quem": 0}
		_assist = false
		await _start("ch1", {"flags": StoryLogic.START_FLAGS.duplicate(true)})
		await _pilot()
		f = game.story.state.flags
		_check("ch1_lost_finished", game.story.state.finished, "step %s" % _step_id())
		_check("ch1_lost_celia_dead", not StoryLogic.truthy(f.get("celia_alive", true)), str(f))

	# Route D: chapter 7 without a formula: no cure, the bad ending.
	_choices = {}
	_assist = true
	var bad := StoryLogic.START_FLAGS.duplicate(true)
	bad["drums"] = 2
	bad["eta_ok"] = true
	bad["substation_ok"] = true
	await _start("ch7", {"flags": bad})
	_shot_prefix = "story_ch7b_"
	_shot_budget = 3 if shots else 0
	await _pilot()
	f = game.story.state.flags
	_check("ch7_bad_ending", str(f.get("ending", "")) == "bad", str(f))
	await _wait_overlay()
	_check("ch7_bad_ending_screen", game.story_ui.has_overlay())
	if shots:
		await _shot("story_ch7_ending_bad")

	_cleanup()
	print("STORY: %d passed, %d failed" % [passed, failed])
	Engine.time_scale = 1.0
	get_tree().quit(1 if failed > 0 else 0)


## Quick check of the last chapter alone (pass "--ch7"): the good ending
## with everything ready, then the bad ending with no formula.
func _run_ch7_only() -> void:
	var good := StoryLogic.START_FLAGS.duplicate(true)
	for k: String in ["formula", "radio_ok", "dose_ok", "test_ok", "eta_ok", "substation_ok"]:
		good[k] = true
	good["drums"] = 3
	_choices = {"jeito": 0}
	_assist = true
	await _start("ch7", {"flags": good})
	await _pilot()
	var f := game.story.state.flags
	_check("ch7only_good_ending", str(f.get("ending", "")) == "good", "step %s %s" % [_step_id(), str(f)])
	_choices = {"jeito": 1}
	await _start("ch7", {"flags": good})
	await _pilot()
	f = game.story.state.flags
	_check("ch7only_good_ending_religar", str(f.get("ending", "")) == "good", "step %s %s" % [_step_id(), str(f)])
	_cleanup()
	print("STORY: %d passed, %d failed" % [passed, failed])
	Engine.time_scale = 1.0
	get_tree().quit(1 if failed > 0 else 0)


func _start(chapter: String, carry: Dictionary) -> void:
	Router.pending_world = {"mode": "story", "chapter": chapter, "carry": carry}
	Router.pending_character = {"name": "Teste"}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(8)
	game = get_tree().current_scene as GameSession


func _step_id() -> String:
	return str(game.story.current_step().get("id", "?"))


func _shot(name: String) -> void:
	await _frames(3)
	var img := get_viewport().get_texture().get_image()
	img.save_png(SHOT_DIR + name + ".png")
	print("STORY: shot ", name)


func _maybe_shot(tag: String) -> void:
	if _shot_budget <= 0:
		return
	_shot_budget -= 1
	_shot_n += 1
	await _shot("%s%02d_%s" % [_shot_prefix, _shot_n, tag])


func _press_overlay() -> void:
	var o: Control = game.story_ui._overlay
	if o == null:
		return
	var buttons := o.find_children("*", "Button", true, false)
	if buttons.is_empty():
		return
	(buttons[0] as Button).pressed.emit()
	await _frames(10)


## Plays the current chapter until it is finished (or the time limit).
func _pilot() -> void:
	var t := 0.0
	var last_step := -1
	var step_t := 0.0
	var step_name := ""
	while t < CHAPTER_LIMIT_S:
		if not is_instance_valid(game) or game.is_queued_for_deletion():
			# A failed step sent the game back to its checkpoint (a new scene).
			print("STORY: retried from the checkpoint after step %s" % step_name)
			await _wait_game()
			last_step = -1
			continue
		if game.story.state.finished:
			break
		step_name = _step_id()
		await get_tree().process_frame
		var dt := get_process_delta_time()  # already scaled by Engine.time_scale
		t += dt
		if not is_instance_valid(game) or game.is_queued_for_deletion():
			continue
		var d := game.story
		if d.state.finished:
			break
		if game.story_ui.has_overlay():
			# Died: try again from the checkpoint.
			deaths += 1
			print("STORY: died at step %s" % _step_id())
			await _press_overlay()
			await _wait_game()
			continue
		if d.is_frozen():
			await _frozen()
			continue
		if d.state.step != last_step:
			last_step = d.state.step
			step_t = 0.0
		step_t += dt
		_fight()
		_chat_t += dt
		if _chat_pending != "" and _chat_t > 0.25:
			_chat_t = 0.0
			await _chat_check(_chat_pending)
			continue
		if step_t < 0.4:
			continue
		await _act()
		if OS.get_cmdline_user_args().has("--trace") and int(t * 10.0) % 100 == 0:
			var tv := game.story.target_pos("vehicle:trio")
			print("STORY: trace %s t=%.0f player=%s trio=%s marker=%s driving=%s" % [_step_id(), t, game.player.world_pos, tv, game.story.marker_pos(), not game.vehicles.driving.is_empty()])
	if _chat_pending != "":
		_check(_chat_pending + "_chat_someone", false, "nobody to talk to during the chapter")
		_chat_pending = ""
	if not game.story.state.finished:
		print("STORY: pilot gave up at step %s (%.0f s)" % [_step_id(), t])


## Waits (up to ~10 s) for the chapter-done, death or ending screen.
func _wait_overlay() -> void:
	for i in 600:
		if not is_instance_valid(game) or game.story_ui.has_overlay():
			return
		await get_tree().process_frame


## Waits for the game scene that a retry or a new chapter loads.
func _wait_game() -> void:
	var old: Variant = game if is_instance_valid(game) else null
	for i in 600:
		await get_tree().process_frame
		var g := get_tree().current_scene as GameSession
		if g != null and (old == null or g != old) and is_instance_valid(g) and not g.is_queued_for_deletion() and g.story != null and g.is_node_ready():
			game = g
			await _frames(8)
			return
	push_error("story_runner: no new game scene")


func _frozen() -> void:
	var st := game.story.state
	if not _ui_checked and (st.blocking.has("choice") or st.blocking.has("card")):
		await _frames(2)
		var vp := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
		var panel: Control = game.story_ui._choice_panel if st.blocking.has("choice") else game.story_ui._card
		if panel.visible:
			_ui_checked = st.blocking.has("choice")
			_check("story_panel_on_screen_" + ("choice" if st.blocking.has("choice") else "card"), vp.encloses(panel.get_global_rect()), "panel %s, screen %s" % [panel.get_global_rect(), vp])
	if st.blocking.has("choice"):
		var c: Dictionary = st.blocking["choice"]
		await _maybe_shot("choice_" + str(c.get("id", "")))
		game.story.choose(int(_choices.get(str(c.get("id", "")), 0)))
	elif st.blocking.has("card"):
		if float(st.blocking["card"].get("s", 3.0)) > 0.0 and game.story._card_t > 1.2:
			if not _seen_say.has("card_" + str(st.blocking["card"].get("title", ""))):
				_seen_say["card_" + str(st.blocking["card"].get("title", ""))] = true
				await _maybe_shot("card")
			game.story.skip()
	elif st.blocking.has("say"):
		var key := str(game.story.state.step) + ":" + str(st.blocking.get("i", 0))
		if not _seen_say.has(str(game.story.state.step)):
			_seen_say[str(game.story.state.step)] = true
			await _frames(4)
			await _maybe_shot("say")
		game.story.advance()
	else:
		await _frames(1)


## Keeps the player (and, with assist, the protected people) alive.
func _fight() -> void:
	var d := game.story
	var guard: Array = [game.player.world_pos]
	if _assist:
		for id: String in d.cast.members.keys():
			if d.cast.alive(id):
				guard.append(d.cast.pos(id))
	var st := d.current_step()
	var down := JSON.stringify(st.get("until", {})).contains("down_near")
	for z: Zombie in game.zombies.zombies:
		if z.state == "dead" or z.state == "down":
			continue
		for p: Vector2 in guard:
			if down and z.pos.distance_to(p) < 2.2:
				# The step wants a knocked-down zombie (the cure test): no killing.
				game.zombies.knock_down(z, game.player.world_pos)
				break
			if z.pos.distance_to(p) < 2.2:
				game.zombies.kill(z, "")
				break
	game.survivor.body.reset()


## One move towards the current objective.
func _act() -> void:
	var d := game.story
	var st := d.current_step()
	# Without assist, a "protect someone" step is left alone: the player
	# keeps away so the zombies can get to the protected person.
	if not _assist and JSON.stringify(st.get("fail", {})).contains("overrun"):
		var far := d.marker_pos() + Vector2(0.0, 30.0)
		if StoryDirector._finite(far) and game.player.world_pos.distance_to(far) > 3.0:
			game.story_teleport(game.physics.resolve(far, Player.RADIUS))
		return
	# 1. A hotspot that can be used now (the marked one first).
	var mp := d.marker_pos()
	var best := ""
	for id: String in d.state.hotspots.keys():
		var h: Dictionary = d.state.hotspots[id]
		if h.has("needs") and not d.has_item(str(h["needs"]), 1):
			continue
		var hp := d._hotspot_pos(h)
		if not StoryDirector._finite(hp):
			continue
		if h.has("needs"):
			best = id
			break
		if best == "" or (StoryDirector._finite(mp) and hp.distance_to(mp) < 1.0):
			best = id
	if best != "":
		var hp := d._hotspot_pos(d.state.hotspots[best])
		_go(hp + Vector2(1.0, 0.6))
		await _frames(2)
		if d.state.hotspots.has(best):
			d.use_hotspot(best)
		await _frames(2)
		return
	# 2. Get on the story vehicle when the step needs driving.
	var until: Variant = _until(st)
	if until is Dictionary and (until as Dictionary).has("driving"):
		var vid := str(until["driving"])
		for v: Dictionary in game.world.vehicles:
			if str(v.get("story_id", "")) == vid and game.vehicles.driving.is_empty():
				game.player.world_pos = Vector2(float(v["x"]), float(v["y"]))
				game.vehicles.enter(v)
				await _frames(3)
				return
	# 3. Bring a vehicle to a place.
	if until is Dictionary and (until as Dictionary).has("near"):
		var pair: Array = until["near"]
		if str(pair[0]).begins_with("vehicle:"):
			var to := d.target_pos(str(pair[1]))
			for v: Dictionary in game.world.vehicles:
				if str(v.get("story_id", "")) == str(pair[0]).substr(8):
					v["x"] = to.x + 2.0
					v["y"] = to.y
			_go(to + Vector2(3.0, 0.0))
			return
	# 4. Walk to the marker.
	if StoryDirector._finite(mp) and game.player.world_pos.distance_to(mp) > 2.5:
		if not game.vehicles.driving.is_empty():
			game.vehicles.exit_vehicle()
		_go(mp)


## Talks to the first named person standing around (as a player would, via
## the E menu) and checks the conversation plays real lines, then a second
## talk gives a different line.
func _chat_check(tag: String) -> void:
	await _frames(6)
	await _unfreeze()
	var d := game.story
	var cid := ""
	var scripted := {}
	for h: Dictionary in d.state.hotspots.values():
		scripted[str(h.get("at", ""))] = true
	for id: String in d.cast.members.keys():
		if scripted.has("cast:" + id):
			continue
		var m: Dictionary = d.cast.members[id]
		if str(m.get("crowd", "")) == "" and bool(m.get("alive", false)) and not str(m.get("mode", "")) in ["down", "dead"] and not StoryData.cast(id).is_empty() and not StoryData.talk(d.state.chapter, id).is_empty():
			cid = id
			break
	if cid == "":
		return
	_chat_pending = ""
	var back := game.player.world_pos
	# Walk up from whichever side is free (a car or a wall may block one).
	for side: Vector2 in [Vector2(1.0, 0.0), Vector2(-1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, -1.0)]:
		game.story_teleport(game.physics.resolve(d.cast.pos(cid) + side, Player.RADIUS))
		await _frames(2)
		if game.player.world_pos.distance_to(d.cast.pos(cid)) <= StoryDirector.HOTSPOT_REACH:
			break
	# A scene that starts meanwhile (or a new scripted talk) wins: try later.
	var busy := d.is_frozen()
	for h: Dictionary in d.state.hotspots.values():
		busy = busy or str(h.get("at", "")) == "cast:" + cid
	if busy or game.player.world_pos.distance_to(d.cast.pos(cid)) > StoryDirector.HOTSPOT_REACH:
		_chat_pending = tag
		game.story_teleport(back)
		await _frames(2)
		return
	var found := {}
	for t: Dictionary in d.targets_near(game.player.world_pos):
		if str(t["id"]) == "chat:" + cid:
			found = t
			break
	_check(tag + "_chat_target", not found.is_empty(), "%s at %s, player %s (%.1f), mode %s" % [cid, d.cast.pos(cid), game.player.world_pos, game.player.world_pos.distance_to(d.cast.pos(cid)), str(d.cast.members[cid].get("mode", ""))])
	if found.is_empty() or not str(found["id"]).begins_with("chat:"):
		game.story_teleport(back)
		return
	var opts := d.options_for(str(found["id"]))
	_check(tag + "_chat_option", opts.size() == 1 and str(opts[0]["label"]).length() > 3, str(opts))
	opts[0]["fn"].call()
	await _frames(2)
	var lines: Array = d.state.blocking.get("say", [])
	_check(tag + "_chat_lines", lines.size() >= 1 and str(lines[0][1]) != "story_chat_none", "%s: %s" % [cid, str(lines)])
	var first := str(lines)
	await _frames(2)
	var vp := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var box: Control = game.story_ui._say_panel
	_check(tag + "_chat_box_on_screen", box.visible and vp.encloses(box.get_global_rect()), "box %s, screen %s" % [box.get_global_rect(), vp])
	if shots:
		await _shot("story_%s_chat_%s" % [tag, cid])
	await _unfreeze()
	opts[0]["fn"].call()
	await _frames(2)
	var again := str(d.state.blocking.get("say", []))
	_check(tag + "_chat_varies", again != first, again)
	await _unfreeze()
	game.story_teleport(back)
	await _frames(2)


## Plays through whatever blocks the game (lines, cards, choices), capped.
func _unfreeze() -> void:
	var n := 0
	while game.story.is_frozen() and n < 2000:
		await _frozen()
		await get_tree().process_frame
		n += 1
	if game.story.is_frozen():
		_check("unfreeze", false, str(game.story.state.blocking.keys()))


func _until(st: Dictionary) -> Variant:
	if st.has("all"):
		for sub: Dictionary in st["all"]:
			var ss: Dictionary = game.story.state.subs.get(str(sub.get("id", "")), {})
			if str(ss.get("state", "open")) == "open":
				return sub.get("until", {})
	return st.get("until", {})


func _go(p: Vector2) -> void:
	if not game.vehicles.driving.is_empty():
		var v := game.vehicles.driving
		v["x"] = p.x
		v["y"] = p.y
		game.player.world_pos = p
		return
	game.streamer.ensure_around(p)
	game.story_teleport(game.physics.resolve(p, Player.RADIUS))


func _cleanup() -> void:
	for s: String in _slots():
		if not s in _slots_before:
			SaveManager.delete_slot(s)
	if _profile == "":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(StoryProfile.PATH))
	else:
		var fa := FileAccess.open(StoryProfile.PATH, FileAccess.WRITE)
		fa.store_string(_profile)
