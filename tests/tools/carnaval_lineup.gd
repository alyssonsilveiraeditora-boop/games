extends SceneTree
## Renders the carnival costumes (v0.9) for checking them by eye against the
## user's reference sheets; see carnaval_lineup_runner.gd for the options.
## Autoloads exist only once the tree runs, so the work is done by a node.


func _initialize() -> void:
	await process_frame
	root.add_child((load("res://tests/tools/carnaval_lineup_runner.gd") as GDScript).new())
