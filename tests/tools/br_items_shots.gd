extends SceneTree
## v0.9 evidence: screenshots of the Brazilian items used in a real game
## (needs a display, e.g. xvfb-run). Saves
## production/qa/evidence/v090_itens_<name>.png:
##   XDG_DATA_HOME=<wt>.xdg xvfb-run -a -s "-screen 0 1600x900x24" godot --path . \
##       --rendering-driver opengl3 -s res://tests/tools/br_items_shots.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/tools/br_items_shots_runner.gd") as GDScript).new()
	root.add_child(runner)
