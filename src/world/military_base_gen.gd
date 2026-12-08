class_name MilitaryBaseGen
extends RefCounted
## Generates an abandoned military base filling one sector: a chain-link
## perimeter with watchtowers and a guarded gate, barracks, an armory with
## locked rooms, a command post, a parade ground with a flag, a motor pool
## with army vehicles, tents, sandbag nests and the aftermath of the fall
## (body bags, blood). Zombies here wear uniforms (see [ZombieManager]).
##
## Usage (inside [SectorGen]): [code]MilitaryBaseGen.new(self).build()[/code]

const MILITARY_VEHICLES := ["army_jeep", "army_truck"]

var gen: SectorGen
var world: MapCanvas
var rng: RandomNumberGenerator
var bgen: BuildingGen
var filler: LotFiller


func _init(g: SectorGen) -> void:
	gen = g
	world = g.world
	rng = g.rng
	bgen = g.bgen
	filler = LotFiller.new(g)


## Builds the base inside the sector's road ring.
func build() -> void:
	var r := gen.inner.grow(-1)
	var ox := r.position.x
	var oy := r.position.y
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			var roll := rng.randf()
			world.set_floor(x, y, gen._v("grass_dry", 2) if roll < 0.45 else (gen._v("dirt", 2) if roll < 0.75 else gen._v("grass", 4)))
	world.fill_zone(r, WorldData.Zone.CIVIC)
	var gate := _gate_side()
	_perimeter(r, gate)
	# Buildings: two barracks along the north, command post and armory along the south.
	var bb: Array = SectorGen.BSIZE["barracks"]
	var bw := mini(rng.randi_range(int(bb[0]), int(bb[1])), r.size.x / 2 - 6)
	var bh := rng.randi_range(int(bb[2]), int(bb[3]))
	gen._add_building("barracks", Rect2i(ox + 3, oy + 3, bw, bh), "s")
	gen._add_building("barracks", Rect2i(r.end.x - 3 - bw, oy + 3, bw, bh), "s")
	var cb: Array = SectorGen.BSIZE["command"]
	var cw := rng.randi_range(int(cb[0]), int(cb[1]))
	var ch := rng.randi_range(int(cb[2]), int(cb[3]))
	var command := Rect2i(ox + 3, r.end.y - 3 - ch, cw, ch)
	gen._add_building("command", command, "n")
	var ab: Array = SectorGen.BSIZE["armory"]
	var aw := rng.randi_range(int(ab[0]), int(ab[1]))
	var ah := rng.randi_range(int(ab[2]), int(ab[3]))
	gen._add_building("armory", Rect2i(r.end.x - 3 - aw, r.end.y - 3 - ah, aw, ah), "n")
	# Parade ground with the flag and a row of parked army vehicles.
	var yard := Rect2i(ox + 13, oy + bh + 6, r.size.x - 26, r.size.y - bh - ch - 12)
	gen._paved(yard, "concrete", 2, WorldData.Zone.CIVIC)
	filler._prop("flag_pole", yard.position.x + yard.size.x / 2, yard.position.y + 1, 0, "")
	for i in rng.randi_range(2, 4):
		var v := gen.add_vehicle(MILITARY_VEHICLES[rng.randi() % 2],
			Vector2(yard.position.x + 3.0 + i * 6.0, yard.end.y - 2.5), PI * 0.5 + rng.randf_range(-0.15, 0.15), rng.randf_range(0.3, 0.9))
		filler._military_trunk(v)
	if rng.randf() < 0.5:
		gen.add_vehicle("wreck_burnt", Vector2(yard.end.x - 3.0, yard.position.y + yard.size.y * 0.5), rng.randf() * TAU, 0.0)
	_body_bags(yard, rng.randi_range(3, 7))
	# The last stand on the parade ground: sandbag nests, barriers, dropped
	# supplies and spent ammo crates.
	var ground := yard.grow(-3)
	for i in rng.randi_range(2, 3):
		var nx := rng.randi_range(ground.position.x, ground.end.x - 6)
		var ny := rng.randi_range(ground.position.y + 3, ground.end.y - 6)
		for d: Vector2i in [Vector2i(0, 0), Vector2i(2, 0), Vector2i(4, 0), Vector2i(0, 1), Vector2i(4, 1)]:
			filler._prop("sandbags", nx + d.x, ny + d.y, 0, "")
		filler._prop("ammo_crate", nx + 2, ny + 1, 0, "military_ammo")
	filler._scatter(ground, ["concrete_barrier", "military_crate", "oil_barrel", "razor_wire", "tank_trap", "burn_barrel"],
		["", "military_crate", "", "", "", ""], rng.randi_range(6, 10))
	# Tent lines west of the yard, supply dump and water east of it.
	var west := Rect2i(ox + 2, yard.position.y, yard.position.x - ox - 3, yard.size.y)
	for y in range(west.position.y, west.end.y - 1, 4):
		filler._prop("tent_army", west.position.x + 1 + (rng.randi() % 3), y, 0, "military_crate")
	filler._scatter(west, ["cot", "ammo_crate", "burn_barrel"], ["", "military_ammo", ""], rng.randi_range(2, 4))
	var east := Rect2i(yard.end.x + 1, yard.position.y, r.end.x - yard.end.x - 3, yard.size.y)
	filler._prop("water_tank", east.position.x + 1, east.position.y + 1, 0, "")
	filler._scatter(east, ["military_crate", "military_crate", "ammo_crate", "supply_crate", "pallet"],
		["military_crate", "military_crate", "military_ammo", "military_crate", "warehouse_crate"], rng.randi_range(4, 7))
	filler._scatter(east, ["hesco", "sandbags", "generator", "oil_barrel"], ["", "", "", ""], rng.randi_range(3, 5))
	filler._prop("radio_mast", command.end.x + 2, command.position.y + 1, 0, "")
	# Sandbag nests across the base, blood of the last stand.
	filler._scatter(r, ["sandbags", "sandbags", "razor_wire"], ["", "", ""], rng.randi_range(4, 8))
	for i in 20:
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		if world.building_at(x, y) == 0:
			world.add_decal(x, y, "blood" if rng.randf() < 0.65 else "trail", rng.randi() % 2)


## Side of the sector whose road the gate opens onto.
func _gate_side() -> String:
	for side: String in ["s", "n", "w", "e"]:
		if int(gen.roads[side]) > 0:
			return side
	return "s"


## Chain-link fence along [param r] with watchtowers in the corners and a
## three-tile gate (flanked by barriers and sandbags) on [param gate].
func _perimeter(r: Rect2i, gate: String) -> void:
	var gx := r.position.x + r.size.x / 2
	var gy := r.position.y + r.size.y / 2
	for x in range(r.position.x, r.end.x):
		if not (gate == "n" and absi(x - gx) <= 1):
			world.set_edge(WorldData.Side.N, x, r.position.y, "fence_chain", WorldData.Kind.FENCE)
		if not (gate == "s" and absi(x - gx) <= 1):
			world.set_edge(WorldData.Side.N, x, r.end.y, "fence_chain", WorldData.Kind.FENCE)
	for y in range(r.position.y, r.end.y):
		if not (gate == "w" and absi(y - gy) <= 1):
			world.set_edge(WorldData.Side.W, r.position.x, y, "fence_chain", WorldData.Kind.FENCE)
		if not (gate == "e" and absi(y - gy) <= 1):
			world.set_edge(WorldData.Side.W, r.end.x, y, "fence_chain", WorldData.Kind.FENCE)
	for c: Vector2i in [r.position, Vector2i(r.end.x - 2, r.position.y), Vector2i(r.position.x, r.end.y - 2), r.end - Vector2i(2, 2)]:
		filler._prop("watchtower", c.x, c.y, 0, "")
	# Guard post just inside the gate.
	var posts := {"n": Vector2i(gx, r.position.y + 2), "s": Vector2i(gx, r.end.y - 3),
		"w": Vector2i(r.position.x + 2, gy), "e": Vector2i(r.end.x - 3, gy)}
	var inside: Vector2i = posts[gate]
	var along_x := gate in ["n", "s"]
	for d in [-4, -3, 3, 4]:
		var p := inside + (Vector2i(d, 0) if along_x else Vector2i(0, d))
		filler._prop("sandbags", p.x, p.y, 0 if along_x else 1, "")
	var b := inside + (Vector2i(-6, 0) if along_x else Vector2i(0, -6))
	filler._prop("concrete_barrier", b.x, b.y, 0 if along_x else 1, "")
	var b2 := inside + (Vector2i(5, 0) if along_x else Vector2i(0, 5))
	filler._prop("concrete_barrier", b2.x, b2.y, 0 if along_x else 1, "")
	filler._prop("ammo_crate", inside.x + (2 if along_x else 1), inside.y + (1 if along_x else 2), 0, "military_ammo")


func _body_bags(r: Rect2i, n: int) -> void:
	var y := r.position.y + 3
	for i in n:
		var x := r.position.x + 2 + i * 2
		if x >= r.end.x - 1:
			break
		filler._prop("body_bag", x, y, 0, "body_bag")
