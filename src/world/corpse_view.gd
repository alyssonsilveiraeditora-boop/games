class_name CorpseView
extends Node
## Draws the corpses stored in [member WorldData.corpses] that are near the
## player (dead pose of the shared character sheet), and removes very old
## bodies far from the player so the world does not fill up forever.

var game: GameSession
var parent: Node2D
var _nodes: Dictionary = {}   # corpse dict id (instance id) -> ActorNode
var _t := 0.0


func setup(g: GameSession, p: Node2D) -> void:
	game = g
	parent = p


func update_view(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	var pp := game.player.world_pos
	var r := game.zombies.view_radius
	var alive := {}
	var w := game.world
	var keep: Array = []
	for c in w.corpses:
		var cd: Dictionary = c
		var pos := Vector2(float(cd["x"]), float(cd["y"]))
		var age := game.clock.hours - float(cd.get("t", 0.0))
		# Old bodies away from the player rot away (items drop to the ground).
		if age > float(Data.bal("world.corpse_rot_hours", 240.0)) and pos.distance_to(pp) > 30.0:
			var items: Array = cd["cont"].get("items", [])
			for it in items:
				w.drop_item(int(pos.x), int(pos.y), it)
			continue
		keep.append(cd)
		var id := hash(str(cd["x"]) + ":" + str(cd["y"]) + ":" + str(cd["seed"]))
		if pos.distance_to(pp) <= r and game.renderer.is_loaded(Vector2i(int(pos.x), int(pos.y))):
			alive[id] = true
			if not _nodes.has(id):
				var n := ActorNode.new()
				var rng := RandomNumberGenerator.new()
				rng.seed = int(cd["seed"])
				n.sprite.set_appearance(Appearance.random_zombie(rng, str(cd.get("outfit", ""))))
				n.sprite.set_gore(clampf(0.4 + float(cd.get("gore", 0.0)), 0.0, 1.0))
				n.sprite.play("dead", int(cd.get("dir", 2)))
				n.sprite.tick(0.0)
				n.world_pos = pos
				n.sync()
				parent.add_child(n)
				_nodes[id] = n
			var nd: ActorNode = _nodes[id]
			var seen := game.player_can_see(pos) or pos.distance_to(pp) < 2.0
			nd.modulate.a = move_toward(nd.modulate.a, 1.0 if seen else 0.0, 0.25)
	w.corpses = keep
	for id in _nodes.keys():
		if not alive.has(id):
			(_nodes[id] as Node).queue_free()
			_nodes.erase(id)
