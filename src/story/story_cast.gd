class_name StoryCast
extends Node
## The people of the story mode: the named characters (Célia, Marta,
## Tonho...) and the anonymous crowds (the bloco, soldiers, the cured).
##
## A person is a plain dictionary (saved as it is) in [member members]:
## [codeblock]
## {"id": "marta", "x": 10.5, "y": 4.5, "fx": 0.0, "fy": 1.0,
##  "mode": "idle",      # idle | follow | go | flee | wander | cheer | down | dead
##  "tx": 0.0, "ty": 0.0, "run": false,   # where "go" / "flee" heads
##  "alive": true, "hp": 1.0, "protect": false,
##  "crowd": "",         # crowd id for anonymous people
##  "look": "",          # cast id, or a crowd look ("carnaval", "soldier"...)
##  "seed": 123, "riding": false, "t": 0.0}
## [/codeblock]
## Zombies go only after people marked "protect" (the ones the player must
## defend): their positions are handed to [member ZombieManager.lures]
## every frame and each zombie standing over them takes health away.

signal died(id: String)

## Seconds a crowd keeps running before it is taken off the map.
const FLEE_TIME := 9.0
## Distance (tiles) at which a follower walks again / runs / is brought along.
const FOLLOW_NEAR := 1.8
const FOLLOW_RUN := 5.0
const FOLLOW_CATCH_UP := 28.0
## People farther than this from the player get no visual node.
const VIEW_RANGE := 30.0
const BODY_RADIUS := 0.3

var game: GameSession
var members: Dictionary = {}

var _parent: Node2D
var _nodes: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _next := 1
var _was_driving := false


func setup(g: GameSession, parent: Node2D) -> void:
	game = g
	_parent = parent
	_rng.seed = 7151


# --- People ------------------------------------------------------------------

## Puts named character [param id] (see story_cast.json) at [param p], in
## [param mode] ("idle", "follow"...). An existing one is moved there.
func spawn(id: String, p: Vector2, mode: String = "idle") -> void:
	if game != null:
		p = game.physics.resolve(p, BODY_RADIUS)
	var m: Dictionary = members.get(id, {})
	if m.is_empty():
		m = _new_member(id, p, "", id)
		members[id] = m
	m["x"] = p.x
	m["y"] = p.y
	m["mode"] = mode
	m["alive"] = true
	m["hp"] = 1.0
	m["riding"] = false
	_drop_node(id)


func _new_member(id: String, p: Vector2, crowd: String, look: String) -> Dictionary:
	_next += 1
	return {"id": id, "x": p.x, "y": p.y, "fx": 0.0, "fy": 1.0, "mode": "idle", "tx": p.x, "ty": p.y,
		"run": false, "alive": true, "hp": 1.0, "protect": false, "crowd": crowd, "look": look,
		"seed": _rng.randi(), "riding": false, "t": 0.0}


func has(id: String) -> bool:
	return members.has(id)


func alive(id: String) -> bool:
	return members.has(id) and bool(members[id].get("alive", false))


## Health of [param id], 0..1 (0 when absent).
func health(id: String) -> float:
	return float(members.get(id, {}).get("hp", 0.0))


## World position of [param id], Vector2.INF when absent.
func pos(id: String) -> Vector2:
	if not members.has(id):
		return Vector2.INF
	return pos_of(members[id])


static func pos_of(m: Dictionary) -> Vector2:
	return Vector2(float(m.get("x", 0.0)), float(m.get("y", 0.0)))


func face(id: String, p: Vector2) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty() or not is_finite(p.x):
		return
	var d := p - pos_of(m)
	if d.length() > 0.01:
		m["fx"] = d.normalized().x
		m["fy"] = d.normalized().y


func remove(id: String) -> void:
	members.erase(id)
	_drop_node(id)
	if game != null and game.zombies != null:
		game.zombies.lures.erase(id)


func set_mode(id: String, mode: String) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty() or not bool(m.get("alive", false)):
		return
	m["mode"] = mode
	m.erase("path")


## Sends [param id] walking (or running) to [param to].
func go(id: String, to: Vector2, run: bool = false) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty() or not bool(m.get("alive", false)):
		return
	m["mode"] = "go"
	m["tx"] = to.x
	m["ty"] = to.y
	m["run"] = run
	m.erase("path")


## Kills [param id]; with [param rise] the body gets up as a zombie a few
## seconds later.
func kill(id: String, rise: bool = false) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty():
		return
	var was_alive := bool(m.get("alive", false))
	m["alive"] = false
	m["hp"] = 0.0
	m["mode"] = "dead"
	m["riding"] = false
	if rise:
		m["rise_t"] = float(Data.bal("story.rise_delay_s", 4.0))
	if game != null and game.zombies != null:
		game.zombies.lures.erase(id)
	if was_alive:
		died.emit(id)


## Marks [param id] as someone the zombies go after (and the player defends).
func set_protected(id: String, on: bool) -> void:
	var m: Dictionary = members.get(id, {})
	if m.is_empty():
		return
	m["protect"] = on
	if not on and game != null and game.zombies != null:
		game.zombies.lures.erase(id)


## Seconds [param id] has had "story.overrun_n" or more zombies on top of
## them without a break (0 when nobody is mauling them).
func overrun_time(id: String) -> float:
	return float(members.get(id, {}).get("overrun_t", 0.0))


# --- Crowds ------------------------------------------------------------------

## [param n] anonymous people around [param p] (radius [param r]) dressed as
## [param look]: "carnaval" (bloco costumes), "soldier", "police", "doctor",
## "nurse", "civil" or "" (everyday clothes).
func spawn_crowd(crowd: String, p: Vector2, n: int, r: float, look: String) -> void:
	remove_crowd(crowd)
	var made := 0
	var tries := 0
	while made < n and tries < n * 15:
		tries += 1
		var q := p + Vector2.from_angle(_rng.randf() * TAU) * r * sqrt(_rng.randf())
		if game != null and game.physics.resolve(q, BODY_RADIUS).distance_to(q) > 0.05:
			continue
		var id := "%s#%d" % [crowd, made]
		var m := _new_member(id, q, crowd, look)
		m["mode"] = "cheer" if look == "carnaval" else "wander"
		m["hx"] = p.x
		m["hy"] = p.y
		m["hr"] = r
		m["t"] = _rng.randf() * 3.0
		var a := _rng.randf() * TAU
		m["fx"] = cos(a)
		m["fy"] = sin(a)
		members[id] = m
		made += 1


func crowd_ids(crowd: String) -> Array:
	var out: Array = []
	for id: String in members.keys():
		if str(members[id].get("crowd", "")) == crowd:
			out.append(id)
	out.sort()
	return out


## A [param share] (0..1) of crowd [param crowd] turns: each one becomes a
## zombie in its own clothes (or [param outfit]) where it stood.
func turn_crowd(crowd: String, share: float, outfit: String = "") -> int:
	var ids := crowd_ids(crowd)
	var n := int(round(ids.size() * clampf(share, 0.0, 1.0)))
	var turned := 0
	for i in n:
		var m: Dictionary = members[ids[i]]
		var z := game.zombies.spawn_zombie(pos_of(m), outfit if outfit != "" else _zombie_outfit(m))
		z.seed = int(m.get("seed", z.seed))
		remove(str(ids[i]))
		turned += 1
	return turned


## The rest of crowd [param crowd] runs away from [param from] and leaves.
func flee_crowd(crowd: String, from: Vector2) -> void:
	for id: String in crowd_ids(crowd):
		var m: Dictionary = members[id]
		var away := pos_of(m) - from
		if away.length() < 0.1:
			away = Vector2.from_angle(_rng.randf() * TAU)
		var to := pos_of(m) + away.normalized() * 30.0 + Vector2(_rng.randf_range(-6, 6), _rng.randf_range(-6, 6))
		m["mode"] = "flee"
		m["tx"] = to.x
		m["ty"] = to.y
		m["run"] = true
		m["t"] = 0.0
		m.erase("path")


func remove_crowd(crowd: String) -> void:
	for id: String in crowd_ids(crowd):
		remove(id)


## The cure reaching the air around [param p]: every zombie within
## [param r] tiles drops, sleeps a little and gets up as a person again.
## With [param named] (a cast id) the zombie nearest to [param p] wakes as
## that character, standing still ("idle"), after "story.cure_named_wake_s";
## the others become anonymous "cured#N" people who wander. Returns how
## many were cured.
func cure_area(p: Vector2, r: float, named: String = "") -> int:
	var n := 0
	var hit: Array = []
	for z: Zombie in game.zombies.zombies:
		if z.state != "dead" and z.pos.distance_to(p) <= r:
			hit.append(z)
	hit.sort_custom(func(a: Zombie, b: Zombie) -> bool: return a.pos.distance_squared_to(p) < b.pos.distance_squared_to(p))
	for z: Zombie in hit:
		var m: Dictionary
		if named != "" and n == 0:
			remove(named)
			m = _new_member(named, z.pos, "", named)
			m["wake_t"] = float(Data.bal("story.cure_named_wake_s", 6.0))
			m["wake_mode"] = "idle"
		else:
			m = _new_member("cured#%d" % _next, z.pos, "cured", z.outfit)
			m["seed"] = z.seed
			m["wake_t"] = _rng.randf_range(float(Data.bal("story.cure_sleep_min_s", 5.0)), float(Data.bal("story.cure_sleep_max_s", 11.0)))
		m["mode"] = "down"
		m["fx"] = z.facing.x
		m["fy"] = z.facing.y
		members[str(m["id"])] = m
		n += 1
	game.zombies.despawn_within(p, r)
	return n


# --- Update ------------------------------------------------------------------

func update(delta: float) -> void:
	var pp := game.player.world_pos
	var driving := game.player.state == "drive"
	for id: String in members.keys():
		if not members.has(id):
			continue
		var m: Dictionary = members[id]
		m["t"] = float(m.get("t", 0.0)) + delta
		_update_member(m, delta, pp, driving)
	_was_driving = driving
	_update_lures(delta)
	_update_nodes(delta, pp)


## Only the visuals (the world is held still by a dialogue or a title card).
func update_view(delta: float) -> void:
	_update_nodes(delta, game.player.world_pos)


func _update_member(m: Dictionary, delta: float, pp: Vector2, driving: bool) -> void:
	var mode := str(m.get("mode", "idle"))
	if mode == "dead":
		if m.has("rise_t"):
			m["rise_t"] = float(m["rise_t"]) - delta
			if float(m["rise_t"]) <= 0.0:
				var z := game.zombies.spawn_zombie(pos_of(m), _zombie_outfit(m))
				z.seed = int(m.get("seed", z.seed))
				remove(str(m["id"]))
		return
	if mode == "down":
		if m.has("wake_t"):
			m["wake_t"] = float(m["wake_t"]) - delta
			if float(m["wake_t"]) <= 0.0:
				m.erase("wake_t")
				m["mode"] = str(m.get("wake_mode", "wander"))
				m.erase("wake_mode")
				if m["mode"] == "wander":
					m["hx"] = float(m["x"])
					m["hy"] = float(m["y"])
					m["hr"] = 3.0
		return
	var p := pos_of(m)
	match mode:
		"follow":
			_follow(m, p, pp, delta, driving)
		"go":
			if _walk(m, Vector2(float(m["tx"]), float(m["ty"])), _speed(m), delta):
				m["mode"] = "idle"
		"flee":
			_walk(m, Vector2(float(m["tx"]), float(m["ty"])), _speed(m), delta)
			if float(m.get("t", 0.0)) > FLEE_TIME and pos_of(m).distance_to(pp) > 12.0:
				remove(str(m["id"]))
		"wander", "cheer":
			_wander(m, delta)
		_:
			# Idle: turn to the player when they come close.
			var to_p := pp - p
			if to_p.length() < 5.0 and to_p.length() > 0.3:
				m["fx"] = to_p.normalized().x
				m["fy"] = to_p.normalized().y


func _speed(m: Dictionary) -> float:
	return float(Data.bal("story.cast_run", 3.6)) if bool(m.get("run", false)) else float(Data.bal("story.cast_walk", 1.7))


func _follow(m: Dictionary, p: Vector2, pp: Vector2, delta: float, driving: bool) -> void:
	if driving:
		# Followers ride along: hidden, carried with the player.
		m["riding"] = true
		m["x"] = pp.x
		m["y"] = pp.y
		return
	if bool(m.get("riding", false)):
		m["riding"] = false
		var spot := _free_spot_near(pp, 1.2)
		m["x"] = spot.x
		m["y"] = spot.y
		m.erase("path")
		return
	var d := p.distance_to(pp)
	if d > FOLLOW_CATCH_UP:
		var spot2 := _free_spot_near(pp, 2.0)
		m["x"] = spot2.x
		m["y"] = spot2.y
		m.erase("path")
		return
	if d > FOLLOW_NEAR + 0.4:
		m["run"] = d > FOLLOW_RUN or game.player.running
		_walk(m, pp, _speed(m), delta, FOLLOW_NEAR)
	elif d > 0.3:
		m["fx"] = (pp - p).normalized().x
		m["fy"] = (pp - p).normalized().y


func _wander(m: Dictionary, delta: float) -> void:
	var home := Vector2(float(m.get("hx", m["x"])), float(m.get("hy", m["y"])))
	if not m.has("wt") or float(m.get("wt", 0.0)) <= 0.0:
		m["wt"] = _rng.randf_range(1.5, 5.0)
		if _rng.randf() < 0.5:
			var r := float(m.get("hr", 3.0))
			var to := home + Vector2.from_angle(_rng.randf() * TAU) * r * sqrt(_rng.randf())
			m["wx"] = to.x
			m["wy"] = to.y
		else:
			m.erase("wx")
	m["wt"] = float(m["wt"]) - delta
	if m.has("wx"):
		m["run"] = false
		if _walk(m, Vector2(float(m["wx"]), float(m["wy"])), float(Data.bal("story.cast_walk", 1.7)) * 0.6, delta):
			m.erase("wx")


## Moves [param m] towards [param to] (straight when the way is clear, else
## along a path); true when it is within [param stop] tiles. People far
## from the player walk straight through (nobody sees them and their
## sectors may not be loaded).
func _walk(m: Dictionary, to: Vector2, speed: float, delta: float, stop: float = 0.4) -> bool:
	var p := pos_of(m)
	if p.distance_to(to) <= stop:
		return true
	var far := p.distance_to(game.player.world_pos) > VIEW_RANGE + 6.0 \
		or not game.world.is_sector_loaded(WorldData.sector_key(int(p.x), int(p.y)))
	var aim := to
	if not far and not (p.distance_to(to) < 18.0 and game.physics.walkable_line(p, to)):
		m["repath"] = float(m.get("repath", 0.0)) - delta
		var path: PackedVector2Array = m.get("path", PackedVector2Array())
		var goal := Vector2(float(m.get("pgx", INF)), float(m.get("pgy", INF)))
		if path.is_empty() or float(m["repath"]) <= 0.0 or goal.distance_to(to) > 1.5:
			path = game.nav.find_path(Vector2i(int(floor(p.x)), int(floor(p.y))), Vector2i(int(floor(to.x)), int(floor(to.y))))
			m["path"] = path
			m["pi"] = 1
			m["pgx"] = to.x
			m["pgy"] = to.y
			m["repath"] = 1.5
		var pi := int(m.get("pi", 1))
		while pi < path.size() and p.distance_to(path[pi]) < 0.3:
			pi += 1
		m["pi"] = pi
		if pi < path.size():
			aim = path[pi]
	var dir := aim - p
	if dir.length() < 0.001:
		return p.distance_to(to) <= stop
	var step := dir.normalized() * minf(speed * delta, dir.length())
	var np := p + step if far else game.physics.move_circle(p, step, BODY_RADIUS)
	m["x"] = np.x
	m["y"] = np.y
	m["fx"] = dir.normalized().x
	m["fy"] = dir.normalized().y
	return np.distance_to(to) <= stop


func _free_spot_near(p: Vector2, r: float) -> Vector2:
	for i in 12:
		var q := p + Vector2.from_angle(_rng.randf() * TAU) * r
		var ok := game.physics.resolve(q, BODY_RADIUS)
		if ok.distance_to(q) < 0.05 and game.physics.line_of_sight(p, q):
			return q
	return game.physics.resolve(p + Vector2(0.6, 0.6), BODY_RADIUS)


## Protected people pull zombies and lose health while zombies maul them.
func _update_lures(delta: float) -> void:
	var lures: Dictionary = game.zombies.lures
	var dps := float(Data.bal("story.maul_dps", 0.06))
	var over_n := int(Data.bal("story.overrun_n", 2))
	for id: String in members.keys():
		var m: Dictionary = members[id]
		if not bool(m.get("protect", false)) or not bool(m.get("alive", false)) or bool(m.get("riding", false)):
			lures.erase(id)
			continue
		lures[id] = pos_of(m)
		var n := game.zombies.mauling(id)
		if n > 0:
			m["hp"] = maxf(float(m.get("hp", 1.0)) - dps * n * delta, 0.0)
		m["overrun_t"] = float(m.get("overrun_t", 0.0)) + delta if n >= over_n else 0.0
		if float(m["hp"]) <= 0.0:
			kill(id, false)


func _zombie_outfit(m: Dictionary) -> String:
	var look := str(m.get("look", ""))
	if look == "carnaval":
		var r := RandomNumberGenerator.new()
		r.seed = int(m.get("seed", 1))
		return Appearance.carnival_outfit(r)
	if Appearance.OUTFITS.has(look):
		return look
	var c := StoryData.cast(look)
	if c.is_empty():
		return ""
	# A named character keeps their own face and clothes when they turn.
	return str(c.get("zombie_outfit", Appearance.CAST_PREFIX + look))


# --- Looks and nodes ---------------------------------------------------------

## The appearance of person [param m]: a named character's look from
## story_cast.json, or a random living person of the crowd's kind.
static func look_for(m: Dictionary) -> Dictionary:
	var look := str(m.get("look", ""))
	var c := StoryData.cast(look)
	if not c.is_empty():
		return cast_look(c)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(m.get("seed", 1))
	var outfit := look
	if look == "carnaval":
		outfit = Appearance.carnival_outfit(rng)
	elif not Appearance.OUTFITS.has(look):
		outfit = ""
	return Appearance.random_zombie(rng, outfit, true)


## Appearance dictionary of cast definition [param c] ("look" in
## story_cast.json: sex, skin and hair colour indices, hair, beard and wear
## {slot: [garment, colour set]}).
static func cast_look(c: Dictionary) -> Dictionary:
	var l: Dictionary = c.get("look", {})
	var sex := str(l.get("sex", "m"))
	var a := Appearance.default_survivor(sex)
	a["skin"] = Appearance.SKIN_TONES[clampi(int(l.get("skin", 3)), 0, Appearance.SKIN_TONES.size() - 1)]
	a["hair"] = str(l.get("hair", a["hair"]))
	a["hair_color"] = Appearance.HAIR_COLORS[clampi(int(l.get("hair_color", 1)), 0, Appearance.HAIR_COLORS.size() - 1)]
	a["beard"] = str(l.get("beard", "none"))
	a["beard_color"] = a["hair_color"]
	var wear := {}
	var w: Dictionary = l.get("wear", {})
	for slot: String in w.keys():
		var e: Array = w[slot]
		wear[slot] = Wardrobe.entry(str(e[0]), int(e[1]) if e.size() > 1 else 0)
	a["wear"] = wear
	if l.has("gore"):
		a["gore"] = float(l["gore"])
	return a


func _update_nodes(delta: float, pp: Vector2) -> void:
	for id: String in members.keys():
		var m: Dictionary = members[id]
		var show := not bool(m.get("riding", false)) and pos_of(m).distance_to(pp) < VIEW_RANGE
		var node: StoryActorNode = _nodes.get(id)
		if show:
			if node == null:
				node = StoryActorNode.new()
				_parent.add_child(node)
				node.bind(m, look_for(m))
				_nodes[id] = node
			node.set_seen(game.player_can_see(pos_of(m)))
			node.update_visual(delta)
		elif node != null:
			_drop_node(id)
	for id: String in _nodes.keys():
		if not members.has(id):
			_drop_node(id)


func _drop_node(id: String) -> void:
	var node: StoryActorNode = _nodes.get(id)
	if node != null:
		node.queue_free()
	_nodes.erase(id)


## Brings followers along when the story moves the player to [param p].
func on_teleport(p: Vector2) -> void:
	for id: String in members.keys():
		var m: Dictionary = members[id]
		if str(m.get("mode", "")) == "follow" and bool(m.get("alive", false)):
			var q := _free_spot_near(p, 1.4)
			m["x"] = q.x
			m["y"] = q.y
			m.erase("path")


# --- Save ----------------------------------------------------------------------

func to_save() -> Dictionary:
	var out: Array = []
	for id: String in members.keys():
		var m: Dictionary = (members[id] as Dictionary).duplicate(true)
		for k in ["path", "pi", "pgx", "pgy", "repath", "wt", "wx", "wy"]:
			m.erase(k)
		out.append(m)
	return {"members": out, "next": _next}


func from_save(d: Dictionary) -> void:
	for id: String in _nodes.keys():
		_drop_node(id)
	members.clear()
	for m: Dictionary in d.get("members", []):
		members[str(m.get("id", ""))] = m.duplicate(true)
	_next = int(d.get("next", 1))
