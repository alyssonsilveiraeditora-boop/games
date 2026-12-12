class_name StoryState
extends RefCounted
## Everything the story mode remembers inside one chapter: where the script
## is, the flags that decide the ending, the clues found and the actions
## still waiting to run. Plain data with [method to_dict] / [method from_dict]
## so it rides in the normal save file and in checkpoints.

## Chapter id ("prologue", "ch1"...).
var chapter := ""
## Index of the current step in the chapter's "steps".
var step := 0
## Seconds since the current step started (real time, while not paused).
var step_t := 0.0
## Parallel objectives of the current step: id -> {"state": "open"|"done"|"failed", "t": seconds}.
var subs: Dictionary = {}
## Story flags (bool, int or String). Carried from chapter to chapter.
var flags: Dictionary = {}
## One-shot events of this chapter ("used:hotspot", "talked:celia", "choice:id=opt").
var events: Dictionary = {}
## Clue ids found, in the order found (shown in the journal).
var clues: Array = []
## Actions waiting to run, in order (dictionaries from the chapter file).
var queue: Array = []
## The blocking action running now (a line of dialogue, a choice, a wait...),
## re-run when a save is loaded in the middle of it.
var blocking: Dictionary = {}
## Story hotspots that can be used now: id -> definition.
var hotspots: Dictionary = {}
## Kills counted when the current step started.
var kills_at_step := 0
## Step ids where a checkpoint was taken in this chapter.
var checkpoints: Array = []
## Marker target that overrides the step's own ("" = the step's).
var marker := ""
## Seconds left on the chapter's visible countdown (< 0 = none) and its label key.
var countdown := -1.0
## Game time the countdown runs to, in minutes since 2000-01-01 (< 0 = a
## plain countdown in seconds); the seconds left follow the clock.
var countdown_to := -1.0
## Seconds since the step's "tick" actions last ran (steps with "every").
var tick_t := 0.0
var countdown_label := ""
## Colour of the world: 1 = full colour, 0 = grey (the Febre Cinza look).
var saturation := 1.0
## The chapter is over and the next one (or the ending) is due.
var finished := false
## Music the script asked for ("" lets the game pick calm / tense music).
var music := ""


func to_dict() -> Dictionary:
	return {
		"chapter": chapter, "step": step, "step_t": step_t, "subs": subs.duplicate(true),
		"flags": flags.duplicate(true), "events": events.duplicate(true), "clues": clues.duplicate(),
		"queue": queue.duplicate(true), "blocking": blocking.duplicate(true),
		"hotspots": hotspots.duplicate(true), "kills_at_step": kills_at_step,
		"checkpoints": checkpoints.duplicate(), "marker": marker,
		"countdown": countdown, "countdown_label": countdown_label, "countdown_to": countdown_to,
		"tick_t": tick_t,
		"saturation": saturation, "finished": finished, "music": music,
	}


func from_dict(d: Dictionary) -> void:
	chapter = str(d.get("chapter", ""))
	step = int(d.get("step", 0))
	step_t = float(d.get("step_t", 0.0))
	subs = (d.get("subs", {}) as Dictionary).duplicate(true)
	flags = (d.get("flags", {}) as Dictionary).duplicate(true)
	events = (d.get("events", {}) as Dictionary).duplicate(true)
	clues = (d.get("clues", []) as Array).duplicate()
	queue = (d.get("queue", []) as Array).duplicate(true)
	blocking = (d.get("blocking", {}) as Dictionary).duplicate(true)
	hotspots = (d.get("hotspots", {}) as Dictionary).duplicate(true)
	kills_at_step = int(d.get("kills_at_step", 0))
	checkpoints = (d.get("checkpoints", []) as Array).duplicate()
	marker = str(d.get("marker", ""))
	countdown = float(d.get("countdown", -1.0))
	countdown_label = str(d.get("countdown_label", ""))
	countdown_to = float(d.get("countdown_to", -1.0))
	tick_t = float(d.get("tick_t", 0.0))
	saturation = float(d.get("saturation", 1.0))
	finished = bool(d.get("finished", false))
	music = str(d.get("music", ""))
	# JSON turns ints into floats: counters stay whole numbers.
	for k: String in flags.keys():
		if typeof(flags[k]) == TYPE_FLOAT and is_equal_approx(float(flags[k]), roundf(float(flags[k]))):
			flags[k] = int(flags[k])


## Starts a fresh step: clears its timer, parallel objectives and marker.
func begin_step(index: int, kills_now: int) -> void:
	step = index
	step_t = 0.0
	subs.clear()
	marker = ""
	tick_t = 0.0
	kills_at_step = kills_now


## Records a clue once; returns true when it was new.
func add_clue(id: String) -> bool:
	if id in clues:
		return false
	clues.append(id)
	return true
