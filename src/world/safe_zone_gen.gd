class_name SafeZoneGen
extends RefCounted
## Generates one quarter of a safe zone: a 2 x 2-sector walled compound at
## each end of the map (see [constant SectorGen.SAFE_ZONE_BLOCKS]) holding the
## best supplies in the game. The main highway ends at its gate.
##
## Each of the four sectors is generated on its own (sectors stream
## independently), so this class works from the sector's quadrant inside the
## block:
## [codeblock]
##  far-north  | near-north      near = the side facing the rest of the map,
##  -----------+-----------  <-  where the gate and the highway are
##  far-south  | near-south
## [/codeblock]
## (mirrored for the east block). Near-north: headquarters (a safehouse) with
## the flag and radio mast. Near-south: the supply depot, a motor pool of
## ready-to-drive vehicles and fuel pumps. Far-north: a tent camp with a
## crop field, a well and a water tank. Far-south: a second safehouse, a
## market and a generator. Concrete walls run around the block, watchtowers
## stand on its corners and a 6-tile avenue crosses it from the gate.
##
## No zombies spawn inside (see [ZombieManager]).
##
## Usage (inside [SectorGen]): [code]SafeZoneGen.new(self).build()[/code]

## Hit points of each leaf of the gate; the walls themselves cannot be broken.
const GATE_HP := 400.0
## Vehicles of the motor pool (always fuelled, unlocked, key in the ignition).
const POOL_VEHICLES := ["army_truck", "army_jeep", "pickup_green", "van_white", "army_jeep"]
## Size of one orderly area in a yard (see [method _yard]).
const YARD_CELL := Vector2i(14, 10)
## What a yard area can hold.
const YARD_THEMES := ["tents", "tents", "utility", "garden", "stack", "defense", "rest", "rest"]

var gen: SectorGen
var world: MapCanvas
var rng: RandomNumberGenerator
var bgen: BuildingGen
var filler: LotFiller
## Quadrant of this sector inside the block (0 or 1 on each axis).
var q := Vector2i.ZERO
## Side ("e" or "w") of the block facing the rest of the map.
var near_side := "e"
## True for the two sectors on the gate side.
var is_near := false
## True for the two sectors north of the avenue.
var is_north := false
## Wall line of this sector (the block's outer boundary where it passes here).
var wall := Rect2i()
## Ground left for buildings and yards (inside the walls, off the avenue).
var area := Rect2i()


func _init(g: SectorGen) -> void:
	gen = g
	world = g.world
	rng = g.rng
	bgen = g.bgen
	filler = LotFiller.new(g)


## Builds this sector's quarter of the safe zone.
func build() -> void:
	var zi := SectorGen.safe_zone_index(gen.key)
	q = gen.key - SectorGen.SAFE_ZONE_BLOCKS[zi]
	near_side = SectorGen.SAFE_ZONE_GATES[zi]
	is_near = (q.x == 1) == (near_side == "e")
	is_north = q.y == 0
	_ground()
	_walls()
	_avenue()
	if is_near and is_north:
		_headquarters()
	elif is_near:
		_depot()
	elif is_north:
		_camp()
	else:
		_market()
	_lamps()


# --- Layout --------------------------------------------------------------------

func _ground() -> void:
	var r := gen.inner
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var roll := rng.randf()
			world.set_floor(x, y, gen._v("grass", 4) if roll < 0.7 else (gen._v("grass_dry", 2) if roll < 0.88 else gen._v("dirt", 2)))
	world.fill_zone(r, WorldData.Zone.CIVIC)
	# A road-less outer side borders the coast: pull the wall in one tile,
	# because an edge on the sector's far boundary belongs to the next sector.
	wall = r
	if q.x == 0 and int(gen.roads["w"]) == 0:
		wall = Rect2i(wall.position.x + 1, wall.position.y, wall.size.x - 1, wall.size.y)
	if q.x == 1 and int(gen.roads["e"]) == 0:
		wall = Rect2i(wall.position.x, wall.position.y, wall.size.x - 1, wall.size.y)
	var top := wall.position.y + 3 if is_north else 4
	var bottom := SectorGen.S - 5 if is_north else wall.end.y - 3
	var left := wall.position.x + (3 if q.x == 0 else 1)
	var right := wall.end.x - (3 if q.x == 1 else 1)
	area = Rect2i(left, top, right - left, bottom - top)


## Concrete walls along the block's outer sides, the gate on the near side
## and watchtowers on the outer corners.
func _walls() -> void:
	var gate_rows := [61, 62, 63] if is_north else [0, 1, 2]
	if is_north:
		for x in range(wall.position.x, wall.end.x):
			world.set_edge(WorldData.Side.N, x, wall.position.y, "concrete", WorldData.Kind.WALL)
	else:
		for x in range(wall.position.x, wall.end.x):
			world.set_edge(WorldData.Side.N, x, wall.end.y, "concrete", WorldData.Kind.WALL)
	var wx := wall.position.x if q.x == 0 else wall.end.x
	var outer_is_near := is_near
	for y in range(wall.position.y, wall.end.y):
		if outer_is_near and y in gate_rows:
			world.add_door(WorldData.Side.W, wx, y, "concrete", "metal", false, GATE_HP)
			world.doors[world.edge_key(WorldData.Side.W, wx, y)]["open"] = true
		else:
			world.set_edge(WorldData.Side.W, wx, y, "concrete", WorldData.Kind.WALL)
	# Watchtower in the outer corner, a second one by the gate.
	var cx := wall.position.x + 1 if q.x == 0 else wall.end.x - 3
	var cy := wall.position.y + 1 if is_north else wall.end.y - 3
	filler._prop("watchtower", cx, cy, 0, "")
	if is_near:
		var gy := 56 if is_north else 6
		filler._prop("watchtower", cx, gy, 0, "")
		# Sandbags and barriers on the inside of the gate.
		var inward := 1 if q.x == 0 else -1
		var bx := wx + inward * 3 - (1 if inward < 0 else 0)
		for y in ([57, 58, 59] if is_north else [4, 5, 6]):
			filler._prop("sandbags", bx, y, 1, "")
		filler._prop("concrete_barrier", bx - inward * 2, 59 if is_north else 4, 0, "")


## The avenue from the gate across the block (rows 61-63 of the northern
## sectors and 0-2 of the southern ones), with a sidewalk on its edge.
func _avenue() -> void:
	var rows := {60: "sidewalk", 61: "asphalt", 62: "asphalt", 63: "line"} if is_north \
		else {0: "asphalt", 1: "asphalt", 2: "asphalt", 3: "sidewalk"}
	for y: int in rows.keys():
		for x in range(gen.inner.position.x, gen.inner.end.x):
			var kind: String = rows[y]
			var name := gen._gs("walk", x, y) if kind == "sidewalk" else \
				("asphalt_line_x" if kind == "line" and x % 3 != 0 else gen._v("asphalt", 3))
			world.set_floor(x, y, name)
			world.zone[world.idx(x, y)] = WorldData.Zone.ROAD


func _lamps() -> void:
	var y := 60 if is_north else 3
	for x in range(gen.inner.position.x + 4, gen.inner.end.x - 2, 9):
		if filler._free(x, y):
			var oid := bgen.place_prop("street_lamp", x, y, 0)
			world.objects[oid]["light"] = true


## A building of [param btype] centred on [param cx] with its front on the
## avenue, sized from [constant SectorGen.BSIZE]. Returns its rect.
func _building(btype: String, cx: int, max_w: int) -> Rect2i:
	var b: Array = SectorGen.BSIZE[btype]
	var bw := rng.randi_range(int(b[0]), mini(int(b[1]), max_w))
	var bh := rng.randi_range(int(b[2]), int(b[3]))
	var bx := clampi(cx - bw / 2, area.position.x, area.end.x - bw)
	var by := area.end.y - 4 - bh if is_north else area.position.y + 4
	var r := Rect2i(bx, by, bw, bh)
	gen._paved_role(Rect2i(r.position.x - 2, r.position.y - 2, r.size.x + 4, r.size.y + 4), "plaza", WorldData.Zone.CIVIC)
	gen._add_building(btype, r, "s" if is_north else "n")
	return r


# --- Quadrants -------------------------------------------------------------------

## Headquarters: a safehouse facing the avenue, the flag, a radio mast and
## a helicopter pad of painted concrete.
func _headquarters() -> void:
	var r := _building("safehouse", area.position.x + area.size.x / 2, area.size.x - 14)
	var front_y := r.end.y + 2
	filler._prop("flag_pole", r.position.x + r.size.x / 2 + 3, mini(front_y, area.end.y - 1), 0, "")
	filler._prop("radio_mast", r.end.x + 3, r.position.y + 1, 0, "")
	filler._prop("generator", r.end.x + 3, r.position.y + 5, 0, "")
	var pad := Rect2i(area.position.x + 1, area.position.y + 1, 9, 9)
	if pad.end.y < r.position.y - 2 or pad.end.x < r.position.x - 2:
		gen._paved_opt(pad, ["concrete", 3], WorldData.Zone.CIVIC)
		for i in 5:
			world.set_floor(pad.position.x + 2 + i, pad.position.y + 4, "parking_line_0")
			world.set_floor(pad.position.x + 2, pad.position.y + 2 + i, "parking_line_0")
			world.set_floor(pad.position.x + 6, pad.position.y + 2 + i, "parking_line_0")
	var yard := Rect2i(area.position.x, area.position.y, area.size.x, r.position.y - 3 - area.position.y)
	_yard(yard)
	_yard(Rect2i(area.position.x, r.position.y, r.position.x - 2 - area.position.x, r.size.y))
	_yard(Rect2i(r.end.x + 6, r.position.y, area.end.x - r.end.x - 6, r.size.y))


## Supply depot, the motor pool and the fuel island.
func _depot() -> void:
	var r := _building("depot", area.position.x + area.size.x / 3, area.size.x / 2)
	# Motor pool beside the depot, vehicles ready to go.
	var pool := Rect2i(r.end.x + 4, area.position.y + 2, area.end.x - r.end.x - 5, area.size.y - 4)
	if pool.size.x >= 8:
		gen._parking(pool, WorldData.Zone.CIVIC)
		var n := clampi(pool.size.x / 6, 1, POOL_VEHICLES.size())
		for i in n:
			var v := gen.add_vehicle(POOL_VEHICLES[i], Vector2(pool.position.x + 3.0 + i * 6.0, pool.position.y + 6.0),
				PI * 0.5, 0.95)
			_ready_to_drive(v)
		# Fuel island at the back of the pool.
		for i in 3:
			var px := pool.position.x + 2 + i * 4
			if px < pool.end.x - 1:
				var oid := filler._prop("gas_pump", px, pool.end.y - 3, 0, "")
				if oid > 0:
					world.objects[oid]["fuel"] = rng.randf_range(600.0, 900.0)
	# Crates stacked behind the depot.
	_yard(Rect2i(area.position.x, r.end.y + 2, r.end.x - area.position.x, area.end.y - r.end.y - 2))
	_yard(Rect2i(area.position.x, area.position.y, r.position.x - 2 - area.position.x, r.end.y - area.position.y))


## Tent camp with a crop field, a well and a water tank.
func _camp() -> void:
	var field := Rect2i(area.position.x + 2, area.position.y + 2, area.size.x / 2 - 2, area.size.y / 2 - 2)
	gen._crop_field(field)
	var tents := Rect2i(area.position.x + area.size.x / 2 + 2, area.position.y + 2, area.size.x / 2 - 4, area.size.y - 8)
	for y in range(tents.position.y, tents.end.y - 2, 5):
		for x in range(tents.position.x, tents.end.x - 2, 6):
			var tent := "tent_army" if rng.randf() < 0.5 else "tent_camp"
			filler._prop(tent, x, y, 0, "safezone_food" if rng.randf() < 0.5 else "safezone_gear")
			filler._prop("cot", x + 3, y, 0, "")
	var commons := Rect2i(area.position.x + 2, field.end.y + 3, area.size.x / 2 - 2, area.end.y - field.end.y - 4)
	filler._prop("well", commons.position.x + 2, commons.position.y + 1, 0, "")
	filler._prop("water_tank", commons.position.x + 6, commons.position.y + 1, 0, "")
	filler._prop("campfire", commons.position.x + 4, commons.position.y + 5, 0, "", false)
	_yard(Rect2i(commons.position.x + 9, commons.position.y, commons.size.x - 9, commons.size.y))
	_yard(Rect2i(tents.position.x, tents.end.y + 1, tents.size.x, area.end.y - tents.end.y - 1))


## Second safehouse, a street market and the generator shed.
func _market() -> void:
	var r := _building("safehouse", area.position.x + area.size.x / 3, area.size.x / 2)
	var stalls := Rect2i(r.end.x + 4, area.position.y + 2, area.end.x - r.end.x - 6, area.size.y - 6)
	for y in range(stalls.position.y, stalls.end.y - 1, 4):
		for x in range(stalls.position.x, stalls.end.x - 2, 5):
			filler._prop("market_stall", x, y, 0, ["safezone_food", "safezone_medical", "safezone_tools", "safezone_gear"][rng.randi() % 4])
	filler._prop("generator", r.position.x - 3 if r.position.x - 3 > area.position.x else r.end.x + 2, r.position.y + 1, 0, "")
	_yard(Rect2i(area.position.x, r.end.y + 2, r.end.x - area.position.x, area.end.y - r.end.y - 2))


# --- Yards -------------------------------------------------------------------------

## Fills open ground [param r] with a grid of small, orderly areas (tent
## rows, utilities, vegetable plots, supply stacks, rest areas, defences),
## so no part of the compound is an empty lawn.
func _yard(r: Rect2i) -> void:
	if r.size.x < YARD_CELL.x / 2 or r.size.y < YARD_CELL.y / 2:
		return
	var cols := maxi(1, r.size.x / YARD_CELL.x)
	var rows := maxi(1, r.size.y / YARD_CELL.y)
	var cw := r.size.x / cols
	var ch := r.size.y / rows
	for j in rows:
		for i in cols:
			var cell := Rect2i(r.position.x + i * cw + 1, r.position.y + j * ch + 1, cw - 2, ch - 2)
			if cell.size.x < 4 or cell.size.y < 4:
				continue
			match YARD_THEMES[rng.randi() % YARD_THEMES.size()]:
				"tents":
					_tent_rows(cell)
				"utility":
					_utility(cell)
				"garden":
					_garden(cell)
				"stack":
					_supply_stack(cell)
				"defense":
					_defense(cell)
				_:
					_rest_area(cell)


func _tent_rows(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y - 1, 4):
		for x in range(r.position.x, r.end.x - 1, 5):
			var tent := "tent_army" if rng.randf() < 0.6 else "tent_camp"
			filler._prop(tent, x, y, 0, "safezone_gear" if rng.randf() < 0.4 else "safezone_food")
			filler._prop("cot", x + 2, y, 0, "")


func _utility(r: Rect2i) -> void:
	var x := r.position.x
	var y := r.position.y
	for i in 3:
		filler._prop("portable_toilet", x + i, y, 0, "")
	filler._prop("water_tank", x + 4, y, 0, "")
	filler._prop("rain_collector", x + 7, y, 0, "")
	filler._prop("generator", x, y + 3, 0, "")
	filler._scatter(Rect2i(x, y + 2, r.size.x, r.size.y - 2), ["oil_barrel", "rain_collector", "crate_wood"],
		["", "", "safezone_tools"], rng.randi_range(2, 4))


func _garden(r: Rect2i) -> void:
	var plot := Rect2i(r.position.x + 1, r.position.y + 1, mini(r.size.x - 2, 12), mini(r.size.y - 2, 8))
	if plot.size.x >= 5 and plot.size.y >= 4 and filler._rect_clear(plot.grow(1)):
		gen._crop_field(plot)
	else:
		_rest_area(r)


func _supply_stack(r: Rect2i) -> void:
	var names := ["supply_crate", "military_crate", "pallet", "ammo_crate"]
	var loots := ["safezone_materials", "safezone_gear", "safezone_materials", "safezone_ammo"]
	for y in range(r.position.y, r.end.y - 1, 3):
		for x in range(r.position.x, r.end.x - 1, 3):
			if rng.randf() < 0.75:
				var k := rng.randi() % names.size()
				filler._prop(names[k], x, y, 0, loots[k])


func _defense(r: Rect2i) -> void:
	var y := r.position.y + r.size.y / 2
	for x in range(r.position.x, r.end.x - 1, 2):
		filler._prop("hesco" if rng.randf() < 0.5 else "sandbags", x, y, 0, "")
	filler._scatter(r, ["concrete_barrier", "sandbags", "ammo_crate"], ["", "", "safezone_ammo"], rng.randi_range(2, 3))


func _rest_area(r: Rect2i) -> void:
	var c := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	var fire := "campfire" if rng.randf() < 0.5 else "burn_barrel"
	filler._prop(fire, c.x, c.y, 0, "", fire == "burn_barrel")
	filler._scatter(r, ["picnic_table", "bench", "plant_pot", "tree_oak", "flowers"], ["", "", "", "", ""], rng.randi_range(4, 7))


func _ready_to_drive(v: Dictionary) -> void:
	if v.is_empty():
		return
	v["fuel"] = float(v["fuel_max"])
	v["battery"] = 1.0
	v["engine"] = rng.randf_range(0.85, 1.0)
	v["body"] = rng.randf_range(0.8, 1.0)
	v["tires"] = [1.0, 1.0, 1.0, 1.0]
	v["locked"] = false
	v["key_in"] = true
	v["alarm"] = false
	v["trunk"]["loot"] = "safezone_gear"
	v["trunk"]["cap"] = 60.0
