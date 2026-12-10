class_name FireSystem
extends Node
## Spreading fires. A burning tile lives in [member WorldData.fires]
## ({tile index: {"t": hours of fuel left}}) so fires are saved with the world.
## Each game hour a fire may ignite flammable neighbours (wooden floors,
## carpets, furniture, dry grass); when its fuel runs out the floor turns to
## ash and flammable objects on it are destroyed. Characters standing in fire
## get burned, zombies die, rain puts outdoor fires out, and fires light up the
## night and make noise.
##
## Usage (done by [GameSession]):
## [codeblock]
## fires = FireSystem.new()
## add_child(fires)
## fires.setup(self, renderer.entities)
## fires.ignite(Vector2i(40, 52), 2.0)
## [/codeblock]

const NEIGHBOURS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
## Floor-name prefixes that burn, with their spread weight.
const FLOOR_FUEL := {"wood_floor": 1.0, "floor_plank": 1.0, "carpet": 1.0, "linoleum": 0.5,
	"grass_dry": 0.8, "grass": 0.35, "lawn": 0.3, "forest_floor": 0.7}
## Object types that never burn.
const FIREPROOF := ["fridge", "stove", "toilet", "bathtub", "sink", "washing_machine", "street_lamp",
	"gas_pump", "generator", "generator_placed", "metal_locker", "dumpster", "campfire", "campfire_lit",
	"rain_collector", "trap_spike", "car_wreck", "fire_barrel", "stairs_up", "stairs_down"]
const ASH_FLOOR := "mud_0"
const VIEW_RADIUS := 26.0
const FRAMES := 8
const FPS := 10.0

var game: GameSession
var parent: Node2D
var _tex: Array[Texture2D] = []
var _nodes: Dictionary = {}
var _anim_t := 0.0
var _hurt_t := 0.0
var _sound_t := 0.0
var _zombie_t := 0.0


## Binds to the session; [param p] is the y-sorted entity layer for sprites.
func setup(g: GameSession, p: Node2D) -> void:
	game = g
	parent = p
	for i in FRAMES:
		var t := Data.tex("res://assets/sprites/fx/fire_%d.png" % i)
		if t:
			_tex.append(t)


func _bal(key: String, def: float) -> float:
	return float(Data.bal("fire." + key, def))


## Number of burning tiles.
func count() -> int:
	return game.world.fires.size()


## True when tile (x, y) is on fire.
func is_burning(x: int, y: int) -> bool:
	return game.world.in_bounds(x, y) and game.world.fires.has(game.world.idx(x, y))


## Spread weight 0-1 of a tile (0 = cannot burn).
func flammability(x: int, y: int) -> float:
	var w := game.world
	if not w.in_bounds(x, y) or w.is_water(x, y):
		return 0.0
	var f := 0.0
	var fname := w.floor_name_at(x, y)
	for k: String in FLOOR_FUEL.keys():
		if fname.begins_with(k):
			f = float(FLOOR_FUEL[k])
			break
	if (fname.begins_with("grass") or fname.begins_with("lawn")) and not fname.begins_with("grass_dry") and game.weather.rain > 0.05:
		f = 0.0
	for oid: int in w.obj_at.get(w.idx(x, y), []):
		var o: Dictionary = w.objects.get(oid, {})
		if not (str(o.get("type", "")) in FIREPROOF):
			f = maxf(f, 0.9)
	return f


## Sets tile (x, y) on fire with [param hours] of fuel. Returns false if it cannot burn.
func ignite(tile: Vector2i, hours: float = -1.0, force: bool = false) -> bool:
	var w := game.world
	if not w.in_bounds(tile.x, tile.y) or w.is_water(tile.x, tile.y):
		return false
	if not force and flammability(tile.x, tile.y) <= 0.0:
		return false
	if w.fires.size() >= int(_bal("max_tiles", 600.0)):
		return false
	var i := w.idx(tile.x, tile.y)
	var fuel := hours if hours > 0.0 else _bal("burn_hours", 1.6) * (0.7 + flammability(tile.x, tile.y) * 0.6)
	if w.fires.has(i):
		(w.fires[i] as Dictionary)["t"] = maxf(float(w.fires[i]["t"]), fuel)
	else:
		w.fires[i] = {"t": fuel}
	return true


## Starts a building fire on a random tile inside building [param bid] (1-based).
func ignite_building(bid: int) -> bool:
	if bid <= 0 or bid > game.world.buildings.size():
		return false
	var r: Array = game.world.buildings[bid - 1].get("rect", [])
	if r.size() < 4:
		return false
	for i in 12:
		var t := Vector2i(int(r[0]) + game.rng.randi_range(1, maxi(int(r[2]) - 2, 1)),
			int(r[1]) + game.rng.randi_range(1, maxi(int(r[3]) - 2, 1)))
		if ignite(t, _bal("burn_hours", 1.6) * 1.5):
			return true
	return false


## Throws a molotov at [param target] (world coords): a 3x3 burst that burns even bare ground.
func burst(target: Vector2) -> void:
	var c := Vector2i(int(floor(target.x)), int(floor(target.y)))
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			ignite(c + Vector2i(dx, dy), _bal("molotov_hours", 0.6), true)
	Audio.play_at("glass_break", target)
	game.emit_noise(target, _bal("molotov_noise", 16.0), "glass")


## Removes [param hours] of fuel from tile (x, y) (water, extinguisher). Returns true if it went out.
func douse(tile: Vector2i, hours: float) -> bool:
	var w := game.world
	var i := w.idx(tile.x, tile.y)
	if not w.fires.has(i):
		return false
	var f: Dictionary = w.fires[i]
	f["t"] = float(f["t"]) - hours
	if float(f["t"]) <= 0.0:
		w.fires.erase(i)
		Audio.play_at("splash", Vector2(tile) + Vector2(0.5, 0.5), -6.0)
		return true
	return false


## Game-time step: fuel, spreading, burn-out, rain. [param dh] = game hours.
func update_world(dh: float) -> void:
	var w := game.world
	if w.fires.is_empty() or dh <= 0.0:
		return
	var spread := _bal("spread_per_hour", 1.4) * (1.0 + game.weather.wind * 0.6)
	var rain := game.weather.rain
	var new_fires: Array = []
	var burned: Array = []
	for i: int in w.fires.keys():
		var f: Dictionary = w.fires[i]
		var x := i % w.w
		var y := i / w.w
		var drain := dh
		if rain > 0.05 and w.roof_at(x, y) == 0:
			drain += dh * rain * _bal("rain_extinguish", 4.0)
		f["t"] = float(f["t"]) - drain
		if float(f["t"]) <= 0.0:
			burned.append(Vector2i(x, y))
			continue
		for d: Vector2i in NEIGHBOURS:
			var nx := x + d.x
			var ny := y + d.y
			if not w.in_bounds(nx, ny) or w.fires.has(w.idx(nx, ny)):
				continue
			# Brick and concrete walls stop fire; wooden ones burn through.
			var e := WorldData.crossing_edge(x, y, d.x, d.y)
			if not e.is_empty() and w.has_edge(int(e[0]), int(e[1]), int(e[2])):
				var mat := w.edge_material(int(e[0]), int(e[1]), int(e[2]))
				if not (mat.begins_with("plank") or mat.begins_with("siding") or mat.begins_with("wood") or mat.begins_with("log")):
					continue
			var fl := flammability(nx, ny)
			if fl > 0.0 and game.rng.randf() < spread * fl * dh:
				new_fires.append(Vector2i(nx, ny))
	for t: Vector2i in burned:
		_burn_out(t)
	for t: Vector2i in new_fires:
		ignite(t)


func _burn_out(t: Vector2i) -> void:
	var w := game.world
	w.fires.erase(w.idx(t.x, t.y))
	var fname := w.floor_name_at(t.x, t.y)
	for k: String in FLOOR_FUEL.keys():
		if fname.begins_with(k):
			w.set_floor(t.x, t.y, ASH_FLOOR)
			break
	for oid: int in (w.obj_at.get(w.idx(t.x, t.y), []) as Array).duplicate():
		var o: Dictionary = w.objects.get(oid, {})
		if o.is_empty() or str(o.get("type", "")) in FIREPROOF:
			continue
		w.remove_object(oid)
		game.nav.update_tile(int(o["x"]), int(o["y"]))
	var items := w.ground_items(t.x, t.y)
	items.clear()
	w.cleanup_ground(t.x, t.y)
	game.renderer.refresh_tile(t)
	game.renderer.refresh_floor(t)


## Real-time step: damage, sprites, sound. Call every frame.
func update_view(delta: float) -> void:
	var w := game.world
	_anim_t += delta
	_hurt_t -= delta
	_sound_t -= delta
	var pp := game.player.world_pos
	var alive := {}
	var near := 0
	var nearest := 999.0
	for i: int in w.fires.keys():
		var c := Vector2(i % w.w, i / w.w) + Vector2(0.5, 0.5)
		var d := c.distance_to(pp)
		if d > VIEW_RADIUS:
			continue
		near += 1
		nearest = minf(nearest, d)
		alive[i] = true
		_sprite_for(i, c)
		if d < 0.75 and _hurt_t <= 0.0 and game.player.state != "dead":
			_hurt_t = _bal("hurt_period_s", 1.0)
			var part := game.survivor.body.random_hit_part()
			game.survivor.body.inflict(part, "burn", 0.35, _bal("burn_damage", 3.0))
			game.survivor.survival.panic = minf(game.survivor.survival.panic + 20.0, 100.0)
			game.message(Data.t("msg_burning"), "warn")
			Audio.play_at("player_hurt", pp, -4.0)
	for i: int in _nodes.keys():
		if not alive.has(i):
			(_nodes[i] as Node).queue_free()
			_nodes.erase(i)
	if _sound_t <= 0.0:
		_sound_t = 0.5
		var vol := clampf(1.0 - nearest / 18.0, 0.0, 1.0) * clampf(float(near) / 4.0, 0.3, 1.0)
		Audio.set_ambient("fire", "fire" if vol > 0.01 else "", vol)
	# Zombies caught in flames (checked twice a second).
	_zombie_t -= delta
	if _zombie_t <= 0.0 and not w.fires.is_empty():
		_zombie_t = 0.5
		for z: Zombie in game.zombies.query(pp, VIEW_RADIUS):
			if z.state != "dead" and is_burning(int(floor(z.pos.x)), int(floor(z.pos.y))):
				game.zombies.damage(z, _bal("zombie_damage", 1.5), z.pos, 0.0, "fire")


func _sprite_for(i: int, c: Vector2) -> void:
	if _tex.is_empty():
		return
	var s: Sprite2D = _nodes.get(i)
	if s == null:
		s = Sprite2D.new()
		s.centered = true
		s.offset = Vector2(0, -14)
		parent.add_child(s)
		_nodes[i] = s
	var f := (int(_anim_t * FPS) + i) % _tex.size()
	s.texture = _tex[f]
	var sp := Iso.to_screen(c)
	var key := Iso.sort_key_actor(c) + 2.0
	s.position = Vector2(sp.x, key)
	s.offset = Vector2(0, sp.y - key - 14.0)


## Light sources for the darkness overlay: [[world pos, radius px, strength, flicker]].
func lights(max_count: int) -> Array:
	var out: Array = []
	var w := game.world
	var pp := game.player.world_pos
	for i: int in w.fires.keys():
		var c := Vector2(i % w.w, i / w.w) + Vector2(0.5, 0.5)
		if c.distance_to(pp) < 24.0:
			out.append([c, 210.0, 1.0, true])
			if out.size() >= max_count:
				break
	return out


## Interaction options for a burning tile (douse with water).
func options(tile: Vector2i) -> Array:
	var s := game.survivor
	var water: Dictionary = {}
	for inv in s.inventories():
		for it: Dictionary in (inv as Inventory).items:
			if str(it.get("ft", "")) in ["water", "tainted_water"] and float(it.get("fl", 0.0)) >= 0.5:
				water = it
				break
		if not water.is_empty():
			break
	var out: Array = []
	if water.is_empty():
		out.append({"label": Data.t("act_douse_need_water"), "fn": func() -> void:
			game.message(Data.t("msg_need_water_fire"), "info"), "disabled": true})
		return out
	out.append({"label": Data.t("act_douse"), "fn": func() -> void:
		game.player.start_action(Data.t("act_douse"), 1.2, func() -> void:
			var litres := minf(float(water.get("fl", 0.0)), 1.0)
			Interactions.set_fluid(water, str(water.get("ft", "water")), float(water.get("fl", 0.0)) - litres)
			if douse(tile, litres * _bal("douse_hours_per_litre", 2.0)):
				game.message(Data.t("msg_fire_out"), "good"), "push", false)})
	return out
