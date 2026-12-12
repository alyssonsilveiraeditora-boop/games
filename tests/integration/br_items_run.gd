extends SceneTree
## v0.9 Brazilian items in a real game session: the survivor gets the new
## items and uses them through the inventory menu and the object menu: sets
## down a botijão and shoots it, lets one blow up in a fire next to another,
## picks one up again, throws rojões, blows the apito, plays the pandeiro,
## hangs the rede and sleeps in it (respawn point, save and load, take down),
## filters water with the filtro de barro, opens a coco, shoots the
## estilingue, eats and drinks the new food; the new loot tables give items.
## Exit code 0 = every check passed. Leaves the user data folder as it was.
##
##   timeout 900 godot --headless --path . -s res://tests/integration/br_items_run.gd


func _initialize() -> void:
	await process_frame
	var runner: Node = (load("res://tests/integration/br_items_runner.gd") as GDScript).new()
	runner.name = "BrItemsRunner"
	root.add_child(runner)
