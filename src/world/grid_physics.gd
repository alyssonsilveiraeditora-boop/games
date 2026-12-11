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


## Smallest move that takes box A out of box B, or [constant Vector2.ZERO]
## when they do not overlap (separating axis test). Each box is a centre,
## half extents (along, across) and a facing angle in radians.
static func obb_mtv(ca: Vector2, ha: Vector2, aa: float, cb: Vector2, hb: Vector2, ab: float) -> Vector2:
	return _box_mtv(ca, ha, Vector2.from_angle(aa), cb, hb, Vector2.from_angle(ab))


## [method obb_mtv] with the boxes' facing given as unit vectors. [param open]
## limits the way box A may leave box B to the sides of B with open ground
## beyond (bits: 1 -x, 2 +x, 4 -y, 8 +y), so a car is never pushed from one
## blocked tile into the next; if no such way is shorter it takes any.
static func _box_mtv(ca: Vector2, ha: Vector2, fa: Vector2, cb: Vector2, hb: Vector2, fb: Vector2, open: int = 15) -> Vector2:
	var sa := Vector2(-fa.y, fa.x)
	var sb := Vector2(-fb.y, fb.x)
	var d := cb - ca
	var best := INF
	var mtv := Vector2.ZERO
	var any_best := INF
	var any_mtv := Vector2.ZERO
	for i in 4:
		var n: Vector2 = fa if i == 0 else (sa if i == 1 else (fb if i == 2 else sb))
		var ra := absf(n.dot(fa)) * ha.x + absf(n.dot(sa)) * ha.y
		var rb := absf(n.dot(fb)) * hb.x + absf(n.dot(sb)) * hb.y
		var dn := n.dot(d)
		var o := ra + rb - absf(dn)
		if o <= 0.0:
			return Vector2.ZERO
		var u := -n if dn > 0.0 else n
		if o < any_best:
			any_best = o
			any_mtv = u * o
		var ok := open == 15 or (u.x < -0.3 and open & 1) or (u.x > 0.3 and open & 2) \
				or (u.y < -0.3 and open & 4) or (u.y > 0.3 and open & 8)
		if ok and o < best:
			best = o
			mtv = u * o
	return mtv if best < INF else any_mtv


## Pushes an oriented box (a vehicle: centre, half extents along and across,
## facing [param angle]) out of the walls, fences, windows, closed doors,
## solid props, water and unloaded ground it overlaps. Returns the new centre;
## the push is the difference. Edges in a line count as one long wall and
## blocked tiles push only through open sides, so a car scraping a wall or a
## shore slides along it instead of catching on the joints between tiles.
func resolve_obb(center: Vector2, half: Vector2, angle: float) -> Vector2:
	var c := center
	var f := Vector2.from_angle(angle)
	var t := WALL_HALF_THICK
	for iter in 3:
		var start := c
		var ex := absf(f.x) * half.x + absf(f.y) * half.y + t
		var ey := absf(f.y) * half.x + absf(f.x) * half.y + t
		var x0 := int(floor(c.x - ex))
		var x1 := int(floor(c.x + ex))
		var y0 := int(floor(c.y - ey))
		var y1 := int(floor(c.y + ey))
		# Runs of walls along a row (north edges) and down a column (west edges),
		# scanned two tiles past the box so a run's cut-off end is never near it.
		for y in range(y0, y1 + 2):
			var run := -1
			for x in range(x0 - 2, x1 + 4):
				var b := x <= x1 + 2 and world.edge_blocks_move(WorldData.Side.N, x, y)
				if b and run < 0:
					run = x
				elif not b and run >= 0:
					c += _box_mtv(c, half, f, Vector2((run + x) * 0.5, y), Vector2((x - run) * 0.5, t), Vector2.RIGHT)
					run = -1
		for x in range(x0, x1 + 2):
			var run := -1
			for y in range(y0 - 2, y1 + 4):
				var b := y <= y1 + 2 and world.edge_blocks_move(WorldData.Side.W, x, y)
				if b and run < 0:
					run = y
				elif not b and run >= 0:
					c += _box_mtv(c, half, f, Vector2(x, (run + y) * 0.5), Vector2(t, (y - run) * 0.5), Vector2.RIGHT)
					run = -1
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var bh := _tile_box(x, y)
				if bh == 0.0:
					continue
				var open := (1 if _tile_box(x - 1, y) == 0.0 else 0) | (2 if _tile_box(x + 1, y) == 0.0 else 0) \
						| (4 if _tile_box(x, y - 1) == 0.0 else 0) | (8 if _tile_box(x, y + 1) == 0.0 else 0)
				c += _box_mtv(c, half, f, Vector2(x + 0.5, y + 0.5), Vector2(bh, bh), Vector2.RIGHT, open)
		if c.distance_squared_to(start) < 0.0000000001:
			break
	return c


## Half size of the square a tile blocks a car with: 0.5 for water and ground
## not loaded, 0.42 for a solid prop (as for people), 0 for open ground.
func _tile_box(x: int, y: int) -> float:
	if not world.in_bounds(x, y) or world.floor_blocks(x, y):
		return 0.5
	if world.solid_at(x, y) != 0:
		return 0.42
	return 0.0


## Fraction (0-1) along a->b where the first blocking edge is crossed, or 1.0.
## [param mode] 0 = sight (walls, closed doors), 1 = movement, 2 = reach (the
## edges that stop movement, but not solid props: you reach over a table).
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


## True when a hand at [param a] reaches [param b]: no wall, fence, window or
## closed door in between (props do not count).
func reach_clear(a: Vector2, b: Vector2) -> bool:
	return trace(a, b, 2) >= 1.0


## Distance (tiles) a sight ray travels from [param origin] along [param dir] (unit) up to [param max_dist].
func ray_distance(origin: Vector2, dir: Vector2, max_dist: float) -> float:
	return trace(origin, origin + dir * max_dist, 0) * max_dist


## True when a straight walk from a to b (for a circle of radius r) is unobstructed.
func walkable_line(a: Vector2, b: Vector2) -> bool:
	return trace(a, b, 1) >= 1.0
