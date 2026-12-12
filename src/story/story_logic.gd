class_name StoryLogic
extends RefCounted
## The rules of the story mode that need no scene: conditions of the
## chapter scripts, the "Plano da cura" (cure plan) and which ending the
## player gets. Pure functions over a context, so they are unit-tested
## without a game running (see tests/unit/story/).
##
## A condition is JSON from a chapter file (assets/data/story/story_ch_<id>.json):
## [codeblock]
## {"at": "place:farmacia", "r": 3}            # player within 3 tiles
## {"near": ["vehicle:moto", "place:quimica_portaria"], "r": 6}
## {"all": [{"flag": "envelope_kept"}, {"has": "envelope_gilmar"}]}
## {"any": [...]}  {"not": {...}}
## {"flag": "drums", "gte": 2}   {"event": "used:quadro_lp7"}
## {"time": 30}                  # seconds since the step started
## {"driving": "moto"}           # "" = any vehicle
## {"alive": "tonho"}  {"dead": "marta"}  {"overrun": "tonho", "t": 3}
## {"kills": 5}  {"clear": "place:ginasio", "r": 10}
## {"zombies_near": "cast:marta", "r": 2, "gte": 1}
## {"clock": "05:00"}            # game time of day reached
## {"clock": "05:00", "date": [2004, 3, 18]}   # that date and time reached
## {"plan": "possible"}  {"plan": "drums", "gte": 2}  {"plan": "lab", "is": "celia"}
## {"plan_method": "street"}     # a way to spread the cure is ready
## {"countdown_over": true}      # the visible countdown reached zero
## {"down_near": "player", "r": 1.6}  # a knocked-down zombie that close
## [/codeblock]
## An empty dictionary or null is true; an array is "all".
##
## The context is any object with the methods listed in [method eval]'s
## documentation (the director in game, a fake in tests).

## Radius (tiles) used by "at" and "near" when the condition gives none.
const DEFAULT_RADIUS := 2.5

## Flags that the story starts with, before the prologue.
const START_FLAGS := {
	"celia_alive": true, "marta_alive": true, "tonho_alive": true, "valdir_alive": true,
	"drums": 0,
}


## Whether condition [param c] holds in [param ctx]. The context provides:
## [code]flag(name) -> Variant[/code], [code]event(name) -> bool[/code],
## [code]player_pos() -> Vector2[/code], [code]target_pos(t) -> Vector2[/code]
## (Vector2.INF when unknown), [code]target_rect(t) -> Rect2[/code] (no area
## when the target has none), [code]has_item(id, n) -> bool[/code],
## [code]step_time() -> float[/code], [code]driving() -> String[/code],
## [code]cast_alive(id) -> bool[/code], [code]overrun_time(id) -> float[/code],
## [code]kills() -> int[/code], [code]zombies_within(pos, r) -> int[/code] and
## [code]clock_minutes() -> int[/code], [code]clock_stamp() -> float[/code]
## (minutes since 2000-01-01), [code]all_flags() -> Dictionary[/code],
## [code]countdown_over() -> bool[/code] and
## [code]zombies_down_within(pos, r) -> int[/code].
static func eval(c: Variant, ctx: Object) -> bool:
	if c == null:
		return true
	if c is Array:
		for sub: Variant in c:
			if not eval(sub, ctx):
				return false
		return true
	if not (c is Dictionary):
		push_warning("StoryLogic: condition is not a dictionary: %s" % str(c))
		return false
	var d: Dictionary = c
	if d.is_empty():
		return true
	if d.has("all"):
		return eval(d["all"], ctx)
	if d.has("any"):
		for sub: Variant in d["any"]:
			if eval(sub, ctx):
				return true
		return false
	if d.has("not"):
		return not eval(d["not"], ctx)
	if d.has("flag"):
		return compare(ctx.flag(str(d["flag"])), d)
	if d.has("event"):
		return bool(ctx.event(str(d["event"])))
	if d.has("at"):
		return _at(ctx, str(d["at"]), d)
	if d.has("near"):
		var pair: Array = d["near"]
		var a: Vector2 = ctx.target_pos(str(pair[0]))
		var b: Vector2 = ctx.target_pos(str(pair[1]))
		if not _finite(a) or not _finite(b):
			return false
		return a.distance_to(b) <= float(d.get("r", DEFAULT_RADIUS))
	if d.has("has"):
		return bool(ctx.has_item(str(d["has"]), int(d.get("n", 1))))
	if d.has("time"):
		return float(ctx.step_time()) >= float(d["time"])
	if d.has("driving"):
		var v := str(ctx.driving())
		var want := str(d["driving"])
		return v != "" if want == "" else v == want
	if d.has("alive"):
		return bool(ctx.cast_alive(str(d["alive"])))
	if d.has("dead"):
		return not bool(ctx.cast_alive(str(d["dead"])))
	if d.has("overrun"):
		return float(ctx.overrun_time(str(d["overrun"]))) >= float(d.get("t", 3.0))
	if d.has("kills"):
		return int(ctx.kills()) >= int(d["kills"])
	if d.has("clear"):
		var p: Vector2 = ctx.target_pos(str(d["clear"]))
		if not _finite(p):
			return false
		return int(ctx.zombies_within(p, float(d.get("r", 8.0)))) <= int(d.get("n", 0))
	if d.has("zombies_near"):
		var q: Vector2 = ctx.target_pos(str(d["zombies_near"]))
		if not _finite(q):
			return false
		return compare(int(ctx.zombies_within(q, float(d.get("r", 2.0)))), d)
	if d.has("clock"):
		if d.has("date"):
			var dt: Array = d["date"]
			var stamp := GameClock.day_number(int(dt[0]), int(dt[1]), int(dt[2])) * 1440 + minutes_of(str(d["clock"]))
			return float(ctx.clock_stamp()) >= float(stamp)
		return int(ctx.clock_minutes()) >= minutes_of(str(d["clock"]))
	if d.has("plan"):
		return compare(cure_plan(ctx.all_flags()).get(str(d["plan"])), d)
	if d.has("plan_method"):
		return (cure_plan(ctx.all_flags())["methods"] as Array).has(str(d["plan_method"]))
	if d.has("countdown_over"):
		return bool(ctx.countdown_over()) == truthy(d["countdown_over"])
	if d.has("down_near"):
		var dp: Vector2 = ctx.target_pos(str(d["down_near"]))
		if not _finite(dp):
			return false
		return int(ctx.zombies_down_within(dp, float(d.get("r", 1.6)))) >= int(d.get("n", 1))
	push_warning("StoryLogic: unknown condition %s" % str(d.keys()))
	return false


## Compares [param value] with the "is", "gte", "lte" keys of [param d];
## without any of them the value must be truthy.
static func compare(value: Variant, d: Dictionary) -> bool:
	if d.has("is"):
		return _same(value, d["is"])
	var ok := true
	var has_bound := false
	if d.has("gte"):
		has_bound = true
		ok = ok and _num(value) >= float(d["gte"])
	if d.has("lte"):
		has_bound = true
		ok = ok and _num(value) <= float(d["lte"])
	if has_bound:
		return ok
	return truthy(value)


static func truthy(v: Variant) -> bool:
	match typeof(v):
		TYPE_NIL:
			return false
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return v != 0
		TYPE_STRING, TYPE_STRING_NAME:
			return str(v) != ""
	return true


## "HH:MM" as minutes since midnight (-1 for malformed text).
static func minutes_of(hhmm: String) -> int:
	var parts := hhmm.split(":")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return -1
	return int(parts[0]) * 60 + int(parts[1])


static func _at(ctx: Object, target: String, d: Dictionary) -> bool:
	var pp: Vector2 = ctx.player_pos()
	if not d.has("r"):
		var rect: Rect2 = ctx.target_rect(target)
		if rect.has_area():
			return rect.grow(0.5).has_point(pp)
	var p: Vector2 = ctx.target_pos(target)
	if not _finite(p):
		return false
	return pp.distance_to(p) <= float(d.get("r", DEFAULT_RADIUS))


static func _finite(v: Vector2) -> bool:
	return is_finite(v.x) and is_finite(v.y)


static func _num(v: Variant) -> float:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT]:
		return float(v)
	if typeof(v) == TYPE_BOOL:
		return 1.0 if v else 0.0
	return 0.0


static func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) in [TYPE_INT, TYPE_FLOAT] and typeof(b) in [TYPE_INT, TYPE_FLOAT]:
		return is_equal_approx(float(a), float(b))
	if typeof(b) == TYPE_BOOL:
		return truthy(a) == b
	return str(a) == str(b)


# --- The cure plan and the two endings -----------------------------------------

## The four parts of the cure from the story flags (see
## design/narrative/modo-historia.md, section 5):
## [codeblock]
## {"formula": bool,          # the POP-LP7 dilution table is in hand
##  "lab": "celia"|"marta"|"",# who can prepare the dose
##  "drums": int,             # TR-7 drums recovered
##  "street": bool,           # Tonho alive: fumacê on the trio elétrico
##  "vapor": bool,            # ETA and substation saved
##  "methods": ["street", "vapor"],   # ways to spread that have a drum
##  "deadline": "05:00"|"01:00",      # when the city burns on the 18th
##  "can_dose": bool,         # formula + someone to prepare + a drum
##  "dose": bool, "tested": bool,
##  "possible": bool}         # the good ending can still be reached
## [/codeblock]
static func cure_plan(flags: Dictionary) -> Dictionary:
	var formula := truthy(flags.get("formula", false))
	var lab := ""
	if truthy(flags.get("celia_alive", false)):
		lab = "celia"
	elif truthy(flags.get("marta_alive", false)):
		lab = "marta"
	var drums := int(_num(flags.get("drums", 0)))
	var street := truthy(flags.get("tonho_alive", false))
	var vapor := truthy(flags.get("eta_ok", false)) and truthy(flags.get("substation_ok", false))
	var methods: Array = []
	if drums >= 1 and street:
		methods.append("street")
	if drums >= 1 and vapor:
		methods.append("vapor")
	var dose := truthy(flags.get("dose_ok", false))
	var tested := truthy(flags.get("test_ok", false))
	return {
		"formula": formula, "lab": lab, "drums": drums, "street": street, "vapor": vapor,
		"methods": methods, "deadline": "05:00" if truthy(flags.get("radio_ok", false)) else "01:00",
		"can_dose": formula and lab != "" and drums >= 1,
		"dose": dose, "tested": tested,
		"possible": formula and lab != "" and dose and tested and not methods.is_empty(),
	}


## Whether a dose of the cure can be prepared now (chapter 6).
static func can_make_dose(flags: Dictionary) -> bool:
	return bool(cure_plan(flags)["can_dose"])


## The ending the story reaches: "good" once the cure was spread over the
## city before the deadline, "bad" otherwise.
static func ending(flags: Dictionary) -> String:
	return "good" if truthy(flags.get("cure_spread", false)) else "bad"


## Survivors named in the good ending's epilogue, in the order they speak.
static func epilogue_cast(flags: Dictionary) -> Array:
	var out: Array = ["luana"]
	for id: String in ["marta", "celia", "tonho", "valdir"]:
		if truthy(flags.get(id + "_alive", false)):
			out.append(id)
	out.append("quim")
	return out


## The conversation to play when the player talks to a character freely.
## [param talk] is the character's entry in story_talk.json for this
## chapter ({"entries": [{"from", "to", "lines"}], "idle": [[speaker, key]]}),
## [param step_ids] the chapter's step ids in order, [param step] the
## current step index and [param heard] the entry indices already heard.
## Returns {"entry": index (-1 for an idle line), "lines": [[speaker, key]...]}:
## the first unheard entry whose window [from, to) holds the current step;
## otherwise one idle line, rotating with [param chats] (how many times the
## player has talked to them); {} when there is nothing to say.
static func pick_talk(talk: Dictionary, step_ids: Array, step: int, heard: Array, chats: int) -> Dictionary:
	var entries: Array = talk.get("entries", [])
	for i in entries.size():
		var e: Dictionary = entries[i]
		if i in heard or not _in_window(e, step_ids, step):
			continue
		var lines: Array = e.get("lines", [])
		if not lines.is_empty():
			return {"entry": i, "lines": lines}
	var idle: Array = talk.get("idle", [])
	if idle.is_empty():
		return {}
	return {"entry": -1, "lines": [idle[posmod(chats, idle.size())]]}


static func _in_window(e: Dictionary, step_ids: Array, step: int) -> bool:
	var from := str(e.get("from", ""))
	var to := str(e.get("to", ""))
	if from != "":
		var fi := step_ids.find(from)
		if fi < 0 or step < fi:
			return false
	if to != "":
		var ti := step_ids.find(to)
		if ti >= 0 and step >= ti:
			return false
	return true
