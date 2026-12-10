class_name Stairs
extends RefCounted
## Going up and down the stairs of a building (see [Levels]): what a stairs
## object leads to, the interaction it offers, and moving the player there.
## A level is generated the first time someone climbs to it.

const PROPS := ["stairs_up", "stairs_down"]

var game: GameSession


func _init(g: GameSession) -> void:
	game = g


static func is_stairs(prop: String) -> bool:
	return prop in PROPS


## Where stairs object [param o] leads:
## [code]{"base": building id on the street, "level": target level,
## "spot": stair spot}[/code], or {} when it leads nowhere.
func destination(o: Dictionary) -> Dictionary:
	var w := game.world
	var bid := w.building_at(int(o["x"]), int(o["y"]))
	var info := w.building_info(bid)
	if info.is_empty() or not info.has("stair"):
		return {}
	var base := int(info.get("base", bid))
	var level := int(info.get("level", 0))
	var up := str(o.get("type", "")) == "stairs_up"
	var to := level + (1 if up else -1)
	var ground := w.building_info(base)
	if to > int(ground.get("floors", 0)) or (to < 0 and not bool(ground.get("basement", false))):
		return {}
	return {"base": base, "level": to, "spot": Levels.link_spot(level if up else to)}


## Tile of the stair core of [param level] of building [param base] (the
## level gets a pocket slot when it has none yet).
func core(base: int, level: int) -> Vector2i:
	var w := game.world
	var ground := w.building_info(base)
	var r: Array = ground["rect"]
	var st: Array = ground["stair"]
	var origin := Vector2i(int(r[0]), int(r[1]))
	if level != 0:
		origin = Levels.pocket_rect(w.pocket_for(base, level), Vector2i(int(r[2]), int(r[3]))).position
	return origin + Vector2i(int(st[0]), int(st[1]))


## Interaction entries for stairs object [param oid].
func options(oid: int) -> Array:
	var o: Dictionary = game.world.objects.get(oid, {})
	var d := destination(o)
	if d.is_empty():
		return []
	var key := "act_stairs_up" if str(o["type"]) == "stairs_up" else "act_stairs_down"
	return [{"label": Data.t(key, [Levels.level_name(int(d["level"])).to_lower()]), "fn": func() -> void: travel(oid)}]


## Takes stairs object [param oid]: the player appears on the landing of the
## matching stairs of the other level. False when it leads nowhere or the
## player is driving.
func travel(oid: int) -> bool:
	if game.vehicles != null and not game.vehicles.driving.is_empty():
		return false
	var o: Dictionary = game.world.objects.get(oid, {})
	var d := destination(o)
	if d.is_empty():
		return false
	var land := Levels.landing(core(int(d["base"]), int(d["level"])), int(d["spot"]))
	var to := Vector2(land) + Vector2(0.5, 0.55)
	game.player.world_pos = to
	game.player.sync()
	game.streamer.ensure_around(to)
	game.snap_camera()
	Audio.play_at("footstep_wood_%d" % (randi() % 3 + 1), to)
	game.message(Data.t("msg_level", [Levels.level_name(int(d["level"])).to_lower()]), "dim")
	return true
