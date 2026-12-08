class_name NavGrid
extends RefCounted
## Navigation graph for zombies over the loaded sectors of a [WorldData],
## backed by the engine's C++ [AStar2D]. Sectors are added and removed as
## [SectorStreamer] loads and unloads them. Edges that zombies can break or climb (doors, windows,
## fences) stay connected — a zombie following a path through a closed door
## stops and bashes it. Walls, solid props and water are not connected.
##
## Usage:
## [codeblock]
## var nav := NavGrid.new(world)
## nav.add_sector(Vector2i(128, 128))                 # when a sector loads
## var path := nav.find_path(from_tile, to_tile)   # PackedVector2Array of tile centres
## nav.update_tile(x, y)                            # after building/removing things
## [/codeblock]

var world: WorldData
var astar := AStar2D.new()
## Sectors whose links are still being built: {k, row, walk}.
var _jobs: Array = []
## Unloaded sectors whose points are still being removed: {k, row}.
var _removals: Array = []
const DIRS4 := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]


func _init(w: WorldData) -> void:
	world = w


func _walkable(x: int, y: int) -> bool:
	return world.walkable(x, y)


func _pass4(x: int, y: int, dx: int, dy: int) -> bool:
	if not world.walkable(x + dx, y + dy):
		return false
	var e := WorldData.crossing_edge(x, y, dx, dy)
	return world.edge_zombie_passable(e[0], e[1], e[2])


func _pass_diag(x: int, y: int, dx: int, dy: int) -> bool:
	# Diagonal only through an open 2x2 block (no edges inside it at all).
	if not world.walkable(x + dx, y + dy) or not world.walkable(x + dx, y) or not world.walkable(x, y + dy):
		return false
	var a := WorldData.crossing_edge(x, y, dx, 0)
	var b := WorldData.crossing_edge(x, y, 0, dy)
	var c := WorldData.crossing_edge(x + dx, y, 0, dy)
	var d := WorldData.crossing_edge(x, y + dy, dx, 0)
	for e in [a, b, c, d]:
		if world.has_edge(e[0], e[1], e[2]):
			return false
	return true


## Rebuilds the graph for every loaded sector (after a load).
func rebuild() -> void:
	astar.clear()
	_jobs.clear()
	_removals.clear()
	for k in world.sectors.keys():
		add_sector(k)
	flush()


## Adds the walkable tiles of loaded sector [param k] and connects them to
## each other and to already loaded neighbours. The points are added at once;
## the links are built over the next frames by [method process] (about 4 ms
## per frame) unless [param immediate] is true. Interior links come straight
## from the sector arrays (fast path); the border ring goes through the
## generic per-tile checks because it touches other sectors.
func add_sector(k: Vector2i, immediate: bool = false) -> void:
	var s: WorldData.Sector = world.sectors.get(k)
	if s == null:
		return
	_finish_removal(k)
	var x0 := k.x * WorldData.SECTOR
	var y0 := k.y * WorldData.SECTOR
	var walk := _walk_mask(s)
	for l in WorldData.SECTOR_TILES:
		if walk[l] != 0:
			var lx := l & 63
			var ly := l >> 6
			astar.add_point((y0 + ly) * WorldData.SIZE + x0 + lx, Vector2(x0 + lx + 0.5, y0 + ly + 0.5))
	_jobs.append({"k": k, "row": 0, "walk": walk})
	if immediate:
		flush()


## Removes stale points and builds pending sector links for up to
## [param budget_usec] microseconds.
func process(budget_usec: int = 4000) -> void:
	var t0 := Time.get_ticks_usec()
	while not _removals.is_empty() and Time.get_ticks_usec() - t0 < budget_usec:
		_step_removal(_removals[0], 8)
	while not _jobs.is_empty() and Time.get_ticks_usec() - t0 < budget_usec:
		_step(_jobs[0], 8)


## Finishes every pending removal and sector link now.
func flush() -> void:
	while not _removals.is_empty():
		_step_removal(_removals[0], 64)
	while not _jobs.is_empty():
		_step(_jobs[0], 64)


## True while some sector still has points to remove or links to build.
func is_busy() -> bool:
	return not _jobs.is_empty() or not _removals.is_empty()


func _step_removal(job: Dictionary, rows: int) -> void:
	var k: Vector2i = job["k"]
	var r0 := int(job["row"])
	var r1 := mini(r0 + rows, WorldData.SECTOR)
	var x0 := k.x * WorldData.SECTOR
	var y0 := k.y * WorldData.SECTOR
	for y in range(y0 + r0, y0 + r1):
		var row := y * WorldData.SIZE
		for x in range(x0, x0 + WorldData.SECTOR):
			if astar.has_point(row + x):
				astar.remove_point(row + x)
	job["row"] = r1
	if r1 >= WorldData.SECTOR:
		_removals.erase(job)


func _finish_removal(k: Vector2i) -> void:
	for job in _removals.duplicate():
		if job["k"] == k:
			_step_removal(job, WorldData.SECTOR)


func _walk_mask(s: WorldData.Sector) -> PackedByteArray:
	var water := world._floor_water
	var walk := PackedByteArray()
	walk.resize(WorldData.SECTOR_TILES)
	for l in WorldData.SECTOR_TILES:
		if s.solid[l] == 0 and water[s.floor[l]] == 0:
			walk[l] = 1
	return walk


func _step(job: Dictionary, rows: int) -> void:
	var k: Vector2i = job["k"]
	var s: WorldData.Sector = world.sectors.get(k)
	if s == null:
		_jobs.erase(job)
		return
	var r0 := int(job["row"])
	var r1 := mini(r0 + rows, 63)
	_connect_rows(s, job["walk"], r0, r1)
	job["row"] = r1
	if r1 >= 63:
		_connect_border(k)
		_jobs.erase(job)


func _connect_rows(s: WorldData.Sector, walk: PackedByteArray, r0: int, r1: int) -> void:
	var x0 := s.key.x * WorldData.SECTOR
	var y0 := s.key.y * WorldData.SECTOR
	var en := s.edge_n
	var ew := s.edge_w
	for ly in range(r0, r1):
		for lx in range(0, 63):
			var l := (ly << 6) | lx
			if walk[l] == 0:
				continue
			var id := (y0 + ly) * WorldData.SIZE + x0 + lx
			var e_e := ew[l + 1]
			if walk[l + 1] != 0 and ((e_e & 0xFF) == 0 or ((e_e >> 8) & 0xF) != WorldData.Kind.WALL):
				astar.connect_points(id, id + 1)
			var e_s := en[l + 64]
			if walk[l + 64] != 0 and ((e_s & 0xFF) == 0 or ((e_s >> 8) & 0xF) != WorldData.Kind.WALL):
				astar.connect_points(id, id + WorldData.SIZE)
			if walk[l + 65] != 0 and walk[l + 1] != 0 and walk[l + 64] != 0 and (e_e & 0xFF) == 0 and (e_s & 0xFF) == 0 \
					and (en[l + 65] & 0xFF) == 0 and (ew[l + 65] & 0xFF) == 0:
				astar.connect_points(id, id + WorldData.SIZE + 1)
			if ly > 0 and walk[l - 63] != 0 and walk[l + 1] != 0 and walk[l - 64] != 0 and (e_e & 0xFF) == 0 \
					and (en[l] & 0xFF) == 0 and (en[l + 1] & 0xFF) == 0 and (ew[l - 63] & 0xFF) == 0:
				astar.connect_points(id, id - WorldData.SIZE + 1)


## Links the last row/column of sector [param k] and its neighbours' edges.
func _connect_border(k: Vector2i) -> void:
	var x0 := k.x * WorldData.SECTOR
	var y0 := k.y * WorldData.SECTOR
	for x in range(x0 - 1, x0 + 64):
		for y in [y0 - 1, y0, y0 + 63, y0 + 64]:
			_connect_from(x, y)
	for y in range(y0, y0 + 63):
		_connect_from(x0 - 1, y)
		_connect_from(x0 + 63, y)


## Removes the tiles of sector [param k] (when it is unloaded). With
## [param deferred] the points go over the next frames in [method process];
## until then they are unreachable from loaded tiles, as the world reads the
## unloaded sector as solid.
func remove_sector(k: Vector2i, deferred: bool = false) -> void:
	for job in _jobs.duplicate():
		if job["k"] == k:
			_jobs.erase(job)
	_finish_removal(k)
	var job := {"k": k, "row": 0}
	if deferred:
		_removals.append(job)
	else:
		_step_removal(job, WorldData.SECTOR)


func _connect_from(x: int, y: int) -> void:
	var id := world.idx(x, y)
	if not astar.has_point(id):
		return
	_link(id, world.idx(x + 1, y), _pass4(x, y, 1, 0))
	_link(id, world.idx(x, y + 1), _pass4(x, y, 0, 1))
	_link(id, world.idx(x + 1, y + 1), _pass_diag(x, y, 1, 1))
	_link(id, world.idx(x + 1, y - 1), _pass_diag(x, y, 1, -1))


func _link(a: int, b: int, ok: bool) -> void:
	if ok and astar.has_point(b):
		astar.connect_points(a, b)


## Refreshes the graph around a tile after the world changed there.
func update_tile(tx: int, ty: int) -> void:
	for job in _jobs:
		if job["k"] == WorldData.sector_key(tx, ty):
			job["walk"] = _walk_mask(world.sectors[job["k"]])
	for y in range(ty - 1, ty + 2):
		for x in range(tx - 1, tx + 2):
			if not world.in_bounds(x, y):
				continue
			var id := world.idx(x, y)
			if astar.has_point(id):
				for c in astar.get_point_connections(id):
					astar.disconnect_points(id, c)
				if not _walkable(x, y):
					astar.remove_point(id)
			elif _walkable(x, y):
				astar.add_point(id, Vector2(x + 0.5, y + 0.5))
	for y in range(ty - 2, ty + 3):
		for x in range(tx - 2, tx + 2):
			if world.in_bounds(x, y):
				_connect_from(x, y)


## Path of tile centres from [param from] to [param to] (tiles). Empty if unreachable.
func find_path(from: Vector2i, to: Vector2i) -> PackedVector2Array:
	if not world.in_bounds(from.x, from.y) or not world.in_bounds(to.x, to.y):
		return PackedVector2Array()
	var a := world.idx(from.x, from.y)
	var b := world.idx(to.x, to.y)
	if not astar.has_point(a):
		a = astar.get_closest_point(Vector2(from.x + 0.5, from.y + 0.5))
	if not astar.has_point(b):
		b = astar.get_closest_point(Vector2(to.x + 0.5, to.y + 0.5))
	if a < 0 or b < 0:
		return PackedVector2Array()
	return astar.get_point_path(a, b, true)
