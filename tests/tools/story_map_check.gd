extends SceneTree
## Generates the whole Vale do Turvo (story map), writes a top-down picture
## and checks that every named place is reachable on foot (see the runner).
## Usage: godot --headless --path . -s res://tests/tools/story_map_check.gd -- [--out=path.png]


func _initialize() -> void:
	await process_frame
	root.add_child((load("res://tests/tools/story_map_check_runner.gd") as GDScript).new())
