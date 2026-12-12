extends Node
## See br_items_run.gd.

const SEED := 2004
const TAG := "BR_ITEMS: "
const NEW_IDS := ["pao_frances", "coxinha", "pao_de_queijo", "pastel", "esfiha", "farofa", "feijoada",
	"achocolatado", "brigadeiro", "acai", "manga", "abacaxi", "coco", "polpa_coco", "limao", "mandioca",
	"mandioca_cozida", "pacoca", "torresmo", "mortadela", "requeijao", "milho_pipoca", "pipoca", "guarana",
	"cerveja_garrafa", "caipirinha", "caldo_de_cana", "cafe_coado", "suco_maracuja", "botijao_gas", "rojao",
	"apito", "pandeiro", "rede_dormir", "filtro_barro", "estilingue"]
const TABLES := ["feira_frutas", "feira_verduras", "feira_pastel", "feira_bebidas", "quiosque_balcao",
	"quiosque_geladeira", "isopor_praia", "salva_vidas_caixa", "padaria_estufa", "padaria_vitrine",
	"padaria_cesto", "padaria_balcao", "boteco_balcao", "boteco_prateleira", "boteco_geladeira",
	"boteco_engradado", "carrinho_lanche", "carrinho_salgados", "carrinho_pipoca", "banca_jornal",
	"bilheteria_metro", "metro_achados", "carnaval_isopor", "favela_laje"]

var game: GameSession
var failed := 0
var passed := 0
var _records := ""
var _settings := ""
var _platform := ""
var _slots_before: PackedStringArray = []
var _noises: Array = []
var _used: Array = []


func _ready() -> void:
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print(TAG, "PASS ", id)
	else:
		failed += 1
		print(TAG, "FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


## Waits for the player's timed action (and a reload) to end, at most
## [param limit] real seconds. True when it ended.
func _action_done(limit: float = 15.0) -> bool:
	var end := Time.get_ticks_msec() + int(limit * 1000.0)
	await get_tree().process_frame
	while game.player.state in ["action", "reload"] and Time.get_ticks_msec() < end:
		await get_tree().process_frame
	return not game.player.state in ["action", "reload"]


func _boot() -> void:
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	game.zombies.despawn_within(game.player.world_pos, 80.0)
	if not Events.noise_emitted.is_connected(_on_noise):
		Events.noise_emitted.connect(_on_noise)


func _load(slot_name: String) -> void:
	Router.pending_load_slot = slot_name
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(6)
	game = get_tree().current_scene as GameSession
	game.zombies.despawn_within(game.player.world_pos, 80.0)


func _on_noise(p: Vector2, r: float, kind: String) -> void:
	_noises.append({"p": p, "r": r, "kind": kind})


func _heard(kind: String) -> Dictionary:
	for n: Dictionary in _noises:
		if str(n["kind"]) == kind:
			return n
	return {}


func _count(id: String) -> int:
	var n := 0
	for inv: Inventory in game.survivor.inventories():
		for it: Dictionary in inv.items:
			if str(it["id"]) == id:
				n += int(it.get("n", 1))
	return n


func _find(id: String) -> Dictionary:
	for inv: Inventory in game.survivor.inventories():
		for it: Dictionary in inv.items:
			if str(it["id"]) == id:
				return it
	return {}


func _give(id: String, n: int = 1) -> Dictionary:
	game.survivor.main.add(Items.make(id, n, game.clock.hours))
	return _find(id)


## Runs the entry labelled [param key] of the inventory menu of [param it]
## (the same list the right click shows). False when there is no such entry.
func _menu(it: Dictionary, key: String, loc: Dictionary = {"k": "main"}) -> bool:
	for o: Dictionary in game.windows._item_actions(it, loc):
		if str(o["label"]) == Data.t(key):
			(o["fn"] as Callable).call()
			return true
	return false


func _labels(it: Dictionary) -> Array:
	var out: Array = []
	for o: Dictionary in game.windows._item_actions(it, {"k": "main"}):
		out.append(str(o["label"]))
	return out


## Runs the entry labelled [param key] of the world object menu of [param oid].
func _object_menu(oid: int, key: String) -> bool:
	for o: Dictionary in game.interactions._object_options(oid):
		if str(o["label"]) == Data.t(key):
			(o["fn"] as Callable).call()
			return true
	return false


func _ground_has(t: Vector2i, id: String) -> Dictionary:
	var g: Variant = game.world.ground.get(game.world.idx(t.x, t.y))
	if g is Array:
		for it: Dictionary in g:
			if str(it.get("id", "")) == id:
				return it
	return {}


func _put_player(p: Vector2, facing: Vector2) -> void:
	game.player.world_pos = p
	game.player.facing = facing.normalized()
	game.player.sync()
	await _frames(2)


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
					if Vector2(u).distance_to(Vector2(c)) < 16.0:
						far = false
				if not far:
					continue
				game.streamer.ensure_around(Vector2(c))
				if _clear(c, r):
					_used.append(c)
					return c
	return Vector2i(-1, -1)


## Takes every blade out of the survivor's hands and bags; returns them for
## [method _give_back].
func _take_blades() -> Array:
	var out: Array = []
	for tag: String in ["sharp", "knife"]:
		var it := game.survivor.find_tag(tag)
		while not it.is_empty():
			game.survivor.remove_instance(it)
			out.append(it)
			it = game.survivor.find_tag(tag)
	return out


func _give_back(items: Array) -> void:
	for it: Dictionary in items:
		game.survivor.main.add(it)


func _zombie(p: Vector2) -> Zombie:
	return game.zombies.spawn_zombie(game.physics.resolve(p, 0.3))


func _run() -> void:
	_backup_user_files()
	await _boot()
	_data_and_menus()
	await _cylinder_shot()
	await _cylinder_fire_chain()
	await _cylinder_pick_up()
	await _rocket()
	await _whistle_and_drum()
	await _hammock()
	await _filter_and_coconut()
	await _slingshot()
	await _eat_and_drink()
	_loot()
	_finish()


# --- data, icons, menus --------------------------------------------------------

func _data_and_menus() -> void:
	var missing: Array = []
	var no_icon: Array = []
	for id: String in NEW_IDS:
		if not Data.items.has(id):
			missing.append(id)
		elif Data.item_icon(id) == null:
			no_icon.append(id)
	_check("all 36 Brazilian items are loaded", missing.is_empty(), str(missing))
	_check("every Brazilian item has its icon in the atlas", no_icon.is_empty(), str(no_icon))
	var wanted := {"rojao": "br_items_ctx_rojao", "apito": "br_items_ctx_apito", "pandeiro": "br_items_ctx_pandeiro",
		"botijao_gas": "br_items_ctx_botijao", "rede_dormir": "br_items_ctx_rede",
		"filtro_barro": "br_items_ctx_filtro", "coco": "br_items_ctx_coco"}
	var bad: Array = []
	for id: String in wanted.keys():
		if not Data.t(str(wanted[id])) in _labels(Items.make(id)):
			bad.append(id)
	_check("the inventory menu offers each gadget's own action", bad.is_empty(), str(bad))
	_check("the menu text is translated", Data.t("br_items_ctx_botijao") != "br_items_ctx_botijao")
	_check("Brazilian food gets the usual eat entry", Data.t("ctx_eat") in _labels(Items.make("coxinha")))


# --- botijão de gás ----------------------------------------------------------------

func _cylinder_shot() -> void:
	var c := _open_area(6)
	_check("an open area for the gas cylinder", c.x >= 0)
	if c.x < 0:
		return
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(1, 0))
	var cyl := _give("botijao_gas")
	_check("the cylinder weighs about 15 kg", absf(Items.weight(cyl) - 15.0) < 1.0, "%.1f kg" % Items.weight(cyl))
	var menu_ok := _menu(cyl, "br_items_ctx_botijao")
	var done := await _action_done(6.0)
	var t := c + Vector2i(1, 0)
	var on_floor := _ground_has(t, "botijao_gas")
	_check("Posicionar botijão sets it down in front of the player", menu_ok and done and not on_floor.is_empty()
		and _count("botijao_gas") == 0, "menu %s done %s floor %s" % [menu_ok, done, on_floor])
	var tc := Vector2(t) + Vector2(0.5, 0.5)
	var near_z: Array = []
	for off: Vector2 in [Vector2(1.0, 1.2), Vector2(2.0, -1.0), Vector2(0.0, -1.5)]:
		near_z.append(_zombie(tc + off))
	var far_z := _zombie(tc + Vector2(0.0, 8.0))
	# The player steps back six tiles (outside the blast) and shoots it.
	await _put_player(tc + Vector2(-6.0, 0.0), Vector2(1, 0))
	var gun := Items.make("pistol_9mm")
	gun["ammo"] = 5
	game.survivor.equip_item(gun, "primary")
	var h0 := game.survivor.body.health
	_noises.clear()
	Combat.player_shoot(game, game.player, true)
	await _frames(2)
	_check("a gunshot blows the cylinder up", _ground_has(t, "botijao_gas").is_empty())
	var dead := 0
	for z: Zombie in near_z:
		if z.state == "dead":
			dead += 1
	_check("the zombies next to it die", dead == near_z.size(), "%d of %d" % [dead, near_z.size()])
	_check("a zombie eight tiles away is untouched", far_z.state != "dead" and far_z.hp >= far_z.max_hp,
		"%s %.2f" % [far_z.state, far_z.hp])
	_check("the shooter six tiles away is unhurt", game.survivor.body.health >= h0 - 0.01, "%.1f" % game.survivor.body.health)
	_check("the blast starts a fire", game.world.fires.has(game.world.idx(t.x, t.y)))
	var boom := _heard("explosion")
	_check("the blast is very loud", float(boom.get("r", 0.0)) >= 60.0, str(boom))
	game.survivor.equip["primary"] = {}
	game.zombies.despawn_within(game.player.world_pos, 80.0)


func _cylinder_fire_chain() -> void:
	var c := _open_area(6)
	if c.x < 0:
		_check("an open area for the fire test", false)
		return
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(1, 0))
	_menu(_give("botijao_gas"), "br_items_ctx_botijao")
	await _action_done(6.0)
	await _put_player(Vector2(c) + Vector2(0.5, 2.5), Vector2(1, 0))
	_menu(_give("botijao_gas"), "br_items_ctx_botijao")
	await _action_done(6.0)
	var a := c + Vector2i(1, 0)
	var b := c + Vector2i(1, 2)
	_check("two cylinders set down two tiles apart", not _ground_has(a, "botijao_gas").is_empty()
		and not _ground_has(b, "botijao_gas").is_empty())
	# The player waits four tiles away: inside the blast, but not in the fire.
	await _put_player(Vector2(c) + Vector2(-2.5, 0.5), Vector2(1, 0))
	var h0 := game.survivor.body.health
	_noises.clear()
	game.fires.ignite(c + Vector2i(2, 0), 0.3, true)
	var fuse := float(Data.bal("br_items.botijao.fire_fuse_s", 2.0))
	await _wait(fuse + 0.6)
	_check("a fire next to a cylinder makes it blow up", _ground_has(a, "botijao_gas").is_empty())
	await _wait(float(Data.bal("br_items.botijao.chain_delay_s", 0.25)) + 0.5)
	_check("the blast sets off the cylinder beside it", _ground_has(b, "botijao_gas").is_empty())
	var booms := 0
	for n: Dictionary in _noises:
		if str(n["kind"]) == "explosion":
			booms += 1
	_check("two explosions", booms == 2, str(booms))
	var burned := false
	for part: String in game.survivor.body.wounds.keys():
		for wd: Dictionary in game.survivor.body.wounds[part]:
			if str(wd.get("type", "")) == "burn":
				burned = true
	_check("the player inside the blast radius is hurt and burned", game.survivor.body.health < h0 - 1.0 and burned,
		"health %.1f -> %.1f burned %s" % [h0, game.survivor.body.health, burned])
	game.survivor.body.reset()
	game.survivor.survival.panic = 0.0


func _cylinder_pick_up() -> void:
	var c := _open_area(3)
	if c.x < 0:
		_check("an open area to pick a cylinder up", false)
		return
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(0, 1))
	_menu(_give("botijao_gas"), "br_items_ctx_botijao")
	await _action_done(6.0)
	var t := c + Vector2i(0, 1)
	var it := _ground_has(t, "botijao_gas")
	var took := false
	if not it.is_empty():
		took = _menu(it, "ctx_take", {"k": "ground", "x": t.x, "y": t.y})
	_check("a cylinder on the floor can be picked up again", took and _count("botijao_gas") == 1
		and _ground_has(t, "botijao_gas").is_empty())
	game.survivor.remove_instance(_find("botijao_gas"))


# --- rojão ----------------------------------------------------------------------

func _rocket() -> void:
	var c := _open_area(6)
	if c.x < 0:
		_check("an open area for the rocket", false)
		return
	var p := Vector2(c) + Vector2(0.5, 0.5)
	await _put_player(p, Vector2(1, 0))
	_give("rojao", 2)
	_menu(_find("rojao"), "br_items_ctx_rojao")
	await _frames(2)
	_check("a rojão needs a lighter or matches", _count("rojao") == 2 and game.player.state != "action")
	_give("lighter")
	var target := p + Vector2(6.0, 0.0)
	var zs: Array = []
	for off: Vector2 in [Vector2(8, 3), Vector2(8, -3), Vector2(9, 0), Vector2(7, 5)]:
		zs.append(_zombie(target + off))
	var h0 := game.survivor.body.health
	_noises.clear()
	BrItems.throw_rocket(game, _find("rojao"), target)
	await _action_done(4.0)
	_check("lighting and throwing uses one rojão", _count("rojao") == 1, str(_count("rojao")))
	await _wait(float(Data.bal("br_items.rojao.fuse_s", 1.6)) + 0.4)
	var bang := _heard("firework")
	_check("the rojão bursts where it was thrown", not bang.is_empty()
		and (bang.get("p", Vector2.INF) as Vector2).distance_to(target) < 0.6, str(bang))
	_check("its bang carries far", float(bang.get("r", 0.0)) >= 45.0, str(bang.get("r", 0.0)))
	var lured := 0
	var hurt := 0
	for z: Zombie in zs:
		if z.state == "investigate" and z.target.distance_to(target) < 5.0:
			lured += 1
		if z.hp < z.max_hp:
			hurt += 1
	_check("the dead around go to the bang", lured >= 2, "%d of %d" % [lured, zs.size()])
	_check("the rojão hurts nobody", hurt == 0 and game.survivor.body.health >= h0 - 0.01)
	# The second one through the real menu (aimed at the pointer).
	_noises.clear()
	_menu(_find("rojao"), "br_items_ctx_rojao")
	await _action_done(4.0)
	await _wait(float(Data.bal("br_items.rojao.fuse_s", 1.6)) + 0.4)
	_check("the menu throws the last rojão too", _count("rojao") == 0 and not _heard("firework").is_empty())
	game.zombies.despawn_within(game.player.world_pos, 80.0)


# --- apito, pandeiro -----------------------------------------------------------------

func _whistle_and_drum() -> void:
	var p := game.player.world_pos
	var ap := _give("apito")
	var zs: Array = []
	for off: Vector2 in [Vector2(-14, 4), Vector2(-15, -3), Vector2(-13, 7)]:
		zs.append(_zombie(p + off))
	_noises.clear()
	game.interactions.use_item(ap)
	await _action_done(4.0)
	var wh := _heard("whistle")
	_check("the apito is heard around the player", not wh.is_empty()
		and (wh.get("p", Vector2.INF) as Vector2).distance_to(game.player.world_pos) < 1.0
		and float(wh.get("r", 0.0)) >= 25.0, str(wh))
	var lured := 0
	for z: Zombie in zs:
		if z.state in ["investigate", "chase"] and z.target.distance_to(game.player.world_pos) < 5.0:
			lured += 1
	_check("zombies come to the whistle", lured >= 2, "%d of %d" % [lured, zs.size()])
	_check("the apito is kept", _count("apito") == 1)
	game.zombies.despawn_within(game.player.world_pos, 80.0)
	var sv := game.survivor.survival
	sv.boredom = 60.0
	sv.unhappiness = 40.0
	_noises.clear()
	_menu(_give("pandeiro"), "br_items_ctx_pandeiro")
	var done := await _action_done(12.0)
	_check("playing the pandeiro beats boredom", done and sv.boredom <= 40.0, "%.1f" % sv.boredom)
	_check("and lifts the mood", sv.unhappiness <= 32.0, "%.1f" % sv.unhappiness)
	_check("it makes music the dead can hear", not _heard("music").is_empty())


# --- rede de dormir --------------------------------------------------------------------

func _hammock_near() -> int:
	var pt := game.player.tile()
	for oid: int in game.world.objects.keys():
		var o: Dictionary = game.world.objects[oid]
		if str(o.get("type", "")) == BrItems.HAMMOCK_PROP and Vector2(int(o["x"]), int(o["y"])).distance_to(Vector2(pt)) < 4.0:
			return oid
	return -1


func _hammock() -> void:
	var c := _open_area(4)
	if c.x < 0:
		_check("an open area for the hammock", false)
		return
	await _put_player(Vector2(c) + Vector2(0.5, 0.5), Vector2(0, 1))
	var rd := _give("rede_dormir")
	rd["c"] = 0.7
	_menu(rd, "br_items_ctx_rede")
	await _action_done(8.0)
	var oid := _hammock_near()
	_check("Armar a rede sets the hammock up in front of the player", oid >= 0 and _count("rede_dormir") == 0)
	if oid < 0:
		return
	var o: Dictionary = game.world.objects[oid]
	var head := Vector2i(int(o["x"]), int(o["y"]))
	var blocked := true
	for cell: Vector2i in BrItems.cells_of(o):
		if game.world.walkable(cell.x, cell.y):
			blocked = false
	_check("the hammock takes two tiles and blocks them", BrItems.cells_of(o).size() == 2 and blocked)
	var labels: Array = []
	for e: Dictionary in game.interactions._object_options(oid):
		labels.append(str(e["label"]))
	_check("its menu offers sleeping in it and taking it down",
		Data.t("br_items_act_sleep_hammock") in labels and Data.t("br_items_act_take_hammock") in labels, str(labels))
	game.survivor.survival.sleepiness = 60.0
	_object_menu(oid, "br_items_act_sleep_hammock")
	_check("sleeping in the hammock sets the respawn point", str(game.survivor.spawn_bed.get("type", "")) == BrItems.HAMMOCK_PROP
		and int(game.survivor.spawn_bed.get("x", -1)) == head.x and int(game.survivor.spawn_bed.get("y", -1)) == head.y,
		str(game.survivor.spawn_bed))
	_check("the survivor falls asleep in it", game.player.state == "sleep", game.player.state)
	game.stop_sleep()
	game.survivor.survival.sleepiness = 10.0
	var sp := Respawn.find_spawn(game)
	_check("a death would bring the survivor back beside the hammock", bool(sp["bed"])
		and (sp["pos"] as Vector2).distance_to(Vector2(head) + Vector2(0.5, 0.5)) < 3.0, str(sp))
	game.save()
	await _load(game.slot)
	oid = -1
	for k: Variant in game.world.obj_at.get(game.world.idx(head.x, head.y), []):
		if str((game.world.objects.get(int(k), {}) as Dictionary).get("type", "")) == BrItems.HAMMOCK_PROP:
			oid = int(k)
	_check("the hammock and the respawn point survive save and load", oid >= 0
		and str(game.survivor.spawn_bed.get("type", "")) == BrItems.HAMMOCK_PROP)
	if oid < 0:
		return
	_object_menu(oid, "br_items_act_take_hammock")
	await _action_done(6.0)
	var back := _find("rede_dormir")
	_check("taking it down gives the rede back, condition kept", not game.world.objects.has(oid) and not back.is_empty()
		and absf(float(back.get("c", 0.0)) - 0.7) < 0.001, str(back))
	_check("and frees its tiles", game.world.walkable(head.x, head.y))


# --- filtro de barro, coco ------------------------------------------------------------

func _filter_and_coconut() -> void:
	_give("filtro_barro")
	_give("water_bottle_tainted")
	var clean0 := _count("water_bottle")
	var r := BrItems.recipe("filtrar_agua")
	var real := float(r.get("minutes", 240)) / 60.0 / (game.clock.hours_per_second() * float(Data.bal("craft.time_scale", 10.0)))
	Engine.time_scale = 4.0
	_menu(_find("filtro_barro"), "br_items_ctx_filtro")
	var done := await _action_done(real / 4.0 + 10.0)
	Engine.time_scale = 1.0
	_check("the clay filter turns tainted water into clean water", done and _count("water_bottle") == clean0 + 1
		and _count("water_bottle_tainted") == 0, "clean %d -> %d, tainted %d" % [clean0, _count("water_bottle"), _count("water_bottle_tainted")])
	_check("the filter is kept for the next bottle", _count("filtro_barro") == 1)
	_give("coco")
	var blades := _take_blades()
	_menu(_find("coco"), "br_items_ctx_coco")
	await _frames(2)
	_check("no blade, no open coconut", _count("coco") == 1 and game.player.state != "action",
		"coco %d state %s" % [_count("coco"), game.player.state])
	_give_back(blades)
	_give("machete")
	var water0 := _count("coconut_water")
	game.interactions.use_item(_find("coco"))
	await _action_done(10.0)
	_check("a machete opens the coconut into its water and flesh", _count("coco") == 0
		and _count("coconut_water") == water0 + 1 and _count("polpa_coco") == 1)


# --- estilingue ----------------------------------------------------------------------------

func _slingshot() -> void:
	var c := _open_area(6)
	if c.x < 0:
		_check("an open area for the slingshot", false)
		return
	var p := Vector2(c) + Vector2(0.5, 0.5)
	await _put_player(p, Vector2(1, 0))
	var sl := _give("estilingue")
	sl["ammo"] = 0
	game.interactions.use_item(sl)
	_check("the estilingue is held like a gun", str((game.survivor.equip["primary"] as Dictionary).get("id", "")) == "estilingue")
	_give("stone", 5)
	game.player.start_reload()
	await _action_done(5.0)
	var gun: Dictionary = game.survivor.equip["primary"]
	_check("reloading takes a stone from the inventory", int(gun.get("ammo", 0)) == 1 and _count("stone") == 4,
		"ammo %d stones %d" % [int(gun.get("ammo", 0)), _count("stone")])
	var cyl_t := c + Vector2i(3, 0)
	game.world.drop_item(cyl_t.x, cyl_t.y, Items.make("botijao_gas"))
	var z := _zombie(p + Vector2(5.0, 0.0))
	await _frames(2)  # the zombie lookup grid is rebuilt every frame
	var xp0 := JSON.stringify(game.survivor.skills.data.get("aiming", {}))
	var keep := float(Data.bal("br_items.estilingue.recover_chance", 0.5))
	(Data.balance["br_items"]["estilingue"] as Dictionary)["recover_chance"] = 1.0
	_noises.clear()
	var aim_dir := (z.pos - game.player.world_pos).normalized()
	var z0 := z.pos
	var hp0 := z.hp
	game.player._fire_cd = 0.0
	game.player.facing = aim_dir
	game.player.aiming = true
	game.player._try_shoot(game.survivor.survival.modifiers(game.survivor.body))
	game.player.aiming = false
	var z1 := z.pos
	var st1 := z.state
	await _frames(2)
	(Data.balance["br_items"]["estilingue"] as Dictionary)["recover_chance"] = keep
	_check("the stone hits the zombie", z.hp < hp0, "%.2f -> %.2f" % [hp0, z.hp])
	_check("and knocks it down or back", st1 in ["down", "dead"] or (z1 - z0).dot(aim_dir) > 0.05,
		"%s %s -> %s" % [st1, z0, z1])
	_check("one stone per shot", int(gun.get("ammo", 0)) == 0)
	var shot := _heard("gunshot")
	_check("the shot is almost silent", not shot.is_empty() and float(shot.get("r", 99.0)) < 10.0, str(shot))
	_check("a slingshot stone does not set a gas cylinder off", not _ground_has(cyl_t, "botijao_gas").is_empty())
	var found := false
	for y in range(c.y - 1, c.y + 2):
		for x in range(c.x + 1, c.x + 7):
			if not _ground_has(Vector2i(x, y), "stone").is_empty():
				found = true
	_check("the stone can be picked up where it fell", found)
	_check("shooting trains the aiming skill", JSON.stringify(game.survivor.skills.data.get("aiming", {})) != xp0)
	game.survivor.equip["primary"] = {}
	game.zombies.despawn_within(game.player.world_pos, 80.0)


# --- food and drink ----------------------------------------------------------------------------

func _eat_and_drink() -> void:
	var sv := game.survivor.survival
	var b0 := _count("empty_glass_bottle")
	var d0 := sv.drunk
	_menu(_give("cerveja_garrafa"), "ctx_drink")
	await _action_done(6.0)
	_check("the 600 ml beer leaves its empty bottle", _count("cerveja_garrafa") == 0 and _count("empty_glass_bottle") == b0 + 1)
	_check("and goes to the head", sv.drunk >= d0 + 10.0, "%.1f -> %.1f" % [d0, sv.drunk])
	sv.stress = 60.0
	sv.panic = 30.0
	_menu(_give("suco_maracuja"), "ctx_drink")
	await _action_done(6.0)
	_check("passion fruit juice calms", sv.stress <= 50.0 and sv.panic <= 22.0, "stress %.1f panic %.1f" % [sv.stress, sv.panic])
	sv.sleepiness = 70.0
	_menu(_give("cafe_coado"), "ctx_drink")
	await _action_done(6.0)
	_check("filter coffee wakes you up", sv.sleepiness <= 55.0, "%.1f" % sv.sleepiness)
	sv.hunger = 70.0
	var s0 := sv.sleepiness
	_menu(_give("feijoada"), "ctx_eat")
	await _action_done(8.0)
	_check("a bowl of feijoada fills you up", sv.hunger <= 45.0, "%.1f" % sv.hunger)
	_check("and makes you sleepy", sv.sleepiness >= s0 + 4.0, "%.1f -> %.1f" % [s0, sv.sleepiness])
	_menu(_give("coxinha"), "ctx_eat")
	await _action_done(8.0)
	_check("a coxinha is eaten like any food", _count("coxinha") == 0)


# --- loot ---------------------------------------------------------------------------------------

func _loot() -> void:
	var ls := LootSystem.new(SEED)
	var empty: Array = []
	var no_br: Array = []
	for t: String in TABLES:
		var got := 0
		var has_br := false
		var can_br := false
		for e: Dictionary in (Data.loot_tables.get(t, {}) as Dictionary).get("entries", []):
			if str(e.get("id", "")) in NEW_IDS:
				can_br = true
		for salt in 16:
			for it: Dictionary in ls.roll_table(t, salt, game.clock.hours):
				got += 1
				if str(it["id"]) in NEW_IDS:
					has_br = true
		if got == 0:
			empty.append(t)
		if can_br and not has_br:
			no_br.append(t)
	_check("every new loot table gives items", empty.is_empty(), str(empty))
	_check("the tables with Brazilian items give them", no_br.is_empty(), str(no_br))
	var cat_places := 0
	var places: Dictionary = Data.catalog.get("places", {})
	for t: String in TABLES:
		for pid: String in places.keys():
			if t in (places[pid] as Dictionary).get("tables", []):
				cat_places += 1
				break
	_check("every new table is in a catalog place", cat_places == TABLES.size(), "%d of %d" % [cat_places, TABLES.size()])


# --- user data ------------------------------------------------------------------------------------

func _slots() -> PackedStringArray:
	var d := DirAccess.open("user://saves")
	return d.get_directories() if d else PackedStringArray()


func _backup_user_files() -> void:
	_records = FileAccess.get_file_as_string("user://records.json") if FileAccess.file_exists("user://records.json") else ""
	_platform = FileAccess.get_file_as_string("user://platform.json") if FileAccess.file_exists("user://platform.json") else ""
	_settings = FileAccess.get_file_as_string(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else ""
	_slots_before = _slots()


func _restore_user_files() -> void:
	for p: Array in [["user://records.json", _records], ["user://platform.json", _platform], [Settings.PATH, _settings]]:
		if str(p[1]) == "":
			if FileAccess.file_exists(str(p[0])):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(str(p[0])))
		else:
			var f := FileAccess.open(str(p[0]), FileAccess.WRITE)
			f.store_string(str(p[1]))
	for sl in _slots():
		if not sl in _slots_before:
			SaveManager.delete_slot(sl)


func _finish() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	print("BR_ITEMS: %d passed, %d failed" % [passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)
