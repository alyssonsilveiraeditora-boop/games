class_name Respawn
extends RefCounted
## What happens when the survivor dies, from the "death_mode" world option
## chosen on the new game screen (choices in modes.json "death_modes"):
##
## - [code]permadeath[/code]: the run ends and the save is deleted (default,
##   and what saves from before this option get).
## - [code]keep[/code]: respawn with everything carried.
## - [code]drop[/code]: respawn with nothing; everything carried stays on the
##   ground where the survivor died, marked on the map.
## - [code]lose[/code]: respawn with nothing; the inventory is gone.
##
## The respawn point is the last bed slept in (like setting a spawn point by
## sleeping), or the world spawn when there is none or it was destroyed.
## Skills and known recipes are kept in every mode.

const MODES := ["permadeath", "keep", "drop", "lose"]
## Props that set the respawn point when slept in (not sofas).
## "hammock_placed": a hammock the player set up (v0.9, BrItems.HAMMOCK_PROP).
const BEDS := ["bed_single", "bed_double", "bed_bunk", "hospital_bed", "bed_built", "cot", "bedroll",
	"hammock_placed"]


static func _b(key: String, def: float) -> float:
	return float(Data.bal("respawn." + key, def))


## Death mode of world [param options]; unknown or missing values mean
## permadeath.
static func mode_of(options: Dictionary) -> String:
	var m := str(options.get("death_mode", "permadeath"))
	return m if m in MODES else "permadeath"


## True when dying brings the survivor back instead of ending the run.
static func enabled(options: Dictionary) -> bool:
	return mode_of(options) != "permadeath"


static func is_bed(prop: String) -> bool:
	return prop in BEDS


## Makes bed object [param oid] the respawn point. Returns true when the
## point changed (another bed than before).
static func set_bed(game: GameSession, oid: int) -> bool:
	var o: Dictionary = game.world.objects.get(oid, {})
	if o.is_empty() or not is_bed(str(o.get("type", ""))):
		return false
	var s := game.survivor
	var mp := game.map_pos()
	var bed := {"x": int(o["x"]), "y": int(o["y"]), "type": str(o["type"]),
		"map": [snappedf(mp.x, 0.1), snappedf(mp.y, 0.1)]}
	var changed: bool = int(s.spawn_bed.get("x", -1)) != int(bed["x"]) or int(s.spawn_bed.get("y", -1)) != int(bed["y"])
	s.spawn_bed = bed
	return changed


## Takes everything the survivor carries (worn, held and in the main
## inventory; a worn bag keeps its contents inside it) and returns it.
static func strip(s: Survivor) -> Array:
	var out: Array = []
	for slot: String in s.equip.keys():
		var it: Dictionary = s.equip[slot]
		if not it.is_empty():
			out.append(it)
			s.equip[slot] = {}
	out.append_array(s.main.items)
	s.main.items.clear()
	return out


## Applies the death mode to the inventory at the moment of death, on tile
## [param tile] (map position [param map_p]). Returns how many items were
## taken from the survivor.
static func on_death(game: GameSession, tile: Vector2i, map_p: Vector2) -> int:
	var mode := mode_of(game.options)
	var s := game.survivor
	if mode == "keep" or mode == "permadeath":
		return 0
	var items := strip(s)
	s.death_spot = {}
	if mode == "drop" and not items.is_empty():
		for it: Dictionary in items:
			game.world.drop_item(tile.x, tile.y, it)
		if game.renderer != null:
			game.renderer.refresh_tile(tile)
		s.death_spot = {"x": tile.x, "y": tile.y, "map": [snappedf(map_p.x, 0.1), snappedf(map_p.y, 0.1)]}
	return items.size()


## Restores health and needs for a respawn.
static func revive(s: Survivor) -> void:
	s.body.reset()
	s.survival.reset_needs(_b("hunger", 20.0), _b("thirst", 20.0))


## True when a bed prop covers tile [param t].
static func bed_at(w: WorldData, t: Vector2i) -> bool:
	if not w.in_bounds(t.x, t.y):
		return false
	for oid: Variant in w.obj_at.get(w.idx(t.x, t.y), []):
		var o: Dictionary = w.objects.get(int(oid), {})
		if is_bed(str(o.get("type", ""))):
			return true
	return false


## A free spot right beside the bed on tile [param t] (same room: no wall in
## between), or Vector2.INF when it is boxed in.
static func beside(game: GameSession, t: Vector2i) -> Vector2:
	var w := game.world
	var home := w.building_at(t.x, t.y)
	# Step, and the wall edge crossed by that step (side, tile).
	var steps := [
		[Vector2i(0, 1), WorldData.Side.N, t + Vector2i(0, 1)],
		[Vector2i(1, 0), WorldData.Side.W, t + Vector2i(1, 0)],
		[Vector2i(0, -1), WorldData.Side.N, t],
		[Vector2i(-1, 0), WorldData.Side.W, t],
	]
	for st: Array in steps:
		var c: Vector2i = t + (st[0] as Vector2i)
		var e: Vector2i = st[2]
		if not w.in_bounds(c.x, c.y) or w.edge_blocks_move(int(st[1]), e.x, e.y):
			continue
		var p := _free(game, c, home)
		if p != Vector2.INF:
			return p
	# A double bed or a cramped corner: two tiles out, same building.
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			var c2 := t + Vector2i(dx, dy)
			if (dx == 0 and dy == 0) or not w.in_bounds(c2.x, c2.y):
				continue
			var p2 := _free(game, c2, home)
			if p2 != Vector2.INF:
				return p2
	return Vector2.INF


static func _free(game: GameSession, c: Vector2i, home: int) -> Vector2:
	var w := game.world
	if w.solid_at(c.x, c.y) != 0 or w.floor_blocks(c.x, c.y) or w.building_at(c.x, c.y) != home:
		return Vector2.INF
	var p := Vector2(c) + Vector2(0.5, 0.5)
	var r := game.physics.resolve(p, Player.RADIUS)
	return r if r.distance_to(p) < 0.3 else Vector2.INF


## Where to respawn: {"pos": Vector2, "bed": bool, "lost_bed": bool}.
## "lost_bed" is true when a bed was set but is gone or boxed in; the
## respawn point then falls back to the world spawn and is cleared.
static func find_spawn(game: GameSession) -> Dictionary:
	var s := game.survivor
	var lost := false
	if not s.spawn_bed.is_empty():
		var t := Vector2i(int(s.spawn_bed.get("x", 0)), int(s.spawn_bed.get("y", 0)))
		if game.streamer != null:
			game.streamer.ensure_around(Vector2(t) + Vector2(0.5, 0.5))
		if bed_at(game.world, t):
			var p := beside(game, t)
			if p != Vector2.INF:
				return {"pos": p, "bed": true, "lost_bed": false}
		s.spawn_bed = {}
		lost = true
	var sp: Vector2 = game.world.spawn_point
	if game.streamer != null:
		game.streamer.ensure_around(sp)
	return {"pos": game.physics.resolve(sp, Player.RADIUS), "bed": false, "lost_bed": lost}
