class_name NpcSystem
extends Node
## Survivors who live in the two safe zones: a trader at the market, a
## medic in the headquarters, a quartermaster at the supply depot, a farmer
## at the camp fire and a commander by the flag. You can trade with each of
## them ([Trade]) and take one mission at a time ([NpcMissions]).
##
## The roster is global and depends only on the world seed (see
## [method roster]); it is saved with the session, not with the sectors.
## A survivor gets a spot the first time its home sector is loaded, next to
## its role's anchor (a building or a prop of that quadrant) and keeps it.
## Data: assets/data/npcs.json.
##
## Usage (done by [GameSession]):
## [codeblock]
## npcs = NpcSystem.new()
## add_child(npcs)
## npcs.setup(self, renderer.entities)
## npcs.npcs = NpcSystem.roster(world_seed)     # or from_save(...)
## [/codeblock]

## Survivors farther than this from the player have no visual node.
const VIEW_RANGE := 18.0
## Personal space: the player is pushed out of this radius.
const BODY_RADIUS := 0.35

var game: GameSession
## Survivor states (plain dictionaries, saved as JSON):
## [code]{id, zone, role, name, g ("f"|"m"), seed, home: [sx, sy],
## pos: [x, y] or [], stock: [items], restock: hours, mission: {},
## next_mission: hours, done: missions completed}[/code].
var npcs: Array = []
var _nodes: Dictionary = {}
var _parent: Node2D
var _slow_t := 0.0
var _last_btype := ""


func setup(g: GameSession, parent: Node2D) -> void:
	game = g
	_parent = parent


# --- Roster --------------------------------------------------------------------

## The survivors of a world with seed [param seed_v]: one per role in
## [code]role_order[/code] for each safe zone, with unique names.
static func roster(seed_v: int) -> Array:
	var cfg: Dictionary = Data.npcs
	var names: Dictionary = cfg.get("names", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("npcs:%d" % seed_v)
	var used := {}
	var out: Array = []
	for zi in SectorGen.SAFE_ZONE_BLOCKS.size():
		for role: String in cfg.get("role_order", []):
			var g := "f" if rng.randf() < 0.5 else "m"
			var first: Array = names.get(g, ["?"])
			var last: Array = names.get("last", ["?"])
			var name := ""
			for _i in 30:
				name = "%s %s" % [first[rng.randi() % first.size()], last[rng.randi() % last.size()]]
				if not used.has(name):
					break
			used[name] = true
			var q := quadrant_sector(zi, str((cfg["roles"][role] as Dictionary).get("quadrant", "market")))
			out.append({"id": "z%d_%s" % [zi, role], "zone": zi, "role": role, "name": name, "g": g,
				"seed": rng.randi(), "home": [q.x, q.y], "pos": [], "stock": [], "restock": -1.0,
				"mission": {}, "next_mission": 0.0, "done": 0})
	return out


## Sector of quadrant [param quadrant] ("hq", "depot", "camp", "market") of
## safe zone [param zone]; mirrors [method SafeZoneGen.build].
static func quadrant_sector(zone: int, quadrant: String) -> Vector2i:
	var block: Vector2i = SectorGen.SAFE_ZONE_BLOCKS[zone]
	var near_x := 1 if str(SectorGen.SAFE_ZONE_GATES[zone]) == "e" else 0
	var far_x := 1 - near_x
	match quadrant:
		"hq":
			return block + Vector2i(near_x, 0)
		"depot":
			return block + Vector2i(near_x, 1)
		"camp":
			return block + Vector2i(far_x, 0)
	return block + Vector2i(far_x, 1)


## World position of survivor [param n] (far away while it has no spot yet).
static func pos_of(n: Dictionary) -> Vector2:
	var p: Array = n.get("pos", [])
	if p.size() < 2:
		return Vector2(-1.0e6, -1.0e6)
	return Vector2(float(p[0]), float(p[1]))


## A living look for survivor [param n] from its seed and its role's outfit
## (an [constant Appearance.OUTFITS] key or {wear slot: [id, colour set]}).
static func appearance_for(n: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(n.get("seed", 1))
	var sex := "f" if str(n.get("g", "m")) == "f" else "m"
	var a := Appearance.default_survivor(sex)
	a["skin"] = Appearance.SKIN_TONES[rng.randi() % Appearance.SKIN_TONES.size()]
	var styles := ["long", "ponytail", "bob", "curly_medium", "bun", "long_wavy"] if sex == "f" \
		else ["short", "buzz", "bald", "curly", "fade_mid", "side_part"]
	a["hair"] = styles[rng.randi() % styles.size()]
	a["hair_color"] = Appearance.HAIR_COLORS[rng.randi() % 8]
	a["beard_color"] = a["hair_color"]
	var beards := ["none", "stubble", "short", "full", "goatee"]
	a["beard"] = beards[rng.randi() % beards.size()] if sex == "m" and rng.randf() < 0.5 else "none"
	var wear := {}
	for slot in Appearance.ZOMBIE_CLOTHES.keys():
		var ids: Array = Appearance.ZOMBIE_CLOTHES[slot]
		var gid: String = ids[rng.randi() % ids.size()]
		wear[slot] = Wardrobe.entry(gid, rng.randi() % maxi(Wardrobe.variants(gid).size(), 1))
	var outfit: Variant = (Data.npcs["roles"][str(n.get("role", ""))] as Dictionary).get("outfit", "")
	var over: Dictionary = {}
	if outfit is String and Appearance.OUTFITS.has(outfit):
		over = Appearance.OUTFITS[outfit]
	elif outfit is Dictionary:
		over = outfit
	for slot in over.keys():
		var o: Array = over[slot]
		wear[slot] = Wardrobe.entry(str(o[0]), int(o[1]))
	a["wear"] = wear
	return a


## Job title of [param n] in the current language ("Médica", "Trader"...).
static func role_name(n: Dictionary) -> String:
	return Data.t("npc_role_%s_%s" % [str(n.get("role", "")), str(n.get("g", "m"))])


# --- Save ----------------------------------------------------------------------

func to_save() -> Dictionary:
	return {"npcs": npcs.duplicate(true)}


## Restores survivors from [param d]; a save from before v0.5 (no
## survivors) gets the roster of [param seed_v].
func from_save(d: Dictionary, seed_v: int = 0) -> void:
	var arr: Array = d.get("npcs", [])
	npcs = arr.duplicate(true) if not arr.is_empty() else roster(seed_v)


# --- World ---------------------------------------------------------------------

## Called by the sector streamer after sector [param k] is inserted.
func on_sector_loaded(k: Vector2i) -> void:
	for n: Dictionary in npcs:
		if (n["pos"] as Array).is_empty() and _home(n) == k:
			_place(n)


static func _home(n: Dictionary) -> Vector2i:
	var h: Array = n.get("home", [0, 0])
	return Vector2i(int(h[0]), int(h[1]))


## Gives survivor [param n] a spot next to its role's anchor in its home sector.
func _place(n: Dictionary) -> void:
	var w := game.world
	var k := _home(n)
	var rect := Rect2i(k * WorldData.SECTOR, Vector2i(WorldData.SECTOR, WorldData.SECTOR))
	var anchor: Dictionary = (Data.npcs["roles"][str(n["role"])] as Dictionary).get("anchor", {})
	var target := rect.get_center()
	var bid := 0
	if anchor.has("building"):
		for b: Dictionary in w.buildings:
			var r: Array = b["rect"]
			var br := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
			if str(b["type"]) == str(anchor["building"]) and rect.has_point(br.get_center()):
				target = br.get_center()
				bid = int(b["id"])
				break
	elif anchor.has("prop"):
		var best := INF
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				for oid in w.obj_at.get(w.idx(x, y), []):
					var o: Dictionary = w.objects[oid]
					if str(o.get("type", "")) != str(anchor["prop"]) or int(o["x"]) != x or int(o["y"]) != y:
						continue
					var d := Vector2(x, y).distance_to(Vector2(rect.get_center()))
					if d < best:
						best = d
						target = Vector2i(x, y + int(o.get("fh", 1)))
	var spot := _free_spot(target, bid, 10)
	n["pos"] = [spot.x + 0.5, spot.y + 0.5]


## Nearest free tile to [param c] (inside building [param bid] when not 0).
## Prefers open tiles, with no wall on any side, so the survivor is not
## hidden behind a wall; falls back to any walkable tile.
func _free_spot(c: Vector2i, bid: int, radius: int) -> Vector2i:
	for need_open: bool in [true, false]:
		for r in radius + 1:
			for dy in range(-r, r + 1):
				for dx in range(-r, r + 1):
					if maxi(absi(dx), absi(dy)) != r:
						continue
					var t := c + Vector2i(dx, dy)
					if _spot_ok(t, bid, need_open):
						return t
	return c


func _spot_ok(t: Vector2i, bid: int, need_open: bool) -> bool:
	var w := game.world
	if not w.walkable(t.x, t.y) or (bid != 0 and w.building_at(t.x, t.y) != bid):
		return false
	if _taken(Vector2(t) + Vector2(0.5, 0.5)):
		return false
	if need_open:
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not w.can_step(t.x, t.y, d.x, d.y):
				return false
		# Props on the tile or in front of it (south/east, drawn later)
		# would cover the survivor.
		for d: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			if not (w.obj_at.get(w.idx(t.x + d.x, t.y + d.y), []) as Array).is_empty():
				return false
	return true


func _taken(p: Vector2) -> bool:
	for n: Dictionary in npcs:
		if pos_of(n).distance_to(p) < 0.9:
			return true
	return false


## Placed survivors within [param r] tiles of [param p], nearest first.
func near(p: Vector2, r: float) -> Array:
	var out: Array = []
	for n: Dictionary in npcs:
		if pos_of(n).distance_to(p) <= r:
			out.append(n)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return pos_of(a).distance_to(p) < pos_of(b).distance_to(p))
	return out


## Survivor with id [param id], or an empty dictionary.
func get_npc(id: String) -> Dictionary:
	for n: Dictionary in npcs:
		if str(n["id"]) == id:
			return n
	return {}


## [param p] moved out of every survivor's personal space.
func push_out(p: Vector2, radius: float) -> Vector2:
	var out := p
	for n: Dictionary in near(p, radius + BODY_RADIUS):
		var np := pos_of(n)
		var d := out - np
		var dist := d.length()
		var min_d := radius + BODY_RADIUS
		if dist < min_d:
			var dir := d / dist if dist > 0.001 else Vector2(0, 1)
			out = np + dir * min_d
	return out


func update(delta: float) -> void:
	_slow_t -= delta
	if _slow_t <= 0.0:
		_slow_t = 0.5
		_tick_slow()
	var pp := game.player.world_pos
	for n: Dictionary in npcs:
		var id := str(n["id"])
		var p := pos_of(n)
		var show := p.distance_to(pp) < VIEW_RANGE and game.world.is_sector_loaded(_home(n))
		var node: NpcNode = _nodes.get(id)
		if show:
			if node == null:
				node = NpcNode.new()
				_parent.add_child(node)
				node.bind(n)
				_nodes[id] = node
			node.set_seen(game.player_can_see(p))
			node.update_visual(delta, pp)
		elif node != null:
			node.queue_free()
			_nodes.erase(id)


func _tick_slow() -> void:
	var w := game.world
	for n: Dictionary in npcs:
		if (n["pos"] as Array).is_empty() and w.is_sector_loaded(_home(n)):
			_place(n)
	# Visit missions: entering a building of the asked type counts.
	var pt := game.player.tile()
	var bid := w.building_at(pt.x, pt.y)
	var bt := str(w.building_info(bid).get("type", "")) if bid != 0 else ""
	if bt != "" and bt != _last_btype:
		for n: Dictionary in npcs:
			if NpcMissions.note_building(n["mission"], bt):
				game.message(Data.t("msg_npc_visit_done", [str(n["name"])]), "info")
	_last_btype = bt


# --- Trade ---------------------------------------------------------------------

func _roll(table: String, salt: int) -> Array:
	var now := game.clock.hours
	var out := game.loot.roll_table(table, salt, now)
	for it: Dictionary in out:
		if it.has("age"):
			it["age"] = 0.0
			it["ts"] = now
	return out


## Fills survivor [param n]'s stock again when it is due (every
## [code]restock_hours[/code]); keeps at most [code]stock_cap[/code] stacks.
func ensure_stock(n: Dictionary) -> void:
	var now := game.clock.hours
	if float(n.get("restock", -1.0)) >= 0.0 and now < float(n["restock"]):
		return
	var cfg: Dictionary = Data.npcs["trade"]
	var stock: Array = n["stock"]
	var inv := Inventory.new(stock, 1.0e9)
	var rolls := int(cfg.get("stock_rolls", 2))
	var salt := hash(str(n["id"])) + int(now) * 7
	var i := 0
	for table: String in (Data.npcs["roles"][str(n["role"])] as Dictionary).get("stock", []):
		for _r in rolls:
			for it: Dictionary in _roll(table, salt + i):
				inv.add(it)
			i += 1
	var cap := int(cfg.get("stock_cap", 28))
	while stock.size() > cap:
		stock.remove_at(0)
	n["restock"] = now + float(cfg.get("restock_hours", 72))


## The player's items a survivor would trade for (carried, not equipped).
func player_goods() -> Array:
	var out: Array = []
	for inv in game.survivor.inventories():
		for it: Dictionary in (inv as Inventory).items:
			if Trade.tradable(it):
				out.append(it)
	return out


func _list_holding(it: Dictionary) -> Variant:
	for inv in game.survivor.inventories():
		for x: Dictionary in (inv as Inventory).items:
			if is_same(x, it):
				return (inv as Inventory).items
	return null


## Swaps [param give] (player's lines) for [param take] (lines of
## [param n]'s stock). False, changing nothing, when it is not fair or an
## item is no longer there.
func trade(n: Dictionary, give: Array, take: Array) -> bool:
	if not Trade.is_fair(give, take):
		return false
	for l: Dictionary in give:
		if _list_holding(l["it"]) == null or int(l["n"]) > int((l["it"] as Dictionary).get("n", 1)):
			return false
	for l: Dictionary in take:
		if not (n["stock"] as Array).any(func(x: Dictionary) -> bool: return is_same(x, l["it"])):
			return false
		if int(l["n"]) > int((l["it"] as Dictionary).get("n", 1)):
			return false
	var got: Array = []
	for l: Dictionary in take:
		got.append(Trade.take_units(n["stock"], l["it"], int(l["n"])))
	var stock := Inventory.new(n["stock"], 1.0e9)
	for l: Dictionary in give:
		stock.add(Trade.take_units(_list_holding(l["it"]), l["it"], int(l["n"])))
	for it: Dictionary in got:
		_hand_over(it)
	game.survivor.stats["trades"] = int(game.survivor.stats.get("trades", 0)) + 1
	Audio.play_ui("ui_click")
	return true


func _hand_over(it: Dictionary) -> void:
	if game.survivor.give(it):
		return
	var pt := game.player.tile()
	game.world.drop_item(pt.x, pt.y, it)
	game.renderer.refresh_tile(pt)
	game.message(Data.t("msg_dropped_heavy"), "info")


# --- Missions ------------------------------------------------------------------

## Offers survivor [param n] a new mission when it has none and its rest
## time since the last one is over.
func ensure_mission(n: Dictionary) -> void:
	if not (n["mission"] as Dictionary).is_empty() or game.clock.hours < float(n.get("next_mission", 0.0)):
		return
	var role: Dictionary = Data.npcs["roles"][str(n["role"])]
	var tpls: Array = role.get("missions", [])
	if tpls.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s:%d:%d" % [str(n["id"]), int(n.get("done", 0)), game.world_seed])
	var t: Dictionary = tpls[rng.randi() % tpls.size()]
	n["mission"] = NpcMissions.make(t, role.get("rewards", []), rng, _roll, hash(str(n["id"])) % 100000 + int(n.get("done", 0)) * 101)


## What mission progress is measured against right now.
func mission_state(n: Dictionary) -> Dictionary:
	var m: Dictionary = n["mission"]
	var count := game.survivor.count_item(str(m["id"]), true) if str(m.get("type", "")) == "fetch" else 0
	return {"kills": int(game.survivor.stats.get("kills", 0)), "count": count}


func accept_mission(n: Dictionary) -> void:
	NpcMissions.accept(n["mission"], mission_state(n))
	game.message(Data.t("msg_npc_mission_taken", [NpcMissions.describe(n["mission"])]), "info")


func abandon_mission(n: Dictionary) -> void:
	(n["mission"] as Dictionary)["accepted"] = false
	(n["mission"] as Dictionary)["visited"] = false


## Hands in survivor [param n]'s mission: takes the fetched items, gives the
## reward. False when it is not done yet.
func complete_mission(n: Dictionary) -> bool:
	var m: Dictionary = n["mission"]
	if not NpcMissions.is_done(m, mission_state(n)):
		return false
	if str(m["type"]) == "fetch":
		game.survivor.consume(str(m["id"]), int(m["n"]), true)
	for it: Dictionary in m.get("reward", []):
		_hand_over(it.duplicate(true))
	n["done"] = int(n.get("done", 0)) + 1
	n["mission"] = {}
	n["next_mission"] = game.clock.hours + float(Data.npcs["missions"].get("cooldown_hours", 12))
	game.survivor.stats["missions"] = int(game.survivor.stats.get("missions", 0)) + 1
	game.message(Data.t("msg_npc_mission_done", [str(n["name"])]), "info")
	Audio.play_ui("ui_open")
	return true
