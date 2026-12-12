class_name LotFiller
extends RefCounted
## Fills the empty ground around buildings, and open countryside, with
## random small constructions and leftovers of the outbreak: extra shops and
## houses, parking lots, pocket parks, construction sites, street markets,
## survivor camps, military checkpoints, ruins, junkyards and hidden weapon
## caches.
##
## Works on the [MapCanvas] of the sector [SectorGen] is generating, with the
## generator's seeded RNG, so a sector still regenerates identically.
##
## Usage (inside [SectorGen]):
## [codeblock]
## LotFiller.new(self).fill_lot(lot, building_rect, apron, "n")
## [/codeblock]

## Smallest strip (tiles) that gets an extra building.
const ANNEX_MIN := Vector2i(11, 11)
## Chance that a strip big enough for an extra building gets one.
const ANNEX_CHANCE := 0.75
## Chance that any filled area also hides a weapon cache.
const CACHE_CHANCE := 0.12
## Extra buildings per district ([type, weight, ...]); sizes come from SectorGen.BSIZE.
const ANNEX_PICKS := {
	"downtown": ["bakery", 3, "pharmacy", 3, "bar", 3, "clothing", 4, "gun_store", 2, "restaurant", 1, "house", 1],
	"urban": ["house", 3, "bakery", 2, "pharmacy", 2, "bar", 2, "gun_store", 2, "clothing", 3],
	"suburb": ["house", 6, "bakery", 1, "gun_store", 1, "bar", 1, "clothing", 1],
	"industrial": ["mechanic", 3, "hardware", 1, "gun_store", 1, "house", 1],
	"country": ["house", 4, "barn", 2, "gun_store", 1],
	# Brazilian regions (see BrGen)
	"favela": ["casa_favela", 6, "boteco", 1],
	"metro": ["casa_favela", 4, "boteco", 2, "padaria", 1],
	"comercio": ["casa_favela", 3, "boteco", 3, "padaria", 2, "pharmacy", 1, "clothing", 1],
	"feira": ["casa_favela", 3, "boteco", 3, "padaria", 2],
	"carnaval": ["casa_favela", 3, "boteco", 4, "padaria", 1],
	"orla": ["boteco", 2, "padaria", 1, "casa_favela", 1],
}
const CIVIL_CARS := ["sedan_red", "sedan_blue", "sedan_white", "sedan_black", "pickup_gray", "van_white", "pickup_green"]

var gen: SectorGen
var world: MapCanvas
var rng: RandomNumberGenerator
var bgen: BuildingGen
var district := ""


func _init(g: SectorGen) -> void:
	gen = g
	world = g.world
	rng = g.rng
	bgen = g.bgen
	district = g.district_name


# --- Entry points ------------------------------------------------------------

## Fills the parts of [param lot] not taken by the building [param b] or its
## front [param apron]; [param face] is the street side ("n" or "s").
func fill_lot(lot: Rect2i, b: Rect2i, apron: Rect2i, face: String) -> void:
	var y0 := apron.end.y if face == "n" else lot.position.y
	var y1 := lot.end.y if face == "n" else apron.position.y
	var left := Rect2i(lot.position.x, y0, b.position.x - 2 - lot.position.x, y1 - y0)
	var right := Rect2i(b.end.x + 2, y0, lot.end.x - b.end.x - 2, y1 - y0)
	var back := Rect2i(b.position.x - 1, b.end.y + 2, b.size.x + 2, lot.end.y - b.end.y - 2) if face == "n" \
		else Rect2i(b.position.x - 1, lot.position.y, b.size.x + 2, b.position.y - 2 - lot.position.y)
	for r: Rect2i in [left, right]:
		fill_rect(r, face, true)
	fill_rect(back, face, false)


## Fills [param r] with one random filler (an extra building when
## [param allow_building] and it fits, otherwise a yard filler).
func fill_rect(r: Rect2i, face: String, allow_building: bool) -> void:
	if r.size.x < 2 or r.size.y < 2:
		return
	if allow_building and r.size.x >= ANNEX_MIN.x and r.size.y >= ANNEX_MIN.y and rng.randf() < ANNEX_CHANCE:
		var used := _annex(r, face)
		if used.size.x > 0:
			var rest := Rect2i(r.position.x, used.end.y + 2, r.size.x, r.end.y - used.end.y - 2) if face == "n" \
				else Rect2i(r.position.x, r.position.y, r.size.x, used.position.y - 2 - r.position.y)
			if rest.size.x >= 3 and rest.size.y >= 3:
				fill_rect(rest, face, false)
			return
	if r.size.x < 3 or r.size.y < 3:
		_litter(r, 2)
		return
	if gen._br != null:
		# Brazilian regions have their own yards (see BrGen.yard).
		gen._br.yard(r, face)
		if rng.randf() < CACHE_CHANCE:
			weapon_cache(r)
		return
	match _pick_yard(r):
		"parking":
			parking(r)
		"park":
			park(r)
		"construction":
			construction(r)
		"market":
			market(r)
		"camp":
			camp(r)
		"checkpoint":
			checkpoint(r)
		"junkyard":
			junkyard(r)
		_:
			ruins(r)
	if rng.randf() < CACHE_CHANCE:
		weapon_cache(r)


## Scatters 1-3 points of interest over open countryside in [param area].
func wild_sites(area: Rect2i) -> void:
	for i in rng.randi_range(1, 3):
		var w := rng.randi_range(9, 14)
		var h := rng.randi_range(8, 12)
		var r := Rect2i(rng.randi_range(area.position.x + 1, area.end.x - w - 1),
			rng.randi_range(area.position.y + 1, area.end.y - h - 1), w, h)
		if not _rect_clear(r):
			continue
		match ["camp", "camp", "crash", "supply_drop", "hunting_stand", "checkpoint", "ruins", "quarry"][rng.randi() % 8]:
			"camp":
				camp(r)
			"crash":
				crash_site(r)
			"supply_drop":
				supply_drop(r)
			"hunting_stand":
				hunting_stand(r)
			"checkpoint":
				checkpoint(r)
			"quarry":
				quarry(r)
			_:
				ruins(r)
		if rng.randf() < CACHE_CHANCE:
			weapon_cache(r)


# --- Fillers -------------------------------------------------------------------

## Small car park with parked and burnt cars.
func parking(r: Rect2i) -> void:
	gen._parking(r, WorldData.Zone.COMMERCIAL)
	var horizontal := r.size.x >= r.size.y
	var n := maxi(1, (r.size.x if horizontal else r.size.y) / 4)
	for i in n:
		if rng.randf() < 0.35:
			continue
		var t := 2.0 + i * 4.0
		var pos := Vector2(r.position.x + t, r.position.y + r.size.y * 0.5) if horizontal \
			else Vector2(r.position.x + r.size.x * 0.5, r.position.y + t)
		var model: String = "wreck_burnt" if rng.randf() < 0.18 else CIVIL_CARS[rng.randi() % CIVIL_CARS.size()]
		gen.add_vehicle(model, pos, (PI * 0.5 if horizontal else 0.0) + rng.randf_range(-0.2, 0.2), rng.randf_range(0.2, 0.9))
	for i in rng.randi_range(0, 2):
		_scatter(r, ["shopping_cart", "trash_can", "traffic_cone"], ["trash", "trash", ""], 1)
	_blood(r, rng.randi_range(0, 3))


## Pocket park: grass, trees, benches, a picnic table and flowers.
func park(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y):
				world.set_floor(x, y, gen._gs("lawn", x, y))
	world.fill_zone(r, WorldData.Zone.PARK)
	var area := r.size.x * r.size.y
	for i in maxi(1, area / 16):
		_scatter(r, ["tree_oak", "tree_birch", "bush", "tree_dead"], ["", "", "", ""], 1)
	_scatter(r, ["bench", "bench", "picnic_table", "trash_can"], ["", "", "", "trash"], rng.randi_range(1, 3))
	if area >= 60 and rng.randf() < 0.4:
		_scatter(r, ["well"], [""], 1)
	for i in maxi(1, area / 7):
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		if _free(x, y):
			bgen.place_prop("flowers" if rng.randf() < 0.4 else gen._v("grass_tuft", 3), x, y, 0, "", false)
	if rng.randf() < 0.25:
		_scatter(r, ["body_bag"], ["body_bag"], 1)
	_blood(r, rng.randi_range(0, 2))


## Fenced construction site with scaffolding, materials and a site office toilet.
func construction(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y):
				world.set_floor(x, y, gen._v("dirt", 2) if rng.randf() < 0.6 else gen._v("gravel", 2))
	world.fill_zone(r, WorldData.Zone.INDUSTRIAL)
	_fence(r, "fence_chain")
	_scatter(r, ["scaffold"], [""], rng.randi_range(1, 2))
	_scatter(r, ["pipe_stack", "brick_pile", "pallet", "cement_mixer"], ["", "", "construction_site", ""], rng.randi_range(2, 5))
	_scatter(r, ["crate_wood", "cardboard_box"], ["construction_site", "construction_site"], rng.randi_range(1, 3))
	_scatter(r, ["portable_toilet", "generator", "oil_barrel", "traffic_cone", "traffic_cone"], ["", "", "", "", ""],
		rng.randi_range(2, 4))


## Open-air street market: stalls, a newsstand and abandoned trolleys.
func market(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y):
				world.set_floor(x, y, gen._gs("plaza", x, y))
	world.fill_zone(r, WorldData.Zone.COMMERCIAL)
	var placed := 0
	for y in range(r.position.y + 1, r.end.y - 1, 3):
		for x in range(r.position.x + 1, r.end.x - 2, 3):
			if rng.randf() < 0.75 and _prop("market_stall", x, y, 0, "market_stall") > 0:
				placed += 1
	if placed == 0:
		_scatter(r, ["market_stall"], ["market_stall"], 1)
	_scatter(r, ["newsstand"], ["newsstand"], 1)
	_scatter(r, ["shopping_cart", "cardboard_box", "crate_wood", "trash_can"], ["", "market_stall", "market_stall", "trash"],
		rng.randi_range(2, 4))
	_blood(r, rng.randi_range(0, 3))


## Overrun survivor camp: tents, a fire, crates and a makeshift barricade.
func camp(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y) and rng.randf() < 0.45:
				world.set_floor(x, y, gen._v("dirt", 2))
	_scatter(r, ["tent_camp"], ["camp_supplies"], rng.randi_range(1, 3))
	var cx := r.position.x + r.size.x / 2
	var cy := r.position.y + r.size.y / 2
	if _free(cx, cy):
		if rng.randf() < 0.5:
			bgen.place_prop("campfire", cx, cy, 0, "", false)
		else:
			_prop("burn_barrel", cx, cy, 0, "")
	_scatter(r, ["crate_wood", "cardboard_box", "cot", "log_pile"], ["camp_supplies", "camp_supplies", "", ""],
		rng.randi_range(2, 4))
	_scatter(r, ["barricade_wood"], [""], rng.randi_range(2, 5))
	if rng.randf() < 0.5:
		_scatter(r, ["body_bag"], ["body_bag"], rng.randi_range(1, 2))
	_blood(r, rng.randi_range(1, 4))


## Abandoned military checkpoint: barriers, sandbags, crates and a vehicle.
func checkpoint(r: Rect2i) -> void:
	for x in range(r.position.x, r.end.x - 1, 2):
		if rng.randf() < 0.7:
			_prop("concrete_barrier", x, r.position.y, 0, "")
	_scatter(r, ["sandbags"], [""], rng.randi_range(3, 6))
	_scatter(r, ["military_crate", "ammo_crate", "ammo_crate"], ["military_crate", "military_ammo", "military_ammo"],
		rng.randi_range(1, 3))
	if r.size.x >= 6 and r.size.y >= 6:
		_scatter(r, ["tent_army"], ["military_crate"], 1)
	_scatter(r, ["tank_trap", "razor_wire", "body_bag"], ["", "", "body_bag"], rng.randi_range(1, 3))
	if r.size.x >= 7 and r.size.y >= 5:
		var v := gen.add_vehicle("army_jeep" if rng.randf() < 0.6 else "army_truck",
			Vector2(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.6), rng.randf() * TAU, rng.randf_range(0.3, 0.8))
		_military_trunk(v)
	_blood(r, rng.randi_range(2, 5))


## Ruins of a collapsed building: rubble, bricks and a burnt wreck.
func ruins(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y) and rng.randf() < 0.5:
				world.set_floor(x, y, gen._v("concrete", 3) if rng.randf() < 0.5 else gen._v("dirt", 2))
	var area := r.size.x * r.size.y
	_scatter(r, ["rubble", "rubble", "brick_pile", "pipe_stack"], ["", "", "", ""], maxi(2, area / 10))
	if area >= 30 and rng.randf() < 0.5:
		gen.add_vehicle("wreck_burnt", Vector2(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5), rng.randf() * TAU, 0.0)
	if rng.randf() < 0.3:
		_scatter(r, ["body_bag"], ["body_bag"], 1)
	_blood(r, rng.randi_range(0, 2))


## Fenced junkyard with wrecks, tyres and barrels (industrial districts).
func junkyard(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y):
				world.set_floor(x, y, gen._v("gravel", 2) if rng.randf() < 0.7 else gen._v("dirt", 2))
	world.fill_zone(r, WorldData.Zone.INDUSTRIAL)
	_fence(r, "fence_chain")
	for i in maxi(1, r.size.x * r.size.y / 40):
		gen.add_vehicle("wreck_burnt" if rng.randf() < 0.6 else CIVIL_CARS[rng.randi() % CIVIL_CARS.size()],
			Vector2(rng.randf_range(r.position.x + 2.0, r.end.x - 2.0), rng.randf_range(r.position.y + 2.0, r.end.y - 2.0)),
			rng.randf() * TAU, rng.randf_range(0.0, 0.4))
	_scatter(r, ["tire_stack", "oil_barrel", "pallet", "pipe_stack", "crate_wood"], ["", "", "warehouse_crate", "", "warehouse_crate"],
		rng.randi_range(3, 6))


## Crashed car off the road with victims (countryside).
func crash_site(r: Rect2i) -> void:
	gen.add_vehicle("wreck_burnt" if rng.randf() < 0.5 else CIVIL_CARS[rng.randi() % CIVIL_CARS.size()],
		Vector2(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5), rng.randf() * TAU, rng.randf_range(0.0, 0.3))
	_scatter(r, ["body_bag", "cardboard_box", "rubble"], ["body_bag", "crate_generic", ""], rng.randi_range(2, 4))
	_blood(r, rng.randi_range(3, 6))


## Supply drop: a parachuted crate with military supplies.
func supply_drop(r: Rect2i) -> void:
	_scatter(r, ["supply_crate"], ["supply_drop"], rng.randi_range(1, 2))
	_scatter(r, ["military_crate", "ammo_crate"], ["military_crate", "military_ammo"], rng.randi_range(0, 2))
	_blood(r, rng.randi_range(0, 2))


## Hunter's stand: a watchtower, a tent and a fire.
func hunting_stand(r: Rect2i) -> void:
	_scatter(r, ["watchtower"], [""], 1)
	_scatter(r, ["tent_camp"], ["camp_supplies"], 1)
	_scatter(r, ["campfire", "log_pile", "crate_wood"], ["", "", "camp_supplies"], rng.randi_range(1, 3))


## Abandoned stone quarry: a gravel pit with boulders to mine, loose rocks and
## a tool crate that may hold a pickaxe (v0.4 gathering).
func quarry(r: Rect2i) -> void:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if _free(x, y):
				world.set_floor(x, y, gen._v("gravel", 2) if rng.randf() < 0.7 else gen._v("dirt", 2))
	_scatter(r, ["boulder"], [""], rng.randi_range(3, 5))
	_scatter(r, ["rock"], [""], rng.randi_range(4, 7))
	_scatter(r, ["crate_wood", "pallet", "oil_barrel"], ["quarry_tools", "", ""], rng.randi_range(1, 3))


## Hidden weapon cache: a crate tucked in a corner of [param r].
func weapon_cache(r: Rect2i) -> void:
	var corners := [r.position, Vector2i(r.end.x - 1, r.position.y), Vector2i(r.position.x, r.end.y - 1), r.end - Vector2i.ONE]
	var c: Vector2i = corners[rng.randi() % corners.size()]
	_prop("crate_wood" if rng.randf() < 0.6 else "ammo_crate", c.x, c.y, 0, "weapon_cache")


# --- Helpers ---------------------------------------------------------------------

func _pick_yard(r: Rect2i) -> String:
	var w := r.size.x
	var h := r.size.y
	var area := w * h
	var opts: Array = ["park", 3.0, "ruins", 2.0]
	if mini(w, h) >= 5:
		opts.append_array(["parking", 3.0])
	if area >= 30:
		opts.append_array(["construction", 3.0, "camp", 2.0])
	if (w >= 7 and h >= 4) or (h >= 7 and w >= 4):
		opts.append_array(["market", 2.0])
	if area >= 30 and district in ["downtown", "urban", "industrial"]:
		opts.append_array(["checkpoint", 1.5])
	if district == "industrial":
		opts.append_array(["junkyard", 3.0, "construction", 2.0])
	var total := 0.0
	for i in range(1, opts.size(), 2):
		total += float(opts[i])
	var roll := rng.randf() * total
	for i in range(0, opts.size(), 2):
		roll -= float(opts[i + 1])
		if roll <= 0.0:
			return opts[i]
	return "ruins"


## Places a building from the district's annex list at the street end of
## [param r]. Returns its rect, or an empty rect when none fits.
func _annex(r: Rect2i, face: String) -> Rect2i:
	var picks: Array = ANNEX_PICKS.get(district, ANNEX_PICKS["urban"])
	for attempt in 6:
		var btype := gen._weighted(picks)
		var b: Array = SectorGen.BSIZE[btype]
		if int(b[0]) > r.size.x - 2 or int(b[2]) > r.size.y - 3:
			continue
		var bw := rng.randi_range(int(b[0]), mini(int(b[1]), r.size.x - 2))
		var bh := rng.randi_range(int(b[2]), mini(int(b[3]), r.size.y - 3))
		var bx := r.position.x + (r.size.x - bw) / 2
		var by := r.position.y + 1 if face == "n" else r.end.y - 1 - bh
		var rect := Rect2i(bx, by, bw, bh)
		if not _rect_clear(rect.grow(1)):
			return Rect2i()
		gen._add_building(btype, rect, face)
		return rect
	return Rect2i()


func _free(x: int, y: int) -> bool:
	if not world.in_bounds(x, y):
		return false
	var i := world.idx(x, y)
	return world.building[i] == 0 and world.solid[i] == 0 and world.zone[i] != WorldData.Zone.ROAD \
		and (world.obj_at.get(i, []) as Array).is_empty() and not world.is_water(x, y)


func _rect_clear(r: Rect2i) -> bool:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if not _free(x, y):
				return false
	return true


## Places [param name] at (x, y) when its whole footprint is free; returns the
## object id or 0.
func _prop(name: String, x: int, y: int, rot: int, loot: String, solid: bool = true) -> int:
	var f := bgen.foot(name, rot)
	if not _rect_clear(Rect2i(x, y, f.x, f.y)):
		return 0
	return bgen.place_prop(name, x, y, rot, loot, solid)


## Places [param count] props picked from [param names] (with matching
## [param loots]) at random free spots of [param r].
func _scatter(r: Rect2i, names: Array, loots: Array, count: int) -> void:
	for i in count:
		var k := rng.randi() % names.size()
		var rot := rng.randi() % 4
		# Keep the whole footprint inside r, not just its corner.
		var f := bgen.foot(names[k], rot)
		if f.x > r.size.x or f.y > r.size.y:
			continue
		for tries in 8:
			var x := rng.randi_range(r.position.x, r.end.x - f.x)
			var y := rng.randi_range(r.position.y, r.end.y - f.y)
			if _prop(names[k], x, y, rot, loots[k], names[k] not in ["flowers", "campfire"]) > 0:
				break


func _litter(r: Rect2i, count: int) -> void:
	_scatter(r, ["trash_can", "cardboard_box", "traffic_cone", "oil_barrel"], ["trash", "crate_generic", "", ""], count)


func _blood(r: Rect2i, count: int) -> void:
	for i in count:
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		if world.in_bounds(x, y) and world.building_at(x, y) == 0:
			world.add_decal(x, y, "blood" if rng.randf() < 0.7 else "trail", rng.randi() % 2)


## Chain-link (or other) fence around [param r] with a gap in the middle of each side.
func _fence(r: Rect2i, material: String) -> void:
	var gx := r.position.x + r.size.x / 2
	var gy := r.position.y + r.size.y / 2
	for x in range(r.position.x, r.end.x):
		if absi(x - gx) <= 1:
			continue
		for fy: int in [r.position.y, r.end.y]:
			if world.in_bounds(x, fy) and world.building_at(x, fy) == 0 and world.building_at(x, fy - 1) == 0:
				world.set_edge(WorldData.Side.N, x, fy, material, WorldData.Kind.FENCE)
	for y in range(r.position.y, r.end.y):
		if absi(y - gy) <= 1:
			continue
		for fx: int in [r.position.x, r.end.x]:
			if world.in_bounds(fx, y) and world.building_at(fx, y) == 0 and world.building_at(fx - 1, y) == 0:
				world.set_edge(WorldData.Side.W, fx, y, material, WorldData.Kind.FENCE)


func _military_trunk(v: Dictionary) -> void:
	if v.is_empty():
		return
	v["trunk"]["loot"] = "military_crate"
	v["trunk"]["cap"] = 60.0
