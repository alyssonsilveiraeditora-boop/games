extends "res://tests/framework/test_case.gd"
## Vehicles of the Brazilian regions: the streets get the regions' own cars
## (populares, peruas and motos), the favela lanes motos, and the carnival
## avenue its trio eletrico on a strip nothing else stands on.

const SEEDS := [12345, 777]
## Models a region street may also hold besides its own mix.
const EXTRA := ["wreck_burnt", "police"]


func _bairro() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in BrRegions.SIZE:
		for x in BrRegions.SIZE:
			out.append(BrRegions.FIRST + Vector2i(x, y))
	return out


func _of_role(role: String, seed_v: int) -> Array:
	var out: Array = []
	for k in _bairro():
		if BrRegions.role_at(k, seed_v) == role:
			out.append(SectorGen.new().generate_sector(k, seed_v))
	return out


func _models(context: String) -> Dictionary:
	return (VehicleModels.data().get("spawn", {}) as Dictionary).get(context, {})


func _long(v: Dictionary) -> bool:
	return VehicleModels.length_of(v) > VehicleModels.LONG_VEHICLE


func test_region_streets_get_the_regions_own_cars() -> void:
	var seen := {}
	for s: int in SEEDS:
		for k in _bairro():
			var role := BrRegions.role_at(k, s)
			var ctx := role if role in ["favela", "carnaval"] else "rua"
			var c: MapCanvas = SectorGen.new().generate_sector(k, s)
			for v: Dictionary in c.vehicles:
				var m := str(v["model"])
				seen[m] = true
				if m in EXTRA or m == BrGen.TRIO:
					continue
				assert_true(_models(ctx).has(m), "%s in a %s sector (%s)" % [m, role, k])
				assert_true(v.has("vm"), "%s at %.1f,%.1f in %s %s got its model data (tank, trunk, keys)" % [m, v["x"], v["y"], role, k])
	var motos := 0
	var populares := 0
	for m: String in seen:
		if VehicleModels.is_moto(m):
			motos += 1
		elif m.begins_with("popular") or m.begins_with("perua"):
			populares += 1
	assert_gt(motos, 1, "several motos: %s" % [seen.keys()])
	assert_gt(populares, 2, "several populares and peruas: %s" % [seen.keys()])


func test_cars_park_along_the_beach_avenue_without_motos() -> void:
	# The sectors holding the beach avenue, one per coast.
	for s: int in SEEDS:
		var cars := 0
		for k: Vector2i in [Vector2i(2, 120), Vector2i(WorldData.SECTORS - 3, 126)]:
			assert_true(BrRegions.is_orla(k), "%s is on the orla" % k)
			var c: MapCanvas = SectorGen.new().generate_sector(k, s)
			for v: Dictionary in c.vehicles:
				var m := str(v["model"])
				if m in EXTRA:
					continue
				cars += 1
				assert_true(_models("orla").has(m), "%s on the orla %s" % [m, k])
				assert_false(VehicleModels.is_moto(m), "no motos on the orla (%s)" % m)
				var x := int(floor(float(v["x"])))
				var y := int(floor(float(v["y"])))
				assert_true(c.floor_name_at(x, y).begins_with("asphalt"), "%s parked on the avenue, not on %s" % [m, c.floor_name_at(x, y)])
		assert_gt(cars, 2, "cars along the beach avenues (seed %d)" % s)


func test_motos_park_lengthwise_in_the_favela_lanes() -> void:
	var motos := 0
	for s: int in SEEDS:
		for c: MapCanvas in _of_role("favela", s):
			for v: Dictionary in c.vehicles:
				if not VehicleModels.is_moto(str(v["model"])):
					continue
				motos += 1
				var p := Vector2(float(v["x"]), float(v["y"]))
				var f := Vector2.from_angle(float(v["heading"]))
				# Front, middle and back stand on open ground, free of objects.
				for t: float in [-0.9, 0.0, 0.9]:
					var q := p + f * t
					var x := int(floor(q.x))
					var y := int(floor(q.y))
					var i := c.idx(x, y)
					assert_true(c.building[i] == 0 and c.solid[i] == 0 and (c.obj_at.get(i, []) as Array).is_empty(),
						"moto at %s: tile %d,%d is free" % [p, x, y])
	assert_gt(motos, 3, "motos in the favela lanes")


func test_the_carnival_avenue_has_one_trio_on_a_clear_strip() -> void:
	for s: int in SEEDS:
		var cs := _of_role("carnaval", s)
		assert_eq(cs.size(), 1, "one carnaval sector per bairro")
		for c: MapCanvas in cs:
			var trios: Array = c.vehicles.filter(func(v: Dictionary) -> bool: return str(v["model"]) == BrGen.TRIO)
			assert_eq(trios.size(), 1, "the trio is on the avenue (seed %d)" % s)
			if trios.is_empty():
				continue
			var t: Dictionary = trios[0]
			var tc := Vector2(float(t["x"]), float(t["y"]))
			var f := Vector2.from_angle(float(t["heading"]))
			assert_near(absf(f.x), 1.0, 0.001, "along the avenue")
			assert_true(float(t["battery"]) >= float(VehicleModels.trio("spawn_battery", 0.6)), "its sound system can play")
			# No other vehicle against it.
			for v: Dictionary in c.vehicles:
				if v == t:
					continue
				var p := Vector2(float(v["x"]), float(v["y"]))
				var d := p.distance_to(tc + f * clampf((p - tc).dot(f), -6.0, 6.0))
				assert_true(d >= BrGen.TRIO_MARGIN, "%s %.1f tiles from the trio's axis" % [v["model"], d])
			# No solid object under it: every tile the 12 x 2.6 m body covers.
			var bad := []
			for a in range(-12, 13):
				for b in range(-2, 3):
					var q := tc + f * (a * 0.5) + f.orthogonal() * (b * 0.5)
					var i := c.idx(int(floor(q.x)), int(floor(q.y)))
					if c.solid[i] != 0 or c.building[i] != 0:
						bad.append(Vector2i(int(floor(q.x)), int(floor(q.y))))
			assert_eq(bad, [], "nothing solid under the trio")


func test_region_vehicles_repeat_for_a_seed() -> void:
	for k: Vector2i in [BrRegions.FIRST, BrRegions.FIRST + Vector2i(1, 0), BrRegions.FIRST + Vector2i(0, 2)]:
		var a: MapCanvas = SectorGen.new().generate_sector(k, 12345)
		var b: MapCanvas = SectorGen.new().generate_sector(k, 12345)
		var la := a.vehicles.map(func(v: Dictionary) -> String: return "%s@%.2f,%.2f" % [v["model"], v["x"], v["y"]])
		var lb := b.vehicles.map(func(v: Dictionary) -> String: return "%s@%.2f,%.2f" % [v["model"], v["x"], v["y"]])
		assert_eq(la, lb, "same vehicles for sector %s" % k)
