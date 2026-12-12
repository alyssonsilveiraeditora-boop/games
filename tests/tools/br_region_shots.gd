extends SceneTree
## Evidence shots of the Brazilian regions as the generator builds them for
## the fixed seed: the comércio, carnaval and feira row, the metro station and
## the favela of the first bairro, and the west beach (orla). The player is
## placed on a free tile in front of each region's landmark and the picture is
## taken at two zooms.
##   XDG_DATA_HOME=... xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/tools/br_region_shots.gd -- [--only=favela]
## Writes production/qa/evidence/v090_regiao_<region>_<wide|close>.png. Only
## moves the player in the running session; nothing is saved. Body:
## br_region_shots_runner.gd (loaded at run time, once the autoloads exist).


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/tools/br_region_shots_runner.gd") as GDScript).new()
	root.add_child(runner)
