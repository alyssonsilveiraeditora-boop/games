extends Node
## Platform service: achievements, stats and cloud-save hooks behind one API so
## gameplay code never talks to a storefront SDK directly.
##
## Backends:
## - LOCAL (always available): achievements/stats stored in user://platform.json.
## - STEAM (prepared, NOT shipped): used only when a Steamworks GDExtension that
##   registers an engine singleton named "Steam" is present at runtime. It has
##   NOT been tested against Steamworks; see docs/game/steam-integration.md.
##
## Usage:
## [codeblock]
## Platform.unlock("first_kill")
## Platform.add_stat("zombies_killed", 1)
## [/codeblock]

const LOCAL_PATH := "user://platform.json"

enum Backend { LOCAL, STEAM }

var backend: Backend = Backend.LOCAL
var _steam: Object = null
var _state: Dictionary = {"achievements": {}, "stats": {}}


func _ready() -> void:
	_load_local()
	if Engine.has_singleton("Steam"):
		_steam = Engine.get_singleton("Steam")
		backend = Backend.STEAM
		_steam_init()


func _steam_init() -> void:
	# Defensive: only call methods that exist on the singleton.
	if _steam and _steam.has_method("steamInitEx"):
		var res: Variant = _steam.call("steamInitEx", false)
		if res is Dictionary and int(res.get("status", 1)) != 0:
			push_warning("Platform: Steam init failed, using local backend")
			_steam = null
			backend = Backend.LOCAL


func _process(_delta: float) -> void:
	if _steam and _steam.has_method("run_callbacks"):
		_steam.call("run_callbacks")


## True when achievements are mirrored to Steam.
func is_steam() -> bool:
	return backend == Backend.STEAM and _steam != null


## Raises an integer stat to [param value] if it is higher (e.g. best days in one run).
func set_stat_max(stat: String, value: int) -> void:
	if value <= int(_state["stats"].get(stat, 0)):
		return
	add_stat(stat, value - int(_state["stats"].get(stat, 0)))


## Unlocks achievement [param id] (ids from assets/data/achievements.json).
func unlock(id: String) -> void:
	if bool(_state["achievements"].get(id, false)):
		return
	_state["achievements"][id] = true
	_save_local()
	if is_steam() and _steam.has_method("setAchievement"):
		_steam.call("setAchievement", id)
		if _steam.has_method("storeStats"):
			_steam.call("storeStats")
	Events.achievement_unlocked.emit(id)


func is_unlocked(id: String) -> bool:
	return bool(_state["achievements"].get(id, false))


## Adds [param amount] to an integer stat and checks stat-driven achievements.
func add_stat(stat: String, amount: int = 1) -> void:
	var v := int(_state["stats"].get(stat, 0)) + amount
	_state["stats"][stat] = v
	if is_steam() and _steam.has_method("setStatInt"):
		_steam.call("setStatInt", stat, v)
	for a in Data.achievements:
		if str(a.get("stat", "")) == stat and v >= int(a.get("threshold", 1)):
			unlock(a["id"])
	_save_local()


func get_stat(stat: String) -> int:
	return int(_state["stats"].get(stat, 0))


## Directory used for save games. Steam Cloud (when configured in Steamworks
## with Auto-Cloud) would sync this folder; no Cloud API calls are made here.
func save_root() -> String:
	return "user://saves/"


func _load_local() -> void:
	if not FileAccess.file_exists(LOCAL_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOCAL_PATH))
	if parsed is Dictionary:
		_state["achievements"] = parsed.get("achievements", {})
		_state["stats"] = parsed.get("stats", {})


func _save_local() -> void:
	var f := FileAccess.open(LOCAL_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_state))
