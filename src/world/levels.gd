class_name Levels
extends RefCounted
## Upper floors and basements of buildings.
##
## A building on the street can have floors above it (1, 2...) and a
## basement (-1). Each of those levels is built in its own sector of the
## "pocket" area, a band of sectors south of the map that cannot be reached
## on foot (rows from [code]pocket.row0[/code] in levels.json, every
## [code]spacing[/code]-th sector so two levels are never loaded together).
## The level is a copy of the building's footprint at the same size, so the
## stairs sit at the same place on every level; taking the stairs moves the
## player between the two. Everything else (streaming, saving, zombies,
## loot, lighting) treats a level like any other sector.
##
## Stairs: the stair hall of a building is a 4 x 5 block
## ([method hall_rect]) around a 2 x 3 core at [code]stair[/code]: two 1 x 2
## stair props side by side (spot 0 on the left, spot 1 on the right) with
## their landings in front of them. Level L and L + 1 are linked by the
## stairs at spot [method link_spot] (L): up on level L, down on level L + 1.
## The spots alternate, so a middle floor has its way up and its way down
## side by side.


static func _cfg() -> Dictionary:
	return Data.levels.get("pocket", {})


## First sector row of the pocket area.
static func row0() -> int:
	return int(_cfg().get("row0", 260))


## Sector key of pocket slot [param slot].
static func slot_key(slot: int) -> Vector2i:
	var sp := int(_cfg().get("spacing", 2))
	var cols := int(_cfg().get("columns", 128))
	return Vector2i(1 + sp * (slot % cols), row0() + sp * (slot / cols))


## Slot of pocket sector [param k], or -1 when [param k] is not a slot.
static func slot_of(k: Vector2i) -> int:
	var sp := int(_cfg().get("spacing", 2))
	var cols := int(_cfg().get("columns", 128))
	if k.y < row0() or k.x < 1 or (k.x - 1) % sp != 0 or (k.y - row0()) % sp != 0:
		return -1
	var col := (k.x - 1) / sp
	if col >= cols:
		return -1
	return (k.y - row0()) / sp * cols + col


## True for sectors of the pocket area (slots and the gaps between them).
static func is_pocket_key(k: Vector2i) -> bool:
	return k.y >= row0()


## True when tile (x, y) lies in the pocket area.
static func is_pocket_tile(x: int, y: int) -> bool:
	return (y >> WorldData.SECTOR_SHIFT) >= row0()


## Rect of a level of size [param size] in pocket slot [param slot]:
## centred in the slot's sector.
static func pocket_rect(slot: int, size: Vector2i) -> Rect2i:
	var o := WorldData.sector_rect(slot_key(slot)).position
	return Rect2i(o + (Vector2i(WorldData.SECTOR, WorldData.SECTOR) - size) / 2, size)


## Floors above and basement for a new building of [param btype]:
## [code]{"floors": n, "basement": bool}[/code].
static func plan(btype: String, rng: RandomNumberGenerator) -> Dictionary:
	var t: Dictionary = (Data.levels.get("types", {}) as Dictionary).get(btype, {})
	var out := {"floors": 0, "basement": false}
	if t.is_empty():
		return out
	if rng.randf() < float(t.get("up_chance", 0.0)):
		var up: Array = t.get("up", [0, 0])
		out["floors"] = rng.randi_range(int(up[0]), int(up[1]))
	out["basement"] = rng.randf() < float(t.get("basement_chance", 0.0))
	return out


## Spot (0 left, 1 right) of the stairs between level [param level] and the
## one above it.
static func link_spot(level: int) -> int:
	return posmod(level, 2)


## Stairs found on [param level] of a building with [param floors] floors
## above the street and a basement when [param basement]:
## [code]{"up": spot or -1, "down": spot or -1}[/code].
static func stairs_on(level: int, floors: int, basement: bool) -> Dictionary:
	var bottom := -1 if basement else 0
	return {"up": link_spot(level) if level < floors else -1,
		"down": link_spot(level - 1) if level > bottom else -1}


## The stair hall around the stair core at [param spot]: the two stair
## props (spot, spot + 1) x (y, y + 1), their landings on row y + 2, and a
## ring of floor around them.
static func hall_rect(spot: Vector2i) -> Rect2i:
	return Rect2i(spot.x - 1, spot.y - 1, 4, 5)


## Landing tile in front of stair spot [param s] of a stair core at
## [param spot].
static func landing(spot: Vector2i, s: int) -> Vector2i:
	return spot + Vector2i(s, 2)


## Short name of [param level]: "Térreo", "1º andar", "Porão".
static func level_name(level: int) -> String:
	if level < 0:
		return Data.t("level_basement")
	if level == 0:
		return Data.t("level_ground")
	return Data.t("level_floor", [level])
