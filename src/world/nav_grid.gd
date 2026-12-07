class_name NavGrid
extends RefCounted
## Navigation graph for zombies over a [WorldData], backed by the engine's
## C++ [AStar2D]. Edges that zombies can break or climb (doors, windows,
## fences) stay connected — a zombie following a path through a closed door
## stops and bashes it. Walls, solid props and water are not connected.
##
## Usage:
## [codeblock]
## var nav := NavGrid.new(world)
## var path := nav.find_path(from_tile, to_tile)   # PackedVector2Array of tile centres
## nav.update_tile(x, y)                            # after building/removing things
## [/codeblock]

var world: WorldData
var astar := AStar2D.new()
const DIRS4 := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]


func _init(w: WorldData) -> void:
	world = w
	rebuild()


func _walkable(x: int, y: int) -> bool:
	return world.in_bounds(x, y) and world.solid[world.idx(x, y)] == 0 and not world.is_water(x, y)


func _pass4(x: int, y: int, dx: int, dy: int) -> bool:
	if not _walkable(x + dx, y + dy):
		return false
	var e := WorldData.crossing_edge(x, y, dx, dy)
	return world.edge_zombie_passable(e[0], e[1], e[2])


func _pass_diag(x: int, y: int, dx: int, dy: int) -> bool:
	# Diagonal only through an open 2x2 block (no edges inside it at all).
	if not _walkable(x + dx, y + dy) or not _walkable(x + dx, y) or not _walkable(x, y + dy):
		return false
	var a := WorldData.crossing_edge(x, y, dx, 0)
	var b := WorldData.crossing_edge(x, y, 0, dy)
	var c := WorldData.crossing_edge(x + dx, y, 0, dy)
	var d := WorldData.crossing_edge(x, y + dy, dx, 0)
	for e in [a, b, c, d]:
		if world.has_edge(e[0], e[1], e[2]):
			return false
	return true


## Rebuilds the whole graph (called once after load/generation).
func rebuild() -> void:
	astar.clear()
	astar.reserve_space(world.w * world.h)
	for y in world.h:
		for x in world.w:
			if _walkable(x, y):
				astar.add_point(world.idx(x, y), Vector2(x + 0.5, y + 0.5))
	for y in world.h:
		for x in world.w:
			_connect_from(x, y)


func _connect_from(x: int, y: int) -> void:
	var id := world.idx(x, y)
	if not astar.has_point(id):
		return
	if _pass4(x, y, 1, 0):
		astar.connect_points(id, world.idx(x + 1, y))
	if _pass4(x, y, 0, 1):
		astar.connect_points(id, world.idx(x, y + 1))
	if _pass_diag(x, y, 1, 1):
		astar.connect_points(id, world.idx(x + 1, y + 1))
	if _pass_diag(x, y, 1, -1):
		astar.connect_points(id, world.idx(x + 1, y - 1))


## Refreshes the graph around a tile after the world changed there.
func update_tile(tx: int, ty: int) -> void:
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
