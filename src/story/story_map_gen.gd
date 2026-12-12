class_name StoryMapGen
extends SectorGen
## The story mode's own map, the Vale do Turvo: 12 x 12 sectors laid out
## by hand in assets/data/story/story_map.json. Sectors outside the plan are
## never loaded ([member SectorStreamer.story_map]).
##
## The plan gives, per sector, a district code ("grid"), the roads that run
## along sector borders ("roads"), the Rio Turvo ("river") and the Ribeirão
## ("stream"), and the landmark buildings the chapters happen in
## ("buildings", placed at fixed rects so the named "places" line up). Filler
## districts reuse the open world's builders ([SectorGen]).
##
## The map is the same in every story game: the plan's "seed" replaces the
## save's seed.

const SIDE_OFFSET := {"n": Vector2i(0, -1), "s": Vector2i(0, 1), "w": Vector2i(-1, 0), "e": Vector2i(1, 0)}
## District codes of the grid and the open-world district each one uses.
const CODE_DISTRICT := {"F": "forest", "f": "forest", "C": "country", "S": "suburb", "U": "urban",
	"D": "downtown", "W": "farm", "R": "country", "L": "urban"}
## Ground and open-world district of each landmark builder.
const BUILDER_DISTRICT := {"quimica": "industrial", "subestacao": "industrial", "eta": "industrial",
	"frigorifico": "industrial", "pedreira": "country", "cemiterio": "country", "sitio_casa": "farm",
	"sitio_galpao": "farm", "cordao_n": "country", "cordao_s": "country"}

const CORDON_TRUCK := "army_truck"

var _plan: Dictionary = {}
var _local := Vector2i.ZERO
var _code := "C"
var _builder := ""


## Map-local sector (0..size-1) of world sector [param k].
static func local_of(k: Vector2i) -> Vector2i:
	return k - StoryData.origin_sector()


## District code of map-local sector [param l] ("" outside the map).
static func code_at(l: Vector2i) -> String:
	var grid: Array = StoryData.map_plan().get("grid", [])
	if l.y < 0 or l.y >= grid.size():
		return ""
	var row := str(grid[l.y])
	if l.x < 0 or l.x >= row.length():
		return ""
	return row[l.x]


## Landmark builder of map-local sector [param l] ("" when none).
static func builder_at(l: Vector2i) -> String:
	for lm: Dictionary in StoryData.map_plan().get("landmarks", []):
		var s: Array = lm["sector"]
		if int(s[0]) == l.x and int(s[1]) == l.y:
			return str(lm["builder"])
	return ""


## Half-width of the road along side [param side] of map-local sector
## [param l] (0 when none). Roads in the plan run on sector borders: "h": r is
## the border above row r, "v": c the border left of column c; their range
## [x0, x1) / [y0, y1) counts sectors.
static func road_width(l: Vector2i, side: String) -> int:
	var nb: Vector2i = l + SIDE_OFFSET[side]
	if code_at(nb) == "":
		return 0
	for r: Dictionary in StoryData.map_plan().get("roads", []):
		if r.has("h") and side in ["n", "s"]:
			var line := l.y if side == "n" else l.y + 1
			if int(r["h"]) == line and l.x >= int(r["x0"]) and l.x < int(r["x1"]):
				return int(r.get("w", 3))
		elif r.has("v") and side in ["w", "e"]:
			var col := l.x if side == "w" else l.x + 1
			if int(r["v"]) == col and l.y >= int(r["y0"]) and l.y < int(r["y1"]):
				return int(r.get("w", 3))
	return 0


func generate_sector(k: Vector2i, seed_v: int) -> MapCanvas:
	_plan = StoryData.map_plan()
	seed_v = int(_plan.get("seed", 2004))
	key = k
	_seed = seed_v
	_local = local_of(k)
	rng.seed = hash(Vector3i(k.x, k.y, seed_v))
	world = MapCanvas.new()
	world.setup(S, S)
	bgen = BuildingGen.new(world, rng)
	_code = code_at(_local)
	_builder = builder_at(_local) if _code == "L" else ""
	district_name = BUILDER_DISTRICT.get(_builder, CODE_DISTRICT.get(_code, "country"))
	urban_roads = _urbanish(district_name) or _code == "L"
	ground_style = GroundStyle.for_area(district_name, hash(Vector3i(k.x, k.y, seed_v)))
	for side: String in ["n", "s", "w", "e"]:
		roads[side] = road_width(_local, side)
	inner = Rect2i(roads["w"], roads["n"], S - roads["w"] - roads["e"], S - roads["n"] - roads["s"])
	_base_terrain()
	_br = null
	match _code:
		"F":
			_forest(0.3)
		"f":
			_forest(0.16)
		"S":
			_suburb()
		"U":
			_city("urban")
		"D":
			_city("downtown")
		"W":
			_farmstead()
		"R":
			_riverbank()
		"L":
			_landmark()
		_:
			_country()
	_river()
	_stream()
	_sector_roads()
	if urban_roads:
		_lamps()
	_road_cars()
	return world


# --- Water ---------------------------------------------------------------------

## Rio Turvo: a band down the plan's river column, meandering by world row.
func _river() -> void:
	var rv: Dictionary = _plan.get("river", {})
	if rv.is_empty() or _local.x != int(rv["column"]):
		return
	var amp := float(rv.get("meander", 4))
	for y in S:
		var gy := key.y * S + y
		var shift := (_vnoise(0.0, gy / 40.0, _seed + 61) - 0.5) * 2.0 * amp
		var x0 := int(round(float(rv["x0"]) + shift))
		var x1 := int(round(float(rv["x1"]) + shift))
		for x in range(x0 - 2, x1 + 2):
			if x < 0 or x >= S:
				continue
			_wet(x, y, x >= x0 and x < x1)


## Ribeirão: a narrow creek along one sector row, from its source to the river.
func _stream() -> void:
	var st: Dictionary = _plan.get("stream", {})
	if st.is_empty() or _local.y != int(st["row"]) or _local.x < int(st["x0"]) or _local.x >= int(st["x1"]):
		return
	var src: Array = st.get("source", [])
	var start := 0
	if src.size() == 4 and _local == Vector2i(int(src[0]), int(src[1])):
		start = int(src[2])
	var half := int(st.get("width", 3)) / 2
	for x in range(start, S):
		var gx := key.x * S + x
		var cy := int(st["y"]) + int(round((_vnoise(gx / 22.0, 0.5, _seed + 67) - 0.5) * 6.0))
		for y in range(cy - half - 1, cy + half + 2):
			if y >= 0 and y < S:
				_wet(x, y, absi(y - cy) <= half)


## Water at ([param x], [param y]), or a muddy bank when [param water] is false.
## Buildings are never flooded.
func _wet(x: int, y: int, water: bool) -> void:
	var i := world.idx(x, y)
	if world.building[i] != 0:
		return
	for oid in world.obj_at.get(i, []).duplicate():
		world.remove_object(oid)
	if water:
		world.floor[i] = world.floor_id(_v("water", 3))
		world.zone[i] = WorldData.Zone.WATER
	elif world.zone[i] != WorldData.Zone.WATER:
		world.floor[i] = world.floor_id("mud_0" if rng.randf() < 0.6 else _v("dirt", 2))
		world.zone[i] = WorldData.Zone.PARK


func _riverbank() -> void:
	world.fill_zone(inner, WorldData.Zone.PARK)
	_scatter_trees(inner, 0.05)


# --- Landmarks -----------------------------------------------------------------

func _landmark() -> void:
	match _builder:
		"quimica", "subestacao", "eta", "frigorifico":
			_paved_role(inner, "yard", WorldData.Zone.INDUSTRIAL)
		"cemiterio", "pedreira", "cordao_n", "cordao_s":
			pass
		"sitio_casa", "sitio_galpao":
			world.fill_zone(inner, WorldData.Zone.FARM)
		_:
			_paved_role(inner, "plaza", WorldData.Zone.COMMERCIAL)
	for id: String in _plan.get("buildings", {}).keys():
		var b: Dictionary = _plan["buildings"][id]
		var s: Array = b["sector"]
		if Vector2i(int(s[0]), int(s[1])) != _local:
			continue
		var r: Array = b["rect"]
		var rect := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
		_add_building(str(b["type"]), rect, str(b["face"]))
		_lot_extras(str(b["type"]), rect, rect.grow(4).intersection(inner), str(b["face"]), Rect2i())
	match _builder:
		"quimica":
			_fence(inner.grow(-1), "fence_chain", "e")
			_props(["oil_barrel", "pipe_stack", "pallet", "water_tank"], 10, "warehouse_crate")
		"subestacao":
			_fence(inner.grow(-2), "fence_chain", "s")
			# Rows of transformers and the poles that feed them.
			for row in 3:
				for i in 7:
					_prop_at("generator", 10 + i * 6, 10 + row * 9)
					_prop_at("poste_eletrico", 12 + i * 6, 14 + row * 9)
			_prop_at("water_tank", 50, 44)
			for i in 4:
				_prop_at("oil_barrel", 44 + i, 50)
			add_vehicle("pickup_gray", Vector2(20.0, 50.0), 0.0, 0.4)
		"radio":
			_prop_at("radio_mast", 46, 14)
			_prop_at("generator", 41, 22)
		"hospital":
			for i in 3:
				add_vehicle("van_white", Vector2(16.0 + i * 12.0, 46.0), PI * 0.5, rng.randf_range(0.3, 0.8))
			# The triage camp of the first days: tents, cots, bags, barriers.
			for i in 4:
				_prop_at("tent_army", 14 + i * 9, 52)
				_prop_at("cot", 16 + i * 9, 56)
			for i in 8:
				_prop_at("body_bag", 12 + i * 3, 59)
			for i in 6:
				_prop_at("barreira_listrada" if i % 2 else "traffic_cone", 10 + i * 8, 44)
			add_vehicle("wreck_burnt", Vector2(50.0, 54.0), 0.6, 0.0)
			_props(["traffic_cone", "body_bag", "bench", "trash_can", "medical_cabinet"], 10, "trash")
		"centro_girassol", "centro_farmacia", "recanto", "clube":
			_props(["bench", "trash_can", "floreira", "orelhao"], 5, "trash")
		"cordao_n", "cordao_s":
			_cordon()
		"escola", "posto_policial":
			_props(["bench", "flag_pole"], 3)
		"oficina":
			_prop_at("monte_areia", 30, 40)
			_props(["tire_stack", "oil_barrel", "car_lift"], 5)
		"eta":
			for i in 3:
				_prop_at("water_tank", 20 + i * 8, 34)
			_props(["pipe_stack", "oil_barrel"], 5)
		"pedreira":
			_quarry()
		"cemiterio":
			_cemetery()
		"frigorifico":
			_fence(inner.grow(-1), "fence_chain", "n")
			_props(["pallet", "freezer_chest", "oil_barrel"], 6, "warehouse_crate")
			add_vehicle("pickup_gray", Vector2(28.0, 40.0), 0.0, 0.7)
		"sitio_casa":
			_prop_at("well", 40, 40)
			_props(["hay_bale", "log_pile", "varal"], 5)
		"sitio_galpao":
			_crop_field(Rect2i(30, 12, 26, 18))
			_props(["hay_bale"], 4)
	_fill_landmark_sector()


## Named places of this sector (local tiles): kept clear by the fillers.
func _sector_places() -> Array:
	var out: Array = []
	for id: String in (_plan.get("places", {}) as Dictionary).keys():
		var pl: Dictionary = _plan["places"][id]
		var s: Array = pl["sector"]
		if Vector2i(int(s[0]), int(s[1])) == _local:
			var at: Array = pl["at"]
			out.append(Vector2i(int(at[0]), int(at[1])))
	return out


## Whether [param r] is open ground: inside the sector, off the roads, clear
## of every building (with a margin) and of the named places.
func _open_lot(r: Rect2i, places: Array) -> bool:
	if not inner.encloses(r):
		return false
	for b: Dictionary in world.buildings:
		var br: Array = b["rect"]
		if Rect2i(int(br[0]), int(br[1]), int(br[2]), int(br[3])).grow(4).intersects(r):
			return false
	for p: Vector2i in places:
		if r.grow(5).has_point(p):
			return false
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i := world.idx(x, y)
			if world.solid[i] != 0 or world.zone[i] == WorldData.Zone.ROAD or world.is_water(x, y):
				return false
	return true


## The empty ground around a landmark: houses and small shops in the town,
## stacks and parked trucks in the industrial yards, trees and props left over.
func _fill_landmark_sector() -> void:
	if _builder in ["cordao_n", "cordao_s", "pedreira", "cemiterio"]:
		_scatter_trees(inner, 0.025)
		return
	var places := _sector_places()
	var industrial := _builder in ["quimica", "subestacao", "eta", "frigorifico"]
	var farm := _builder in ["sitio_casa", "sitio_galpao"]
	var lw := 16
	var lh := 20
	var y := inner.position.y + 2
	while y + lh <= inner.end.y - 1:
		var x := inner.position.x + 2
		while x + lw <= inner.end.x - 1:
			var lot := Rect2i(x, y, lw, lh)
			if _open_lot(lot, places):
				var face := "s" if lot.get_center().y > S / 2 else "n"
				if industrial:
					_yard_stack(lot)
				elif farm:
					_crop_field(lot.grow(-2))
				elif rng.randf() < 0.6:
					_lot_house(lot, face)
				elif _shop_lot(lot, face, PICKS["suburb_shop"], "sidewalk") == 0:
					_lot_house(lot, face)
				x += lw + 1
			else:
				x += 4
		y += 6
	# Whatever is still open gets trees, benches and litter.
	if industrial:
		_props(["oil_barrel", "pallet", "crate_wood", "tire_stack", "pipe_stack"], 14, "warehouse_crate")
	elif not farm:
		_props(["bench", "trash_can", "floreira", "tree_oak", "bush", "tree_oak", "orelhao"], 14, "trash")
	_scatter_trees(inner, 0.02)


## An industrial yard lot: pallets, barrels and a parked truck or container.
func _yard_stack(lot: Rect2i) -> void:
	for i in rng.randi_range(5, 9):
		var px := rng.randi_range(lot.position.x + 1, lot.end.x - 2)
		var py := rng.randi_range(lot.position.y + 1, lot.end.y - 2)
		if world.solid[world.idx(px, py)] == 0:
			var p: String = ["pallet", "oil_barrel", "crate_wood", "tire_stack", "pipe_stack"][rng.randi() % 5]
			bgen.place_prop(p, px, py, 0, "warehouse_crate" if p in ["pallet", "crate_wood"] else "")
	if rng.randf() < 0.6:
		add_vehicle(["pickup_gray", "van_white", "army_truck"][rng.randi() % 2], Vector2(lot.get_center()), rng.randf() * TAU, rng.randf_range(0.1, 0.5))


## A prop at local ([param x], [param y]) when the tile is free.
func _prop_at(prop: String, x: int, y: int, loot: String = "") -> void:
	if world.in_bounds(x, y) and world.solid[world.idx(x, y)] == 0 and world.building_at(x, y) == 0 \
			and world.zone[world.idx(x, y)] != WorldData.Zone.ROAD:
		bgen.place_prop(prop, x, y, 0, loot)


## [param n] props picked from [param list] at free spots inside the sector.
func _props(list: Array, n: int, loot: String = "") -> void:
	for i in n:
		var x := rng.randi_range(inner.position.x + 1, inner.end.x - 2)
		var y := rng.randi_range(inner.position.y + 1, inner.end.y - 2)
		# Keep a ring clear around buildings so no door gets blocked.
		var near := false
		for b: Dictionary in world.buildings:
			var br: Array = b["rect"]
			if Rect2i(int(br[0]), int(br[1]), int(br[2]), int(br[3])).grow(2).has_point(Vector2i(x, y)):
				near = true
				break
		if not near:
			_prop_at(str(list[rng.randi() % list.size()]), x, y, loot)


## A fence around [param r] with a 5-tile gap in the middle of side [param gate].
func _fence(r: Rect2i, material: String, gate: String) -> void:
	var cx := r.position.x + r.size.x / 2
	var cy := r.position.y + r.size.y / 2
	for x in range(r.position.x, r.end.x):
		for pair: Array in [[r.position.y, "n"], [r.end.y, "s"]]:
			if pair[1] == gate and absi(x - cx) <= 2:
				continue
			if world.building_at(x, pair[0]) == 0 and world.building_at(x, int(pair[0]) - 1) == 0:
				world.set_edge(WorldData.Side.N, x, pair[0], material, WorldData.Kind.FENCE)
	for y in range(r.position.y, r.end.y):
		for pair: Array in [[r.position.x, "w"], [r.end.x, "e"]]:
			if pair[1] == gate and absi(y - cy) <= 2:
				continue
			if world.building_at(pair[0], y) == 0 and world.building_at(int(pair[0]) - 1, y) == 0:
				world.set_edge(WorldData.Side.W, pair[0], y, material, WorldData.Kind.FENCE)


## The Army's cordon east of the bridge: sandbags, barriers, tents, a tower.
func _cordon() -> void:
	var north := _builder == "cordao_n"
	var y_line := 52 if north else 10
	for x in range(6, 58, 2):
		if absi(x - 22) <= 2:
			continue
		_prop_at("hesco" if x % 6 == 0 else "sandbags", x, y_line)
	_prop_at("concrete_barrier", 20, y_line)
	_prop_at("concrete_barrier", 24, y_line)
	_prop_at("watchtower", 40, y_line - 6 if north else y_line + 6)
	for i in 3:
		_prop_at("tent_army", 12 + i * 12, 30)
	_props(["military_crate", "razor_wire", "tank_trap"], 8, "military_crate")
	add_vehicle(CORDON_TRUCK, Vector2(34.0, 22.0), 0.0, 0.9)


func _quarry() -> void:
	for y in range(inner.position.y, inner.end.y):
		for x in range(inner.position.x, inner.end.x):
			if rng.randf() < 0.8:
				world.set_floor(x, y, _v("gravel", 2) if rng.randf() < 0.6 else _v("dirt", 2))
	world.fill_zone(inner, WorldData.Zone.INDUSTRIAL)
	_props(["boulder", "boulder", "rock", "rubble"], 22)
	if _local.x == 2:
		_prop_at("portable_toilet", 34, 26)
		_prop_at("workbench", 26, 26)
		add_vehicle("pickup_gray", Vector2(36.0, 34.0), 0.0, 0.5)


func _cemetery() -> void:
	world.fill_zone(inner, WorldData.Zone.PARK)
	for y in range(14, 48, 3):
		for x in range(10, 36, 3):
			if world.building_at(x, y) == 0:
				_prop_at("rock" if (x + y) % 4 else "flowers", x, y)
	_fence(Rect2i(8, 10, 32, 42), "fence_picket", "s")


## A sítio of the valley: house, barn and shed up front, an orchard, a fenced
## pasture with hay and a smaller vegetable field behind (the open world's
## farmstead is one big field).
func _farmstead() -> void:
	world.fill_zone(inner, WorldData.Zone.FARM)
	var top := inner.position.y + 2
	var hx := inner.position.x + 3
	_add_building("house", Rect2i(hx, top, rng.randi_range(10, 12), rng.randi_range(8, 10)), "s")
	var bx := hx + 16
	if bx + 14 < inner.end.x:
		_add_building("barn", Rect2i(bx, top, rng.randi_range(12, 14), rng.randi_range(10, 11)), "s")
	var shed_x := bx + 18
	if shed_x + 9 < inner.end.x:
		_add_building("casa_favela", Rect2i(shed_x, top + 1, 8, 7), "s")
	# Yard: packed dirt, a well, a washing line, firewood, a pickup.
	for y in range(top, top + 16):
		for x in range(inner.position.x + 1, inner.end.x - 1):
			if world.building_at(x, y) == 0 and rng.randf() < 0.45:
				world.set_floor(x, y, _v("dirt", 2))
	_prop_at("well", hx + 4, top + 13)
	_prop_at("varal", hx + 9, top + 13)
	_prop_at("log_pile", hx + 1, top + 13)
	_prop_at("caixa_dagua_suporte", hx + 13, top + 13)
	for i in 4:
		_prop_at("hay_bale", bx + 2 + i * 2, top + 13 + i % 2)
	var truck := add_vehicle("pickup_green", Vector2(hx + 2.0, top + 15.0), 0.0, rng.randf_range(0.4, 0.9))
	if not truck.is_empty():
		truck["locked"] = rng.randf() < 0.4
	var back := top + 18
	var mid := inner.position.x + inner.size.x / 2
	# Orchard on the left: rows of fruit trees.
	for y in range(back + 1, inner.end.y - 3, 4):
		for x in range(inner.position.x + 3, mid - 2, 4):
			_prop_at("tree_oak" if (x + y) % 3 else "tree_birch", x, y)
	# Vegetable field on the right, half the depth; pasture with hay after it.
	var field := Rect2i(mid + 1, back, inner.end.x - mid - 4, (inner.end.y - back) / 2 - 1)
	if field.size.x >= 8 and field.size.y >= 6:
		_crop_field(field)
	var pasture := Rect2i(mid + 1, field.end.y + 2, inner.end.x - mid - 4, inner.end.y - field.end.y - 5)
	if pasture.size.y >= 4:
		_fence(pasture, "fence_wood", "w")
		for i in 5:
			_prop_at("hay_bale", rng.randi_range(pasture.position.x + 1, pasture.end.x - 2), rng.randi_range(pasture.position.y + 1, pasture.end.y - 2))
	_scatter_trees(Rect2i(inner.position.x, inner.position.y, inner.size.x, 18), 0.03)
