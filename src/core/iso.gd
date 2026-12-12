class_name Iso
extends RefCounted
## Isometric projection helpers shared by rendering, input and AI.
##
## World space: 1 unit = 1 tile = 1 metre, +x screen down-right, +y screen
## down-left, z = metres up. Screen space: canvas pixels (64x32 tile diamonds,
## 32 px per vertical metre). See docs/game/asset-contract.md section 1.

const TILE_W := 64.0
const TILE_H := 32.0
const HALF_W := 32.0
const HALF_H := 16.0
const Z_SCALE := 32.0
const WALL_HEIGHT_PX := 80.0

## Screen-space direction vectors for the 8 sprite directions (0 = E, clockwise).
const DIR_COUNT := 8


## Projects a world point on the ground plane (plus optional height) to canvas pixels.
static func to_screen(world: Vector2, z: float = 0.0) -> Vector2:
	return Vector2(HALF_W * (world.x - world.y), HALF_H * (world.x + world.y) - Z_SCALE * z)


## Inverse of [method to_screen] for points on the ground plane (z = 0).
static func to_world(screen: Vector2) -> Vector2:
	return Vector2(screen.x / TILE_W + screen.y / TILE_H, screen.y / TILE_H - screen.x / TILE_W)


## Converts a screen-space direction (e.g. WASD input) to a normalised world direction.
static func screen_dir_to_world(dir: Vector2) -> Vector2:
	if dir == Vector2.ZERO:
		return Vector2.ZERO
	var w := Vector2(dir.x / TILE_W + dir.y / TILE_H, dir.y / TILE_H - dir.x / TILE_W)
	return w.normalized()


## Movement keys that follow the streets: each key walks along a world axis
## (D = +x, screen down-right; W = -y, screen up-right; A and S the opposite
## ways), so two keys go straight across the screen (W + D = screen right,
## W + A = screen up). [param keys] is the key vector (x right, y down, as
## from the move actions); returns the screen direction with the same
## strength, since the rest of the game reads movement as a screen direction.
static func street_keys_to_screen(keys: Vector2) -> Vector2:
	if keys == Vector2.ZERO:
		return Vector2.ZERO
	return world_dir_to_screen(keys) * keys.length()


## Converts a world-space direction to its on-screen direction (normalised).
static func world_dir_to_screen(dir: Vector2) -> Vector2:
	return Vector2(HALF_W * (dir.x - dir.y), HALF_H * (dir.x + dir.y)).normalized()


## Returns the 8-way sprite direction index (0 = screen right, clockwise) for a world direction.
static func dir8_from_world(dir: Vector2) -> int:
	if dir.length_squared() < 0.000001:
		return 2
	var s := world_dir_to_screen(dir)
	var a := atan2(s.y, s.x)
	var idx := int(round(a / (PI / 4.0)))
	return posmod(idx, DIR_COUNT)


## World-space unit vector for a sprite direction index.
static func world_dir_from_dir8(d: int) -> Vector2:
	var a := float(d) * PI / 4.0
	return screen_dir_to_world(Vector2(cos(a), sin(a)))


## Y-sort key (canvas y) for a dynamic object at a world position.
## Objects are sorted per tile diagonal so edge walls never cut through
## characters; see docs/game/architecture.md "Depth sorting".
static func sort_key_actor(world: Vector2) -> float:
	var cx := floorf(world.x)
	var cy := floorf(world.y)
	var frac := ((world.x - cx) + (world.y - cy)) * 0.5
	return HALF_H * (cx + cy) + 3.0 + 10.0 * frac


## Y-sort key for edge pieces (walls, windows, closed doors) of tile (x, y).
static func sort_key_edge(x: int, y: int) -> float:
	return HALF_H * float(x + y) + 1.0


## Y-sort key for a static object whose front-most footprint cell is (x, y).
static func sort_key_cell(x: int, y: int, sub: float = 8.0) -> float:
	return HALF_H * float(x + y) + sub
