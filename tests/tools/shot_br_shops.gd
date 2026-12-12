extends SceneTree
## Evidence shots of the v0.9 Brazilian shop/beach props (env_props_v9.py)
## standing in the real game world: starts the fixed-seed run, clears an open
## lot near the start, places every prop of the set on it (the signs, the
## bottle shelf and the drinks fridge against a built wall) and captures it.
##   XDG_DATA_HOME=... xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/tools/shot_br_shops.gd -- --out=production/qa/evidence --hour=5
## Writes <out>/v090_shops_ingame_<n>.png. Only places objects in the running
## session; nothing is saved. Body: shot_br_shops_runner.gd (loaded at run
## time, once the autoloads exist).


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/tools/shot_br_shops_runner.gd") as GDScript).new()
	root.add_child(runner)
