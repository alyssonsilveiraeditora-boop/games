extends Node
## Body of br_items_shots.gd: starts a fixed-seed run, uses the Brazilian
## items through the same menus the player has and captures each moment.

const SEED := 12345
const PREFIX := "v090_itens_"

var game: GameSession
var out := ""
var _used: Array = []
var _noises: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	out = ProjectSettings.globalize_path("res://production/qa/evidence")
	DirAccess.make_dir_recursive_absolute(out)
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	Settings.values["game"]["tutorial"] = false
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _wait(0.5)
	game = get_tree().current_scene as GameSession
	if game == null:
		push_error("br_items_shots: no game")
		get_tree().quit(1)
		return
	Events.noise_emitted.connect(func(p: Vector2, r: float, kind: String) -> void:
		_noises.append({"p": p, "r": r, "kind": kind}))
	game.clock.hours = 5.0  # noon: the run starts at 07:00
	game._zoom_i = 3
	game.zombies.despawn_within(game.player.world_pos, 80.0)
	await _inventory()
	await _cylinder()
	await _rocket()
	await _hammock()
	await _slingshot()
	print("br_items_shots: done")
	get_tree().quit(0)


# --- helpers -----------------------------------------------------------------------------

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _save(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := out.path_join(PREFIX + name + ".png")
	img.save_png(path)
	print("br_items_shots: ", path)


func _action_done(limit: float = 15.0) -> void:
	var t := 0.0
	await get_tree().process_frame
	while game.player.state in ["action", "reload"] and t < limit:
		await _wait(0.1)
		t += 0.1


func _find(id: String) -> Dictionary:
	for inv: Inventory in game.survivor.inventories():
		for it: Dictionary in inv.items:
			if str(it["id"]) == id:
				return it
	return {}


func _give(id: String, n: int = 1) -> Dictionary:
	game.survivor.main.add(Items.make(id, n, game.clock.hours))
	return _find(id)


func _menu(it: Dictionary, key: String) -> bool:
	for o: Dictionary in game.windows._item_actions(it, {"k": "main"}):
		if str(o["label"]) == Data.t(key):
			(o["fn"] as Callable).call()
			return true
	return false


func _clear(c: Vector2i, r: int) -> bool:
	var w := game.world
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if not w.in_bounds(x, y) or not w.walkable(x, y) or w.building_at(x, y) != 0 or w.roof_at(x, y) != 0:
				return false
			if w.has_edge(WorldData.Side.N, x, y) or w.has_edge(WorldData.Side.W, x, y):
				return false
			if w.fires.has(w.idx(x, y)):
				return false
	for v: Dictionary in w.vehicles:
		if Vector2(float(v["x"]), float(v["y"])).distance_to(Vector2(c)) < float(r) + 3.0:
			return false
	return true


## An outdoor tile near the start with [param r] free tiles all around,
## away from the areas used before.
func _open_area(r: int) -> Vector2i:
	var c0 := Vector2i(game.world.spawn_point)
	for d in range(0, 120, 2):
		for dy in range(-d, d + 1, 2):
			for dx in range(-d, d + 1, 2):
				if maxi(absi(dx), absi(dy)) != d:
					continue
				var c := c0 + Vector2i(dx, dy)
				var far := true
				for u: Vector2i in _used:
					if Vector2(u).distance_to(Vector2(c)) < 20.0:
						far = false
				if not far:
					continue
				game.streamer.ensure_around(Vector2(c))
				if _clear(c, r):
					_used.append(c)
					return c
	return Vector2i(game.world.spawn_point)


func _put_player(p: Vector2, facing: Vector2) -> void:
	game.player.world_pos = p
	game.player.facing = facing.normalized()
	game.player.sync()
	game.streamer.ensure_around(p)
	await get_tree().process_frame


func _zombie(p: Vector2) -> Zombie:
	var z := game.zombies.spawn_zombie(game.physics.resolve(p, 0.3))
	return z


# --- shots ---------------------------------------------------------------------------------

## The inventory with the new items and the menu of the gas cylinder.
func _inventory() -> void:
	var c := _open_area(4)
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(1, 0))
	for id: String in ["botijao_gas", "rojao", "apito", "pandeiro", "rede_dormir", "filtro_barro", "estilingue",
			"coxinha", "pao_de_queijo", "pastel", "pao_frances", "guarana", "cerveja_garrafa", "caipirinha",
			"acai", "coco", "feijoada", "brigadeiro"]:
		_give(id)
	await _wait(1.0)
	game.windows.toggle("inventory")
	await _wait(0.6)
	game.windows.show_context(game.windows._item_actions(_find("botijao_gas"), {"k": "main"}))
	await _wait(0.6)
	await _save("inventario")
	game.windows.close_all()
	# The same in Portuguese, with the hammock's menu.
	var locale := Data.locale
	Data.locale = "pt_BR"
	game.windows.toggle("inventory")
	await _wait(0.6)
	game.windows.show_context(game.windows._item_actions(_find("rede_dormir"), {"k": "main"}))
	await _wait(0.6)
	await _save("inventario_ptbr")
	game.windows.close_all()
	Data.locale = locale
	for id: String in ["coxinha", "pao_de_queijo", "pastel", "pao_frances", "guarana", "cerveja_garrafa",
			"caipirinha", "acai", "coco", "feijoada", "brigadeiro", "pandeiro", "filtro_barro", "apito"]:
		game.survivor.remove_instance(_find(id))


## Botijão: set down with its menu entry, zombies around it, then shot.
func _cylinder() -> void:
	var c := _open_area(6)
	game._zoom_i = 2
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(1, 0))
	_menu(_find("botijao_gas"), "br_items_ctx_botijao")
	await _action_done(6.0)
	var tc := Vector2(c + Vector2i(1, 0)) + Vector2(0.5, 0.5)
	# Beside and behind the cylinder, so that none of them hides it.
	for off: Vector2 in [Vector2(2.0, -1.0), Vector2(-1.0, 2.0), Vector2(-1.4, -1.2), Vector2(2.6, 0.6)]:
		_zombie(tc + off)
	await _put_player(tc + Vector2(-5.5, 0.0), Vector2(1, 0))
	var gun := Items.make("pistol_9mm")
	gun["ammo"] = 5
	game.survivor.equip_item(gun, "primary")
	game.player.refresh_look()
	await _wait(0.8)
	await _save("botijao")
	game.player.facing = Vector2(1, 0)
	Combat.player_shoot(game, game.player, true)
	await _wait(0.1)
	await _save("explosao")
	await _wait(1.2)
	await _save("explosao_fogo")
	game.survivor.equip["primary"] = {}
	game.player.refresh_look()
	game.survivor.body.reset()
	game.zombies.despawn_within(game.player.world_pos, 80.0)


## Rojão: lit and thrown; the shot is taken as it bursts.
func _rocket() -> void:
	var c := _open_area(6)
	var p := Vector2(c) + Vector2(0.5, 0.5)
	await _put_player(p, Vector2(1, 0))
	_give("lighter")
	var target := p + Vector2(6.0, 1.0)
	await _wait(0.8)
	_noises.clear()
	BrItems.throw_rocket(game, _find("rojao"), target)
	await _wait(0.8 + 0.8)
	await _save("rojao_voo")
	var t := 0.0
	while t < 4.0:
		var heard := false
		for n: Dictionary in _noises:
			if str(n["kind"]) == "firework":
				heard = true
		if heard:
			break
		await get_tree().process_frame
		t += get_process_delta_time()
	await _wait(0.2)
	await _save("rojao")
	game._zoom_i = 3


func _hammock_near() -> int:
	var pt := game.player.tile()
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if str(o.get("type", "")) == BrItems.HAMMOCK_PROP and Vector2(int(o["x"]), int(o["y"])).distance_to(Vector2(pt)) < 4.0:
			return oid
	return -1


## Rede: set up in front of the player, its menu, then asleep in it.
func _hammock() -> void:
	var c := _open_area(4)
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(1, 0))
	_menu(_find("rede_dormir"), "br_items_ctx_rede")
	await _action_done(8.0)
	var oid := _hammock_near()
	await _put_player(Vector2(c) + Vector2(0.5, 1.5), Vector2(1, -1))
	await _wait(0.6)
	await _save("rede")
	if oid >= 0:
		# The menu opens at the pointer: keep it off the hammock.
		get_viewport().warp_mouse(Vector2(330.0, 170.0))
		await get_tree().process_frame
		game.windows.show_context(game.interactions.options_for({"type": "object", "oid": oid}))
	await _wait(0.6)
	await _save("rede_menu")
	game.windows.close_all()
	if oid >= 0:
		game.survivor.survival.sleepiness = 80.0
		for o: Dictionary in game.interactions._object_options(oid):
			if str(o["label"]) == Data.t("br_items_act_sleep_hammock"):
				(o["fn"] as Callable).call()
		await _wait(1.5)
		await _save("rede_dormindo")
		game.stop_sleep()
		await _wait(0.5)


## Estilingue: held like a gun, a stone flies at a zombie.
func _slingshot() -> void:
	var c := _open_area(6)
	var p := Vector2(c) + Vector2(0.5, 0.5)
	await _put_player(p, Vector2(1, 0))
	var sl := _find("estilingue")
	game.interactions.use_item(sl)
	_give("stone", 6)
	var gun: Dictionary = game.survivor.equip["primary"]
	gun["ammo"] = 1
	game.player.refresh_look()
	var z := _zombie(p + Vector2(5.0, 0.4))
	await _wait(0.6)
	game.player._fire_cd = 0.0
	game.player.facing = (z.pos - game.player.world_pos).normalized()
	game.player.aiming = true
	game.player._try_shoot(game.survivor.survival.modifiers(game.survivor.body))
	game.player.aiming = false
	await _wait(0.05)
	await _save("estilingue")
