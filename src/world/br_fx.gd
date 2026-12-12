class_name BrFx
extends Node2D
## v0.9 Brazilian items: short effects drawn over the world for a gas cylinder
## blast (fireball, shock ring, smoke and sparks) and a firework rocket (a
## spark arcing to where it lands, then a burst of coloured sparks). Spawned
## as a child of the game's FX layer (same world-to-screen space); frees
## itself when done. Drawn procedurally, no textures.

## Muted festive colours of the rocket burst.
const BURST_COLORS := [Color(0.86, 0.38, 0.30), Color(0.90, 0.76, 0.38), Color(0.50, 0.76, 0.48),
	Color(0.92, 0.90, 0.80), Color(0.48, 0.62, 0.86)]

var kind := ""
## World position the effect starts from (rocket launch).
var start := Vector2.ZERO
## World position of the burst / blast centre.
var target := Vector2.ZERO
## Blast radius in tiles.
var radius := 1.0
## Seconds of the burst or blast.
var dur := 1.0
## Seconds of flight before the burst (rocket only).
var flight := 0.0
var t := 0.0
var _puffs: Array = []   # [offset Vector2 (tiles), size, rise]
var _sparks: Array = []  # [angle, speed, colour index]


## Adds an effect of [param k] ("blast" or "rocket") to [param game]'s FX
## layer: from [param from] to [param to], [param r] tiles wide, lasting
## [param d] seconds after [param fl] seconds of flight.
static func spawn(game: GameSession, k: String, from: Vector2, to: Vector2, r: float, d: float, fl: float = 0.0) -> BrFx:
	var n := BrFx.new()
	n.kind = k
	n.start = from
	n.target = to
	n.radius = r
	n.dur = d
	n.flight = fl
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(to))
	for i in 9:
		n._puffs.append([Vector2(rng.randf_range(-0.9, 0.9), rng.randf_range(-0.9, 0.9)) * r * 0.35,
			rng.randf_range(0.6, 1.2), rng.randf_range(0.6, 1.6)])
	for i in 22:
		n._sparks.append([TAU * float(i) / 22.0 + rng.randf_range(-0.12, 0.12), rng.randf_range(0.7, 1.15), i % BURST_COLORS.size()])
	var parent: Node = game.fx if game.fx != null else game
	parent.add_child(n)
	return n


func _process(delta: float) -> void:
	t += delta
	if t >= flight + dur:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	if t < flight:
		_draw_flight(t / maxf(flight, 0.001))
	elif kind == "blast":
		_draw_blast(clampf((t - flight) / dur, 0.0, 1.0))
	else:
		_draw_burst(clampf((t - flight) / dur, 0.0, 1.0))


## Height (tiles) of the rocket along its arc at [param u] (0-1).
func _arc_z(u: float) -> float:
	return 0.9 + sin(u * PI) * clampf(start.distance_to(target) * 0.35, 1.0, 4.0) + u * 2.0


func _draw_flight(u: float) -> void:
	for k in range(6, -1, -1):
		var uu := maxf(u - float(k) * 0.035, 0.0)
		var p := Iso.to_screen(start.lerp(target, uu), _arc_z(uu))
		var a := 1.0 - float(k) / 7.0
		draw_circle(p, 1.2 + a * 1.6, Color(1.0, 0.78 - k * 0.06, 0.45, 0.85 * a))
	var head := Iso.to_screen(start.lerp(target, u), _arc_z(u))
	draw_circle(head, 2.6, Color(1.0, 0.95, 0.8, 1.0))


func _draw_burst(u: float) -> void:
	var c := Iso.to_screen(target, _arc_z(1.0))
	if u < 0.18:
		draw_circle(c, 10.0 * (1.0 - u / 0.18) + 3.0, Color(1.0, 0.96, 0.85, 0.9))
	var reach := 46.0 * (1.0 - pow(1.0 - u, 3.0))
	for s: Array in _sparks:
		var dir := Vector2(cos(float(s[0])), sin(float(s[0])) * 0.8)
		var p := c + dir * reach * float(s[1]) + Vector2(0.0, 18.0 * u * u)
		var col: Color = BURST_COLORS[int(s[2])]
		col.a = 1.0 - u
		draw_line(p - dir * 4.0, p, col, 2.0)
		draw_circle(p, 1.6, col)


func _draw_blast(u: float) -> void:
	var c := Iso.to_screen(target, 0.3)
	var rpx := radius * Iso.HALF_W
	# Smoke rising and spreading after the flash.
	for pf: Array in _puffs:
		var off := Iso.to_screen(target + (pf[0] as Vector2), 0.4 + u * float(pf[2])) - Iso.to_screen(target, 0.0)
		var rad := (8.0 + 18.0 * u) * float(pf[1])
		draw_circle(c + off, rad, Color(0.22, 0.21, 0.20, 0.55 * (1.0 - u) * clampf(u * 4.0, 0.0, 1.0)))
	# Fireball: white core, orange body, dark red rim, shrinking away.
	if u < 0.55:
		var k := u / 0.55
		var fb := lerpf(10.0, rpx * 0.55, sqrt(k))
		var a := 1.0 - k * k
		draw_circle(c, fb, Color(0.55, 0.18, 0.10, 0.85 * a))
		draw_circle(c, fb * 0.78, Color(0.95, 0.52, 0.18, 0.9 * a))
		draw_circle(c, fb * 0.45, Color(1.0, 0.92, 0.66, a))
	# Shock ring on the ground.
	var ring := rpx * (0.2 + 0.9 * sqrt(u))
	var pts := PackedVector2Array()
	for i in 41:
		var ang := float(i) / 40.0 * TAU
		pts.append(Iso.to_screen(target, 0.0) + Vector2(cos(ang) * ring, sin(ang) * ring * 0.5))
	draw_polyline(pts, Color(1.0, 0.85, 0.6, 0.55 * (1.0 - u)), 2.0)
	# Sparks and debris thrown out.
	for s: Array in _sparks:
		var dir := Vector2(cos(float(s[0])), sin(float(s[0])) * 0.5)
		var p := c + dir * rpx * 0.8 * float(s[1]) * sqrt(u) + Vector2(0.0, 30.0 * u * u - 14.0 * u)
		draw_line(p - dir * 3.0, p, Color(1.0, 0.75, 0.35, 1.0 - u), 1.5)
