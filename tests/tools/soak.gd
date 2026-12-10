extends SceneTree
## Long exploratory run that drives every system it can reach and prints
## "SOAK:" lines; script errors print in between, so they can be tied to a
## section. See soak_runner.gd.
##
## It plays in the real user data folder: every boot autosaves a run_<time>
## slot, and the deaths and kills land in records.json and platform.json.
## Back those two files up first and delete the new run_ slots afterwards.
##
##   timeout 3000 godot --headless --path . -s res://tests/tools/soak.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/tools/soak_runner.gd") as GDScript).new()
	runner.name = "SoakRunner"
	root.add_child(runner)
