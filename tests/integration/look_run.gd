extends SceneTree
## The 0.6 look in a real game session, from the player's report that the
## graphics were too pixelated and ugly. Until 0.5.3 every picture was drawn
## at 1 texel per logical pixel with nearest filtering, the walls in front of
## the player inside a building and anything tall covering the player turned
## into whole see-through sheets ("ghost panels"), even when a prop's corner
## only grazed the player's feet.
## Checks: art drawn at 2 texels per pixel and shown at its logical size, the
## smooth world filter, packed character sheets, the front walls inside the
## building cut down to stubs (the far ones too), the see-through oval behind
## a building, a tall prop that only grazes the feet staying solid, one that
## hides the legs opening the oval, and every sprite getting its own look back.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/look_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/look_runner.gd") as GDScript).new()
	runner.name = "LookRunner"
	root.add_child(runner)
