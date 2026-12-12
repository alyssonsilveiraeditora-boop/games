extends SceneTree
## Opens the story mode from the main menu the way a player does: the
## "Modo História" entry, the chapter list (locked / open / finished), Play on
## the prologue (goes to character creation, whose Back returns to the menu),
## and Play on a later chapter (starts the game in that chapter with what it
## began with). Uses its own story profile file. With --shots it saves a
## screenshot of the chapter list (needs a display).
##
##   timeout 300 godot --headless --path . -s res://tests/integration/story_menu_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/story_menu_runner.gd") as GDScript).new()
	runner.name = "StoryMenuRunner"
	root.add_child(runner)
