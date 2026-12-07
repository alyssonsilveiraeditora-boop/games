class_name FXLayer
extends Node2D
## Short-lived world effects drawn above the world: bullet tracers, muzzle
## flashes, hearing rings for loud noises and placement ghosts.

var game: GameSession
var _tracers: Array = []     # [a_screen, b_screen, t]
var _flashes: Array = []     # [screen, t]
var _rings: Array = []       # [screen_center, radius_px_x, t]
var _flash_tex: Texture2D
## Build placement preview: {"cells": [Vector2i], "ok": bool} or {}.
var ghost: Dictionary = {}


func setup(g: GameSession) -> void:
	game = g
	_flash_tex = Data.tex("res://assets/sprites/fx/muzzle_flash.png")


func tracer(a: Vector2, b: Vector2) -> void:
	_tracers.append([Iso.to_screen(a, 0.9), Iso.to_screen(b, 0.9), 0.07])


func flash(p: Vector2) -> void:
	_flashes.append([Iso.to_screen(p, 0.9), 0.06])


func noise_ring(p: Vector2, radius: float) -> void:
	if not bool(Settings.get_value("game", "show_hints")):
		return
	_rings.append([Iso.to_screen(p), radius, 0.6])


func update_fx(delta: float) -> void:
	for arr in [_tracers, _flashes, _rings]:
		var keep: Array = []
		for e in arr:
			var ee: Array = e
			ee[ee.size() - 1] = float(ee[ee.size() - 1]) - delta
			if float(ee[ee.size() - 1]) > 0.0:
				keep.append(ee)
		arr.clear()
		arr.append_array(keep)
	queue_redraw()


func _draw() -> void:
	for t in _tracers:
		var a: float = clampf(float(t[2]) / 0.07, 0.0, 1.0)
		draw_line(t[0], t[1], Color(1.0, 0.92, 0.6, 0.55 * a), 1.0)
	for f in _flashes:
		var p: Vector2 = f[0]
		if _flash_tex:
			draw_texture(_flash_tex, p - _flash_tex.get_size() * 0.5, Color(1, 1, 1, clampf(float(f[1]) / 0.06, 0, 1)))
		else:
			draw_circle(p, 6.0, Color(1.0, 0.85, 0.4, 0.8))
	for r in _rings:
		var k: float = 1.0 - float(r[2]) / 0.6
		var rad: float = float(r[1]) * Iso.HALF_W * (0.3 + 0.7 * k)
		_draw_iso_ellipse(r[0], rad, Color(0.85, 0.8, 0.7, 0.18 * (1.0 - k)))
	if not ghost.is_empty():
		var col := Color(0.4, 0.8, 0.4, 0.45) if bool(ghost.get("ok", false)) else Color(0.85, 0.25, 0.2, 0.45)
		for c in ghost.get("cells", []):
			var cell: Vector2i = c
			var pts := PackedVector2Array([Iso.to_screen(Vector2(cell.x, cell.y)), Iso.to_screen(Vector2(cell.x + 1, cell.y)),
				Iso.to_screen(Vector2(cell.x + 1, cell.y + 1)), Iso.to_screen(Vector2(cell.x, cell.y + 1))])
			draw_colored_polygon(pts, col)


func _draw_iso_ellipse(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 33:
		var a := float(i) / 32.0 * TAU
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * 0.5))
	draw_polyline(pts, col, 1.0)
