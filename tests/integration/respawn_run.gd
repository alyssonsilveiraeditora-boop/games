extends SceneTree
## Death and respawn in real game sessions, one per death mode: permanent
## death ends the run; the respawn modes bring the survivor back at the last
## bed slept in (or the world spawn), keeping, dropping or losing the
## inventory. Also: a destroyed bed, a bed on an upper floor, closing the
## window while dead, and the choice on the new game screen.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/respawn_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/respawn_runner.gd") as GDScript).new()
	runner.name = "RespawnRunner"
	root.add_child(runner)
