class_name Locomotion
extends RefCounted
## Pure helpers that make walking feel smooth instead of robotic: speed that
## eases in and out, a body that turns instead of snapping round, walk
## cycles played at the pace of the feet, and footsteps on the frames where
## a foot lands. Used by [Player], [ZombieNode] and [NpcNode]; static so
## they can be unit-tested without a scene.
##
## [codeblock]
## vel = Locomotion.approach_velocity(vel, wish, 16.0, 20.0, delta)
## facing = Locomotion.turn_toward(facing, vel.normalized(), deg_to_rad(900.0) * delta)
## sprite.play("walk", dir, Locomotion.playback_rate(vel.length(), 1.86, 0.4, 1.6))
## [/codeblock]

## Below this ground speed (tiles/s) a character is drawn standing.
const STILL_SPEED := 0.25


## Moves velocity [param vel] toward [param target] (tiles/s): exponential
## ease at [param rate_move] per second while there is somewhere to go and
## [param rate_stop] when [param target] is zero. Turning round passes
## through a stop instead of flipping. Snaps to zero when almost still.
static func approach_velocity(vel: Vector2, target: Vector2, rate_move: float, rate_stop: float, delta: float) -> Vector2:
	var rate := rate_stop if target == Vector2.ZERO else rate_move
	var k := 1.0 - exp(-maxf(rate, 0.0) * maxf(delta, 0.0))
	var out := vel.lerp(target, k)
	if target == Vector2.ZERO and out.length() < 0.02:
		return Vector2.ZERO
	return out


## Turns unit vector [param facing] toward [param want] by at most
## [param max_rad] radians, the short way round (clockwise on screen for an
## exact half turn). Returns [param want] once within reach.
static func turn_toward(facing: Vector2, want: Vector2, max_rad: float) -> Vector2:
	if want == Vector2.ZERO:
		return facing
	var w := want.normalized()
	if facing == Vector2.ZERO:
		return w
	var diff := wrapf(w.angle() - facing.angle(), -PI, PI)
	if absf(diff) <= max_rad:
		return w
	# An exact half turn has no short way: always go the same way round.
	var s := signf(diff) if absf(absf(diff) - PI) > 0.0001 else 1.0
	return facing.normalized().rotated(s * max_rad)


## Playback rate for a walk/run cycle drawn for [param authored_speed]
## (tiles/s, characters.json "speed") when the character really moves at
## [param ground_speed]: the feet keep pace with the ground. Clamped to
## [[param lo], [param hi]] so a crawl or a sprint does not look silly.
static func playback_rate(ground_speed: float, authored_speed: float, lo: float, hi: float) -> float:
	if authored_speed <= 0.0:
		return 1.0
	return clampf(ground_speed / authored_speed, lo, hi)


## True when a looping cycle of [param count] frames moved from frame
## position [param prev] to [param cur] (it may have wrapped) across a frame
## where a foot lands. [param contacts] lists those frame positions
## (characters.json "steps"); empty means frame 0 and frame count / 2.
static func step_crossed(prev: float, cur: float, count: int, contacts: Array = []) -> bool:
	if count < 2:
		return false
	var n := float(count)
	var a := fposmod(prev, n)
	var b := fposmod(cur, n)
	var marks: Array = contacts if not contacts.is_empty() else [0.0, n * 0.5]
	for m: Variant in marks:
		var contact := fposmod(float(m), n)
		if a < b:
			if contact > a and contact <= b:
				return true
		elif b < a:
			# Wrapped past the end of the cycle.
			if contact > a or contact <= b:
				return true
	return false


## Frame position in a cycle of [param new_count] frames that keeps the
## stride of a character switching animation (walk to run, say) at frame
## [param frame] of a cycle of [param old_count] frames: the same share of
## the cycle after the first footfall ([param old_steps] / [param new_steps],
## characters.json "steps"; empty means the cycle starts on a footfall).
static func carry_phase(frame: float, old_count: int, old_steps: Array, new_count: int, new_steps: Array) -> float:
	if old_count <= 0 or new_count <= 0:
		return 0.0
	var old_land := float(old_steps[0]) / float(old_count) if not old_steps.is_empty() else 0.0
	var new_land := float(new_steps[0]) / float(new_count) if not new_steps.is_empty() else 0.0
	var phase := fposmod(frame / float(old_count) - old_land, 1.0)
	return fposmod(phase + new_land, 1.0) * float(new_count)
