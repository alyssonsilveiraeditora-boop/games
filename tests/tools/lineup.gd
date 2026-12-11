extends SceneTree
## Renders a grid of characters for checking clothes by eye; see
## lineup_runner.gd for the options. Autoloads exist only once the tree
## runs, so the work is done by a node.


func _initialize() -> void:
	await process_frame
	root.add_child((load("res://tests/tools/lineup_runner.gd") as GDScript).new())
