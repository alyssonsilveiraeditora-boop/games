class_name BrGen
extends RefCounted
## Builds one sector of a Brazilian region (see [BrRegions]): favela alleys
## and houses, the surface metro (tracks, a station, stopped trains), a
## commercial street of padarias and botecos, a street market (feira), a
## carnival street and the beach promenade (orla). [SectorGen] calls it only
## for sectors whose district is a region role; every other sector is built
## as before.
##
## Usage (inside [SectorGen]): [code]_br = BrGen.new(self); _br.build()[/code],
## then [method after_roads] once the boundary roads are paved and
## [method finish] at the very end.

# --- Orla (in tiles from the world edge, west or east coast) ----------------
## Base distance of the orla shoreline from the world edge.
const SHORE := 100.0
## How far the orla shoreline wanders (tiles, total).
const SHORE_WOBBLE := 10.0
## First tile of the calçadão (the black-and-white promenade).
const CALCADAO_FROM := 124
## Width of the calçadão.
const CALCADAO_W := 7
## Width of the beach avenue (asphalt) after the calçadão.
const AVENIDA_W := 6
## Width of the sidewalk on the city side of the avenue.
const WALK_W := 2
## Last tile (exclusive) of the strip of buildings facing the sea.
const LOTS_TO := 186
## Tiles over which the orla shoreline blends into the normal coast at both
## ends of a promenade.
const ORLA_BLEND := 64.0

# --- Metro (sector-local rows and columns) ----------------------------------
## Rows of the two rails (track A, track B).
const TRACK_ROWS := [30, 33]
## Fenced rail corridor: rows [x, y).
const CORRIDOR := Vector2i(28, 36)
## North and south platforms of a station: rows [x, y).
const PLATFORM_N := Vector2i(26, 29)
const PLATFORM_S := Vector2i(35, 38)
## Columns [x, y) of the station platforms.
const PLATFORM_X := Vector2i(10, 54)
## Station halls (north and south), rows [x, y) and columns [x, y).
const HALL_N := Rect2i(24, 18, 16, 8)
const HALL_S := Rect2i(24, 38, 16, 8)
## Length of one metro car (tiles) and the gap between cars.
const CAR_LEN := 14
const CAR_GAP := 1
## Chance of a road works spot (drums and a barrier) on a busy street sector.
const WORKS_CHANCE := 0.35
## The trio eletrico model, parked on the carnival avenue.
const TRIO := "trio_eletrico"
## Tiles between the trio's axis and the centre of any other vehicle placed
## on the avenue (a car's half length, the trio's half width and a gap).
const TRIO_MARGIN := 4.5

# --- Lots ---------------------------------------------------------------------
## Buildings of a commercial street in a bairro ([type, weight, ...]).
const PICKS_RUA := ["padaria", 5, "boteco", 6, "casa_favela", 3, "pharmacy", 2, "clothing", 2, "supermarket", 1,
	"church", 1, "restaurant", 1, "apartments", 1]
## Buildings around the feira, the carnival street and the metro.
const PICKS_BAIRRO := ["casa_favela", 6, "boteco", 4, "padaria", 3, "pharmacy", 1, "clothing", 1]
## Buildings facing the sea.
const PICKS_ORLA := ["apartments", 5, "boteco", 3, "padaria", 2, "restaurant", 2, "pharmacy", 1, "clothing", 1]
## Painted plaster and bare brick for the shops and buildings of a region
## (see [member BuildingGen.facade_pool]).
const FACADES := ["tijolo_baiano", "reboco_amarelo", "reboco_azul", "reboco_rosa", "reboco_verde_agua",
	"plaster_white", "plaster_beige"]

# --- Street furniture ---------------------------------------------------------
## Props along favela alleys ([name, weight, solid, loot] lists).
const BECO_PROPS := [["sacos_lixo", 5, false, ""], ["caixa_dagua_suporte", 3, true, ""], ["lixeira_verde", 2, true, "trash"],
	["tijolos_pilha", 2, true, ""], ["monte_areia", 1, true, ""], ["antena_parabolica", 1, true, ""],
	["lona", 1, false, ""], ["varal", 2, false, ""], ["conteiner_lixo", 1, true, "dumpster"], ["plant_pot", 1, true, ""],
	["caixa_dagua", 1, true, ""], ["isopor", 1, true, "favela_laje"]]
## Feira stalls ([name, weight, loot]).
const STALLS := [["barraca_frutas", 3, "feira_frutas"], ["barraca_verduras", 3, "feira_verduras"],
	["barraca_vermelha", 2, "feira_frutas"], ["barraca_pastel", 1, "feira_pastel"], ["barraca_bebidas", 1, "feira_bebidas"]]
## Street food carts ([name, loot]).
const CARTS := [["carrinho_lanche", "carrinho_lanche"], ["carrinho_salgados", "carrinho_salgados"],
	["carrinho_pipoca", "carrinho_pipoca"]]

var gen: SectorGen
var world: MapCanvas
var rng: RandomNumberGenerator
var bgen: BuildingGen
## Role of the sector ("favela", "metro", "comercio", "feira", "carnaval" or "orla").
var role := ""
## Top-left sector of the bairro (or (-1, -1) on the orla).
var origin := Vector2i(-1, -1)
## Position of the sector inside its bairro (0..2, 0..2).
var cell := Vector2i.ZERO
## Rects kept free of props (the trio's strip on the carnival avenue).
var _keep_clear: Array[Rect2i] = []


func _init(g: SectorGen) -> void:
	gen = g
	world = g.world
	rng = g.rng
	bgen = g.bgen
	role = g.district_name
	if role != BrRegions.ORLA:
		origin = BrRegions.bairro_origin(g.key, g._seed)
		cell = g.key - origin
	bgen.facade_pool = FACADES


## Builds the sector for its role.
func build() -> void:
	match role:
		"favela":
			_favela()
		"metro":
			_metro()
		"comercio":
			_comercio()
		"feira":
			_feira()
		"carnaval":
			_carnaval()
		"orla":
			_orla()


## Runs after [method SectorGen._sector_roads]: level crossings where the
## metro line crosses a street.
func after_roads() -> void:
	if role != "metro":
		return
	for side: String in ["w", "e"]:
		if not _metro_continues(side):
			continue
		var wd: int = gen.roads[side]
		var x0 := 0 if side == "w" else SectorGen.S - wd
		for x in range(x0, x0 + wd):
			for ty: int in TRACK_ROWS:
				world.set_floor(x, ty, "trilho_cruz_x")


## Runs last: carnival leftovers (confetti, cans) over the whole bairro, as
## the outbreak began during Carnaval.
func finish() -> void:
	_street_furniture()
	if role == BrRegions.ORLA:
		return
	var n := 260 if role == "carnaval" else 40
	for i in n:
		var x := rng.randi_range(1, SectorGen.S - 2)
		var y := rng.randi_range(1, SectorGen.S - 2)
		if world.building_at(x, y) == 0 and not world.is_water(x, y):
			if rng.randf() < 0.75:
				world.add_decal(x, y, "confete", rng.randi() % WorldRenderer.CONFETTI_VARIANTS)
			else:
				world.add_decal(x, y, "latinhas", rng.randi() % WorldRenderer.CANS_VARIANTS)


## Manhole covers on the asphalt, drain grates along the kerbs and, on the
## busy streets, now and then a road works spot (traffic drums and an
## A-frame barrier against the kerb). Nothing goes on or next to a vehicle,
## so no car is boxed in.
func _street_furniture() -> void:
	var road: Array[Vector2i] = []
	var kerb: Array[Vector2i] = []
	for y in range(1, SectorGen.S - 1):
		for x in range(1, SectorGen.S - 1):
			if not world.floor_name_at(x, y).begins_with("asphalt") or not _tile_free(x, y) or _near_vehicle(x, y):
				continue
			road.append(Vector2i(x, y))
			for d: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
				var n := Vector2i(x, y) + d
				if world.in_bounds(n.x, n.y) and not world.floor_name_at(n.x, n.y).begins_with("asphalt") \
						and not world.is_water(n.x, n.y):
					kerb.append(Vector2i(x, y))
					break
	if road.is_empty():
		return
	for i in rng.randi_range(1, 3):
		var t: Vector2i = road[rng.randi() % road.size()]
		_try_prop("tampa_bueiro", t.x, t.y, 0, "", false)
	for i in mini(kerb.size(), rng.randi_range(2, 5)):
		var t: Vector2i = kerb[rng.randi() % kerb.size()]
		_try_prop("grelha_bueiro", t.x, t.y, 0, "", false)
	if role in ["comercio", "metro", "feira"] and not kerb.is_empty() and rng.randf() < WORKS_CHANCE:
		var t: Vector2i = kerb[rng.randi() % kerb.size()]
		# The kerb runs north-south when the road goes on both north and south.
		var along := Vector2i(0, 1) if world.floor_name_at(t.x, t.y - 1).begins_with("asphalt") \
			and world.floor_name_at(t.x, t.y + 1).begins_with("asphalt") else Vector2i(1, 0)
		for i in 3:
			var p := t + along * i * 2
			if not _near_vehicle(p.x, p.y):
				_try_prop("tambor_transito", p.x, p.y, 0, "", true)
		var b := t - along * 2
		if not _near_vehicle(b.x, b.y):
			_try_prop("barreira_laranja", b.x, b.y, 1 if along == Vector2i(0, 1) else 0, "", true)


## True when a vehicle of the sector stands within 3 tiles of (x, y).
func _near_vehicle(x: int, y: int) -> bool:
	for v: Dictionary in world.vehicles:
		if Vector2(float(v["x"]), float(v["y"])).distance_to(Vector2(x + 0.5, y + 0.5)) < 3.0:
			return true
	return false


## Street lamp prop for the boundary roads of a bairro sector.
func lamp_prop(_side: String) -> String:
	if role == "favela":
		return "poste_eletrico"
	return "poste_curvo" if rng.randf() < 0.6 else "poste_eletrico"


## Vehicle model for a car parked on a street of the region: the region's
## own mix of populares, peruas and motos (mostly motos in the favela, none on
## the orla), see [method VehicleModels.pick_br_model]. Long vehicles (the
## 12 m trio) are only placed on the carnival avenue, by [method _trio].
func street_vehicle() -> String:
	var m := VehicleModels.pick_br_model(rng, vehicle_context())
	if m == "" or VehicleModels.length_of({"model": m}) > VehicleModels.LONG_VEHICLE:
		m = VehicleModels.pick_br_model(rng, "rua")
	return m if m != "" else "sedan_white"


## Context of [method VehicleModels.pick_br_model] for this sector.
func vehicle_context() -> String:
	if role in ["favela", "orla", "carnaval"]:
		return role
	return "rua"


# --- Favela ---------------------------------------------------------------------

## Dense blocks of small brick and plaster houses separated by alleys
## (becos) and a few wider lanes, with water tanks, clotheslines, trash
## bags and utility poles; an unfinished house or a little square here and
## there.
func _favela() -> void:
	var r := gen.inner
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			world.set_floor(x, y, _beco_floor())
	world.fill_zone(r, WorldData.Zone.RESIDENTIAL)
	var lanes: Array[Rect2i] = []
	var bands := _segments(r.position.x + 1, r.size.x - 2, 11, 17, 2, 3)
	for i in bands.size():
		var b: Vector2i = bands[i]
		if i + 1 < bands.size():
			var nb: Vector2i = bands[i + 1]
			lanes.append(Rect2i(b.x + b.y, r.position.y, nb.x - b.x - b.y, r.size.y))
		for q: Vector2i in _segments(r.position.y + 1, r.size.y - 2, 9, 13, 1, 2):
			_quadra(Rect2i(b.x, q.x, b.y, q.y))
	# Wider lanes between the bands: rough concrete with utility poles.
	for lane in lanes:
		for y in range(lane.position.y, lane.end.y):
			for x in range(lane.position.x, lane.end.x):
				if world.building_at(x, y) == 0:
					world.set_floor(x, y, "contrapiso_%d" % (rng.randi() % 2))
		for y in range(lane.position.y + 4, lane.end.y - 2, 9):
			_side_prop("poste_eletrico", lane.position.x, y, true, "", true)
	_alley_props(r, 6)
	_orelhao_somewhere(r)
	_lane_motos(lanes)


## Motorbikes parked along the favela lanes, where cars do not fit: lengthwise,
## on three free tiles in a row.
func _lane_motos(lanes: Array[Rect2i]) -> void:
	var models := VehicleModels.alley_models()
	if models.is_empty():
		return
	for lane in lanes:
		for i in rng.randi_range(1, 3):
			var x := lane.position.x + rng.randi_range(0, lane.size.x - 1)
			var y := rng.randi_range(lane.position.y + 2, lane.end.y - 3)
			if not (_tile_free(x, y - 1) and _tile_free(x, y) and _tile_free(x, y + 1)):
				continue
			var heading := (PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5) + rng.randf_range(-0.12, 0.12)
			gen.add_vehicle(str(models[rng.randi() % models.size()]), Vector2(x + 0.5, y + 0.5), heading, rng.randf_range(0.3, 0.9))


## One block of the favela: two rows of houses back to back (or a single
## row, an unfinished house or a little square).
func _quadra(q: Rect2i) -> void:
	var roll := rng.randf()
	if roll < 0.07:
		_obra(q)
		return
	if roll < 0.12:
		_pracinha(q)
		return
	if q.size.y >= 8:
		var hn := q.size.y / 2 + rng.randi_range(-1, 0)
		_house_row(Rect2i(q.position.x, q.position.y, q.size.x, hn), "n")
		_house_row(Rect2i(q.position.x, q.position.y + hn, q.size.x, q.size.y - hn), "s")
	else:
		_house_row(q, "n" if rng.randf() < 0.5 else "s")


## Houses side by side along [param row], doors on side [param face],
## sometimes with a one-tile beco between two of them.
func _house_row(row: Rect2i, face: String) -> void:
	if row.size.y < 4:
		return
	var x := row.position.x
	while row.end.x - x >= 4:
		var w := rng.randi_range(4, 7)
		if row.end.x - x - w < 4:
			w = row.end.x - x
		var h := row.size.y - (rng.randi_range(0, 1) if row.size.y > 4 else 0)
		var hr := Rect2i(x, row.position.y if face == "n" else row.end.y - h, w, h)
		_casa(hr, face)
		x += w + (1 if rng.randf() < 0.45 else 0)


## A favela house: brick or painted plaster, burnt-cement or screed floors.
func _casa(r: Rect2i, face: String) -> int:
	var bid := gen._add_building("casa_favela", r, face)
	_rough_floors(r)
	return bid


## Replaces carpet and parquet in [param r] by red burnt cement or screed.
func _rough_floors(r: Rect2i) -> void:
	var fam := "piso_vermelhao" if rng.randf() < 0.6 else "contrapiso"
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var f := world.floor_name_at(x, y)
			if f.begins_with("carpet") or f.begins_with("wood") or f.begins_with("floor_plank"):
				world.set_floor(x, y, "%s_%d" % [fam, rng.randi() % 2])


## An unfinished house: screed floor, bare brick walls on part of the
## outline, no roof, bricks, sand and a sawhorse.
func _obra(q: Rect2i) -> void:
	var r := Rect2i(q.position.x + 1, q.position.y + 1, mini(q.size.x - 2, rng.randi_range(6, 9)), mini(q.size.y - 2, rng.randi_range(5, 8)))
	if r.size.x < 4 or r.size.y < 4:
		return
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			world.set_floor(x, y, "contrapiso_%d" % (rng.randi() % 2))
	for x in range(r.position.x, r.end.x):
		if rng.randf() < 0.6:
			world.set_edge(WorldData.Side.N, x, r.position.y, "tijolo_baiano")
		if rng.randf() < 0.45 and x != r.position.x + r.size.x / 2:
			world.set_edge(WorldData.Side.N, x, r.end.y, "tijolo_baiano")
	for y in range(r.position.y, r.end.y):
		if rng.randf() < 0.6:
			world.set_edge(WorldData.Side.W, r.position.x, y, "tijolo_baiano")
		if rng.randf() < 0.45:
			world.set_edge(WorldData.Side.W, r.end.x, y, "tijolo_baiano")
	_try_prop("tijolos_pilha", r.position.x + 1, r.position.y + 1, 0, "", true)
	_try_prop("monte_areia", r.end.x - 2, r.position.y + 1, 0, "", true)
	_try_prop("cavalete_obra", r.position.x + r.size.x / 2, r.end.y, 0, "", true)
	_try_prop("tijolos_pilha", r.end.x - 2, r.end.y - 2, 0, "", true)
	if rng.randf() < 0.5:
		_try_prop("scaffold", r.position.x + 1, r.end.y - 2, 0, "", true)


## Fills a spare strip [param r] of a lot in a region (called by
## [LotFiller] instead of its generic yards): a row of houses with a
## backyard in front, a backyard, a building site, a little square or a
## small car park. [param face] is the side of the lot's street.
func yard(r: Rect2i, face: String) -> void:
	if r.size.x >= 9 and r.size.y >= 8 and rng.randf() < 0.6:
		var h := mini(r.size.y - 3, rng.randi_range(5, 7))
		_house_row(Rect2i(r.position.x + 1, r.end.y - 1 - h if face == "n" else r.position.y + 1, r.size.x - 2, h), face)
		_quintal(r)
		return
	var opts: Array = [["quintal", 5], ["obra", 2], ["pracinha", 2]]
	if mini(r.size.x, r.size.y) >= 5 and role != "favela":
		opts.append(["parking", 2])
	match str(_weighted_row(opts)[0]):
		"obra":
			if r.size.x >= 6 and r.size.y >= 6:
				_obra(r)
			else:
				_quintal(r)
		"pracinha":
			_pracinha(r)
		"parking":
			_parking(r)
		_:
			_quintal(r)


## A backyard: screed and bare earth, a clothesline, a water tank on its
## stand, bricks, rubbish bags and pot plants.
func _quintal(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _tile_free(x, y):
				world.set_floor(x, y, "contrapiso_%d" % (rng.randi() % 2) if rng.randf() < 0.55 else gen._v("dirt", 2))
	world.fill_zone(r, WorldData.Zone.RESIDENTIAL)
	var area := r.size.x * r.size.y
	_scatter(r, [["varal", "", false], ["varal", "", false], ["caixa_dagua_suporte", "", true]], 1 + area / 40)
	_scatter(r, [["sacos_lixo", "trash", false], ["tijolos_pilha", "", true], ["plant_pot", "", true], ["lona", "", false],
		["lixeira_verde", "trash", true], ["monte_areia", "", true]], 1 + area / 18)


## Parked cars of the region on a paved strip.
func _parking(r: Rect2i) -> void:
	gen._parking(r, WorldData.Zone.COMMERCIAL)
	var horizontal := r.size.x >= r.size.y
	var n := maxi(1, (r.size.x if horizontal else r.size.y) / 5)
	for i in n:
		if rng.randf() < 0.3:
			continue
		var t := 2.5 + i * 5.0
		var pos := Vector2(r.position.x + t, r.position.y + r.size.y * 0.5) if horizontal \
			else Vector2(r.position.x + r.size.x * 0.5, r.position.y + t)
		gen.add_vehicle(street_vehicle(), pos, (PI * 0.5 if horizontal else 0.0) + rng.randf_range(-0.2, 0.2), rng.randf_range(0.2, 0.9))


## Up to [param n] props from [param props] ([name, loot, solid] lists) on
## free tiles of [param r], each with a free tile around it.
func _scatter(r: Rect2i, props: Array, n: int) -> void:
	var placed := 0
	for t in n * 8:
		if placed >= n:
			return
		var p: Array = props[rng.randi() % props.size()]
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		if not _rect_clear(Rect2i(x - 1, y - 1, 3, 3)):
			continue
		if _try_prop(str(p[0]), x, y, rng.randi() % 4, str(p[1]), bool(p[2])) != -1:
			placed += 1


## A little square: dirt and patchy grass, a tree or palm, a bench, an
## orelhão and a bin.
func _pracinha(q: Rect2i) -> void:
	for y in range(q.position.y, q.end.y):
		for x in range(q.position.x, q.end.x):
			world.set_floor(x, y, gen._v("dirt", 2) if rng.randf() < 0.6 else gen._v("grass_dry", 2))
	world.fill_zone(q, WorldData.Zone.PARK)
	var c := q.get_center()
	_try_prop("tree_coqueiro" if rng.randf() < 0.5 else "tree_oak", c.x, c.y, 0, "", true)
	_try_prop("banco_concreto", c.x - 2, c.y + 1, 0, "", true)
	_try_prop("orelhao", q.position.x + 1, q.position.y + 1, 0, "", true)
	_try_prop("lixeira_verde", q.end.x - 2, q.end.y - 2, 0, "trash", true)


## Street props along the alleys of [param r]: about one free tile in
## [param every] that touches a house wall (never in front of a door, with
## the alley kept passable) gets one, at least two tiles apart.
func _alley_props(r: Rect2i, every: int) -> void:
	var spots: Array[Vector2i] = []
	for y in range(r.position.y + 1, r.end.y - 1):
		for x in range(r.position.x + 1, r.end.x - 1):
			if _wall_side_free(x, y):
				spots.append(Vector2i(x, y))
	for i in range(spots.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp := spots[i]
		spots[i] = spots[j]
		spots[j] = tmp
	var taken: Array[Vector2i] = []
	var want := spots.size() / maxi(1, every)
	for c in spots:
		if taken.size() >= want:
			break
		var near := false
		for t in taken:
			if absi(t.x - c.x) + absi(t.y - c.y) < 3:
				near = true
				break
		if near or not _wall_side_free(c.x, c.y):
			continue
		var p: Array = _weighted_row(BECO_PROPS)
		if _side_prop(str(p[0]), c.x, c.y, bool(p[2]), str(p[3]), false) != -1:
			taken.append(c)


## Places [param prop] at (x, y) when that tile is an alley tile against a
## wall (not in front of a door) whose other side stays free, so the alley
## remains passable. When [param search] is true, also tries the tiles of
## the same row next to (x, y).
func _side_prop(prop: String, x: int, y: int, solid: bool, loot: String, search: bool) -> int:
	var xs: Array = [x]
	if search:
		xs = [x, x + 1, x - 1, x + 2, x - 2]
	for xx: int in xs:
		if not _wall_side_free(xx, y):
			continue
		var rot := _face_away_rot(xx, y)
		var f := bgen.foot(prop, rot)
		var room := true
		for yy in range(y, y + f.y):
			for x2 in range(xx, xx + f.x):
				if (x2 != xx or yy != y) and not _tile_free(x2, yy):
					room = false
		if room:
			return bgen.place_prop(prop, xx, y, rot, loot, solid)
	return -1


## True when (x, y) is a free alley tile touching a wall on one side, not
## in front of a door, with the tile on the opposite side free too.
func _wall_side_free(x: int, y: int) -> bool:
	if not _tile_free(x, y):
		return false
	var dirs := [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for d: Vector2i in dirs:
		var n := Vector2i(x, y) + d
		if not world.in_bounds(n.x, n.y) or world.building_at(n.x, n.y) == 0:
			continue
		if _door_between(Vector2i(x, y), n):
			return false
		var o := Vector2i(x, y) - d
		return world.in_bounds(o.x, o.y) and _tile_free(o.x, o.y)
	return false


## True when the edge between neighbouring tiles [param a] and [param b] is
## a door or a doorway.
func _door_between(a: Vector2i, b: Vector2i) -> bool:
	var kind := -1
	if a.y == b.y:
		var ex := maxi(a.x, b.x)
		if world.has_edge(WorldData.Side.W, ex, a.y):
			kind = world.edge_kind(WorldData.Side.W, ex, a.y)
	else:
		var ey := maxi(a.y, b.y)
		if world.has_edge(WorldData.Side.N, a.x, ey):
			kind = world.edge_kind(WorldData.Side.N, a.x, ey)
	return kind == WorldData.Kind.DOOR or kind == WorldData.Kind.DOORWAY


## Rotation that turns a prop at (x, y) away from the wall it touches.
func _face_away_rot(x: int, y: int) -> int:
	if world.in_bounds(x, y - 1) and world.building_at(x, y - 1) != 0:
		return 0
	if world.in_bounds(x - 1, y) and world.building_at(x - 1, y) != 0:
		return 1
	if world.in_bounds(x, y + 1) and world.building_at(x, y + 1) != 0:
		return 2
	return 3


func _beco_floor() -> String:
	var roll := rng.randf()
	if roll < 0.06:
		return gen._v("dirt", 2)
	if roll < 0.12:
		return "beco_2"
	return "beco_%d" % (rng.randi() % 2)


## One payphone on a free tile against a wall in [param r].
func _orelhao_somewhere(r: Rect2i) -> void:
	for i in 40:
		if _side_prop("orelhao", rng.randi_range(r.position.x + 1, r.end.x - 2), rng.randi_range(r.position.y + 1, r.end.y - 2), true, "", false) >= 0:
			return


# --- Metro ------------------------------------------------------------------------

## The surface metro: a fenced corridor with two tracks running west-east
## through the middle row of the bairro, a station in its middle sector
## (platforms, shelters, two station halls with turnstiles and a ticket
## booth) and trains stopped on the line. Shops and houses fill the rest.
func _metro() -> void:
	var r := gen.inner
	var station := cell.x == 1
	var west_end := not _metro_continues("w")
	var east_end := not _metro_continues("e")
	var x0 := r.position.x + (2 if west_end else 0)
	var x1 := r.end.x - (2 if east_end else 0)
	# Ballast, sleepers and rails.
	for y in range(CORRIDOR.x, CORRIDOR.y):
		for x in range(r.position.x, r.end.x):
			world.set_floor(x, y, "brita_%d" % (rng.randi() % 2))
			world.zone[world.idx(x, y)] = WorldData.Zone.INDUSTRIAL
	for ty: int in TRACK_ROWS:
		for x in range(x0, x1):
			world.set_floor(x, ty, "trilho_x_%d" % (rng.randi() % 2))
	# Buffer stops at the ends of the line.
	for ty: int in TRACK_ROWS:
		if west_end:
			_try_prop("barreira_listrada", x0 - 1, ty, 1, "", true)
		if east_end:
			_try_prop("barreira_listrada", x1, ty, 1, "", true)
	# Fences along the corridor (the station sector opens onto its platforms).
	for x in range(r.position.x, r.end.x):
		var on_platform := station and x >= PLATFORM_X.x and x < PLATFORM_X.y
		if not on_platform:
			world.set_edge(WorldData.Side.N, x, CORRIDOR.x, "grade_ferro", WorldData.Kind.FENCE)
			world.set_edge(WorldData.Side.N, x, CORRIDOR.y, "grade_ferro", WorldData.Kind.FENCE)
	for y in range(CORRIDOR.x, CORRIDOR.y):
		if west_end:
			world.set_edge(WorldData.Side.W, r.position.x, y, "grade_ferro", WorldData.Kind.FENCE)
		if east_end:
			world.set_edge(WorldData.Side.W, r.end.x, y, "grade_ferro", WorldData.Kind.FENCE)
	if station:
		_station(r)
	else:
		# Lots north and south of the corridor; a strip of sidewalk along the fence.
		_strip(Rect2i(r.position.x, CORRIDOR.x - 2, r.size.x, 2))
		_strip(Rect2i(r.position.x, CORRIDOR.y, r.size.x, 2))
		_lots(Rect2i(r.position.x, r.position.y, r.size.x, CORRIDOR.x - 2 - r.position.y), "n", PICKS_BAIRRO)
		_lots(Rect2i(r.position.x, CORRIDOR.y + 2, r.size.x, r.end.y - CORRIDOR.y - 2), "s", PICKS_BAIRRO)
		# A train stopped between stations (sometimes).
		if rng.randf() < 0.6:
			var track := rng.randi() % 2
			var cars := 2 if x1 - x0 >= 2 * CAR_LEN + CAR_GAP + 4 else 1
			var tx := rng.randi_range(x0 + 1, maxi(x0 + 1, x1 - cars * (CAR_LEN + CAR_GAP) - 1))
			_train(tx, int(TRACK_ROWS[track]), cars, "n" if track == 0 else "s")


## True when the metro line goes on past side [param side] ("w" or "e") of
## this sector (the next sector is also part of the line).
func _metro_continues(side: String) -> bool:
	var nb := gen.key + (Vector2i(-1, 0) if side == "w" else Vector2i(1, 0))
	return BrRegions.role_at(nb, gen._seed) == "metro" and BrRegions.bairro_origin(nb, gen._seed) == origin


## The station of the middle sector: platforms with shelters, benches and
## signs on both sides of the tracks, a hall on each side with turnstiles
## and a ticket booth, a plaza in front of each hall, a train at the north
## platform and shops on the sides.
func _station(r: Rect2i) -> void:
	for x in range(PLATFORM_X.x, PLATFORM_X.y):
		for y in range(PLATFORM_N.x, PLATFORM_N.y):
			world.set_floor(x, y, "plataforma_borda_s" if y == PLATFORM_N.y - 1 else "plataforma_%d" % (rng.randi() % 3))
		for y in range(PLATFORM_S.x, PLATFORM_S.y):
			world.set_floor(x, y, "plataforma_borda_n" if y == PLATFORM_S.x else "plataforma_%d" % (rng.randi() % 3))
	world.fill_zone(Rect2i(PLATFORM_X.x, PLATFORM_N.x, PLATFORM_X.y - PLATFORM_X.x, PLATFORM_N.y - PLATFORM_N.x), WorldData.Zone.CIVIC)
	world.fill_zone(Rect2i(PLATFORM_X.x, PLATFORM_S.x, PLATFORM_X.y - PLATFORM_X.x, PLATFORM_S.y - PLATFORM_S.x), WorldData.Zone.CIVIC)
	# Platform fences: back edges (except where a hall opens onto them) and ends.
	for x in range(PLATFORM_X.x, PLATFORM_X.y):
		if x < HALL_N.position.x or x >= HALL_N.end.x:
			world.set_edge(WorldData.Side.N, x, PLATFORM_N.x, "grade_ferro", WorldData.Kind.FENCE)
		if x < HALL_S.position.x or x >= HALL_S.end.x:
			world.set_edge(WorldData.Side.N, x, PLATFORM_S.y, "grade_ferro", WorldData.Kind.FENCE)
	for y in range(PLATFORM_N.x, CORRIDOR.x):
		world.set_edge(WorldData.Side.W, PLATFORM_X.x, y, "grade_ferro", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.W, PLATFORM_X.y, y, "grade_ferro", WorldData.Kind.FENCE)
	for y in range(CORRIDOR.y, PLATFORM_S.y):
		world.set_edge(WorldData.Side.W, PLATFORM_X.x, y, "grade_ferro", WorldData.Kind.FENCE)
		world.set_edge(WorldData.Side.W, PLATFORM_X.y, y, "grade_ferro", WorldData.Kind.FENCE)
	# Shelters, benches, signs and railings on the platforms.
	for x in range(PLATFORM_X.x + 3, PLATFORM_X.y - 3, 9):
		if x + 1 < HALL_N.position.x or x > HALL_N.end.x:
			_try_prop("cobertura_estacao", x, PLATFORM_N.x + 1, 0, "", false)
			_try_prop("banco_estacao", x, PLATFORM_N.x, 0, "", true)
		if x + 1 < HALL_S.position.x or x > HALL_S.end.x:
			_try_prop("cobertura_estacao", x, PLATFORM_S.x + 1, 2, "", false)
			_try_prop("banco_estacao", x, PLATFORM_S.y - 1, 2, "", true)
	for x in [PLATFORM_X.x + 7, PLATFORM_X.y - 8]:
		_try_prop("placa_estacao", int(x), PLATFORM_N.x, 0, "", true)
		_try_prop("placa_estacao", int(x), PLATFORM_S.y - 1, 2, "", true)
	for y in [PLATFORM_N.x, PLATFORM_S.y - 1]:
		_try_prop("grade_plataforma", PLATFORM_X.x, int(y), 0, "", true)
		_try_prop("grade_plataforma", PLATFORM_X.y - 1, int(y), 0, "", true)
	# The halls: street door on the plaza side, open doorways onto the platform.
	_open_wall(bgen.build("estacao_metro", HALL_N, "n"), HALL_N, "s", 2)
	_open_wall(bgen.build("estacao_metro", HALL_S, "s"), HALL_S, "n", 2)
	# Plazas in front of the halls.
	var pn := Rect2i(HALL_N.position.x - 6, r.position.y, HALL_N.size.x + 12, HALL_N.position.y - r.position.y)
	var ps := Rect2i(HALL_S.position.x - 6, HALL_S.end.y, HALL_S.size.x + 12, r.end.y - HALL_S.end.y)
	_plaza(pn, HALL_N.position.y - 1)
	_plaza(ps, HALL_S.end.y)
	_try_prop("placa_metro", HALL_N.position.x - 2, HALL_N.position.y - 2, 0, "", true)
	_try_prop("placa_metro", HALL_S.end.x + 1, HALL_S.end.y + 1, 0, "", true)
	# Shops and houses beside the plazas.
	_lots(Rect2i(r.position.x, r.position.y, pn.position.x - r.position.x, PLATFORM_N.x - r.position.y), "n", PICKS_BAIRRO)
	_lots(Rect2i(pn.end.x, r.position.y, r.end.x - pn.end.x, PLATFORM_N.x - r.position.y), "n", PICKS_BAIRRO)
	_lots(Rect2i(r.position.x, PLATFORM_S.y, ps.position.x - r.position.x, r.end.y - PLATFORM_S.y), "s", PICKS_BAIRRO)
	_lots(Rect2i(ps.end.x, PLATFORM_S.y, r.end.x - ps.end.x, r.end.y - PLATFORM_S.y), "s", PICKS_BAIRRO)
	# A train waiting at the north platform.
	_train(PLATFORM_X.x + 3, int(TRACK_ROWS[0]), 2, "n")


## Opens [param n] doorways in the middle of wall [param side] ("n" or "s")
## of building [param bid] at [param r].
func _open_wall(bid: int, r: Rect2i, side: String, n: int) -> void:
	var xm := r.position.x + r.size.x / 2 - n / 2
	var y := r.end.y if side == "s" else r.position.y
	var b: Dictionary = world.buildings[bid - 1]
	var mat := str(b.get("ext", "concrete")) if side == "s" else str(b.get("int", "plaster_white"))
	for i in n:
		_doorway(WorldData.Side.N, xm + i, y, mat)


## Turns edge (side, x, y) into an open doorway of [param mat], dropping
## any door or window that was there.
func _doorway(side: int, x: int, y: int, mat: String) -> void:
	var k := world.edge_key(side, x, y)
	world.doors.erase(k)
	world.windows.erase(k)
	world.set_edge(side, x, y, mat, WorldData.Kind.DOORWAY)


## Paves a station plaza and dresses it (benches, planters, lamps, a bin,
## an orelhão and a newsstand); [param door_row] is the row in front of the
## hall door, kept clear.
func _plaza(p: Rect2i, door_row: int) -> void:
	var opt := GroundStyle.choose("comercio", "plaza", hash(Vector3i(gen.key.x, gen.key.y, 7)))
	gen._paved_opt(p, opt, WorldData.Zone.CIVIC)
	var props := [["banco_concreto", ""], ["floreira", ""], ["floreira", ""], ["lixeira_aramada", "trash"],
		["orelhao", ""], ["newsstand", "banca_jornal"], ["poste_curvo", ""], ["tree_coqueiro_jovem", ""]]
	for pr: Array in props:
		for t in 12:
			var x := rng.randi_range(p.position.x + 1, p.end.x - 2)
			var y := rng.randi_range(p.position.y + 1, p.end.y - 2)
			if absi(y - door_row) <= 1 and absi(x - (HALL_N.position.x + HALL_N.size.x / 2)) <= 3:
				continue
			if _try_prop(str(pr[0]), x, y, 0, str(pr[1]), true) >= 0:
				break


## A stopped train of [param cars] metro cars on the rail at row
## [param track_row], from column [param x0]; doors open on side
## [param door_side] ("n" or "s", the platform side).
func _train(x0: int, track_row: int, cars: int, door_side: String) -> void:
	for i in cars:
		var r := Rect2i(x0 + i * (CAR_LEN + CAR_GAP), track_row - 1, CAR_LEN, 3)
		if r.end.x > gen.inner.end.x or not _rect_clear(r):
			return
		bgen.build("vagao_metro", r, door_side)
		# Big windows all along, sliding doors in three places, the cab at the front.
		for x in range(r.position.x + 1, r.end.x - 1):
			for ey: int in [r.position.y, r.end.y]:
				if world.edge_kind(WorldData.Side.N, x, ey) == WorldData.Kind.WALL:
					world.add_window(WorldData.Side.N, x, ey, "trem")
		var door_y := r.position.y if door_side == "n" else r.end.y
		var door_xs: Array[int] = []
		for f: float in [0.2, 0.5, 0.8]:
			var dx := r.position.x + int(r.size.x * f)
			door_xs.append(dx)
			_doorway(WorldData.Side.N, dx, door_y, "trem")
		if i == cars - 1:
			for y in range(r.position.y, r.end.y):
				var part := "a" if y == r.position.y else "c" if y == r.end.y - 1 else "b"
				world.set_edge(WorldData.Side.W, r.end.x, y, "trem_frente_" + part)
		# Seats along both sides (none in front of the doors), the aisle free;
		# a box of things left behind by the passengers.
		var sx := r.position.x
		while sx < r.end.x - 1:
			if sx in door_xs or sx + 1 in door_xs:
				sx += 1
				continue
			bgen.place_prop("banco_estacao", sx, r.position.y, 0, "")
			bgen.place_prop("banco_estacao", sx, r.end.y - 1, 2, "")
			sx += 3
		var bx := r.position.x + 3 + 4 * (rng.randi() % maxi(1, (r.size.x - 4) / 4))
		if world.solid[world.idx(bx, r.position.y)] == 0 and not bx in door_xs:
			bgen.place_prop("cardboard_box", bx, r.position.y, 0, "metro_achados")


## True when no building, solid tile or object is in [param r].
func _rect_clear(r: Rect2i) -> bool:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if not world.in_bounds(x, y) or world.building_at(x, y) != 0 or world.solid[world.idx(x, y)] != 0:
				return false
	return true


## Sidewalk strip with utility poles (along the metro fence).
func _strip(s: Rect2i) -> void:
	for y in range(s.position.y, s.end.y):
		for x in range(s.position.x, s.end.x):
			world.set_floor(x, y, gen._gs("walk", x, y))
	world.fill_zone(s, WorldData.Zone.ROAD)
	for x in range(s.position.x + 4, s.end.x - 2, 11):
		_try_prop("poste_eletrico", x, s.position.y if s.position.y < CORRIDOR.x else s.end.y - 1, 0, "", true)


# --- Commercial street, feira, carnaval --------------------------------------------

## A street of padarias, botecos and small shops in painted plaster, with
## plastic tables outside the bars and food carts on the sidewalks.
func _comercio() -> void:
	for row in gen._half_rows():
		_lots(row[0], row[1], PICKS_RUA)
	_carts(gen.inner, 3)


## The street market: the middle of the sector is a closed street with two
## rows of striped stalls facing each other, crates, carts and a cooler;
## shops and houses north and south of it.
func _feira() -> void:
	var r := gen.inner
	var mid := Rect2i(r.position.x, 24, r.size.x, 16)
	for y in range(mid.position.y, mid.end.y):
		for x in range(mid.position.x, mid.end.x):
			world.set_floor(x, y, gen._v("asphalt", 3))
	world.fill_zone(mid, WorldData.Zone.COMMERCIAL)
	_lots(Rect2i(r.position.x, r.position.y, r.size.x, mid.position.y - r.position.y), "n", PICKS_BAIRRO)
	_lots(Rect2i(r.position.x, mid.end.y, r.size.x, r.end.y - mid.end.y), "s", PICKS_BAIRRO)
	for x in range(mid.position.x + 2, mid.end.x - 3, 3):
		for row: Array in [[mid.position.y + 3, 0], [mid.end.y - 4, 2]]:
			var st: Array = _weighted_row3(STALLS)
			_try_prop(str(st[0]), x, int(row[0]), int(row[1]), str(st[2]), true)
			if rng.randf() < 0.35:
				_try_prop("caixotes_frutas", x + 2, int(row[0]) + (-1 if int(row[1]) == 0 else 1), 0, "feira_frutas", true)
			elif rng.randf() < 0.25:
				_try_prop("sacos_lixo", x + 2, int(row[0]), 0, "", false)
	_try_prop("isopor", mid.position.x + 1, mid.position.y + 6, 0, "isopor_praia", true)
	_carts(mid, 2)
	for i in 40:
		var dx := rng.randi_range(mid.position.x, mid.end.x - 1)
		var dy := rng.randi_range(mid.position.y + 4, mid.end.y - 5)
		world.add_decal(dx, dy, "latinhas", rng.randi() % WorldRenderer.CANS_VARIANTS)


## The carnival street: an avenue fenced by crowd barriers, portable toilets
## and speaker stacks, giant masks and bunting, confetti everywhere, the
## carnival truck left in the middle, and botecos around it.
func _carnaval() -> void:
	var r := gen.inner
	var av := Rect2i(r.position.x, 26, r.size.x, 12)
	for y in range(av.position.y, av.end.y):
		for x in range(av.position.x, av.end.x):
			var lane := y == av.position.y + av.size.y / 2 and x % 3 != 0
			world.set_floor(x, y, "asphalt_line_x" if lane else gen._v("asphalt", 3))
	world.fill_zone(av, WorldData.Zone.ROAD)
	_trio(av)
	var walk_n := Rect2i(r.position.x, av.position.y - 2, r.size.x, 2)
	var walk_s := Rect2i(r.position.x, av.end.y, r.size.x, 2)
	for s in [walk_n, walk_s]:
		for y in range(s.position.y, s.end.y):
			for x in range(s.position.x, s.end.x):
				world.set_floor(x, y, gen._gs("walk", x, y))
		world.fill_zone(s, WorldData.Zone.ROAD)
	_lots(Rect2i(r.position.x, r.position.y, r.size.x, walk_n.position.y - r.position.y), "n", ["boteco", 6, "casa_favela", 3, "padaria", 2, "clothing", 1])
	_lots(Rect2i(r.position.x, walk_s.end.y, r.size.x, r.end.y - walk_s.end.y), "s", ["boteco", 6, "casa_favela", 3, "padaria", 2, "clothing", 1])
	# Crowd barriers along the avenue, with gaps.
	for x in range(av.position.x, av.end.x):
		if x % 9 < 7:
			_try_prop("grade_contencao", x, av.position.y, 0, "", true)
			_try_prop("grade_contencao", x, av.end.y - 1, 0, "", true)
	# Toilets, speakers, masks and bunting on the sidewalks.
	for x in range(walk_n.position.x + 2, walk_n.end.x - 2, 6):
		var roll := rng.randf()
		var p := "faixa_carnaval"
		if roll < 0.25:
			p = "portable_toilet"
		elif roll < 0.4:
			p = "caixa_som"
		elif roll < 0.55:
			p = "mascara_gigante"
		_try_prop(p, x, walk_n.position.y, 0, "", true)
		_try_prop("faixa_carnaval" if rng.randf() < 0.6 else "mascara_gigante", x + 3, walk_s.end.y - 1, 2, "", true)
	# Costume stalls and coolers left behind.
	for i in 3:
		_try_prop("barraca_vermelha", rng.randi_range(av.position.x + 2, av.end.x - 4), av.position.y + 2 + rng.randi() % 2, 0, "carnaval_fantasias", true)
	for i in 4:
		_try_prop("isopor", rng.randi_range(av.position.x + 1, av.end.x - 2), rng.randi_range(av.position.y + 1, av.end.y - 2), 0, "carnaval_isopor", true)
	for i in 14:
		_try_prop("sacos_lixo", rng.randi_range(av.position.x + 1, av.end.x - 2), rng.randi_range(av.position.y + 1, av.end.y - 2), 0, "", false)
	# The aftermath.
	for i in 50:
		var dx := rng.randi_range(av.position.x, av.end.x - 1)
		var dy := rng.randi_range(av.position.y, av.end.y - 1)
		world.add_decal(dx, dy, "blood" if rng.randf() < 0.7 else "trail", rng.randi() % 2)
	for i in 2:
		var wp := Vector2(rng.randf_range(av.position.x + 4.0, av.end.x - 4.0), av.position.y + rng.randf_range(2.0, 9.0))
		var wh := rng.randf() * TAU
		if _clear_of_long(wp, TRIO_MARGIN):
			gen.add_vehicle("wreck_burnt", wp, wh, 0.0)
	if rng.randf() < 0.5:
		var pp := Vector2(rng.randf_range(av.position.x + 4.0, av.end.x - 4.0), av.position.y + 3.0)
		var pc := rng.randf_range(0.3, 0.7)
		if _clear_of_long(pp, TRIO_MARGIN):
			gen.add_vehicle("police", pp, PI * 0.5, pc)


## The trio eletrico stopped in the middle of the avenue when the outbreak
## began: the 12 m truck along the avenue, on a strip kept free of stalls,
## coolers, rubbish and other vehicles. Its battery still holds enough for
## the sound system, so the player can switch the music on (and draw every
## zombie around to it).
func _trio(av: Rect2i) -> void:
	if not (Data.vehicles_meta.get("models", {}) as Dictionary).has(TRIO):
		return
	var half := int(ceil(VehicleModels.length_of({"model": TRIO}) * 0.5)) + 1
	if av.size.x < half * 2 + 4:
		return
	var cx := rng.randi_range(av.position.x + half + 1, av.end.x - half - 1)
	var cy := av.position.y + av.size.y / 2
	var v := gen.add_vehicle(TRIO, Vector2(cx, cy), 0.0 if rng.randf() < 0.5 else PI, rng.randf_range(0.5, 0.9))
	if v.is_empty():
		return
	v["battery"] = maxf(float(v["battery"]), float(VehicleModels.trio("spawn_battery", 0.6)))
	_keep_clear.append(Rect2i(cx - half, cy - 2, half * 2, 4))


## True when [param pos] is at least [param margin] tiles from the axis of
## every long vehicle of the sector (the trio), so nothing is placed into it.
func _clear_of_long(pos: Vector2, margin: float) -> bool:
	for v: Dictionary in world.vehicles:
		var hl := VehicleModels.length_of(v) * 0.5
		if hl * 2.0 <= VehicleModels.LONG_VEHICLE:
			continue
		var c := Vector2(float(v["x"]), float(v["y"]))
		var f := Vector2.from_angle(float(v.get("heading", 0.0)))
		if pos.distance_to(c + f * clampf((pos - c).dot(f), -hl, hl)) < margin:
			return false
	return true


# --- Lots and shops -----------------------------------------------------------------

## Splits [param area] into lots along x and builds one shop or house on
## each ([param face] is the street side), then dresses padarias and botecos.
func _lots(area: Rect2i, face: String, picks: Array) -> void:
	if area.size.x < 8 or area.size.y < 9:
		return
	var x0 := area.position.x
	for wd in gen._split_widths(area.size.x):
		var lot := Rect2i(x0, area.position.y, int(wd), area.size.y)
		var bid := gen._shop_lot(lot, face, picks, "sidewalk")
		if bid > 0:
			_dress(bid, face)
		x0 += int(wd)


## Storefront sign and awning on padarias and botecos, plastic tables and
## beer crates outside the botecos, the house floors of the casas.
func _dress(bid: int, face: String) -> void:
	var b: Dictionary = world.buildings[bid - 1]
	var ra: Array = b["rect"]
	var r := Rect2i(int(ra[0]), int(ra[1]), int(ra[2]), int(ra[3]))
	var t := str(b.get("type", ""))
	var out_y := r.end.y if face == "s" else r.position.y - 1
	var rot := 0 if face == "s" else 2
	var door_x := clampi(r.position.x + int(r.size.x * 0.5), r.position.x + 1, r.end.x - 2)
	match t:
		"casa_favela":
			_rough_floors(r)
		"padaria":
			_try_prop("toldo_padaria", door_x - 3, out_y, rot, "", false)
		"boteco":
			_try_prop("toldo_boteco", door_x - 3, out_y, rot, "", false)
			var step := 1 if face == "s" else -1
			for i in rng.randi_range(1, 3):
				_try_prop("mesa_plastico" if rng.randf() < 0.7 else "mesa_plastico_vermelha", door_x + 2 + i * 2, out_y + step, 0, "", true)
			if rng.randf() < 0.6:
				_try_prop("engradado_cerveja" if rng.randf() < 0.6 else "engradado_amarelo", r.end.x, out_y - step, 0, "boteco_engradado", true)


## Up to [param n] street food carts on free sidewalk tiles of [param r].
func _carts(r: Rect2i, n: int) -> void:
	var placed := 0
	for t in 60:
		if placed >= n:
			return
		var x := rng.randi_range(r.position.x + 1, r.end.x - 2)
		var y := rng.randi_range(r.position.y + 1, r.end.y - 2)
		var f := world.floor_name_at(x, y)
		if world.zone[world.idx(x, y)] != WorldData.Zone.COMMERCIAL and not f.begins_with("sidewalk") and not f.begins_with("asphalt"):
			continue
		var c: Array = CARTS[rng.randi() % CARTS.size()]
		if _try_prop(str(c[0]), x, y, rng.randi() % 4, str(c[1]), true) >= 0:
			placed += 1


# --- Orla ------------------------------------------------------------------------------

## The beach: sea, a wide sandy beach with umbrellas, loungers, kiosks,
## volleyball nets and lifeguard towers, coconut palms along the calçadão
## (black-and-white wave mosaic), the beach avenue and a row of buildings
## facing the sea. Laid out from world coordinates, so it runs on from
## sector to sector.
func _orla() -> void:
	var oi := BrRegions.orla_index(gen.key)
	var west := str(BrRegions.ORLAS[oi][0]) == "w"
	var ox := gen.key.x * SectorGen.S
	var oy := gen.key.y * SectorGen.S
	var y_first := int(BrRegions.ORLAS[oi][1]) * SectorGen.S
	var y_last := (int(BrRegions.ORLAS[oi][2]) + 1) * SectorGen.S
	for y in SectorGen.S:
		var gy := oy + y
		var t := clampf(minf(gy - y_first, y_last - gy) / ORLA_BLEND, 0.0, 1.0)
		t = t * t * (3.0 - 2.0 * t)
		for x in SectorGen.S:
			var gx := ox + x
			var d := gx if west else WorldData.SIZE - 1 - gx
			var i := world.idx(x, y)
			var coast := SectorGen.SHORE + (SectorGen._vnoise(gx / 48.0, gy / 48.0, gen._seed + 17) - 0.5) * 50.0
			var flat := SHORE + (SectorGen._vnoise(0.0, gy / 40.0, gen._seed + 23) - 0.5) * SHORE_WOBBLE
			# Near the ends the shore bends back to the normal coastline, but
			# always leaves some beach in front of the calçadão.
			var shore := minf(lerpf(coast, flat, t), CALCADAO_FROM - 6.0)
			if d < shore:
				world.floor[i] = world.floor_id(gen._v("water", 3))
				world.zone[i] = WorldData.Zone.WATER
			elif d < CALCADAO_FROM:
				world.floor[i] = world.floor_id("sand_0")
				world.zone[i] = WorldData.Zone.PARK
			elif d < CALCADAO_FROM + CALCADAO_W:
				world.floor[i] = world.floor_id("calcadao_y_p%d%d" % [posmod(gx, 4), posmod(gy, 4)])
				world.zone[i] = WorldData.Zone.ROAD
			elif d < CALCADAO_FROM + CALCADAO_W + AVENIDA_W:
				var lane := d == CALCADAO_FROM + CALCADAO_W + AVENIDA_W / 2 and posmod(gy, 3) != 0
				world.floor[i] = world.floor_id("asphalt_line_y" if lane else gen._v("asphalt", 3))
				world.zone[i] = WorldData.Zone.ROAD
			elif d < CALCADAO_FROM + CALCADAO_W + AVENIDA_W + WALK_W:
				world.floor[i] = world.floor_id(gen._gs("walk", gx, gy))
				world.zone[i] = WorldData.Zone.ROAD
	_beach_props(west, ox, oy)
	_orla_lots(west, ox, oy)
	_orla_cars(west, ox)


## Cars parked along both kerbs of the beach avenue, lengthwise, a little
## off the kerb (populares and peruas, see [method street_vehicle]).
func _orla_cars(west: bool, ox: int) -> void:
	var a := CALCADAO_FROM + CALCADAO_W
	for dc: float in [a + 0.9, a + AVENIDA_W - 0.9]:
		var u := dc if west else WorldData.SIZE - dc
		var lx := u - ox
		if lx < 2.0 or lx > SectorGen.S - 2.0:
			continue
		for i in rng.randi_range(1, 3):
			var y := rng.randi_range(3, SectorGen.S - 4)
			var ok := true
			for yy in range(y - 1, y + 2):
				for xx in range(int(floor(lx - 0.9)), int(floor(lx + 0.9)) + 1):
					if not _tile_free(xx, yy):
						ok = false
			var heading := (PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5) + rng.randf_range(-0.06, 0.06)
			var cond := rng.randf_range(0.2, 0.9)
			var model := street_vehicle()
			if ok:
				gen.add_vehicle(model, Vector2(lx, y + 0.5), heading, cond)


## Local column of distance [param d] from the coast's world edge.
func _dx(d: int, west: bool, ox: int) -> int:
	return d - ox if west else WorldData.SIZE - 1 - d - ox


## Kiosks, palms, umbrellas, loungers, nets, towers and showers, placed by
## world row so they line up across sectors.
func _beach_props(west: bool, ox: int, oy: int) -> void:
	var sea_rot := 3 if west else 1
	for y in SectorGen.S:
		var gy := oy + y
		var palm_x := _dx(CALCADAO_FROM - 1, west, ox)
		var lamp_x := _dx(CALCADAO_FROM + CALCADAO_W - 1, west, ox)
		var bench_x := _dx(CALCADAO_FROM + 1, west, ox)
		if posmod(gy, 9) == 4:
			_try_prop("tree_coqueiro" if posmod(gy, 27) != 4 else "tree_coqueiro_jovem", palm_x, y, 0, "", true)
		if posmod(gy, 16) == 8:
			_try_prop("poste_curvo", lamp_x, y, sea_rot, "", true)
		if posmod(gy, 22) == 2:
			_try_prop("banco_concreto", bench_x, y, sea_rot, "", true)
		if posmod(gy, 44) == 13:
			_try_prop("lixeira_aramada", bench_x, y, 0, "trash", true)
		if posmod(gy, 70) == 30:
			_try_prop("quiosque_praia" if posmod(gy, 140) == 30 else "quiosque_sape", _dx(CALCADAO_FROM - 4, west, ox), y, sea_rot, "quiosque_balcao", true)
			_try_prop("chuveiro_praia", _dx(CALCADAO_FROM - 2, west, ox), y + 3, 0, "", true)
			_try_prop("pranchas_surf", _dx(CALCADAO_FROM - 5, west, ox), y + 3, sea_rot, "", true)
		if posmod(gy, 96) == 60:
			_try_prop("posto_salva_vidas", _dx(int(SHORE) + 8, west, ox), y, sea_rot, "salva_vidas_caixa", true)
		if posmod(gy, 84) == 50:
			_try_prop("rede_volei", _dx(int(SHORE) + 14, west, ox), y, 0, "", true)
		if posmod(gy, 7) == 3:
			var ux := _dx(int(SHORE) + 6 + posmod(gy * 7, 12), west, ox)
			var roll := posmod(gy * 31, 10)
			if roll < 4:
				_try_prop("guarda_sol_mesa", ux, y, 0, "", true)
			elif roll < 6:
				_try_prop("guarda_sol", ux, y, 0, "", true)
				_try_prop("espreguicadeira", ux + (1 if west else -1), y, sea_rot, "", true)
			elif roll < 7:
				_try_prop("isopor", ux, y, 0, "isopor_praia", true)
			elif roll < 8:
				_try_prop("espreguicadeira", ux, y, sea_rot, "", true)


## The buildings facing the sea, doors towards the avenue, with forecourts.
func _orla_lots(west: bool, ox: int, oy: int) -> void:
	var from := CALCADAO_FROM + CALCADAO_W + AVENIDA_W + WALK_W
	var face := "w" if west else "e"
	for seg: Vector2i in _segments(0, SectorGen.S, 13, 20, 2, 3):
		var depth := rng.randi_range(10, 18)
		var lot_d0 := from + 3
		var x_a := _dx(lot_d0, west, ox)
		var x_b := _dx(lot_d0 + depth - 1, west, ox)
		var bx := mini(x_a, x_b)
		var r := Rect2i(bx, seg.x + 1, depth, seg.y - 1)
		if r.position.x < 0 or r.end.x > SectorGen.S or r.size.y < 8:
			continue
		# Forecourt between the sidewalk and the building.
		var fx0 := mini(_dx(from, west, ox), _dx(lot_d0 - 1, west, ox))
		var fx1 := maxi(_dx(from, west, ox), _dx(lot_d0 - 1, west, ox))
		var fore := Rect2i(fx0, seg.x, fx1 - fx0 + 1, seg.y)
		gen._paved_opt(fore, GroundStyle.choose("orla", "plaza", hash(Vector3i(gen.key.x, seg.x, gen._seed))), WorldData.Zone.COMMERCIAL)
		var btype := gen._weighted(PICKS_ORLA)
		var bid := gen._add_building(btype, r, face)
		if btype == "boteco" or btype == "padaria":
			var sign_x := r.position.x - 1 if west else r.end.x
			_try_prop("toldo_" + btype, sign_x, r.position.y + 1, 3 if west else 1, "", false)
		if bid > 0 and btype == "boteco":
			for k in 2:
				_try_prop("mesa_plastico", r.position.x - 2 if west else r.end.x + 1, r.position.y + 3 + k * 2, 0, "", true)
	# Behind the buildings: scrub up to the next ring.
	for y in SectorGen.S:
		for d in range(from + 21, LOTS_TO):
			var x := _dx(d, west, ox)
			if x < 0 or x >= SectorGen.S:
				continue
			if world.building_at(x, y) == 0 and rng.randf() < 0.03:
				_try_prop(["bush", "tree_coqueiro_jovem", "grass_tuft_0"][rng.randi() % 3], x, y, 0, "", true)


# --- Helpers ----------------------------------------------------------------------------

## Places [param prop] at (x, y) when every tile of its footprint is inside
## the sector, outside buildings, dry and empty; returns the object id or -1.
func _try_prop(prop: String, x: int, y: int, rot: int, loot: String, solid: bool) -> int:
	var f := bgen.foot(prop, rot)
	for yy in range(y, y + f.y):
		for xx in range(x, x + f.x):
			if not _tile_free(xx, yy):
				return -1
	return bgen.place_prop(prop, x, y, rot, loot, solid)


## True when (x, y) is inside the sector, not in a building, not solid, dry
## and holds no object.
func _tile_free(x: int, y: int) -> bool:
	if not world.in_bounds(x, y):
		return false
	for k in _keep_clear:
		if k.has_point(Vector2i(x, y)):
			return false
	var i := world.idx(x, y)
	return world.building[i] == 0 and world.solid[i] == 0 and not world.is_water(x, y) \
		and (world.obj_at.get(i, []) as Array).is_empty()


## Splits [code][start, start + total)[/code] into runs of [param lo]..[param hi]
## tiles separated by gaps of [param gap_lo]..[param gap_hi]; the last run
## absorbs a tail too short for another one. Returns (start, length) pairs.
func _segments(start: int, total: int, lo: int, hi: int, gap_lo: int, gap_hi: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var p := start
	var end := start + total
	while end - p >= lo:
		var n := rng.randi_range(lo, hi)
		if end - p - n < lo + gap_lo:
			n = end - p
		out.append(Vector2i(p, mini(n, end - p)))
		p += n + rng.randi_range(gap_lo, gap_hi)
	return out


## Weighted pick from rows [name, weight, ...].
func _weighted_row(rows: Array) -> Array:
	var total := 0
	for r: Array in rows:
		total += int(r[1])
	var roll := rng.randi() % maxi(total, 1)
	for r: Array in rows:
		roll -= int(r[1])
		if roll < 0:
			return r
	return rows[0]


## Weighted pick from rows [name, weight, loot].
func _weighted_row3(rows: Array) -> Array:
	return _weighted_row(rows)
