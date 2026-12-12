class_name StoryDirector
extends Node
## Runs one chapter of the story mode inside the game session: the chapter
## script's steps (objectives), their actions (dialogue, choices, spawns,
## flags, time skips...) and the conditions that end each step.
##
## A chapter file (assets/data/story/story_ch_<id>.json) holds:
## [codeblock]
## {"id": "prologue", "title": "story_pro_title", "subtitle": "story_pro_sub",
##  "start": {"date": [2004, 2, 21], "at": "09:00", "place": "farmacia_frente",
##            "weather": "clear", "zombies": 0.0, "power": true, "water": true,
##            "saturation": 1.0},
##  "init": [actions],                 # run once when the chapter starts
##  "steps": [
##    {"id": "talk_celia", "obj": "story_pro_obj_1", "marker": "cast:celia",
##     "do": [actions],                # when the step starts
##     "until": condition,             # the step is done (see StoryLogic)
##     "fail": condition, "on_fail": [actions], "retry": false,
##     "timeout": 90, "timeout_ok": false,
##     "every": 4.0, "tick": [actions],   # repeated while the step is open
##     "then": [actions]},             # when it is done
##    {"id": "deliveries", "all": [ {sub-objective like a step}, ... ], "then": [...]}
##  ]}
## [/codeblock]
## Actions are dictionaries with one main key (see [method _run]); "say",
## "choice" and "card" stop the world until the player moves on, "wait"
## only holds the script. The UI ([StoryUI]) draws [method view] and calls
## [method advance] / [method choose]; tests call them directly.

signal chapter_finished(chapter_id: String)
signal ending_reached(kind: String)

## How long a non-blocking subtitle stays on screen (seconds per character, minimum).
const SUB_PER_CHAR := 0.06
const SUB_MIN := 2.8
## Reach (tiles) of a story hotspot when its definition gives none.
const HOTSPOT_REACH := 1.8

var game: GameSession
var state := StoryState.new()
var cast: StoryCast
var chapter: Dictionary = {}

var _subtitles: Array = []
var _wait_t := 0.0
var _card_t := 0.0
var _view_version := 0
## True while the step's conditions may be checked (no queue, no block).
var _settled := false


func setup(g: GameSession) -> void:
	game = g
	cast = StoryCast.new()
	cast.name = "StoryCast"
	add_child(cast)
	cast.setup(g, g.renderer.entities)
	cast.died.connect(_on_cast_died)


func _on_cast_died(id: String) -> void:
	state.flags[id + "_alive"] = false
	_touch()


# --- Chapter start ---------------------------------------------------------------

## Starts chapter [param id] with what the previous chapter left
## ([param carry]: "flags" and "clues"; empty for a new story).
func start_chapter(id: String, carry: Dictionary) -> void:
	chapter = StoryData.chapter(id)
	if chapter.is_empty():
		push_error("StoryDirector: chapter %s has no data" % id)
	state = StoryState.new()
	state.chapter = id
	state.flags = (carry.get("flags", StoryLogic.START_FLAGS) as Dictionary).duplicate(true)
	for k: String in StoryLogic.START_FLAGS.keys():
		if not state.flags.has(k):
			state.flags[k] = StoryLogic.START_FLAGS[k]
	state.clues = (carry.get("clues", []) as Array).duplicate()
	var st: Dictionary = chapter.get("start", {})
	_apply_start(st)
	state.queue.append({"card": {"title": str(chapter.get("title", "")), "sub": str(chapter.get("subtitle", "")), "s": 4.0}})
	state.queue.append_array((chapter.get("init", []) as Array).duplicate(true))
	_enter_step(0, false)
	_touch()


func _apply_start(st: Dictionary) -> void:
	if st.has("date"):
		var d: Array = st["date"]
		game.clock.set_datetime(int(d[0]), int(d[1]), int(d[2]), _hours_of(str(st.get("at", "08:00"))))
	if st.has("weather"):
		game.weather.hold(str(st["weather"]))
	if st.has("power") or st.has("water"):
		game.set_utilities(bool(st.get("power", game.power_on)), bool(st.get("water", game.water_on)))
	state.saturation = float(st.get("saturation", 1.0))


static func _hours_of(hhmm: String) -> float:
	var m := StoryLogic.minutes_of(hhmm)
	return 8.0 if m < 0 else m / 60.0


# --- Main loop -------------------------------------------------------------------

## True while dialogue, a choice or a title card holds the world still.
func is_frozen() -> bool:
	return state.blocking.has("say") or state.blocking.has("choice") or state.blocking.has("card")


## Advances the script; called by the game every frame (also while frozen).
func update(delta: float) -> void:
	_update_subtitles(delta)
	if state.blocking.has("card"):
		_card_t += delta
		if _card_t >= float((state.blocking["card"] as Dictionary).get("s", 3.0)):
			_unblock()
	elif state.blocking.has("wait"):
		_wait_t += delta
		if _wait_t >= float(state.blocking["wait"]):
			_unblock()
	if state.finished:
		return
	_run_queue()
	if not state.blocking.is_empty() or not state.queue.is_empty():
		_settled = false
		return
	_settled = true
	if is_frozen():
		return
	state.step_t += delta
	if state.countdown_to >= 0.0:
		state.countdown = maxf((state.countdown_to - clock_stamp()) * _seconds_per_game_minute(), 0.0)
	elif state.countdown >= 0.0:
		state.countdown = maxf(state.countdown - delta, 0.0)
	_check_step(delta)


## Real seconds one game minute lasts at normal speed.
func _seconds_per_game_minute() -> float:
	return 1.0 / maxf(game.clock.hours_per_second() * 60.0, 0.0001)


## Moves the dialogue on (next line, or closes it).
func advance() -> void:
	if not state.blocking.has("say"):
		return
	var b: Dictionary = state.blocking
	b["i"] = int(b.get("i", 0)) + 1
	if int(b["i"]) >= (b["say"] as Array).size():
		_unblock()
	_touch()


## Picks option [param i] of the choice on screen.
func choose(i: int) -> void:
	if not state.blocking.has("choice"):
		return
	var c: Dictionary = state.blocking["choice"]
	var opts: Array = c.get("options", [])
	if i < 0 or i >= opts.size():
		return
	state.events["choice:%s=%d" % [str(c.get("id", "")), i]] = true
	var o: Dictionary = opts[i]
	_unblock()
	_push_front((o.get("do", []) as Array).duplicate(true))
	_touch()


## Skips whatever holds the script (title cards and waits; tests and the
## "skip" key). Dialogue goes on with [method advance].
func skip() -> void:
	if state.blocking.has("card") or state.blocking.has("wait"):
		_unblock()


func _unblock() -> void:
	state.blocking = {}
	_wait_t = 0.0
	_card_t = 0.0
	_touch()


func _run_queue() -> void:
	var guard := 0
	while state.blocking.is_empty() and not state.queue.is_empty() and not state.finished:
		guard += 1
		if guard > 500:
			push_error("StoryDirector: action loop in %s" % state.chapter)
			state.queue.clear()
			return
		var a: Dictionary = state.queue.pop_front()
		_run(a)


func _push_front(actions: Array) -> void:
	for i in range(actions.size() - 1, -1, -1):
		state.queue.push_front(actions[i])


# --- Steps -----------------------------------------------------------------------

func steps() -> Array:
	return chapter.get("steps", [])


func current_step() -> Dictionary:
	var s := steps()
	return s[state.step] if state.step >= 0 and state.step < s.size() else {}


func _index_of(step_id: String) -> int:
	var s := steps()
	for i in s.size():
		if str((s[i] as Dictionary).get("id", "")) == step_id:
			return i
	return -1


func _enter_step(index: int, run_now: bool = true) -> void:
	state.begin_step(index, int(game.survivor.stats.get("kills", 0)))
	var st := current_step()
	if st.is_empty():
		return
	for sub: Dictionary in st.get("all", []):
		state.subs[str(sub.get("id", ""))] = {"state": "open", "t": 0.0}
		state.queue.append_array((sub.get("do", []) as Array).duplicate(true))
	state.queue.append_array((st.get("do", []) as Array).duplicate(true))
	_touch()
	if run_now:
		_run_queue()


func _next_step() -> void:
	if state.finished:
		return
	if state.step + 1 >= steps().size():
		_finish_chapter()
		return
	_enter_step(state.step + 1)


func _check_step(delta: float) -> void:
	var st := current_step()
	if st.is_empty():
		if not state.finished and steps().size() > 0:
			_finish_chapter()
		return
	if st.has("all"):
		var open := 0
		for sub: Dictionary in st["all"]:
			var sid := str(sub.get("id", ""))
			var ss: Dictionary = state.subs.get(sid, {"state": "open", "t": 0.0})
			if str(ss["state"]) != "open":
				continue
			ss["t"] = float(ss["t"]) + delta
			if sub.has("every"):
				ss["k"] = float(ss.get("k", 0.0)) + delta
				if float(ss["k"]) >= float(sub["every"]):
					ss["k"] = float(ss["k"]) - float(sub["every"])
					state.queue.append_array((sub.get("tick", []) as Array).duplicate(true))
			state.subs[sid] = ss
			var verdict := _verdict(sub, float(ss["t"]))
			if verdict == "done":
				ss["state"] = "done"
				state.queue.append_array((sub.get("then", []) as Array).duplicate(true))
				_touch()
			elif verdict == "failed":
				ss["state"] = "failed"
				state.queue.append_array((sub.get("on_fail", []) as Array).duplicate(true))
				_touch()
			else:
				open += 1
		if open == 0 and state.queue.is_empty():
			state.queue.append_array((st.get("then", []) as Array).duplicate(true))
			state.queue.append({"_next": true})
			_touch()
		return
	if st.has("every"):
		state.tick_t += delta
		if state.tick_t >= float(st["every"]):
			state.tick_t -= float(st["every"])
			state.queue.append_array((st.get("tick", []) as Array).duplicate(true))
	var v := _verdict(st, state.step_t)
	if v == "done":
		state.queue.append_array((st.get("then", []) as Array).duplicate(true))
		state.queue.append({"_next": true})
		_touch()
	elif v == "failed":
		state.queue.append_array((st.get("on_fail", []) as Array).duplicate(true))
		if bool(st.get("retry", false)):
			state.queue.append({"retry": true})
		elif st.has("fail_goto"):
			state.queue.append({"goto": str(st["fail_goto"])})
		else:
			state.queue.append({"_next": true})
		_touch()


## "done", "failed" or "" for step or sub-objective [param s] after [param t] seconds.
func _verdict(s: Dictionary, t: float) -> String:
	if s.has("fail") and StoryLogic.eval(s["fail"], self):
		return "failed"
	if s.has("timeout") and t >= float(s["timeout"]):
		return "done" if bool(s.get("timeout_ok", false)) else "failed"
	if s.has("until") and StoryLogic.eval(s["until"], self):
		return "done"
	return ""


func _finish_chapter() -> void:
	if state.finished:
		return
	state.finished = true
	_touch()
	chapter_finished.emit(state.chapter)


# --- Actions ---------------------------------------------------------------------

func _run(a: Dictionary) -> void:
	if a.has("_next"):
		_next_step()
	elif a.has("say"):
		var lines: Array = a["say"]
		if not lines.is_empty():
			state.blocking = {"say": lines.duplicate(true), "i": 0}
			_touch()
	elif a.has("choice"):
		state.blocking = {"choice": (a["choice"] as Dictionary).duplicate(true)}
		_touch()
	elif a.has("card"):
		state.blocking = {"card": (a["card"] as Dictionary).duplicate(true)}
		_card_t = 0.0
		_touch()
	elif a.has("wait"):
		state.blocking = {"wait": float(a["wait"])}
		_wait_t = 0.0
	elif a.has("if"):
		var branch: Array = a.get("then", []) if StoryLogic.eval(a["if"], self) else a.get("else", [])
		_push_front(branch.duplicate(true))
	elif a.has("goto"):
		var i := _index_of(str(a["goto"]))
		if i < 0:
			push_error("StoryDirector: no step %s" % str(a["goto"]))
		else:
			state.queue.clear()
			_enter_step(i, false)
	elif a.has("bark"):
		var b: Array = a["bark"]
		_subtitle(str(b[0]), Data.t(str(b[1])))
	elif a.has("radio"):
		_subtitle("radio", Data.t(str(a["radio"])))
		Audio.play_ui("radio_estatica", -12.0)
	elif a.has("note"):
		game.message(Data.t(str(a["note"])), str(a.get("kind", "info")))
	elif a.has("flag"):
		for k: String in (a["flag"] as Dictionary).keys():
			state.flags[k] = a["flag"][k]
		_touch()
	elif a.has("add"):
		for k: String in (a["add"] as Dictionary).keys():
			state.flags[k] = int(StoryLogic._num(state.flags.get(k, 0))) + int(a["add"][k])
		_touch()
	elif a.has("clue"):
		var cid := str(a["clue"])
		if state.add_clue(cid):
			var c := StoryData.clue(cid)
			game.message(Data.t("story_msg_clue", [Data.t(str(c.get("title", cid)))]), "good")
			Audio.play_ui("pickup", -6.0)
		_touch()
	elif a.has("give"):
		_give(a["give"])
	elif a.has("take"):
		var t: Array = a["take"] if a["take"] is Array else [a["take"], 1]
		game.survivor.consume(str(t[0]), int(t[1]) if t.size() > 1 else 1)
	elif a.has("clear_inventory"):
		_clear_inventory()
	elif a.has("rest"):
		game.survivor.body.reset()
		game.survivor.survival.reset_needs(float(Data.bal("story.rest_hunger", 15.0)), float(Data.bal("story.rest_thirst", 15.0)))
	elif a.has("checkpoint"):
		_checkpoint()
	elif a.has("retry"):
		game.story_retry()
	elif a.has("time"):
		var tm: Dictionary = a["time"]
		var d: Array = tm.get("date", game.clock.date())
		game.clock.set_datetime(int(d[0]), int(d[1]), int(d[2]), _hours_of(str(tm.get("at", "08:00"))))
		game.on_story_time_jump()
	elif a.has("weather"):
		game.weather.hold(str(a["weather"]))
	elif a.has("power") or a.has("water"):
		game.set_utilities(bool(a.get("power", game.power_on)), bool(a.get("water", game.water_on)))
	elif a.has("saturation"):
		state.saturation = clampf(float(a["saturation"]), 0.0, 1.0)
	elif a.has("teleport"):
		var tp := target_pos(str(a["teleport"]))
		if _finite(tp):
			game.story_teleport(tp)
	elif a.has("marker"):
		state.marker = str(a["marker"])
		_touch()
	elif a.has("countdown"):
		var cd: Dictionary = a["countdown"]
		state.countdown_to = -1.0
		state.countdown = float(cd.get("s", 60.0))
		if cd.has("to"):
			var at := str(cd["to"])
			if at == "deadline":
				at = str(StoryLogic.cure_plan(state.flags)["deadline"])
			var d: Array = cd.get("date", game.clock.date())
			state.countdown_to = float(GameClock.day_number(int(d[0]), int(d[1]), int(d[2])) * 1440 + StoryLogic.minutes_of(at))
			state.countdown = maxf((state.countdown_to - clock_stamp()) * _seconds_per_game_minute(), 0.0)
		state.countdown_label = str(cd.get("label", ""))
		_touch()
	elif a.has("countdown_off"):
		state.countdown = -1.0
		state.countdown_to = -1.0
		_touch()
	elif a.has("hotspot"):
		var h: Dictionary = (a["hotspot"] as Dictionary).duplicate(true)
		state.hotspots[str(h.get("id", ""))] = h
		_touch()
	elif a.has("hotspot_off"):
		state.hotspots.erase(str(a["hotspot_off"]))
		_touch()
	elif a.has("music"):
		state.music = str(a["music"])
		Audio.play_music(state.music)
	elif a.has("sfx"):
		Audio.play_ui(str(a["sfx"]), float(a.get("db", -4.0)))
	elif a.has("end_chapter"):
		_finish_chapter()
	elif a.has("ending"):
		state.flags["ending"] = str(a["ending"])
		state.finished = true
		_touch()
		ending_reached.emit(str(a["ending"]))
	else:
		_run_world(a)


## Actions that change the world: people, zombies, vehicles, effects.
func _run_world(a: Dictionary) -> void:
	if a.has("cast"):
		var c: Dictionary = a["cast"]
		var p := target_pos(str(c.get("at", "player")))
		if _finite(p):
			cast.spawn(str(c["id"]), p, str(c.get("mode", "idle")))
			if c.has("face"):
				cast.face(str(c["id"]), target_pos(str(c["face"])))
	elif a.has("cast_off"):
		cast.remove(str(a["cast_off"]))
	elif a.has("follow"):
		cast.set_mode(str(a["follow"]), "follow")
	elif a.has("stay"):
		cast.set_mode(str(a["stay"]), "idle")
	elif a.has("go"):
		var g: Dictionary = a["go"]
		var to := target_pos(str(g.get("to", "")))
		if _finite(to):
			cast.go(str(g["id"]), to, bool(g.get("run", false)))
	elif a.has("kill"):
		var k: Dictionary = a["kill"] if a["kill"] is Dictionary else {"id": str(a["kill"])}
		cast.kill(str(k["id"]), bool(k.get("rise", false)))
		state.flags[str(k["id"]) + "_alive"] = false
		_touch()
	elif a.has("protect"):
		cast.set_protected(str(a["protect"]), true)
	elif a.has("unprotect"):
		cast.set_protected(str(a["unprotect"]), false)
	elif a.has("zombies"):
		var z: Dictionary = a["zombies"]
		var zp := target_pos(str(z.get("at", "player")))
		if _finite(zp):
			_spawn_zombies(zp, int(z.get("n", 4)), float(z.get("r", 4.0)), str(z.get("outfit", "")), bool(z.get("chase", false)),
				float(z.get("min_r", 0.0)))
	elif a.has("horde"):
		var h: Dictionary = a["horde"]
		var from := target_pos(str(h.get("from", "")))
		var to := target_pos(str(h.get("to", "player")))
		if _finite(from) and _finite(to):
			_spawn_zombies(from, int(h.get("n", 12)), float(h.get("r", 6.0)), str(h.get("outfit", "")), false, 0.0)
			game.zombies.start_migration(from, to, float(h.get("r", 6.0)) + 2.0, int(h.get("n", 12)) + 4)
	elif a.has("clear_zombies"):
		var cz: Dictionary = a["clear_zombies"]
		var cp := target_pos(str(cz.get("at", "player")))
		if _finite(cp):
			game.zombies.despawn_within(cp, float(cz.get("r", 20.0)))
	elif a.has("vehicle"):
		_spawn_vehicle(a["vehicle"])
	elif a.has("vehicle_off"):
		_remove_vehicle(str(a["vehicle_off"]))
	elif a.has("vehicle_set"):
		_set_vehicle(a["vehicle_set"])
	elif a.has("noise"):
		var nz: Dictionary = a["noise"]
		var np := target_pos(str(nz.get("at", "player")))
		if _finite(np):
			game.emit_noise(np, float(nz.get("r", 20.0)), str(nz.get("kind", "story")))
	elif a.has("crowd"):
		var cr: Dictionary = a["crowd"]
		var crp := target_pos(str(cr.get("at", "player")))
		if _finite(crp):
			cast.spawn_crowd(str(cr.get("id", "crowd")), crp, int(cr.get("n", 12)), float(cr.get("r", 6.0)), str(cr.get("look", "")))
	elif a.has("crowd_turn"):
		var ct: Dictionary = a["crowd_turn"]
		cast.turn_crowd(str(ct.get("id", "crowd")), float(ct.get("share", 0.5)), str(ct.get("outfit", "")))
	elif a.has("crowd_flee"):
		var cf: Dictionary = a["crowd_flee"]
		cast.flee_crowd(str(cf.get("id", "crowd")), target_pos(str(cf.get("from", "player"))))
	elif a.has("crowd_off"):
		cast.remove_crowd(str(a["crowd_off"]))
	elif a.has("cure"):
		var cu: Dictionary = a["cure"]
		var cup := target_pos(str(cu.get("at", "player")))
		if _finite(cup):
			cast.cure_area(cup, float(cu.get("r", 10.0)), str(cu.get("as", "")))
	elif a.has("fire"):
		var f: Dictionary = a["fire"]
		var fp := target_pos(str(f.get("at", "player")))
		if _finite(fp):
			game.story_fires(fp, float(f.get("r", 8.0)), int(f.get("n", 6)))
	else:
		push_warning("StoryDirector: unknown action %s" % str(a.keys()))


func _give(g: Variant) -> void:
	var id := ""
	var n := 1
	if g is Array:
		id = str(g[0])
		n = int(g[1]) if (g as Array).size() > 1 else 1
	elif g is Dictionary:
		id = str(g.get("item", ""))
		n = int(g.get("n", 1))
	else:
		id = str(g)
	if not Data.items.has(id):
		push_warning("StoryDirector: unknown item %s" % id)
		return
	var it := Items.make(id, n)
	if bool(Data.item(id).get("story", false)):
		# Story items (a drum, the cure) always go on the player, however
		# heavy: dropping one where it can't be picked back up would lock
		# the chapter. The extra weight just slows the player down.
		if not game.survivor.give(it):
			game.survivor.main.add(it)
	elif not game.survivor.give(it):
		game.world.drop_item(game.player.tile().x, game.player.tile().y, it)
	game.message(Data.t("story_msg_got", [Data.item_name(id)]), "good")


func _clear_inventory() -> void:
	var s := game.survivor
	s.main.items.clear()
	var b := s.bag()
	if b != null:
		b.items.clear()
	for slot: String in ["hand_r", "hand_l", "back"]:
		if s.equip.has(slot):
			s.equip[slot] = {}


func _spawn_zombies(at: Vector2, n: int, r: float, outfit: String, chase: bool, min_r: float) -> void:
	var made := 0
	var tries := 0
	while made < n and tries < n * 12:
		tries += 1
		var ang := randf() * TAU
		var d := lerpf(min_r, r, sqrt(randf()))
		var p := at + Vector2.from_angle(ang) * d
		if game.physics.resolve(p, 0.3).distance_to(p) > 0.05:
			continue
		var z := game.zombies.spawn_zombie(p, outfit)
		if chase:
			z.awareness = 2.0
			z.last_seen = game.player.world_pos
			z.state = "chase"
		made += 1


func _spawn_vehicle(v: Dictionary) -> void:
	var p := target_pos(str(v.get("at", "player")))
	if not _finite(p):
		return
	_remove_vehicle(str(v.get("id", "")))
	var w := game.world
	var rec := {
		"vid": w.next_vid, "key_id": w.next_vid, "model": str(v.get("model", "popular_branco")),
		"x": p.x, "y": p.y, "heading": deg_to_rad(float(v.get("heading", 0.0))), "speed": 0.0,
		"fuel": 0.0, "fuel_max": 50.0, "battery": 1.0, "engine": float(v.get("engine", 1.0)),
		"tires": [1.0, 1.0, 1.0, 1.0], "body": 1.0, "lights": true, "headlights_on": false,
		"locked": bool(v.get("locked", false)), "key_in": bool(v.get("key", true)),
		"alarm": false, "running": false, "wreck": false,
		"trunk": {"loot": "", "gen": true, "items": [], "cap": 30.0, "cold": false},
		"glove": {"loot": "", "gen": true, "items": [], "cap": 2.0, "cold": false},
		"story_id": str(v.get("id", "")),
	}
	w.next_vid += 1
	VehicleModels.init_record(rec)
	rec["fuel"] = float(rec.get("fuel_max", 50.0)) * float(v.get("fuel", 0.8))
	rec["locked"] = bool(v.get("locked", false))
	rec["key_in"] = bool(v.get("key", true))
	w.vehicles.append(rec)


## Changes story vehicle [code]id[/code]: "engine" (0..1), "fuel" (share of
## the tank), "locked", "key" (key in the ignition) and "running": false
## stalls it (the driver stays in).
func _set_vehicle(d: Dictionary) -> void:
	for v: Dictionary in game.world.vehicles:
		if str(v.get("story_id", "")) != str(d.get("id", "")):
			continue
		if d.has("engine"):
			v["engine"] = clampf(float(d["engine"]), 0.0, 1.0)
		if d.has("fuel"):
			v["fuel"] = float(v.get("fuel_max", 50.0)) * clampf(float(d["fuel"]), 0.0, 1.0)
		if d.has("locked"):
			v["locked"] = bool(d["locked"])
		if d.has("key"):
			v["key_in"] = bool(d["key"])
		if d.has("running") and not bool(d["running"]):
			v["running"] = false
			v["speed"] = 0.0
			if is_same(game.vehicles.driving, v):
				Audio.set_ambient("engine", "", 0.0)
		return


func _remove_vehicle(id: String) -> void:
	if id == "":
		return
	var w := game.world
	for i in range(w.vehicles.size() - 1, -1, -1):
		var v: Dictionary = w.vehicles[i]
		if str(v.get("story_id", "")) == id:
			if is_same(game.vehicles.driving, v):
				v["speed"] = 0.0
				game.vehicles.exit_vehicle()
			w.vehicles.remove_at(i)


func _checkpoint() -> void:
	if not current_step().is_empty():
		state.checkpoints.append(str(current_step().get("id", "")))
	game.story_checkpoint()


# --- Subtitles -------------------------------------------------------------------

func _subtitle(who: String, text: String) -> void:
	_subtitles.append({"who": who, "text": text, "t": maxf(SUB_MIN, text.length() * SUB_PER_CHAR)})
	if _subtitles.size() > 3:
		_subtitles.pop_front()
	_touch()


func _update_subtitles(delta: float) -> void:
	if _subtitles.is_empty():
		return
	var keep: Array = []
	for s: Dictionary in _subtitles:
		s["t"] = float(s["t"]) - delta
		if float(s["t"]) > 0.0:
			keep.append(s)
	if keep.size() != _subtitles.size():
		_touch()
	_subtitles = keep


# --- Condition context (see StoryLogic.eval) -------------------------------------

func flag(name: String) -> Variant:
	return state.flags.get(name, null)


func event(name: String) -> bool:
	return state.events.has(name)


func player_pos() -> Vector2:
	return game.player.world_pos


## World position of a target: "place:<id>", "cast:<id>", "vehicle:<id>",
## "hotspot:<id>", "route:<route id>:<point index>", "player", or a bare
## place / cast id, optionally shifted by "+dx,dy" tiles
## ("place:avenida_marta+1.5,0"). Vector2.INF if unknown.
func target_pos(t: String) -> Vector2:
	var plus := t.rfind("+")
	if plus > 0:
		var off := t.substr(plus + 1).split(",")
		var base := target_pos(t.substr(0, plus))
		if off.size() == 2 and off[0].is_valid_float() and off[1].is_valid_float():
			return base + Vector2(float(off[0]), float(off[1]))
		return base
	if t == "" or t == "player":
		return game.player.world_pos
	var kind := ""
	var id := t
	var colon := t.find(":")
	if colon > 0:
		kind = t.substr(0, colon)
		id = t.substr(colon + 1)
	match kind:
		"place":
			return StoryData.place_pos(id)
		"cast":
			return cast.pos(id)
		"vehicle":
			return _vehicle_pos(id)
		"hotspot":
			return _hotspot_pos(state.hotspots.get(id, {}))
		"route":
			var cut := id.rfind(":")
			if cut > 0 and id.substr(cut + 1).is_valid_int():
				var pts := StoryData.route(id.substr(0, cut))
				var i := int(id.substr(cut + 1))
				if i >= 0 and i < pts.size():
					return pts[i]
			return Vector2.INF
	var p := StoryData.place_pos(id)
	if _finite(p):
		return p
	return cast.pos(id)


func target_rect(t: String) -> Rect2:
	if t.begins_with("place:"):
		return StoryData.place_rect(t.substr(6))
	return Rect2()


func has_item(id: String, n: int) -> bool:
	return game.survivor.count_item(id) >= n


func step_time() -> float:
	return state.step_t


func driving() -> String:
	var v := game.vehicles.driving
	if v.is_empty():
		return ""
	var sid := str(v.get("story_id", ""))
	return sid if sid != "" else "car"


func cast_alive(id: String) -> bool:
	if cast.has(id):
		return cast.alive(id)
	return StoryLogic.truthy(state.flags.get(id + "_alive", true))


func overrun_time(id: String) -> float:
	return cast.overrun_time(id)


func kills() -> int:
	return int(game.survivor.stats.get("kills", 0)) - state.kills_at_step


func zombies_within(p: Vector2, r: float) -> int:
	var n := 0
	var r2 := r * r
	for z: Zombie in game.zombies.zombies:
		if z.state != "dead" and z.pos.distance_squared_to(p) <= r2:
			n += 1
	return n


func clock_minutes() -> int:
	return int(game.clock.hour_of_day() * 60.0)


## Game time as minutes since 2000-01-01 (for dated "clock" conditions).
func clock_stamp() -> float:
	var d: Array = game.clock.date()
	return float(GameClock.day_number(int(d[0]), int(d[1]), int(d[2])) * 1440) + game.clock.hour_of_day() * 60.0


func all_flags() -> Dictionary:
	return state.flags


## True once a running countdown has reached zero.
func countdown_over() -> bool:
	return state.countdown >= 0.0 and state.countdown <= 0.0001


## Zombies knocked down (state "down") within [param r] tiles of [param p].
func zombies_down_within(p: Vector2, r: float) -> int:
	var n := 0
	var r2 := r * r
	for z: Zombie in game.zombies.zombies:
		if z.state == "down" and z.pos.distance_squared_to(p) <= r2:
			n += 1
	return n


func _vehicle_pos(id: String) -> Vector2:
	for v: Dictionary in game.world.vehicles:
		if str(v.get("story_id", "")) == id:
			return Vector2(float(v["x"]), float(v["y"]))
	return Vector2.INF


func _hotspot_pos(h: Dictionary) -> Vector2:
	if h.is_empty():
		return Vector2.INF
	return target_pos(str(h.get("at", "player")))


static func _finite(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)


# --- Hotspots (the E key) --------------------------------------------------------

## Story targets within reach of [param p] for [Interactions]: [{type, id, pos}].
func targets_near(p: Vector2) -> Array:
	var out: Array = []
	if is_frozen() or state.finished:
		return out
	for id: String in state.hotspots.keys():
		var h: Dictionary = state.hotspots[id]
		var hp := _hotspot_pos(h)
		if not _finite(hp):
			continue
		var at := str(h.get("at", ""))
		if at.begins_with("cast:") and not cast.alive(at.substr(5)):
			continue
		if hp.distance_to(p) <= float(h.get("r", HOTSPOT_REACH)):
			out.append({"type": "story", "id": id, "pos": hp})
	# Anyone named can be talked to when no scripted talk is waiting on them.
	var scripted := {}
	for h: Dictionary in state.hotspots.values():
		scripted[str(h.get("at", ""))] = true
	for cid: String in cast.members.keys():
		var m: Dictionary = cast.members[cid]
		if str(m.get("crowd", "")) != "" or not bool(m.get("alive", false)) or str(m.get("mode", "")) in ["down", "dead"]:
			continue
		if scripted.has("cast:" + cid) or StoryData.cast(cid).is_empty():
			continue
		var cp := StoryCast.pos_of(m)
		if cp.distance_to(p) <= HOTSPOT_REACH:
			out.append({"type": "story", "id": "chat:" + cid, "pos": cp})
	return out


## Talks freely with cast member [param cid] (see [method StoryLogic.pick_talk]).
func chat(cid: String) -> void:
	if is_frozen() or not cast.alive(cid):
		return
	var heard: Array = []
	var prefix := "talk:%s:" % cid
	for e: String in state.events.keys():
		if e.begins_with(prefix):
			heard.append(int(e.substr(prefix.length())))
	var chats := int(state.events.get("chats:" + cid, 0))
	var ids: Array = []
	for st: Dictionary in steps():
		ids.append(str(st.get("id", "")))
	var pick := StoryLogic.pick_talk(StoryData.talk(state.chapter, cid), ids, state.step, heard, chats)
	var lines: Array = pick.get("lines", [])
	if lines.is_empty():
		lines = [[cid, "story_chat_none"]]
	elif int(pick["entry"]) >= 0:
		state.events[prefix + str(pick["entry"])] = true
	state.events["chats:" + cid] = chats + 1
	state.events["talked:" + cid] = true
	cast.face(cid, player_pos())
	var talk: Array = [{"say": lines}]
	if state.blocking.has("wait"):
		# A timed pause of the script: talk now, then sit out what was left.
		talk.append({"wait": maxf(0.0, float(state.blocking["wait"]) - _wait_t)})
		_unblock()
	_push_front(talk)
	_touch()
	_run_queue()


## The E-menu entries of story hotspot [param id].
func options_for(id: String) -> Array:
	if id.begins_with("chat:"):
		var cid := id.substr(5)
		return [{"label": Data.t("story_act_talk", [StoryData.speaker_name(cid)]), "story": true,
			"fn": func() -> void: chat(cid)}]
	var h: Dictionary = state.hotspots.get(id, {})
	if h.is_empty():
		return []
	var label := ""
	if h.has("label"):
		label = Data.t(str(h["label"]))
	else:
		var at := str(h.get("at", ""))
		label = Data.t("story_act_talk", [StoryData.speaker_name(at.substr(5))]) if at.begins_with("cast:") else Data.t("story_act_use")
	return [{"label": label, "story": true, "fn": func() -> void: use_hotspot(id)}]


## Uses story hotspot [param id]: records "used:<id>" and runs its actions.
func use_hotspot(id: String) -> void:
	var h: Dictionary = state.hotspots.get(id, {})
	if h.is_empty():
		return
	if h.has("needs") and not has_item(str(h["needs"]), 1):
		game.message(Data.t(str(h.get("missing", "story_msg_missing")), [Data.item_name(str(h["needs"]))]), "warn")
		return
	state.events["used:" + id] = true
	if bool(h.get("once", true)):
		state.hotspots.erase(id)
	_push_front((h.get("do", []) as Array).duplicate(true))
	_touch()
	_run_queue()


# --- What the UI shows -----------------------------------------------------------

func _touch() -> void:
	_view_version += 1


## Changes whenever [method view] would return something different.
func view_version() -> int:
	return _view_version


## Everything the story UI draws this frame.
func view() -> Dictionary:
	var out := {"say": {}, "choice": {}, "card": {}, "subtitles": [], "objectives": [], "countdown": {}}
	var pname := str(game.survivor.profile.get("name", ""))
	if state.blocking.has("say"):
		var lines: Array = state.blocking["say"]
		var i := clampi(int(state.blocking.get("i", 0)), 0, lines.size() - 1)
		var line: Array = lines[i]
		out["say"] = {"who": str(line[0]), "name": StoryData.speaker_name(str(line[0]), pname),
			"text": Data.t(str(line[1]), [pname]), "i": i, "n": lines.size()}
	elif state.blocking.has("choice"):
		var c: Dictionary = state.blocking["choice"]
		var opts: Array = []
		for o: Dictionary in c.get("options", []):
			opts.append(Data.t(str(o.get("text", ""))))
		out["choice"] = {"who": str(c.get("who", "")), "name": StoryData.speaker_name(str(c.get("who", "")), pname),
			"text": Data.t(str(c.get("text", "")), [pname]), "options": opts}
	elif state.blocking.has("card"):
		var cd: Dictionary = state.blocking["card"]
		out["card"] = {"title": Data.t(str(cd.get("title", ""))), "sub": Data.t(str(cd.get("sub", ""))),
			"t": _card_t, "s": float(cd.get("s", 3.0))}
	for s: Dictionary in _subtitles:
		var who := str(s["who"])
		out["subtitles"].append({"name": Data.t("story_radio_name") if who == "radio" else StoryData.speaker_name(who, pname),
			"text": str(s["text"]), "radio": who == "radio"})
	out["objectives"] = objectives()
	if state.countdown >= 0.0:
		out["countdown"] = {"label": Data.t(state.countdown_label), "s": state.countdown}
	return out


## Objective lines of the current step: [{text, state: "open"|"done"|"failed"}].
func objectives() -> Array:
	var out: Array = []
	var st := current_step()
	if st.is_empty() or state.finished:
		return out
	if st.has("all"):
		for sub: Dictionary in st["all"]:
			if not sub.has("obj"):
				continue
			var ss: Dictionary = state.subs.get(str(sub.get("id", "")), {"state": "open"})
			out.append({"text": Data.t(str(sub["obj"])), "state": str(ss.get("state", "open"))})
	elif st.has("obj"):
		out.append({"text": Data.t(str(st["obj"])), "state": "open"})
	return out


## Where the objective marker points (Vector2.INF for none).
func marker_pos() -> Vector2:
	if state.finished or not _settled:
		return Vector2.INF
	var t := state.marker
	var st := current_step()
	if t == "" and st.has("all"):
		for sub: Dictionary in st["all"]:
			var ss: Dictionary = state.subs.get(str(sub.get("id", "")), {"state": "open"})
			if str(ss.get("state", "open")) == "open" and sub.has("marker"):
				t = str(sub["marker"])
				break
	if t == "":
		t = str(st.get("marker", ""))
	if t == "":
		return Vector2.INF
	return target_pos(t)


## All open markers (the map shows every one of a parallel step).
func marker_list() -> Array:
	var out: Array = []
	var st := current_step()
	if state.finished or st.is_empty():
		return out
	if state.marker != "":
		out.append(target_pos(state.marker))
		return out
	if st.has("all"):
		for sub: Dictionary in st["all"]:
			var ss: Dictionary = state.subs.get(str(sub.get("id", "")), {"state": "open"})
			if str(ss.get("state", "open")) == "open" and sub.has("marker"):
				out.append(target_pos(str(sub["marker"])))
	elif st.has("marker"):
		out.append(target_pos(str(st["marker"])))
	return out.filter(func(p: Vector2) -> bool: return _finite(p))


# --- Save --------------------------------------------------------------------------

func to_save() -> Dictionary:
	return {"state": state.to_dict(), "cast": cast.to_save()}


func from_save(d: Dictionary) -> void:
	state = StoryState.new()
	state.from_dict(d.get("state", {}))
	chapter = StoryData.chapter(state.chapter)
	cast.from_save(d.get("cast", {}))
	_touch()


## What the next chapter starts with.
func carry() -> Dictionary:
	return {"flags": state.flags.duplicate(true), "clues": state.clues.duplicate()}
