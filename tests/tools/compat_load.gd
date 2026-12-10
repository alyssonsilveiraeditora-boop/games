extends SceneTree
## Loads the save slot given by --slot=NAME and prints checks (see compat_load_runner.gd).
func _initialize() -> void:
	await process_frame
	var n: Node = (load("res://tests/tools/compat_load_runner.gd") as GDScript).new()
	root.add_child(n)
