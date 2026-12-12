extends SceneTree
## Prints an ASCII view of generated Brazilian-region sectors (debug tool).
## Usage: godot --headless --path . -s res://tests/tools/br_ascii.gd -- <seed> [<sx> <sy> ...]


func _initialize() -> void:
	await process_frame
	root.add_child((load("res://tests/tools/br_ascii_runner.gd") as GDScript).new())
