class_name BrItems
extends RefCounted
## v0.9 Brazilian items (assets/data/items_br.json): what the gadgets do and
## the extra effects of the Brazilian food and drink.
##
## - Rojão (firework rocket): lit and thrown like the molotov; after a short
##   fuse it bursts where it lands: a very loud noise that lures the dead, no
##   damage.
## - Apito (whistle) and pandeiro: noise around the player; the pandeiro also
##   lifts the mood.
## - Botijão de gás: set down on the floor, fire nearby or a gunshot makes it
##   explode (damage falling off with distance, fire, a huge noise) and set
##   off the other cylinders around it. Picked up like any floor item.
## - Rede de dormir (hammock): set up as an object that is a bed: sleeping in
##   it sets the respawn point (see [constant Respawn.BEDS]); taken down again
##   from its menu.
## - Filtro de barro, coco: run their recipes (filtrar_agua, abrir_coco).
## - Estilingue (slingshot): a quiet firearm that shoots the plain "stone"
##   item; a stone may be found again where the shot ended.
## - Items with an "effects" block ({need: delta}) change those needs per unit
##   eaten or drunk (coffee keeps you awake, passion fruit juice calms).
##
## Rules are static functions of plain data so the unit tests can run them
## without a game; the game-bound actions below them start timed player
## actions. Numbers live in balance_br.json ("br_items"), text in
## assets/i18n/strings_br_items.json ("br_items_*").
##
## One-line hooks in shared code call into this file: ItemUses.options,
## Interactions.use_item / eat / drink_item / _object_options,
## Combat.player_shoot and GameSession._process (twice a second).

const CYLINDER := "botijao_gas"
const ROCKET := "rojao"
const WHISTLE := "apito"
const DRUM := "pandeiro"
const HAMMOCK_ITEM := "rede_dormir"
const FILTER := "filtro_barro"
const COCONUT := "coco"
const SLINGSHOT := "estilingue"
## World object of a hammock that was set up (a bed, see Respawn.BEDS).
const HAMMOCK_PROP := "hammock_placed"
## Needs an item's "effects" block may change (all on a 0-100 scale).
const EFFECT_STATS := ["hunger", "thirst", "sleepiness", "fatigue", "endurance", "stress", "anxiety",
	"panic", "boredom", "unhappiness", "drunk"]
## Sounds made by the audio pipeline for these items, and what plays while a
## file is missing (balance_br.json "br_items.sound_fallback" overrides).
const SOUND_FALLBACK := {"rojao": "gun_shotgun", "apito": "notify", "pandeiro": "shell_drop",
	"botijao_explosao": "car_crash"}
## Seconds between two calls of [method tick] (GameSession's half-second step).
const TICK_S := 0.5


static func _b(key: String, def: float) -> float:
	return float(Data.bal("br_items." + key, def))


# --- Rules (plain data, unit-tested) ------------------------------------------

## True when a sound file exists for [param id] (assets/audio/audio.json).
static func has_sound(id: String) -> bool:
	return (Data.audio_meta.get("sfx", {}) as Dictionary).has(id)


## Sound id to play for [param id]: the id itself once the audio pipeline made
## it, otherwise its stand-in, so a missing file never leaves the action silent.
static func sound(id: String) -> String:
	if has_sound(id):
		return id
	return str(Data.bal("br_items.sound_fallback." + id, SOUND_FALLBACK.get(id, id)))


## Adds [param effects] ({need: delta}, scaled by [param mult]) to the needs
## of [param sv], each kept within 0-100. Unknown needs are ignored.
static func apply_effects(sv: Survival, effects: Dictionary, mult: float = 1.0) -> void:
	for k: String in effects.keys():
		if k in EFFECT_STATS:
			sv.set(k, clampf(float(sv.get(k)) + float(effects[k]) * mult, 0.0, 100.0))


## Uses up one unit of the stack [param it] carried by [param s].
static func take_one(s: Survivor, it: Dictionary) -> void:
	if int(it.get("n", 1)) > 1:
		it["n"] = int(it["n"]) - 1
	else:
		s.remove_instance(it)


## Where a thrown rocket comes down: towards [param aim], at most
## [param max_range] tiles away and short of the first wall
## ([param wall_d] tiles along that line).
static func landing(from: Vector2, aim: Vector2, max_range: float, wall_d: float) -> Vector2:
	var to := aim - from
	if to.length() < 0.01:
		return from
	var d := minf(minf(to.length(), max_range), maxf(wall_d - 0.3, 0.0))
	return from + to.normalized() * d


## Noise radius (tiles) of a bursting rocket.
static func rocket_noise() -> float:
	return _b("rojao.noise", 55.0)


## Noise radius (tiles) of a whistle blast.
static func whistle_noise() -> float:
	return _b("apito.noise", 30.0)


## Share (0-1) of a blast felt at [param d] tiles: all of it inside
## [param inner], nothing from [param radius] out, falling linearly between.
static func blast_falloff(d: float, radius: float, inner: float) -> float:
	if d >= radius:
		return 0.0
	if d <= inner:
		return 1.0
	return clampf(1.0 - (d - inner) / maxf(radius - inner, 0.001), 0.0, 1.0)


## Damage a gas cylinder blast does at [param d] tiles ([param max_dmg] at
## the centre).
static func blast_damage(d: float, max_dmg: float, radius: float = -1.0, inner: float = -1.0) -> float:
	var r := radius if radius > 0.0 else _b("botijao.radius", 5.0)
	var i := inner if inner >= 0.0 else _b("botijao.inner", 1.2)
	return max_dmg * blast_falloff(d, r, i)


## The order in which cylinders go off once the one at [param start] blows:
## every explosion sets off the cylinders within [param radius] of it.
## [param others] holds the other cylinders' positions; returns the indices
## of the ones that go off, in order (breadth first).
static func chain_order(start: Vector2, others: Array, radius: float) -> Array:
	var out: Array = []
	var done := {}
	var queue: Array = [start]
	while not queue.is_empty():
		var c: Vector2 = queue.pop_front()
		for i in others.size():
			if done.has(i):
				continue
			if (others[i] as Vector2).distance_to(c) <= radius:
				done[i] = true
				out.append(i)
				queue.append(others[i])
	return out


## Gas cylinders lying on the floor within [param r] tiles of [param c]:
## [{"tile": Vector2i, "item": Dictionary}], ones already blowing left out.
static func cylinders_near(w: WorldData, c: Vector2, r: float) -> Array:
	var out: Array = []
	for y in range(int(floor(c.y - r)), int(floor(c.y + r)) + 1):
		for x in range(int(floor(c.x - r)), int(floor(c.x + r)) + 1):
			if not w.in_bounds(x, y) or Vector2(x + 0.5, y + 0.5).distance_to(c) > r:
				continue
			var g: Variant = w.ground.get(w.idx(x, y))
			if not g is Array:
				continue
			for it: Dictionary in g:
				if str(it.get("id", "")) == CYLINDER and not bool(it.get("boom", false)):
					out.append({"tile": Vector2i(x, y), "item": it})
	return out


## The first gas cylinder on the floor that a shot from [param from] along
## [param dir] (unit) crosses within [param max_t] tiles:
## {"t": distance, "tile", "item"}, or {} when none.
static func cylinder_on_ray(w: WorldData, from: Vector2, dir: Vector2, max_t: float) -> Dictionary:
	var best := {}
	var seen := {}
	var t := 0.3
	while t <= max_t:
		var q := from + dir * t
		var tile := Vector2i(int(floor(q.x)), int(floor(q.y)))
		t += 0.2
		if seen.has(tile) or not w.in_bounds(tile.x, tile.y):
			continue
		seen[tile] = true
		var g: Variant = w.ground.get(w.idx(tile.x, tile.y))
		if not g is Array:
			continue
		var c := Vector2(tile) + Vector2(0.5, 0.5)
		var along := (c - from).dot(dir)
		if along < 0.3 or along > max_t or absf((c - from).cross(dir)) > 0.4:
			continue
		for it: Dictionary in g:
			if str(it.get("id", "")) == CYLINDER and not bool(it.get("boom", false)):
				if best.is_empty() or along < float(best["t"]):
					best = {"t": along, "tile": tile, "item": it}
	return best


## Where a hammock fits for a player on tile [param pt] facing
## [param facing]: the free 1x2 (rot 0) or 2x1 (rot 1) footprint in the same
## building nearest to the spot in front of the player, as
## {"x", "y", "rot", "fw", "fh"}; {} when there is no room. [param reach],
## when valid, tells whether the player's hand gets to a point (no wall in
## between).
static func hammock_spot(w: WorldData, pt: Vector2i, facing: Vector2, reach: Callable = Callable()) -> Dictionary:
	var want := Vector2(pt) + Vector2(0.5, 0.5) + facing.normalized() * 1.5
	var home := w.building_at(pt.x, pt.y)
	var best := {}
	var best_d := INF
	for rot in [0, 1]:
		var f := Vector2i(1, 2) if rot == 0 else Vector2i(2, 1)
		for oy in range(-2, 3):
			for ox in range(-2, 3):
				var o := pt + Vector2i(ox, oy)
				if not _hammock_fits(w, o, f, pt, home):
					continue
				var c := Vector2(o) + Vector2(f) * 0.5
				if reach.is_valid() and not bool(reach.call(c)):
					continue
				var d := c.distance_to(want)
				if d < best_d:
					best_d = d
					best = {"x": o.x, "y": o.y, "rot": rot, "fw": f.x, "fh": f.y}
	return best


static func _hammock_fits(w: WorldData, o: Vector2i, f: Vector2i, pt: Vector2i, home: int) -> bool:
	for yy in range(o.y, o.y + f.y):
		for xx in range(o.x, o.x + f.x):
			if Vector2i(xx, yy) == pt or not w.in_bounds(xx, yy) or not w.walkable(xx, yy):
				return false
			if w.floor_blocks(xx, yy) or w.building_at(xx, yy) != home:
				return false
			if not (w.obj_at.get(w.idx(xx, yy), []) as Array).is_empty():
				return false
	# No wall between its two tiles.
	if f.y == 2 and w.edge_blocks_move(WorldData.Side.N, o.x, o.y + 1):
		return false
	if f.x == 2 and w.edge_blocks_move(WorldData.Side.W, o.x + 1, o.y):
		return false
	return true


## Sets a hammock up on [param spot] (from [method hammock_spot]) as a bed
## object that keeps the item's condition. Returns the object id.
static func add_hammock(w: WorldData, spot: Dictionary, it: Dictionary) -> int:
	return w.add_object({"type": HAMMOCK_PROP, "x": int(spot["x"]), "y": int(spot["y"]),
		"rot": int(spot["rot"]), "fw": int(spot["fw"]), "fh": int(spot["fh"]), "solid": true,
		"data": {"item": HAMMOCK_ITEM, "c": float(it.get("c", 1.0))}})


## Takes the hammock object [param oid] down and returns its item ({} when
## [param oid] is not a hammock).
static func remove_hammock(w: WorldData, oid: int) -> Dictionary:
	var o: Dictionary = w.objects.get(oid, {})
	if str(o.get("type", "")) != HAMMOCK_PROP:
		return {}
	var it := Items.make(HAMMOCK_ITEM)
	var data: Variant = o.get("data", {})
	it["c"] = float((data as Dictionary).get("c", 1.0)) if data is Dictionary else 1.0
	w.remove_object(oid)
	return it


## Tiles of the footprint of object [param o].
static func cells_of(o: Dictionary) -> Array:
	var out: Array = []
	for y in range(int(o["y"]), int(o["y"]) + int(o.get("fh", 1))):
		for x in range(int(o["x"]), int(o["x"]) + int(o.get("fw", 1))):
			out.append(Vector2i(x, y))
	return out


## True when a shot from firearm [param def] can set a gas cylinder off: real
## gunshots do; the quiet slingshot and crossbow do not.
static func shot_ignites(def: Dictionary) -> bool:
	var f: Dictionary = def.get("firearm", {})
	return float(f.get("noise", 0.0)) >= _b("botijao.shot_min_noise", 20.0)


## Recipe [param id] ({} when unknown).
static func recipe(id: String) -> Dictionary:
	return Data.recipes_by_id.get(id, {})


# --- Hooks ---------------------------------------------------------------------

## Inventory menu entries ({label, fn}) for [param it] (ItemUses.options).
static func options(game: GameSession, it: Dictionary) -> Array:
	var out: Array = []
	match str(it.get("id", "")):
		ROCKET:
			out.append({"label": Data.t("br_items_ctx_rojao"), "fn": func() -> void: throw_rocket(game, it)})
		WHISTLE:
			out.append({"label": Data.t("br_items_ctx_apito"), "fn": func() -> void: blow_whistle(game, it)})
		DRUM:
			out.append({"label": Data.t("br_items_ctx_pandeiro"), "fn": func() -> void: play_drum(game, it)})
		CYLINDER:
			out.append({"label": Data.t("br_items_ctx_botijao"), "fn": func() -> void: place_cylinder(game, it)})
		HAMMOCK_ITEM:
			out.append({"label": Data.t("br_items_ctx_rede"), "fn": func() -> void: set_up_hammock(game, it)})
		FILTER:
			out.append({"label": Data.t("br_items_ctx_filtro"), "fn": func() -> void: Crafting.craft(game, recipe("filtrar_agua"))})
		COCONUT:
			out.append({"label": Data.t("br_items_ctx_coco"), "fn": func() -> void: Crafting.craft(game, recipe("abrir_coco"))})
	return out


## Default action (double click, hotbar) of these gadgets (Interactions.use_item).
## True when [param it] was one of them.
static func use_item(game: GameSession, it: Dictionary) -> bool:
	var opts := options(game, it)
	if opts.is_empty():
		return false
	((opts[0] as Dictionary)["fn"] as Callable).call()
	return true


## Extra effects of one unit of [param def] eaten or drunk (Interactions.eat /
## drink_item); [param mult] is the share eaten.
static func after_consume(game: GameSession, def: Dictionary, mult: float = 1.0) -> void:
	var fx: Variant = def.get("effects")
	if fx is Dictionary and not (fx as Dictionary).is_empty():
		apply_effects(game.survivor.survival, fx, mult)


## Context menu entries of world object [param oid] (Interactions._object_options).
static func object_options(game: GameSession, oid: int) -> Array:
	var out: Array = []
	var o: Dictionary = game.world.objects.get(oid, {})
	if str(o.get("type", "")) != HAMMOCK_PROP:
		return out
	var q := _b("rede.sleep_quality", 0.8)
	out.append({"label": Data.t("br_items_act_sleep_hammock"), "fn": func() -> void: game.sleep_in_bed(oid, q)})
	out.append({"label": Data.t("br_items_act_take_hammock"), "fn": func() -> void: take_down_hammock(game, oid)})
	return out


## Per pellet of Combat.player_shoot: a gunshot that crosses a gas cylinder on
## the floor before [param hit_t] blows it up and stops there; a slingshot
## stone may fall where the shot ended. Returns how far the shot went.
static func on_shot(game: GameSession, weapon_id: String, from: Vector2, dir: Vector2, hit_t: float) -> float:
	var def := Data.item(weapon_id)
	var t := hit_t
	if shot_ignites(def):
		var hit := cylinder_on_ray(game.world, from, dir, hit_t)
		if not hit.is_empty():
			t = float(hit["t"])
			explode(game, hit["tile"], hit["item"])
	if str(def.get("firearm", {}).get("ammo", "")) == "stone" \
			and game.rng.randf() < _b("estilingue.recover_chance", 0.5):
		var p := from + dir * maxf(t - 0.35, 0.0)
		_drop_merged(game, Vector2i(int(floor(p.x)), int(floor(p.y))), "stone")
	return t


## Twice a second (GameSession._process): a gas cylinder on or next to a
## burning tile heats up and blows after botijao.fire_fuse_s seconds.
static func tick(game: GameSession) -> void:
	var w := game.world
	if w.fires.is_empty():
		return
	var hot: Array = []
	for i: int in w.fires.keys():
		var fx := i % w.w
		var fy := i / w.w
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var x := fx + dx
				var y := fy + dy
				if not w.in_bounds(x, y):
					continue
				var g: Variant = w.ground.get(w.idx(x, y))
				if not g is Array:
					continue
				for it: Dictionary in g:
					if str(it.get("id", "")) == CYLINDER and not bool(it.get("boom", false)):
						hot.append([Vector2i(x, y), it])
	for h: Array in hot:
		var it: Dictionary = h[1]
		if bool(it.get("boom", false)):
			continue
		var was := float(it.get("heat", 0.0))
		it["heat"] = was + TICK_S
		if float(it["heat"]) >= _b("botijao.fire_fuse_s", 2.0):
			explode(game, h[0], it)
		elif was <= 0.0:
			var c := Vector2(h[0]) + Vector2(0.5, 0.5)
			if c.distance_to(game.player.world_pos) < _b("botijao.warn_dist", 25.0):
				game.message(Data.t("br_items_msg_botijao_hiss"), "danger")


# --- Game-bound actions ----------------------------------------------------------

## Rojão: lit (needs a lighter or matches) and thrown towards [param target]
## (the mouse or stick aim when not given); it bursts where it lands after a
## short fuse.
static func throw_rocket(game: GameSession, it: Dictionary, target: Vector2 = Vector2.INF) -> void:
	var s := game.survivor
	if not s.has_tag("firestarter"):
		game.message(Data.t("msg_need_tool", [Data.t("tag_firestarter")]), "info")
		return
	var from := game.player.world_pos
	var aim := game.pointer_world("aim") if target == Vector2.INF else target
	game.player.start_action(Data.t("br_items_act_rojao"), _b("rojao.light_s", 0.8), func() -> void:
		if not s.holds(it):
			return
		take_one(s, it)
		var dir := (aim - from).normalized() if aim.distance_to(from) > 0.01 else game.player.facing
		var rng := _b("rojao.range", 12.0)
		var land := landing(from, from + dir * maxf(aim.distance_to(from), 1.0), rng,
			game.physics.ray_distance(from, dir, rng) if game.physics != null else rng)
		var fuse := _b("rojao.fuse_s", 1.6)
		Audio.play_at("fire_ignite", from, -6.0)
		if has_sound("rojao"):
			# The recorded rocket whistles on its way and bangs at the end.
			Audio.play_at("rojao", land, 0.0)
		BrFx.spawn(game, "rocket", from, land, 1.0, 0.9, fuse)
		game.message(Data.t("br_items_msg_rojao_thrown"), "dim")
		game.get_tree().create_timer(fuse).timeout.connect(func() -> void: rocket_bang(game, land)), "attack", false)


## The rocket bursts at [param p]: a very loud noise there, a flash, no harm.
static func rocket_bang(game: GameSession, p: Vector2) -> void:
	if not is_instance_valid(game) or not game.is_inside_tree():
		return
	game.emit_noise(p, rocket_noise(), "firework")
	if not has_sound("rojao"):
		Audio.play_at(sound("rojao"), p, 0.0)
	game.muzzle_flash(p)
	game.message(Data.t("br_items_msg_rojao_bang"), "info")


## Apito: one loud blast that draws the dead to the player.
static func blow_whistle(game: GameSession, it: Dictionary) -> void:
	game.player.start_action(Data.t("br_items_act_apito"), _b("apito.seconds", 0.6), func() -> void:
		if not game.survivor.holds(it):
			return
		var p := game.player.world_pos
		game.emit_noise(p, whistle_noise(), "whistle")
		Audio.play_at(sound("apito"), p, 0.0)
		game.message(Data.t("br_items_msg_apito"), "warn"), "idle", true)


## Pandeiro: a few seconds of samba; less boredom and sadness, more noise.
static func play_drum(game: GameSession, it: Dictionary) -> void:
	var noise := _b("pandeiro.noise", 16.0)
	Audio.play_at(sound("pandeiro"), game.player.world_pos, -2.0)
	game.emit_noise(game.player.world_pos, noise, "music")
	game.player.start_action(Data.t("br_items_act_pandeiro"), _b("pandeiro.seconds", 6.0), func() -> void:
		if not game.survivor.holds(it):
			return
		apply_effects(game.survivor.survival, Data.bal("br_items.pandeiro.effects", {}))
		game.emit_noise(game.player.world_pos, noise, "music")
		Audio.play_at(sound("pandeiro"), game.player.world_pos, -2.0)
		game.message(Data.t("br_items_msg_pandeiro"), "good"), "idle", false)


## Botijão: set down on the floor in front of the player (or where the player
## stands when that tile is blocked).
static func place_cylinder(game: GameSession, it: Dictionary) -> void:
	game.player.start_action(Data.t("br_items_act_botijao"), _b("botijao.place_s", 1.5), func() -> void:
		var s := game.survivor
		if not s.holds(it):
			return
		var t := _front_tile(game)
		s.remove_instance(it)
		it["placed"] = true
		it.erase("heat")
		game.world.drop_item(t.x, t.y, it)
		game.renderer.refresh_tile(t)
		Audio.play_at("drop", Vector2(t) + Vector2(0.5, 0.5), -4.0)
		game.message(Data.t("br_items_msg_botijao_placed"), "info"), "push", false)


## Blows up gas cylinder [param it] lying on tile [param t]: damage with
## falloff to zombies and the player (walls shield), fire around it, a flash,
## a very loud noise, and the other cylinders near it go off a moment later.
static func explode(game: GameSession, t: Vector2i, it: Dictionary) -> void:
	var w := game.world
	if bool(it.get("boom", false)) or not _on_tile(w, t, it):
		return
	it["boom"] = true
	(w.ground_items(t.x, t.y) as Array).erase(it)
	w.cleanup_ground(t.x, t.y)
	if game.renderer != null:
		game.renderer.refresh_tile(t)
	var c := Vector2(t) + Vector2(0.5, 0.5)
	var radius := _b("botijao.radius", 5.0)
	var inner := _b("botijao.inner", 1.2)
	for z: Zombie in game.zombies.query(c, radius):
		var k := blast_falloff(z.pos.distance_to(c), radius, inner) * _shield(game, c, z.pos)
		if k > 0.0:
			game.zombies.damage(z, _b("botijao.damage", 6.0) * k, c, k, CYLINDER)
	var pp := game.player.world_pos
	var pk := blast_falloff(pp.distance_to(c), radius, inner) * _shield(game, c, pp)
	if pk > 0.0 and game.player.state != "dead":
		var dmg := _b("botijao.player_damage", 60.0) * pk
		var body := game.survivor.body
		body.inflict(body.random_hit_part(), "burn", clampf(pk, 0.1, 1.0), dmg * 0.6)
		body.inflict(body.random_hit_part(), "laceration", clampf(pk, 0.1, 1.0), dmg * 0.4)
		game.survivor.survival.panic = minf(game.survivor.survival.panic + 40.0, 100.0)
		Audio.play_at("player_hurt", pp, 0.0)
		game.message(Data.t("br_items_msg_blast_hit"), "danger")
	var fr := _b("botijao.fire_radius", 1.5)
	for y in range(int(floor(c.y - fr)), int(floor(c.y + fr)) + 1):
		for x in range(int(floor(c.x - fr)), int(floor(c.x + fr)) + 1):
			if Vector2(x + 0.5, y + 0.5).distance_to(c) <= fr:
				game.fires.ignite(Vector2i(x, y), _b("botijao.fire_hours", 0.5), true)
	game.emit_noise(c, _b("botijao.noise", 70.0), "explosion")
	Audio.play_at(sound("botijao_explosao"), c, 4.0)
	game.muzzle_flash(c)
	if game.lighting != null:
		game.lighting.add_flash(c, 0.5)
	BrFx.spawn(game, "blast", c, c, radius, 1.4)
	game.message(Data.t("br_items_msg_botijao_boom"), "danger")
	for o: Dictionary in cylinders_near(w, c, _b("botijao.chain_radius", 3.5)):
		var og: Dictionary = o["item"]
		if bool(og.get("chain", false)):
			continue
		og["chain"] = true
		var ot: Vector2i = o["tile"]
		game.get_tree().create_timer(_b("botijao.chain_delay_s", 0.25)).timeout.connect(func() -> void:
			if is_instance_valid(game) and game.is_inside_tree():
				og.erase("chain")
				explode(game, ot, og))


## Rede: set up on the free spot nearest to the front of the player.
static func set_up_hammock(game: GameSession, it: Dictionary) -> void:
	if _spot_for(game).is_empty():
		game.message(Data.t("br_items_msg_hammock_no_room"), "info")
		return
	game.player.start_action(Data.t("br_items_act_rede"), _b("rede.set_up_s", 3.0), func() -> void:
		var s := game.survivor
		var spot := _spot_for(game)
		if not s.holds(it):
			return
		if spot.is_empty():
			game.message(Data.t("br_items_msg_hammock_no_room"), "info")
			return
		s.remove_instance(it)
		var oid := add_hammock(game.world, spot, it)
		for cell: Vector2i in cells_of(game.world.objects[oid]):
			game.nav.update_tile(cell.x, cell.y)
		game.renderer.refresh_tile(Vector2i(int(spot["x"]), int(spot["y"])))
		game.message(Data.t("br_items_msg_hammock_set"), "good"), "push", false)


## Takes hammock object [param oid] down; the item goes to the inventory (or
## the floor when it does not fit).
static func take_down_hammock(game: GameSession, oid: int) -> void:
	game.player.start_action(Data.t("br_items_act_taking_hammock"), _b("rede.take_down_s", 2.0), func() -> void:
		var o: Dictionary = game.world.objects.get(oid, {})
		if o.is_empty():
			return
		var cells := cells_of(o)
		var it := remove_hammock(game.world, oid)
		if it.is_empty():
			return
		for cell: Vector2i in cells:
			game.nav.update_tile(cell.x, cell.y)
			game.renderer.refresh_tile(cell)
		if not game.survivor.give(it):
			var pt := game.player.tile()
			game.world.drop_item(pt.x, pt.y, it)
			game.renderer.refresh_tile(pt)
		game.message(Data.t("br_items_msg_hammock_taken"), "info"), "push", false)


static func _spot_for(game: GameSession) -> Dictionary:
	var p := game.player.world_pos
	var reach := Callable()
	if game.physics != null:
		reach = func(q: Vector2) -> bool: return game.physics.reach_clear(p, q)
	return hammock_spot(game.world, game.player.tile(), game.player.facing, reach)


## The tile in front of the player when an item can be set down there, else
## the player's own tile.
static func _front_tile(game: GameSession) -> Vector2i:
	var pt := game.player.tile()
	var f := game.player.facing
	var t := pt + Vector2i(roundi(f.x), roundi(f.y))
	var w := game.world
	if t != pt and w.in_bounds(t.x, t.y) and w.walkable(t.x, t.y) \
			and (game.physics == null or game.physics.reach_clear(game.player.world_pos, Vector2(t) + Vector2(0.5, 0.5))):
		return t
	return pt


## Blast share that gets past walls between [param c] and [param p].
static func _shield(game: GameSession, c: Vector2, p: Vector2) -> float:
	var d := c.distance_to(p)
	if d < 0.5 or game.physics == null:
		return 1.0
	if game.physics.ray_distance(c, (p - c) / d, d) < d - 0.3:
		return _b("botijao.wall_factor", 0.3)
	return 1.0


static func _on_tile(w: WorldData, t: Vector2i, it: Dictionary) -> bool:
	var g: Variant = w.ground.get(w.idx(t.x, t.y))
	if not g is Array:
		return false
	for other: Dictionary in g:
		if is_same(other, it):
			return true
	return false


## Drops one [param id] on tile [param t], on top of a stack already there.
static func _drop_merged(game: GameSession, t: Vector2i, id: String) -> void:
	var w := game.world
	if not w.in_bounds(t.x, t.y) or not w.walkable(t.x, t.y):
		return
	var g: Variant = w.ground.get(w.idx(t.x, t.y))
	if g is Array:
		for other: Dictionary in g:
			if str(other.get("id", "")) == id and int(other.get("n", 1)) < Items.stack_max(id):
				other["n"] = int(other.get("n", 1)) + 1
				game.renderer.refresh_tile(t)
				return
	w.drop_item(t.x, t.y, Items.make(id))
	game.renderer.refresh_tile(t)
