extends "res://tests/framework/test_case.gd"
## LotFiller: city lots no longer leave big empty paved areas, every yard
## filler stays inside the ground it was given, extra buildings fit their
## strip, and weapon caches hold weapons.

const SEED := 424242
## Largest empty square (tiles) allowed in a city sector. Without the
## filler, downtown sectors had empty squares of 18-31 tiles (median 26).
const MAX_EMPTY_SQUARE := 20
const FILLERS := ["parking", "park", "construction", "market", "camp", "checkpoint", "ruins", "junkyard",
	"crash_site", "supply_drop", "hunting_stand", "weapon_cache", "quarry"]


## A generator with a blank 64 x 64 canvas, as SectorGen has mid-generation.
func _blank_gen(district: String, seed_v: int) -> SectorGen:
	var g := SectorGen.new()
	g.rng.seed = seed_v
	g.world = MapCanvas.new()
	g.world.setup(SectorGen.S, SectorGen.S)
	g.bgen = BuildingGen.new(g.world, g.rng)
	g.district_name = district
	g.inner = Rect2i(0, 0, SectorGen.S, SectorGen.S)
	return g


## Side of the largest square of open ground (no building, road, water,
## object or vehicle) inside [param r].
func _largest_empty_square(c: MapCanvas, r: Rect2i) -> int:
	var occ := PackedByteArray()
	occ.resize(c.w * c.h)
	for o: Dictionary in c.objects.values():
		for dy in int(o.get("fh", 1)):
			for dx in int(o.get("fw", 1)):
				if c.in_bounds(int(o["x"]) + dx, int(o["y"]) + dy):
					occ[c.idx(int(o["x"]) + dx, int(o["y"]) + dy)] = 1
	for v: Dictionary in c.vehicles:
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if c.in_bounds(int(v["x"]) + dx, int(v["y"]) + dy):
					occ[c.idx(int(v["x"]) + dx, int(v["y"]) + dy)] = 1
	var dp := PackedInt32Array()
	dp.resize(c.w * c.h)
	var best := 0
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var i := c.idx(x, y)
			if c.building[i] != 0 or c.zone[i] == WorldData.Zone.ROAD or occ[i] != 0 or c.is_water(x, y):
				continue
			var up := dp[c.idx(x, y - 1)] if y > r.position.y else 0
			var left := dp[c.idx(x - 1, y)] if x > r.position.x else 0
			var diag := dp[c.idx(x - 1, y - 1)] if x > r.position.x and y > r.position.y else 0
			dp[i] = 1 + mini(mini(up, left), diag)
			best = maxi(best, dp[i])
	return best


func test_city_sectors_have_no_large_empty_areas() -> void:
	var checked := 0
	for y in range(112, 148, 3):
		for x in range(112, 148, 3):
			var k := Vector2i(x, y)
			if SectorGen.district(k, SEED) not in ["downtown", "urban", "industrial"]:
				continue
			var g := SectorGen.new()
			var c := g.generate_sector(k, SEED)
			var empty := _largest_empty_square(c, g.inner)
			assert_lt(float(empty), float(MAX_EMPTY_SQUARE) + 0.5, "%s %s: empty square of %d tiles" % [g.district_name, k, empty])
			checked += 1
	assert_gt(float(checked), 15.0, "enough city sectors sampled")


func test_each_yard_filler_places_things_inside_its_ground() -> void:
	var r := Rect2i(20, 20, 16, 12)
	for name: String in FILLERS:
		var g := _blank_gen("urban", 11)
		LotFiller.new(g).call(name, r)
		var c := g.world
		assert_gt(float(c.objects.size() + c.vehicles.size()), 0.0, name + " placed something")
		for o: Dictionary in c.objects.values():
			var fp := Rect2i(int(o["x"]), int(o["y"]), int(o.get("fw", 1)), int(o.get("fh", 1)))
			assert_true(r.encloses(fp), "%s: %s at %s stays inside %s" % [name, o["type"], fp, r])
		for v: Dictionary in c.vehicles:
			assert_true(Rect2(r).grow(1.0).has_point(Vector2(float(v["x"]), float(v["y"]))), "%s: vehicle inside" % name)


func test_weapon_cache_holds_weapons() -> void:
	var g := _blank_gen("country", 3)
	LotFiller.new(g).weapon_cache(Rect2i(10, 10, 10, 10))
	var caches := 0
	for o: Dictionary in g.world.objects.values():
		if str(o.get("cont", {}).get("loot", "")) == "weapon_cache":
			caches += 1
	assert_eq(caches, 1, "one cache container")
	var guns := 0
	for e: Dictionary in Data.loot_tables["weapon_cache"]["entries"]:
		if Data.item(str(e["id"])).has("firearm"):
			guns += 1
	assert_gt(float(guns), 2.0, "the cache table rolls several kinds of gun")


func test_extra_building_fits_inside_its_strip() -> void:
	var strip := Rect2i(4, 4, 20, 30)
	var built := 0
	for s in 12:
		var g := _blank_gen("downtown", 100 + s)
		LotFiller.new(g).fill_rect(strip, "n", true)
		for b: Dictionary in g.world.buildings:
			var br: Array = b["rect"]
			var rect := Rect2i(int(br[0]), int(br[1]), int(br[2]), int(br[3]))
			assert_true(strip.encloses(rect), "building %s inside strip %s" % [rect, strip])
			built += 1
	assert_gt(float(built), 4.0, "most big strips get an extra building")


func test_countryside_gets_points_of_interest() -> void:
	var sites := 0
	for s in 8:
		var g := _blank_gen("country", 200 + s)
		LotFiller.new(g).wild_sites(Rect2i(2, 2, 60, 60))
		if g.world.objects.size() + g.world.vehicles.size() > 0:
			sites += 1
	assert_gt(float(sites), 5.0, "open countryside gets camps, wrecks, drops...")
