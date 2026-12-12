extends Node
## Local save system with atomic writes and a rolling backup.
##
## Layout: user://saves/<slot>/meta.json (small, shown in menus) and
## user://saves/<slot>/world.sav (zstd-compressed Variant). Writes go to a
## temp file first, the previous save is kept as world.bak, so a crash during
## saving never destroys the last good save. Permadeath deletes the slot.
##
## Usage:
## [codeblock]
## SaveManager.save_game("run_1", state_dict, meta_dict)
## var state := SaveManager.load_game("run_1")
## [/codeblock]

const SAVE_VERSION := 1
const RECORDS_PATH := "user://records.json"

var last_error := ""


func _root() -> String:
	return Platform.save_root()


func _slot_dir(slot: String) -> String:
	return _root() + slot + "/"


## Saves [param state] into [param slot]. Returns true on success.
func save_game(slot: String, state: Dictionary, meta: Dictionary) -> bool:
	last_error = ""
	var dir := _slot_dir(slot)
	DirAccess.make_dir_recursive_absolute(dir)
	var payload := {"version": SAVE_VERSION, "state": state}
	var tmp := dir + "world.tmp"
	var f := FileAccess.open_compressed(tmp, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		last_error = "open failed: %s" % error_string(FileAccess.get_open_error())
		return false
	if not f.store_var(payload, false):
		f.close()
		last_error = "write failed"
		return false
	f.close()
	# Verify the temp file can be read back before replacing the real save.
	var check := _read_payload(tmp)
	if check.is_empty():
		last_error = "verification failed"
		return false
	var main := dir + "world.sav"
	var bak := dir + "world.bak"
	if FileAccess.file_exists(main):
		if FileAccess.file_exists(bak):
			DirAccess.remove_absolute(bak)
		DirAccess.rename_absolute(main, bak)
	var err := DirAccess.rename_absolute(tmp, main)
	if err != OK:
		last_error = "rename failed"
		return false
	var m := meta.duplicate()
	m["slot"] = slot
	m["version"] = SAVE_VERSION
	m["game_version"] = ProjectSettings.get_setting("application/config/version", "0")
	m["timestamp"] = Time.get_unix_time_from_system()
	var mf := FileAccess.open(dir + "meta.json", FileAccess.WRITE)
	if mf:
		mf.store_string(JSON.stringify(m, "  "))
	return true


func _read_payload(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var v: Variant = f.get_var(false)
	f.close()
	if v is Dictionary and v.has("state"):
		return v
	return {}


## Loads a slot's state. Falls back to the backup if the main file is corrupt.
## Returns an empty dictionary when nothing could be loaded.
func load_game(slot: String) -> Dictionary:
	var dir := _slot_dir(slot)
	var payload := _read_payload(dir + "world.sav")
	if payload.is_empty():
		payload = _read_payload(dir + "world.bak")
		if payload.is_empty():
			last_error = "no readable save"
			return {}
	return migrate(payload)


## Stores the story mode's last checkpoint of [param slot] (its own file in
## the slot's folder, so it never shows as a save of its own).
func save_checkpoint(slot: String, state: Dictionary) -> bool:
	var dir := _slot_dir(slot)
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open_compressed(dir + "checkpoint.sav", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		last_error = "open failed: %s" % error_string(FileAccess.get_open_error())
		return false
	var ok := f.store_var({"version": SAVE_VERSION, "state": state}, false)
	f.close()
	return ok


## The story mode checkpoint of [param slot] ({} when there is none).
func load_checkpoint(slot: String) -> Dictionary:
	var payload := _read_payload(_slot_dir(slot) + "checkpoint.sav")
	return {} if payload.is_empty() else migrate(payload)


## Upgrades older save payloads to the current format.
func migrate(payload: Dictionary) -> Dictionary:
	var v := int(payload.get("version", 0))
	var state: Dictionary = payload["state"]
	if v < 1:
		state["migrated_from"] = v
	return state


func has_slot(slot: String) -> bool:
	return FileAccess.file_exists(_slot_dir(slot) + "world.sav") or FileAccess.file_exists(_slot_dir(slot) + "world.bak")


## Metadata of every save slot, newest first.
func list_slots() -> Array:
	var out: Array = []
	var d := DirAccess.open(_root())
	if d == null:
		return out
	for slot in d.get_directories():
		var mp := _slot_dir(slot) + "meta.json"
		if not FileAccess.file_exists(mp) or not has_slot(slot):
			continue
		var m: Variant = JSON.parse_string(FileAccess.get_file_as_string(mp))
		if m is Dictionary:
			out.append(m)
	out.sort_custom(func(a, b): return float(a.get("timestamp", 0)) > float(b.get("timestamp", 0)))
	return out


## Deletes every file of a slot (permadeath or user request).
func delete_slot(slot: String) -> void:
	var dir := _slot_dir(slot)
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(dir + f)
	DirAccess.remove_absolute(dir)


## Unique new slot name.
func new_slot_name() -> String:
	return "run_%d" % int(Time.get_unix_time_from_system())


# --- Records ---------------------------------------------------------------

func load_records() -> Dictionary:
	if not FileAccess.file_exists(RECORDS_PATH):
		return {"best_days": 0.0, "best_kills": 0, "runs": []}
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECORDS_PATH))
	return v if v is Dictionary else {"best_days": 0.0, "best_kills": 0, "runs": []}


## Stores a finished run; returns the records including whether it is a new best.
func record_run(run: Dictionary) -> Dictionary:
	var rec := load_records()
	var days := float(run.get("days", 0.0))
	run["new_best"] = days > float(rec.get("best_days", 0.0))
	rec["best_days"] = maxf(float(rec.get("best_days", 0.0)), days)
	rec["best_kills"] = maxi(int(rec.get("best_kills", 0)), int(run.get("kills", 0)))
	var runs: Array = rec.get("runs", [])
	runs.push_front(run)
	while runs.size() > 20:
		runs.pop_back()
	rec["runs"] = runs
	var f := FileAccess.open(RECORDS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(rec, "  "))
	return rec
