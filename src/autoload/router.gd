extends Node
## Scene flow: boot -> main menu -> new game / load -> character creation ->
## game -> death screen. Holds the hand-off data between scenes.

const SCENES := {
	"menu": "res://src/scenes/main_menu.tscn",
	"new_game": "res://src/scenes/new_game.tscn",
	"character": "res://src/scenes/character_creation.tscn",
	"game": "res://src/scenes/game.tscn",
	"death": "res://src/scenes/death_screen.tscn",
	"credits": "res://src/scenes/credits.tscn",
}

## World options chosen in the new-game screen (mode id + sandbox overrides).
var pending_world: Dictionary = {}
## Character built in character creation.
var pending_character: Dictionary = {}
## Save slot to load ("" for a new game).
var pending_load_slot := ""
## Summary of the run that just ended (for the death screen).
var last_run: Dictionary = {}


func go(scene_id: String) -> void:
	var path: String = SCENES.get(scene_id, "")
	if path == "":
		push_error("Router: unknown scene " + scene_id)
		return
	get_tree().paused = false
	get_tree().call_deferred("change_scene_to_file", path)


## Starts a brand new run with the pending world + character.
func start_new_game() -> void:
	pending_load_slot = ""
	go("game")


## Loads an existing save slot.
func continue_game(slot: String) -> void:
	pending_load_slot = slot
	go("game")
