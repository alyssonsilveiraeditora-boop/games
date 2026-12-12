class_name ZombieManager
extends Node
## Owns every zombie in the world: spawning, perception (sight + hearing),
## behaviour states, pathing, door/window bashing, hordes and migration,
## and the visual nodes for those near the player.
##
## Zombies near the player ("active", within [member active_radius]) run the
## full behaviour every frame; distant ones are simulated coarsely every
## [constant FAR_TICK] seconds so the world stays persistent and cheap.

const FAR_TICK := 1.5
const CELL := 4
## Only zombies this close to the player go into the spatial hash: every
## [method query] is made around the player, and the loaded world holds far
## more zombies than are ever queried.
const HASH_RADIUS := 80.0

var game: GameSession
var zombies: Array[Zombie] = []
var next_zid := 1
var active_radius := 34.0
var view_radius := 26.0
var rng := RandomNumberGenerator.new()
var _far_t := 0.0
var _hash: Dictionary = {}
var _active: Array[Zombie] = []
var _nodes_parent: Node2D
var _next_horde := 1
## People of the story mode that zombies go after besides the player
## ([StoryCast]): id -> world position, refreshed by the cast every frame.
## A zombie that is not chasing the player and has one within
## "story.lure_radius" walks to it and mauls it (state "maul").
var lures: Dictionary = {}
var _respawn_t := 0.0


func setup(g: GameSession, parent: Node2D) -> void:
	game = g
	_nodes_parent = parent
	rng.seed = int(g.world_seed) ^ 0x5A17
	Events.noise_emitted.connect(on_noise)


func _opt(key: String, def: Variant) -> Variant:
	return game.options.get(key, def)


# --- Spawning --------------------------------------------------------------

## Fills sector [param k] (just generated and loaded) with its initial
## population: a fixed number of attempts per sector, each accepted with the
## weight of the tile's zone, so cities are crowded and forests nearly empty.
func populate_sector(k: Vector2i) -> int:
	# Safe zones start (and stay) clear of the dead.
	if SectorGen.safe_zone_index(k) >= 0:
		return 0
	var w := game.world
	var density := float(_opt("zombie_density", 1.0))
	var spawn := w.spawn_point
	var r := WorldData.sector_rect(k)
	# The Brazilian regions (see BrRegions) are busier or quieter than the
	# rest of the map: the carnival streets hold the costumed horde.
	var role := "" if Levels.is_pocket_key(k) else BrRegions.role_at(k, game.world_seed)
	var attempts := int(float(Data.bal("zombie.sector_attempts", 110)) * density * region_density(role))
	var military := SectorGen.is_military(k, game.world_seed)
	# A building level (see Levels) is small: keep only its stairs clear.
	var near_r := float(Data.bal("zombie.safe_spawn_radius", 14.0))
	if Levels.is_pocket_key(k):
		near_r = float(Data.levels.get("landing_clear_radius", 5))
	var made := 0
	for t in attempts:
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		if not w.walkable(x, y):
			continue
		var weight := 0.25
		match w.zone_at(x, y):
			WorldData.Zone.RESIDENTIAL:
				weight = 1.0
			WorldData.Zone.COMMERCIAL, WorldData.Zone.CIVIC:
				weight = 1.4
			WorldData.Zone.ROAD:
				weight = 0.9
			WorldData.Zone.INDUSTRIAL:
				weight = 0.6
			WorldData.Zone.FARM:
				weight = 0.3
			WorldData.Zone.FOREST, WorldData.Zone.PARK:
				weight = 0.15
		var bid := w.building_at(x, y)
		if bid != 0:
			weight *= 0.8
			var b := w.building_info(bid)
			if bool(b.get("start_house", false)) or str(b.get("type", "")) == BuildSystem.BASE_TYPE:
				continue
			if str(b.get("type", "")) == "hospital":
				weight *= 1.6
		if rng.randf() > weight:
			continue
		if Vector2(x, y).distance_to(spawn) < float(Data.bal("zombie.safe_spawn_radius", 14.0)):
			continue
		if Vector2(x, y).distance_to(game.player.world_pos if game.player and game.player.is_inside_tree() else spawn) < near_r:
			continue
		var outfit := _outfit_for(bid)
		# The outbreak began at Carnaval: in the regions, many still wear
		# their costumes.
		if role != "" and rng.randf() < carnival_share(role):
			outfit = Appearance.carnival_outfit(rng)
		# Most of the dead on a military base were its garrison.
		if military and rng.randf() < float(Data.bal("zombie.military_soldier_chance", 0.75)):
			outfit = "soldier"
		spawn_zombie(Vector2(x + 0.5, y + 0.5), outfit)
		made += 1
	return made


## Multiplier on the number of zombies of a sector in Brazilian region
## [param role] (balance "zombie.region_density"; 1 outside the regions).
static func region_density(role: String) -> float:
	if role == "":
		return 1.0
	return float(Data.bal("zombie.region_density", {}).get(role, 1.0))


## Share of the zombies of Brazilian region [param role] that wear a carnival
## costume (balance "zombie.carnival_costume"; 0 outside the regions).
static func carnival_share(role: String) -> float:
	if role == "":
		return 0.0
	return float(Data.bal("zombie.carnival_costume", {}).get(role, 0.0))


## Removes and returns (as save dictionaries) the living zombies inside
## [param r] — the sector being unloaded.
func extract_in_rect(r: Rect2i) -> Array:
	var out: Array = []
	var keep: Array[Zombie] = []
	for z in zombies:
		if r.has_point(Vector2i(int(floor(z.pos.x)), int(floor(z.pos.y)))):
			if z.state != "dead":
				out.append(z.to_save())
			if z.node:
				z.node.queue_free()
				z.node = null
		else:
			keep.append(z)
	zombies = keep
	_rebuild_hash()
	return out


## Restores zombies saved with a sector record.
func insert_saved(arr: Array) -> void:
	for a in arr:
		var z := Zombie.from_save(a)
		if z.zid <= 0 or z.zid >= next_zid:
			z.zid = next_zid
			next_zid += 1
		zombies.append(z)


func _outfit_for(bid: int) -> String:
	if bid == 0:
		return ["", "", "", "worker", "student", "cashier"][rng.randi() % 6]
	var b := game.world.building_info(bid)
	match str(b.get("type", "")):
		"police":
			return "police" if rng.randf() < 0.6 else ""
		"clinic", "hospital":
			return ["doctor", "nurse", "nurse"][rng.randi() % 3] if rng.randf() < 0.7 else ""
		"supermarket", "pharmacy", "gas_station":
			return "cashier" if rng.randf() < 0.5 else ""
		"restaurant", "bakery", "bar", "padaria", "boteco":
			return "cook" if rng.randf() < 0.5 else ""
		"hardware", "clothing", "office", "motel":
			return "cashier" if rng.randf() < 0.4 else ""
		"fire_station":
			return "worker" if rng.randf() < 0.5 else ""
		"barracks", "armory", "command":
			return "soldier" if rng.randf() < 0.85 else ""
		"gun_store":
			return "worker" if rng.randf() < 0.3 else ""
		"school":
			return "student" if rng.randf() < 0.7 else ""
		"mechanic", "warehouse":
			return "worker" if rng.randf() < 0.6 else ""
		"barn":
			return "farmer" if rng.randf() < 0.7 else ""
	return ""


## Creates a zombie at [param p] (tiles). Returns it.
func spawn_zombie(p: Vector2, outfit: String = "") -> Zombie:
	var z := Zombie.new()
	z.zid = next_zid
	next_zid += 1
	z.pos = p
	z._last_pos = p
	z.seed = rng.randi()
	z.outfit = outfit
	var strength := float(_opt("zombie_strength", 1.0))
	z.max_hp = rng.randf_range(1.6, 2.4) * strength
	z.hp = z.max_hp
	z.gore = rng.randf_range(0.0, 0.5)
	z.facing = Vector2.from_angle(rng.randf() * TAU)
	match str(_opt("zombie_speed", "mixed")):
		"shamblers":
			z.tier = Zombie.Tier.SHAMBLER
		"fast":
			var r := rng.randf()
			z.tier = Zombie.Tier.SPRINTER if r < 0.3 else (Zombie.Tier.FAST_SHAMBLER if r < 0.6 else Zombie.Tier.SHAMBLER)
		_:
			var r2 := rng.randf()
			z.tier = Zombie.Tier.SPRINTER if r2 < 0.05 else (Zombie.Tier.FAST_SHAMBLER if r2 < 0.25 else Zombie.Tier.SHAMBLER)
	z.crawler = rng.randf() < float(Data.bal("zombie.crawler_chance", 0.05))
	z.state = "idle" if rng.randf() < 0.6 else "wander"
	if z.state == "wander":
		z.target = p + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
	z.think_t = rng.randf() * 2.0
	zombies.append(z)
	return z


## Where a zombie heads for nav path point [param pt]: the point itself,
## since NavGrid points are already tile centres (adding half a tile again
## aimed at tile corners and caught zombies on door frames).
static func path_step(pt: Vector2) -> Vector2:
	return pt


# --- Update ----------------------------------------------------------------

func update(delta: float) -> void:
	var player := game.player
	var ppos := player.world_pos
	_rebuild_hash()
	_active.clear()
	for z in zombies:
		if z.state == "dead":
			continue
		if z.pos.distance_squared_to(ppos) <= active_radius * active_radius:
			_active.append(z)
	for z in _active:
		_update_active(z, delta)
	_separate(delta)
	_far_t += delta
	if _far_t >= FAR_TICK:
		_update_far(_far_t)
		_far_t = 0.0
	_update_nodes(delta)


func _rebuild_hash() -> void:
	_hash.clear()
	var near := game != null and game.player != null
	var pp := game.player.world_pos if near else Vector2.ZERO
	var r2 := HASH_RADIUS * HASH_RADIUS
	for z in zombies:
		if z.state == "dead":
			continue
		if near and z.pos.distance_squared_to(pp) > r2:
			continue
		var k := Vector2i(int(z.pos.x) / CELL, int(z.pos.y) / CELL)
		var arr: Array = _hash.get(k, [])
		if arr.is_empty():
			_hash[k] = arr
		arr.append(z)


## Living zombies within [param r] tiles of [param p].
func query(p: Vector2, r: float) -> Array[Zombie]:
	var out: Array[Zombie] = []
	var c0 := Vector2i(int(p.x - r) / CELL, int(p.y - r) / CELL)
	var c1 := Vector2i(int(p.x + r) / CELL, int(p.y + r) / CELL)
	for cy in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var arr: Array = _hash.get(Vector2i(cx, cy), [])
			for zz in arr:
				var z: Zombie = zz
				if z.state != "dead" and z.pos.distance_squared_to(p) <= r * r:
					out.append(z)
	return out


func _player_visibility_range() -> float:
	var g := game
	var day := g.clock.daylight()
	var base := lerpf(float(Data.bal("zombie.sight_night", 5.0)), float(Data.bal("zombie.sight_day", 10.0)), day)
	base *= lerpf(0.55, 1.0, g.weather.visibility())
	if g.player.flashlight_on and day < 0.6:
		base = maxf(base, 16.0)
	if g.renderer.player_building() != 0 and day < 0.5 and not g.power_on:
		base *= 0.8
	var p := g.player
	if p.sneaking:
		base *= 0.55 * (1.0 - p.s.skills.level("stealth") * 0.03)
	elif p.running:
		base *= 1.15
	if p.state == "sleep":
		base *= 0.4
	if p.state == "drive":
		base *= 1.3
	return base


func _update_active(z: Zombie, delta: float) -> void:
	z.state_t += delta
	z.think_t -= delta
	var g := game
	var ppos := g.player.world_pos
	var to_p := ppos - z.pos
	var dist := to_p.length()
	# Perception (throttled).
	if z.think_t <= 0.0 and z.state not in ["down", "dead", "climb"]:
		z.think_t = 0.25 + rng.randf() * 0.15
		_perceive(z, dist, to_p, 0.3)
		ItemUses.check_alarm(g, z.tile())
		if not lures.is_empty() and z.state in ["idle", "wander", "migrate", "investigate"]:
			_pick_lure(z)
	match z.state:
		"idle":
			if z.state_t > 4.0 and rng.randf() < 0.01:
				_set_state(z, "wander")
				z.target = z.pos + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
		"wander", "migrate", "investigate":
			var spd := float(Data.bal("zombie.speed_wander", 0.38))
			if z.state == "investigate":
				spd = z.chase_speed() * 0.75
			if z.crawler:
				spd = minf(spd, 0.3)
			if _go_towards(z, z.target, spd, delta):
				_set_state(z, "idle")
			elif z.state_t > 25.0:
				_set_state(z, "idle")
		"chase":
			if g.player.state == "dead":
				_set_state(z, "wander")
				z.target = z.pos + Vector2(rng.randf_range(-4, 4), rng.randf_range(-4, 4))
				return
			var reach := float(Data.bal("zombie.attack_reach", 0.85))
			if dist < reach and g.physics.line_of_sight(z.pos, ppos) and g.player.state != "drive":
				_set_state(z, "attack")
				z.attack_t = 0.0
				z.facing = to_p.normalized()
				return
			var tgt := ppos if z.lost_t <= 0.0 else z.last_seen
			if _go_towards(z, tgt, z.chase_speed(), delta) and z.lost_t > 0.0:
				_set_state(z, "investigate")
				z.target = z.last_seen + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
			if z.lost_t > 0.0:
				z.lost_t += delta
				if z.lost_t > float(Data.bal("zombie.chase_memory_s", 12.0)):
					_set_state(z, "investigate")
					z.target = z.last_seen
		"attack":
			z.attack_t += delta
			if dist > 0.15:
				z.facing = to_p.normalized()
			var windup := float(Data.bal("zombie.attack_windup", 0.75))
			if z.tier == Zombie.Tier.SPRINTER:
				windup *= 0.8
			if z.attack_t >= windup:
				z.attack_t = -float(Data.bal("zombie.attack_recover", 0.55))
				if dist < float(Data.bal("zombie.attack_reach", 0.85)) + 0.15 and g.player.state not in ["dead", "dodge", "drive"]:
					Combat.zombie_hit_player(g, z)
			elif z.attack_t >= 0.0 and dist > float(Data.bal("zombie.attack_reach", 0.85)) + 0.35:
				_set_state(z, "chase")
		"maul":
			_update_maul(z, delta)
		"bash":
			_update_bash(z, delta)
		"climb":
			var dur := float(Data.bal("zombie.climb_time", 1.6))
			var k := clampf(z.state_t / dur, 0.0, 1.0)
			z.pos = z.climb_from.lerp(z.climb_to, k)
			if k >= 1.0:
				_set_state(z, "chase" if z.awareness >= 1.0 else "investigate")
		"down":
			z.down_t -= delta
			if z.down_t <= 0.0:
				_set_state(z, "chase" if z.awareness >= 1.0 else "idle")
	if z.pos.distance_squared_to(z._last_pos) < 0.0004 and z.state in ["chase", "investigate", "wander", "migrate"] \
			or z.state == "maul" and z.pos.distance_squared_to(z._last_pos) < 0.0004 and z.state_t > 0.5 \
			and z.pos.distance_to(lures.get(z.lure, z.pos)) > float(Data.bal("story.maul_reach", 0.95)) + 0.2:
		z.stuck_t += delta
		if z.stuck_t > 2.0:
			z.stuck_t = 0.0
			z.path = PackedVector2Array()
			z.repath_t = 0.0
			if z.state != "chase":
				_set_state(z, "idle")
	else:
		z.stuck_t = 0.0
	z._last_pos = z.pos


## Sends [param z] after the nearest story person within reach, if any.
func _pick_lure(z: Zombie) -> void:
	var best := ""
	var best_d := float(Data.bal("story.lure_radius", 11.0))
	for id: String in lures.keys():
		var lp: Vector2 = lures[id]
		var d := z.pos.distance_to(lp)
		if d < best_d:
			best_d = d
			best = id
	if best != "":
		_set_state(z, "maul")
		z.lure = best


## A zombie after a story person: walks to it, then stands over it
## clawing (the cast loses health while zombies are this close).
func _update_maul(z: Zombie, delta: float) -> void:
	if not lures.has(z.lure):
		z.lure = ""
		_set_state(z, "idle")
		return
	var lp: Vector2 = lures[z.lure]
	var to := lp - z.pos
	if to.length() > float(Data.bal("story.maul_reach", 0.95)):
		_go_towards(z, lp, z.chase_speed(), delta)
	elif to.length() > 0.05:
		z.facing = to.normalized()


## Living zombies mauling (standing at) story person [param id].
func mauling(id: String) -> int:
	var n := 0
	var reach := float(Data.bal("story.maul_reach", 0.95)) + 0.25
	var lp: Vector2 = lures.get(id, Vector2.INF)
	if not is_finite(lp.x):
		return 0
	for z in query(lp, reach + 0.5):
		if z.state == "maul" and z.lure == id and z.pos.distance_to(lp) <= reach:
			n += 1
	return n


func _set_state(z: Zombie, st: String) -> void:
	z.state = st
	z.state_t = 0.0
	z.path = PackedVector2Array()
	z.path_i = 0
	z.repath_t = 0.0


## Awareness a zombie gains in [param dt] seconds of seeing the player at
## [param dist] tiles, with sight range [param vr]. [param cosang] is the
## cosine between its facing and the player: full rate in front, the
## "notice_side" share to the side, "notice_back" behind (full while chasing).
static func notice_gain(dist: float, vr: float, cosang: float, chasing: bool, dt: float) -> float:
	if vr <= 0.0 or dist > vr:
		return 0.0
	var cone := 1.0
	if not chasing:
		if cosang <= -0.3:
			cone = float(Data.bal("zombie.notice_back", 0.0))
		elif cosang <= 0.35:
			cone = float(Data.bal("zombie.notice_side", 0.15))
	var gain := (1.0 - dist / vr) * float(Data.bal("zombie.notice_rate", 1.0)) * cone * dt
	if dist < 2.0:
		gain += dt * 2.0
	return gain


func _perceive(z: Zombie, dist: float, to_p: Vector2, dt: float) -> void:
	var g := game
	if g.player.state == "dead":
		return
	var vr := _player_visibility_range()
	if dist > vr:
		if z.state == "chase" and z.lost_t <= 0.0:
			z.lost_t = 0.001
		z.awareness = maxf(z.awareness - dt * 0.15, 0.0) if z.state != "chase" else z.awareness
		return
	var dirn := to_p / maxf(dist, 0.001)
	var cosang := dirn.dot(z.facing.normalized())
	if not g.physics.line_of_sight(z.pos, g.player.world_pos):
		if z.state == "chase" and z.lost_t <= 0.0:
			z.lost_t = 0.001
		# Very close zombies still "sense" the player through doors.
		if dist < 1.5 and z.state != "chase":
			z.awareness += dt * 0.5
		return
	z.awareness = minf(z.awareness + notice_gain(dist, vr, cosang, z.state == "chase", dt), 2.0)
	# Half-noticed: it stops and turns to look, which gives the player a
	# moment to back off or crouch before it gives chase.
	if z.awareness >= float(Data.bal("zombie.notice_turn_at", 0.4)) and z.awareness < 1.0 \
			and z.state in ["idle", "wander", "migrate"]:
		z.facing = dirn
		_set_state(z, "idle")
	if z.awareness >= 1.0:
		z.last_seen = g.player.world_pos
		z.lost_t = 0.0
		if z.state not in ["chase", "attack", "bash", "climb", "down"]:
			_set_state(z, "chase")
			if rng.randf() < 0.5:
				Audio.play_at("zombie_alert", z.pos, -4.0)
			_alert_neighbours(z)


## Zombies near an alerted one start following it (collective behaviour).
func _alert_neighbours(z: Zombie) -> void:
	for o in query(z.pos, float(Data.bal("zombie.alert_share_radius", 5.0))):
		if o == z or o.state in ["chase", "attack", "down", "climb", "bash"]:
			continue
		if rng.randf() < float(Data.bal("zombie.alert_share_chance", 0.35)) and game.physics.line_of_sight(o.pos, z.pos):
			_set_state(o, "investigate")
			o.target = game.player.world_pos + Vector2(rng.randf_range(-2, 2), rng.randf_range(-2, 2))
			o.awareness = maxf(o.awareness, 0.6)


## Reaction to a noise. Zombies inside [param radius] investigate.
func on_noise(p: Vector2, radius: float, kind: String) -> void:
	if radius <= 0.0:
		return
	var hearing := float(Data.bal("zombie.hearing_mult", 1.0))
	var r := radius * hearing * lerpf(0.75, 1.0, 1.0 - game.weather.rain * 0.4)
	var near_player := p.distance_to(game.player.world_pos) < 1.5
	var list: Array[Zombie] = query(p, r) if r < 20.0 else _all_within(p, r)
	for z in list:
		if z.state in ["chase", "attack", "bash", "down", "climb", "dead"]:
			if z.state == "chase" and z.lost_t > 0.0:
				z.last_seen = p
			continue
		var d := z.pos.distance_to(p)
		var chance := 1.0 - (d / r) * 0.5
		if rng.randf() > chance:
			continue
		_set_state(z, "investigate")
		var spread := clampf(d * 0.15, 0.5, 6.0)
		z.target = p + Vector2(rng.randf_range(-spread, spread), rng.randf_range(-spread, spread))
		if near_player and d < r * 0.5:
			z.awareness = maxf(z.awareness, 0.5)


func _all_within(p: Vector2, r: float) -> Array[Zombie]:
	var out: Array[Zombie] = []
	var r2 := r * r
	for z in zombies:
		if z.state != "dead" and z.pos.distance_squared_to(p) <= r2:
			out.append(z)
	return out


# --- Movement --------------------------------------------------------------

## Moves towards [param tgt]; returns true when arrived.
func _go_towards(z: Zombie, tgt: Vector2, speed: float, delta: float) -> bool:
	var g := game
	var to := tgt - z.pos
	var d := to.length()
	if d < 0.35:
		return true
	var step_target := tgt
	var direct := d < 18.0 and g.physics.walkable_line(z.pos, tgt)
	if not direct:
		z.repath_t -= delta
		if z.path.is_empty() or z.repath_t <= 0.0:
			z.repath_t = 1.2 + rng.randf() * 0.6
			z.path = g.nav.find_path(z.tile(), Vector2i(int(floor(tgt.x)), int(floor(tgt.y))))
			z.path_i = 1
			if z.path.is_empty():
				z.repath_t = 3.0
				return z.state != "chase" and d < 2.0
		while z.path_i < z.path.size() and z.pos.distance_to(path_step(z.path[z.path_i])) < 0.3:
			z.path_i += 1
		if z.path_i >= z.path.size():
			z.path = PackedVector2Array()
			step_target = tgt
		else:
			var nxt := z.path[z.path_i]
			step_target = path_step(nxt)
			# Blocked edge between our tile and the next path tile?
			var cur := z.tile()
			var dx := int(nxt.x) - cur.x
			var dy := int(nxt.y) - cur.y
			if absi(dx) + absi(dy) == 1:
				var e := WorldData.crossing_edge(cur.x, cur.y, dx, dy)
				if g.world.edge_blocks_move(e[0], e[1], e[2]):
					_start_bash(z, e, step_target)
					return false
	var dirv := (step_target - z.pos).normalized()
	z.facing = z.facing.lerp(dirv, minf(delta * 8.0, 1.0)).normalized()
	var np := g.physics.move_circle(z.pos, dirv * speed * delta, 0.22)
	z.pos = np
	return false


func _start_bash(z: Zombie, edge: Array, beyond: Vector2) -> void:
	var w := game.world
	var kind := w.edge_kind(edge[0], edge[1], edge[2])
	z.bash_edge = edge
	z.climb_to = beyond
	if kind == WorldData.Kind.FENCE or (kind == WorldData.Kind.WINDOW and _window_open(edge)):
		z.state = "climb"
		z.state_t = 0.0
		z.climb_from = z.pos
		return
	z.state = "bash"
	z.state_t = 0.0
	z.attack_t = 0.0


func _window_open(edge: Array) -> bool:
	var wi: Dictionary = game.world.windows.get(game.world.edge_key(edge[0], edge[1], edge[2]), {})
	return str(wi.get("state", "closed")) in ["open", "broken"] and int(wi.get("barricade", 0)) == 0


func _update_bash(z: Zombie, delta: float) -> void:
	var g := game
	if z.bash_edge.is_empty():
		_set_state(z, "chase" if z.awareness >= 1.0 else "idle")
		return
	var e := z.bash_edge
	if not g.world.edge_blocks_move(e[0], e[1], e[2]):
		_set_state(z, "chase" if z.awareness >= 1.0 else "investigate")
		return
	z.attack_t += delta
	var period := float(Data.bal("zombie.bash_period", 1.3))
	if z.attack_t >= period:
		z.attack_t = 0.0
		var dmg := float(Data.bal("zombie.bash_damage", 1.6)) * float(_opt("zombie_strength", 1.0))
		var res := g.damage_edge(e, dmg, z.pos)
		if res == "climb":
			z.state = "climb"
			z.state_t = 0.0
			z.climb_from = z.pos
	# Give up after a long time if nothing to chase.
	if z.state_t > 40.0 and z.awareness < 1.0:
		_set_state(z, "idle")


## Keeps zombies (and the player) from overlapping.
func _separate(delta: float) -> void:
	var g := game
	var pp := g.player.world_pos
	for z in _active:
		if z.state in ["climb", "down"]:
			continue
		var push := Vector2.ZERO
		for o in query(z.pos, 0.5):
			if o == z:
				continue
			var d := z.pos - o.pos
			var l := d.length()
			if l < 0.44 and l > 0.0001:
				push += d / l * (0.44 - l)
			elif l <= 0.0001:
				push += Vector2(rng.randf_range(-0.1, 0.1), rng.randf_range(-0.1, 0.1))
		var dp := z.pos - pp
		var lp := dp.length()
		if lp < 0.46 and lp > 0.0001 and g.player.state != "drive":
			push += dp / lp * (0.46 - lp)
		if push != Vector2.ZERO:
			z.pos = g.physics.move_circle(z.pos, push * minf(delta * 10.0, 1.0), 0.22)
		z.pos = g.vehicles.push_out(z.pos, 0.22)


## Coarse simulation for distant zombies: wander, migrate, respawn.
func _update_far(dt: float) -> void:
	var g := game
	var pp := g.player.world_pos
	for z in zombies:
		if z.state == "dead" or z.pos.distance_squared_to(pp) <= active_radius * active_radius:
			continue
		match z.state:
			"migrate", "investigate", "chase":
				var to := z.target - z.pos
				if to.length() < 1.0:
					z.state = "idle"
					continue
				var stepv := to.normalized() * float(Data.bal("zombie.speed_wander", 0.38)) * dt
				var np := z.pos + stepv
				var t := Vector2i(int(np.x), int(np.y))
				if g.world.walkable(t.x, t.y):
					var cur := z.tile()
					if t == cur or g.physics.walkable_line(z.pos, np):
						z.pos = np
					else:
						z.state = "idle"
				else:
					z.state = "idle"
			"bash", "attack", "climb", "down":
				z.state = "idle"
			_:
				if rng.randf() < 0.02 * dt:
					z.state = "wander"
					z.target = z.pos + Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5))
	_respawn(dt)


func _respawn(dt: float) -> void:
	var hours := float(_opt("zombie_respawn_hours", 96))
	if hours <= 0.0:
		return
	# Game hours, so sleeping (a faster clock) counts in full.
	_respawn_t += dt * game.clock.hours_per_second() * maxf(game.clock.time_scale, 1.0)
	if _respawn_t < hours / 8.0:
		return
	_respawn_t = 0.0
	var w := game.world
	var keys: Array = w.sectors.keys()
	if keys.is_empty():
		return
	var target := int(float(Data.bal("zombie.respawn_per_sector", 40)) * keys.size() * float(_opt("zombie_density", 1.0)))
	var alive := 0
	for z in zombies:
		if z.state != "dead":
			alive += 1
	var missing := target - alive
	if missing <= 0:
		return
	# Respawn a share of the missing dead in loaded sectors far from the player.
	var n := mini(missing, maxi(target / 16, 4))
	for i in n:
		for tries in 30:
			var sk: Vector2i = keys[rng.randi() % keys.size()]
			if SectorGen.safe_zone_index(sk) >= 0:
				continue
			var r := WorldData.sector_rect(sk)
			var x := rng.randi_range(r.position.x, r.end.x - 1)
			var y := rng.randi_range(r.position.y, r.end.y - 1)
			if not w.walkable(x, y):
				continue
			if Vector2(x, y).distance_to(game.player.world_pos) < 50.0:
				continue
			var z := spawn_zombie(Vector2(x + 0.5, y + 0.5))
			z.state = "migrate"
			var tk: Vector2i = keys[rng.randi() % keys.size()]
			if SectorGen.safe_zone_index(tk) >= 0:
				tk = sk
			var r2 := WorldData.sector_rect(tk)
			z.target = Vector2(rng.randi_range(r2.position.x, r2.end.x - 1), rng.randi_range(r2.position.y, r2.end.y - 1))
			break


## Sends a group of zombies across the map (horde migration event).
## Returns the number of zombies involved.
func start_migration(from: Vector2, to: Vector2, radius: float, max_count: int) -> int:
	var h := _next_horde
	_next_horde += 1
	var n := 0
	for z in _all_within(from, radius):
		if n >= max_count:
			break
		if z.state in ["chase", "attack", "bash", "climb"]:
			continue
		z.state = "migrate"
		z.state_t = 0.0
		z.horde = h
		z.target = to + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6))
		n += 1
	return n


# --- Damage ----------------------------------------------------------------

## Applies damage. Returns true if the zombie died.
func damage(z: Zombie, amount: float, from: Vector2, knock_chance: float, weapon_id: String) -> bool:
	if z.state == "dead":
		return false
	z.hp -= amount
	z.gore = minf(z.gore + 0.12, 1.0)
	if z.node:
		z.node.sprite.flash(Color(1, 0.8, 0.75), 0.5)
		z.node.sprite.set_gore(clampf(0.25 + z.gore, 0.0, 1.0))
	game.splatter(z.pos, 1 if amount < 1.2 else 2)
	if z.hp <= 0.0:
		kill(z, weapon_id)
		return true
	z.awareness = 2.0
	z.last_seen = from
	if z.state not in ["down", "climb"]:
		if rng.randf() < knock_chance:
			knock_down(z, from)
		else:
			_set_state(z, "chase")
			# Brief stagger: push back a little.
			var away := (z.pos - from).normalized()
			z.pos = game.physics.move_circle(z.pos, away * 0.25, 0.22)
			z.attack_t = minf(z.attack_t, 0.0)
	return false


func knock_down(z: Zombie, from: Vector2) -> void:
	_set_state(z, "down")
	z.down_t = rng.randf_range(1.6, 3.2)
	var away := (z.pos - from).normalized()
	z.pos = game.physics.move_circle(z.pos, away * 0.45, 0.22)
	z.facing = -away
	if z.node:
		z.node.sprite.frame_f = 0.0
		z.node.sprite.finished = false
	z.awareness = 2.0


func kill(z: Zombie, weapon_id: String) -> void:
	z.state = "dead"
	z.state_t = 0.0
	if z.node:
		z.node.sprite.frame_f = 0.0
		z.node.sprite.finished = false
	game.on_zombie_killed(z, weapon_id)


## Removes every zombie within [param r] tiles of [param p] without a kill
## (no corpse, no stats). Used by tests and the sandbox. Returns how many.
func despawn_within(p: Vector2, r: float) -> int:
	var keep: Array[Zombie] = []
	var n := 0
	for z in zombies:
		if z.pos.distance_to(p) <= r:
			if z.node:
				z.node.queue_free()
				z.node = null
			n += 1
		else:
			keep.append(z)
	zombies = keep
	_rebuild_hash()
	return n


func living_count() -> int:
	var n := 0
	for z in zombies:
		if z.state != "dead":
			n += 1
	return n


# --- Nodes -----------------------------------------------------------------

func _update_nodes(delta: float) -> void:
	var g := game
	var pp := g.player.world_pos
	var vr2 := view_radius * view_radius
	var seen_range := g.player_sight_range()
	var hear_range := g.player_hearing_range()
	for z in zombies:
		var d2 := z.pos.distance_squared_to(pp)
		if d2 <= vr2 and g.renderer.is_loaded(z.tile()):
			if z.node == null:
				var n := ZombieNode.new()
				_nodes_parent.add_child(n)
				n.bind(z)
			var seen := false
			if z.state == "dead":
				seen = d2 < seen_range * seen_range * 1.2
			elif d2 < seen_range * seen_range:
				seen = g.player_can_see(z.pos)
			# A shuffling zombie close by is heard through walls and in the dark.
			if not seen and z.state != "dead" and z.state != "idle" and d2 < hear_range * hear_range:
				seen = true
			z.node.set_seen(seen)
			z.node.update_visual(delta)
		elif z.node != null:
			z.node.queue_free()
			z.node = null
	# Drop dead zombies once their body has settled and moved to the corpse list.
	var settled := false
	for z in zombies:
		if z.state == "dead":
			z.state_t += delta
			settled = settled or z.state_t > 2.0
	if not settled:
		return
	var keep: Array[Zombie] = []
	for z in zombies:
		if z.state == "dead" and z.state_t > 2.0:
			if z.node:
				z.node.queue_free()
				z.node = null
			continue
		keep.append(z)
	zombies = keep


# --- Save ------------------------------------------------------------------

func to_save() -> Dictionary:
	var arr: Array = []
	for z in zombies:
		if z.state != "dead":
			arr.append(z.to_save())
	return {"z": arr, "next": next_zid, "horde": _next_horde, "respawn": _respawn_t}


func from_save(d: Dictionary) -> void:
	for z in zombies:
		if z.node:
			z.node.queue_free()
	zombies.clear()
	for a in d.get("z", []):
		zombies.append(Zombie.from_save(a))
	next_zid = int(d.get("next", zombies.size() + 1))
	_next_horde = int(d.get("horde", 1))
	_respawn_t = float(d.get("respawn", 0.0))
