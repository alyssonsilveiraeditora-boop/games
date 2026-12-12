class_name StoryProfile
extends RefCounted
## What the player has done in the story mode across playthroughs, kept in
## user://story_profile.json: chapters finished (they can be played again
## from the chapter list), what each chapter started with (to replay it),
## and the endings seen.
##
## [codeblock]
## {"done": ["prologue", "ch1"],
##  "starts": {"ch1": {carry the chapter began with}},
##  "endings": {"good": 1, "bad": 2}}
## [/codeblock]

const PATH := "user://story_profile.json"

## Tests point this somewhere else.
static var path := PATH


static func load_profile() -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"done": [], "starts": {}, "endings": {}}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (v is Dictionary):
		return {"done": [], "starts": {}, "endings": {}}
	var d: Dictionary = v
	for k: String in ["done", "starts", "endings"]:
		if not d.has(k):
			d[k] = [] if k == "done" else {}
	return d


static func _store(d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d, "  "))


## Remembers what chapter [param id] started with, so it can be replayed.
static func chapter_started(id: String, carry: Dictionary) -> void:
	var d := load_profile()
	var starts: Dictionary = d["starts"]
	starts[id] = carry.duplicate(true)
	_store(d)


static func chapter_done(id: String) -> void:
	var d := load_profile()
	var done: Array = d["done"]
	if not id in done:
		done.append(id)
	_store(d)


static func ending_seen(kind: String) -> void:
	var d := load_profile()
	var e: Dictionary = d["endings"]
	e[kind] = int(e.get(kind, 0)) + 1
	_store(d)


## Chapters that can be started from the chapter list: the first one, every
## finished one and the one after the last finished.
static func unlocked() -> Array:
	var d := load_profile()
	var out: Array = []
	var ids := StoryData.chapter_ids()
	for i in ids.size():
		var id := str(ids[i])
		if i == 0 or id in d["done"] or str(ids[i - 1]) in d["done"]:
			out.append(id)
	return out


## The carry chapter [param id] starts with when replayed ({} for the first).
static func start_of(id: String) -> Dictionary:
	return (load_profile()["starts"] as Dictionary).get(id, {})
