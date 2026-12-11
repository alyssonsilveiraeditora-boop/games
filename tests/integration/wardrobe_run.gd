extends SceneTree
## Character looks in real sessions: the creation screen (sex, hair, a
## ready-made style, a colour change) starts a game whose survivor wears the
## chosen clothes and is drawn with the female body and the right overlays;
## the look survives save and load; a found helmet covers the cosmetic hat
## and taking it off brings the hat back; zombies use both bodies; a look
## saved before v0.7 still loads.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/wardrobe_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/wardrobe_runner.gd") as GDScript).new()
	runner.name = "WardrobeRunner"
	root.add_child(runner)
