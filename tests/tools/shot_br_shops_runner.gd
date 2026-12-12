extends Node
## Body of shot_br_shops.gd: places the v0.9 props on an open lot and captures it.

const SEED := 12345
## [prop, tile x, tile y, rotation, footprint x, footprint y] relative to the
## lot's top-left tile. Row 1 stands against a wall on the tiles' north edge.
const LAYOUT := [
	["toldo_padaria", 0, 1, 0, 2, 1], ["toldo_boteco", 3, 1, 0, 2, 1], ["prateleira_garrafas", 6, 1, 0, 2, 1],
	["geladeira_bebidas", 9, 1, 0, 1, 1],
	["balcao_padaria", 0, 4, 0, 2, 1], ["vitrine_paes", 3, 4, 0, 2, 1], ["estufa_salgados", 6, 4, 0, 1, 1],
	["cesto_paes", 8, 4, 0, 1, 1], ["balcao_boteco", 10, 4, 0, 2, 1], ["mesa_sinuca", 13, 4, 0, 2, 1],
	["mesa_plastico", 1, 7, 0, 1, 1], ["mesa_plastico_vermelha", 4, 7, 0, 1, 1], ["cadeira_plastico", 6, 7, 0, 1, 1],
	["banqueta", 8, 7, 0, 1, 1], ["engradado_cerveja", 10, 7, 0, 1, 1], ["engradado_amarelo", 12, 7, 0, 1, 1],
	["barril_chope", 14, 7, 0, 1, 1],
	["barraca_frutas", 0, 10, 1, 1, 2], ["barraca_verduras", 3, 10, 1, 1, 2], ["barraca_vermelha", 6, 10, 1, 1, 2],
	["barraca_pastel", 9, 10, 1, 1, 2], ["barraca_bebidas", 12, 10, 1, 1, 2], ["caixotes_frutas", 15, 10, 0, 1, 1],
	["carrinho_lanche", 0, 14, 0, 1, 1], ["carrinho_salgados", 2, 14, 0, 1, 1], ["carrinho_pipoca", 4, 14, 0, 1, 1],
	["isopor", 6, 14, 0, 1, 1], ["chuveiro_praia", 8, 14, 0, 1, 1], ["pranchas_surf", 10, 14, 0, 1, 1],
	["espreguicadeira", 12, 14, 0, 1, 2], ["guarda_sol", 14, 14, 0, 1, 1], ["guarda_sol_mesa", 16, 14, 0, 1, 1],
	["quiosque_praia", 0, 17, 0, 2, 2], ["quiosque_sape", 4, 17, 0, 2, 2], ["posto_salva_vidas", 8, 17, 0, 2, 2],
	["rede_volei", 12, 17, 0, 1, 3], ["tree_coqueiro", 15, 18, 0, 1, 1], ["tree_coqueiro_jovem", 17, 18, 0, 1, 1],
]
const LOT := Vector2i(19, 21)
## Where the player stands for each shot (lot-relative tile) and the zoom index.
const SHOTS := [[Vector2(7.5, 7.0), -1], [Vector2(8.5, 15.0), -1], [Vector2(9.0, 10.0), 0]]


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return def


func _ready() -> void:
	var out := _arg("out", "production/qa/evidence")
	if not out.begins_with("/"):
		out = ProjectSettings.globalize_path("res://" + out)
	DirAccess.make_dir_recursive_absolute(out)
	var mode: Dictionary = Data.modes.get("survivor", {})
	Router.pending_world = {"mode": "survivor", "options": (mode.get("options", {}) as Dictionary).duplicate(true),
		"seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	Settings.values["game"]["tutorial"] = false
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await get_tree().create_timer(0.5).timeout
	var game := get_tree().current_scene as GameSession
	if game == null:
		push_error("shot_br_shops: no game")
		get_tree().quit(1)
		return
	game.clock.hours = float(_arg("hour", "5"))
	var p := _clear_lot(game, LOT)
	if p == Vector2i(-1, -1):
		push_error("shot_br_shops: no open lot")
		get_tree().quit(1)
		return
	_build(game, p)
	var n := 0
	for s: Array in SHOTS:
		n += 1
		if int(s[1]) >= 0:
			game._zoom_i = clampi(int(s[1]), 0, GameSession.ZOOMS.size() - 1)
		game.player.world_pos = Vector2(p) + (s[0] as Vector2)
		game.player.sync()
		game.streamer.ensure_around(game.player.world_pos)
		game.zombies.despawn_within(game.player.world_pos, 30.0)
		await get_tree().create_timer(1.5).timeout
		var img := get_viewport().get_texture().get_image()
		var path := out.path_join("v090_shops_ingame_%d.png" % n)
		img.save_png(path)
		print("shot_br_shops: saved %s" % path)
	get_tree().quit(0)


## Clears the lot at [param p] of loose objects, then places the wall and
## every prop of LAYOUT on it.
func _build(game: GameSession, p: Vector2i) -> void:
	var w := game.world
	for yy in range(p.y - 1, p.y + LOT.y + 1):
		for xx in range(p.x - 1, p.x + LOT.x + 1):
			for oid in (w.obj_at.get(w.idx(xx, yy), []) as Array).duplicate():
				w.remove_object(int(oid))
	var wall: Dictionary = Data.buildables_by_id["wall_stone"]
	for x in range(p.x - 1, p.x + 11):
		BuildSystem.create_edge(w, wall, WorldData.Side.N, x, p.y + 1)
		game.refresh_edge(WorldData.Side.N, x, p.y + 1)
	var placed := 0
	for e: Array in LAYOUT:
		var t := p + Vector2i(int(e[1]), int(e[2]))
		var def := {"type": str(e[0]), "x": t.x, "y": t.y, "rot": int(e[3]), "fw": int(e[4]), "fh": int(e[5]),
			"solid": true}
		if w.add_object(def) > 0:
			placed += 1
	for y in range(p.y - 1, p.y + LOT.y + 1, 2):
		for x in range(p.x - 1, p.x + LOT.x + 1, 2):
			game.renderer.refresh_tile(Vector2i(x, y))
	print("shot_br_shops: lot at %s, %d of %d props placed" % [p, placed, LAYOUT.size()])


## Top-left of a [param size] block near the start that is walkable, outside
## buildings and roofs, without edges, objects or water; (-1, -1) if none.
func _clear_lot(game: GameSession, size: Vector2i) -> Vector2i:
	var w := game.world
	var from := game.player.tile()
	for rad in range(0, 64):
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if maxi(absi(dx), absi(dy)) != rad:
					continue
				var c := from + Vector2i(dx, dy)
				if _free(w, c, size):
					return c
	return Vector2i(-1, -1)


## True when the block (with a one-tile margin) is open ground: no building,
## roof, wall or water. Loose objects are allowed; _build clears them.
func _free(w: WorldData, c: Vector2i, size: Vector2i) -> bool:
	for yy in range(c.y - 1, c.y + size.y + 1):
		for xx in range(c.x - 1, c.x + size.x + 1):
			if not w.in_bounds(xx, yy) or w.building_at(xx, yy) != 0 or w.roof_at(xx, yy) != 0 \
					or w.has_edge(WorldData.Side.N, xx, yy) or w.has_edge(WorldData.Side.W, xx, yy) \
					or w.is_water(xx, yy) \
					or not (w.walkable(xx, yy) or not w.obj_at.get(w.idx(xx, yy), []).is_empty()):
				return false
	return true
