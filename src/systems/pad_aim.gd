class_name PadAim
extends RefCounted
## Where a controller player is pointing, in world tiles, and hotbar cycling.
## Pure helpers: the game passes in the player's position and facing, the
## right stick and nearby zombie positions.

## Distance ahead used when the right stick is idle and for the interaction
## focus (the same one tile the keyboard uses when the mouse is far away).
const AHEAD := 1.0
## Aim distance with the stick barely pushed, and the extra at full push.
const STICK_MIN_DIST := 2.0
const STICK_EXTRA_DIST := 5.0
## Aim assist: zombies up to this far and within this angle of the facing.
const ASSIST_RANGE := 8.0
const ASSIST_ANGLE_DEG := 35.0


## Aim point for a player at [param pos] facing [param facing] (world).
## [param stick] is the right stick in screen space. With the stick idle
## and [param assist] on, it snaps to the closest of [param zombies] in
## front; otherwise it is a point just ahead.
static func aim_point(pos: Vector2, facing: Vector2, stick: Vector2, zombies: Array, assist: bool) -> Vector2:
	if stick != Vector2.ZERO:
		var dir := Iso.screen_dir_to_world(stick)
		return pos + dir * (STICK_MIN_DIST + STICK_EXTRA_DIST * clampf(stick.length(), 0.0, 1.0))
	var f := facing.normalized() if facing != Vector2.ZERO else Vector2(1, 0)
	if assist:
		var best := Vector2.INF
		var best_d := INF
		var cos_max := cos(deg_to_rad(ASSIST_ANGLE_DEG))
		for zp: Vector2 in zombies:
			var to := zp - pos
			var d := to.length()
			if d < 0.3 or d > ASSIST_RANGE:
				continue
			if to.normalized().dot(f) < cos_max:
				continue
			if d < best_d:
				best_d = d
				best = zp
		if best != Vector2.INF:
			return best
	return pos + f * AHEAD


## Point to use or examine things at: [constant AHEAD] tiles along the right
## [param stick] when it is pushed, otherwise along [param facing].
static func focus_point(pos: Vector2, facing: Vector2, stick: Vector2) -> Vector2:
	var dir := Iso.screen_dir_to_world(stick) if stick != Vector2.ZERO else facing
	if dir == Vector2.ZERO:
		dir = Vector2(1, 0)
	return pos + dir.normalized() * AHEAD


## Next hotbar slot holding an item after [param from], moving by [param step]
## (+1 or -1) and wrapping around; -1 when the hotbar is empty.
static func next_slot(bar: Array, from: int, step: int) -> int:
	var n := bar.size()
	if n == 0:
		return -1
	for k in range(1, n + 1):
		var i := posmod(from + step * k, n)
		if str(bar[i]) != "":
			return i
	return -1
