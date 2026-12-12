class_name BrRegions
extends RefCounted
## Brazilian neighbourhoods ("bairros") and beach promenades ("orlas"): a few
## regions of the map where [SectorGen] builds a favela with alleys and
## rooftop lajes, a surface metro line, a street market, padarias and
## botecos, a carnival street and the beach. Every other sector keeps the
## district it always had (see [method SectorGen.district]).
##
## A bairro is a block of [constant SIZE] x [constant SIZE] sectors: one row
## of favela, one row crossed by the metro line (station in the middle) and
## one commercial row (comércio, feira and carnaval, in a shuffled order).
## The first bairro sits right south of the starting town; the others are
## scattered over the built-up parts of the map, at most one per
## [constant GRID] x [constant GRID] block of sectors. Two orlas run along the
## west and east coasts, past the safe zones.
##
## Pure and static: the same seed always gives the same regions.

## Roles a bairro sector can have (also its district name).
const BAIRRO_ROLES := ["favela", "metro", "comercio", "feira", "carnaval"]
## District name of a beach-promenade sector.
const ORLA := "orla"
## Width and height of a bairro, in sectors.
const SIZE := 3
## Top-left sector of the first bairro (just south of the starting town,
## clear of the hospitals and of the military grid).
const FIRST := Vector2i(129, 130)
## Other bairros: one candidate per GRID x GRID block of sectors.
const GRID := 18
## Chance that a candidate block holds a bairro.
const CHANCE := 0.6
## Minimum built-up value at the centre of a bairro (see
## [method SectorGen.urban_value]); towns and cities only.
const MIN_URBAN := 0.56
## Beach promenades: [side ("w" or "e"), first sector row, last sector row].
const ORLAS := [["w", 118, 137], ["e", 118, 137]]
## Fictional names for the bairros (the first one is always the first name).
const NAMES := ["Morro da Aurora", "Vila Esperança", "Morro do Farol", "Jardim Primavera", "Morro São Jorge",
	"Vila Boa Vista", "Parque das Palmeiras", "Morro do Cruzeiro", "Vila Operária", "Morro da Saudade",
	"Jardim das Acácias", "Vila do Sossego", "Morro do Sabiá", "Vila Nova Aurora", "Morro das Pedras",
	"Jardim Bela Vista"]
## Fictional names of the two beaches (west, east).
const ORLA_NAMES := ["Praia da Aurora", "Praia do Farol"]


## Top-left sector of the bairro containing [param k], or (-1, -1).
static func bairro_origin(k: Vector2i, seed_v: int) -> Vector2i:
	if _inside(k, FIRST):
		return FIRST
	var o := _candidate(Vector2i(floori(k.x / float(GRID)), floori(k.y / float(GRID))), seed_v)
	if o.x >= 0 and _inside(k, o):
		return o
	return Vector2i(-1, -1)


## Role of sector [param k] when it lies in a bairro (one of
## [constant BAIRRO_ROLES]), [constant ORLA] on a beach promenade, or "".
static func role_at(k: Vector2i, seed_v: int) -> String:
	if is_orla(k):
		return ORLA
	var o := bairro_origin(k, seed_v)
	if o.x < 0:
		return ""
	return bairro_roles(o, seed_v)[k.y - o.y][k.x - o.x]


## The roles of the bairro at [param origin], as rows (north to south) of
## [constant SIZE] roles (west to east).
static func bairro_roles(origin: Vector2i, seed_v: int) -> Array:
	var shop_row: Array = ["comercio", "carnaval", "feira"]
	var favela_north := false
	if origin != FIRST:
		var h := _hash(origin, seed_v + 401)
		favela_north = h % 2 == 0
		var perms := [["comercio", "carnaval", "feira"], ["feira", "comercio", "carnaval"], ["carnaval", "feira", "comercio"],
			["comercio", "feira", "carnaval"], ["feira", "carnaval", "comercio"], ["carnaval", "comercio", "feira"]]
		shop_row = perms[(h / 2) % perms.size()]
	var favela_row: Array = ["favela", "favela", "favela"]
	var metro_row: Array = ["metro", "metro", "metro"]
	return [favela_row, metro_row, shop_row] if favela_north else [shop_row, metro_row, favela_row]


## Name of the bairro at [param origin] (fictional).
static func bairro_name(origin: Vector2i, seed_v: int) -> String:
	if origin == FIRST:
		return NAMES[0]
	return NAMES[1 + _hash(origin, seed_v + 409) % (NAMES.size() - 1)]


## True when sector [param k] is part of a beach promenade.
static func is_orla(k: Vector2i) -> bool:
	return orla_index(k) >= 0


## Index in [constant ORLAS] of the promenade covering sector [param k], or -1.
static func orla_index(k: Vector2i) -> int:
	var last := WorldData.SECTORS - 1
	for i in ORLAS.size():
		var o: Array = ORLAS[i]
		if k.y < int(o[1]) or k.y > int(o[2]):
			continue
		var ring := k.x if str(o[0]) == "w" else last - k.x
		if ring >= 1 and ring < SectorGen.COAST:
			return i
	return -1


## Every bairro origin of the map (for the map window), the first one first.
static func all_bairros(seed_v: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = [FIRST]
	var blocks := ceili(WorldData.SECTORS / float(GRID))
	for by in blocks:
		for bx in blocks:
			var o := _candidate(Vector2i(bx, by), seed_v)
			if o.x >= 0:
				out.append(o)
	return out


## World tile at the centre of the bairro at [param origin].
static func bairro_center(origin: Vector2i) -> Vector2:
	return Vector2((origin.x + SIZE * 0.5) * SectorGen.S, (origin.y + SIZE * 0.5) * SectorGen.S)


## World tile on the middle of beach promenade [param i] (on the calçadão).
static func orla_center(i: int) -> Vector2:
	var o: Array = ORLAS[i]
	var y := (int(o[1]) + int(o[2]) + 1) * 0.5 * SectorGen.S
	var d := float(BrGen.CALCADAO_FROM + 3)
	var x := d if str(o[0]) == "w" else WorldData.SIZE - 1 - d
	return Vector2(x, y)


# --- Placement ---------------------------------------------------------------

## The bairro of candidate block [param b] (its top-left sector), or (-1, -1)
## when the block has none.
static func _candidate(b: Vector2i, seed_v: int) -> Vector2i:
	if b.x < 0 or b.y < 0:
		return Vector2i(-1, -1)
	if _h01(b, seed_v + 397) >= CHANCE:
		return Vector2i(-1, -1)
	var span := GRID - SIZE - 1
	var o := Vector2i(b.x * GRID + 1 + _hash(b, seed_v + 389) % span, b.y * GRID + 1 + _hash(b, seed_v + 383) % span)
	if o.x + SIZE > WorldData.SECTORS or o.y + SIZE > WorldData.SECTORS:
		return Vector2i(-1, -1)
	# Not over (or next to) the first bairro, the town, the coast, a safe zone,
	# a fixed hospital or a military base.
	if Rect2i(o - Vector2i.ONE, Vector2i(SIZE + 2, SIZE + 2)).intersects(Rect2i(FIRST - Vector2i.ONE, Vector2i(SIZE + 2, SIZE + 2))):
		return Vector2i(-1, -1)
	for y in range(o.y - 1, o.y + SIZE + 1):
		for x in range(o.x - 1, o.x + SIZE + 1):
			var k := Vector2i(x, y)
			if SectorGen.edge_ring(k) <= SectorGen.COAST or SectorGen.safe_zone_index(k) >= 0 or SectorGen.is_town(k):
				return Vector2i(-1, -1)
	for y in range(o.y, o.y + SIZE):
		for x in range(o.x, o.x + SIZE):
			var k2 := Vector2i(x, y)
			if k2 == Vector2i(130, 128) or k2 == Vector2i(126, 129) or SectorGen.is_military(k2, seed_v):
				return Vector2i(-1, -1)
	if SectorGen.urban_value(o + Vector2i.ONE, seed_v) < MIN_URBAN:
		return Vector2i(-1, -1)
	return o


static func _inside(k: Vector2i, o: Vector2i) -> bool:
	return k.x >= o.x and k.y >= o.y and k.x < o.x + SIZE and k.y < o.y + SIZE


static func _hash(v: Vector2i, salt: int) -> int:
	return hash(Vector3i(v.x, v.y, salt)) & 0x7FFFFFFF


static func _h01(v: Vector2i, salt: int) -> float:
	return float(hash(Vector3i(v.x, v.y, salt)) & 0xFFFFFF) / 16777215.0
