class_name GridPhysics
extends RefCounted
## Collision and line-of-sight queries against a [WorldData] grid.
##
## Characters are circles moving on the ground plane; walls are thin
## segments on tile edges; solid props occupy whole tiles. No physics engine
## is used: this is deterministic, allocation-free and cheap enough for
## hundreds of zombies.
##
## Usage:
## [codeblock]
## var phys := GridPhysics.new(world)
## pos = phys.move_circle(pos, velocity * delta, 0.3)
## if phys.line_of_sight(a, b): ...
## [/codeblock]

const WALL_HALF_THICK := 0.06

var world: WorldData


func _init(w: WorldData) -> void:
	world = w


## Moves a circle by [param motion], sliding along obstacles. Returns the new position.
func move_circle(pos: Vector2, motion: Vector2, radius: float) -> Vector2:
	var len := motion.length()
	var steps := maxi(1, int(ceil(len / (radius * 0.5))))
	var step := motion / float(steps)
	var p := pos
	for i in steps:
		p += step
		p = resolve(p, radius)
	return p


## Pushes a circle out of every nearby obstacle.
func resolve(pos: Vector2, radius: float) -> Vector2:
	var p := pos
	var r := radius + WALL_HALF_THICK
	for iter in 2:
		var cx := int(floor(p.x))
		var cy := int(floor(p.y))
		for y in range(cy - 1, cy + 2):
			for x in range(cx - 1, cx + 2):
				if not world.in_bounds(x, y):
					p = _push_box(p, radius, Rect2(x, y, 1, 1))
					continue
				if world.edge_blocks_move(WorldData.Side.N, x, y):
					p = _push_segment(p, r, Vector2(x, y), Vector2(x + 1, y))
				if world.edge_blocks_move(WorldData.Side.W, x, y):
					p = _push_segment(p, r, Vector2(x, y), Vector2(x, y + 1))
				if world.solid_at(x, y) != 0:
					p = _push_box(p, radius, Rect2(x + 0.08, y + 0.08, 0.84, 0.84))
				elif world.floor_blocks(x, y):
					p = _push_box(p, radius, Rect2(x, y, 1, 1))
	return p


func _push_segment(p: Vector2, r: float, a: Vector2, b: Vector2) -> Vector2:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	var q := a + ab * t
	var d := p - q
	var dist2 := d.length_squared()
	if dist2 >= r * r:
		return p
	if dist2 < 0.0000001:
		return q + Vector2(-ab.y, ab.x).normalized() * r
	return q + d / sqrt(dist2) * r


func _push_box(p: Vector2, r: float, box: Rect2) -> Vector2:
	var q := Vector2(clampf(p.x, box.position.x, box.end.x), clampf(p.y, box.position.y, box.end.y))
	var d := p - q
	var dist2 := d.length_squared()
	if dist2 >= r * r:
		return p
	if dist2 < 0.0000001:
		# Centre inside the box: push out along the shortest axis.
		var left := p.x - box.position.x
		var right := box.end.x - p.x
		var top := p.y - box.position.y
		var bottom := box.end.y - p.y
		var m := minf(minf(left, right), minf(top, bottom))
		if m == left:
			return Vector2(box.position.x - r, p.y)
		if m == right:
			return Vector2(box.end.x + r, p.y)
		if m == top:
			return Vector2(p.x, box.position.y - r)
		return Vector2(p.x, box.end.y + r)
	return q + d / sqrt(dist2) * r


## Pushes a circle out of an oriented box (vehicles).
static func push_obb(p: Vector2, r: float, center: Vector2, half: Vector2, angle: float) -> Vector2:
	var local := (p - center).rotated(-angle)
	var q := Vector2(clampf(local.x, -half.x, half.x), clampf(local.y, -half.y, half.y))
	var d := local - q
	var dist2 := d.length_squared()
	if dist2 >= r * r:
		return p
	if dist2 < 0.0000001:
		var dx := half.x - absf(local.x)
		var dy := half.y - absf(local.y)
		if dx < dy:
			local.x = (half.x + r) * signf(local.x if local.x != 0.0 else 1.0)
		else:
			local.y = (half.y + r) * signf(local.y if local.y != 0.0 else 1.0)
		return center + local.rotated(angle)
	local = q + d / sqrt(dist2) * r
	return center + local.rotated(angle)


## Fraction (0-1) along a->b where the first blocking edge is crossed, or 1.0.
## [param mode] 0 = sight (walls, closed doors), 1 = movement.
func trace(a: Vector2, b: Vector2, mode: int = 0) -> float:
	var x := int(floor(a.x))
	var y := int(floor(a.y))
	var d := b - a
	var step_x := 1 if d.x > 0.0 else -1
	var step_y := 1 if d.y > 0.0 else -1
	var t_max_x := INF
	var t_max_y := INF
	var t_dx := INF
	var t_dy := INF
	if absf(d.x) > 0.000001:
		t_dx = 1.0 / absf(d.x)
		t_max_x = ((x + 1 - a.x) if d.x > 0.0 else (a.x - x)) * t_dx
	if absf(d.y) > 0.000001:
		t_dy = 1.0 / absf(d.y)
		t_max_y = ((y + 1 - a.y) if d.y > 0.0 else (a.y - y)) * t_dy
	var guard := 0
	while guard < 512:
		guard += 1
		if t_max_x < t_max_y:
			if t_max_x > 1.0:
				return 1.0
			var ex := x + 1 if step_x > 0 else x
			if _blocks(WorldData.Side.W, ex, y, mode):
				return t_max_x
			x += step_x
			t_max_x += t_dx
		else:
			if t_max_y > 1.0:
				return 1.0
			var ey := y + 1 if step_y > 0 else y
			if _blocks(WorldData.Side.N, x, ey, mode):
				return t_max_y
			y += step_y
			t_max_y += t_dy
		if not world.in_bounds(x, y):
			return minf(t_max_x, t_max_y)
		if mode == 1 and (world.solid_at(x, y) != 0 or world.floor_blocks(x, y)):
			return minf(t_max_x - t_dx if step_x != 0 else 1.0, t_max_y)
	return 1.0


func _blocks(side: int, x: int, y: int, mode: int) -> bool:
	if mode == 0:
		return world.edge_blocks_sight(side, x, y)
	return world.edge_blocks_move(side, x, y)


## True when nothing opaque lies between [param a] and [param b].
func line_of_sight(a: Vector2, b: Vector2) -> bool:
	return trace(a, b, 0) >= 1.0


## Distance (tiles) a sight ray travels from [param origin] along [param dir] (unit) up to [param max_dist].
func ray_distance(origin: Vector2, dir: Vector2, max_dist: float) -> float:
	return trace(origin, origin + dir * max_dist, 0) * max_dist


## True when a straight walk from a to b (for a circle of radius r) is unobstructed.
func walkable_line(a: Vector2, b: Vector2) -> bool:
	return trace(a, b, 1) >= 1.0
