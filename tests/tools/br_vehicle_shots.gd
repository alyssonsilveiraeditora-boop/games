extends SceneTree
## In-game pictures of the Brazilian vehicles (v0.9.0) for
## production/qa/evidence/v090_vehicles_ingame_*.png: motorbikes parked and
## ridden, the populares and peruas, the trio eletrico with its sound on.
## Needs a display; leaves the user data folder as it was.
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/tools/br_vehicle_shots.gd [-- --only=motos|ride|cars|trio]


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/tools/br_vehicle_shots_runner.gd") as GDScript).new()
	runner.name = "BrVehicleShots"
	root.add_child(runner)
