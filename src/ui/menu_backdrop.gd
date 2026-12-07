class_name MenuBackdrop
extends Control
## Full-screen front-end background: the pixel-art title image
## (res://assets/sprites/ui/menu_bg.png, scaled to cover with nearest
## filtering) or, when it is missing, a procedural dusk skyline drawn in code
## with a flickering street lamp. On top: the drifting fog/vignette shader,
## a left-side darkening gradient (the menu column sits there) and an
## optional uniform dim for sub-pages.
##
## Usage:
## [codeblock]
## var bg := MenuBackdrop.new()
## bg.dim = 0.55
## add_child(bg)
## [/codeblock]

## Title art path (see docs/game/asset-contract.md).
const BG_PATH := "res://assets/sprites/ui/menu_bg.png"
const FOG_SHADER_PATH := "res://src/shaders/canvas_ui_menu_fog.gdshader"
## Sky colours of the procedural fallback (top -> horizon).
const SKY_TOP := Color(0.025, 0.025, 0.03)
const SKY_HORIZON := Color(0.17, 0.075, 0.05)
const GROUND := Color(0.02, 0.02, 0.022)
const FAR_BUILDINGS := Color(0.07, 0.06, 0.058)
const NEAR_BUILDINGS := Color(0.028, 0.027, 0.03)
const WINDOW_LIT := Color(0.62, 0.45, 0.22, 0.55)
const LAMP_LIGHT := Color(0.95, 0.72, 0.42)
## Horizon height as a fraction of the screen height.
const HORIZON := 0.74
## Seed of the procedural skyline (fixed so the menu always looks the same).
const SKYLINE_SEED := 2004

## 0 = full brightness (main menu), up to 1 = black (sub-pages use ~0.5).
var dim := 0.0:
	set(v):
		dim = clampf(v, 0.0, 1.0)
		if _dim_rect:
			_dim_rect.color = Color(0, 0, 0, dim)
## Darken the left side for a menu column.
var left_shade := true
## Fog opacity multiplier (0 hides the fog).
var fog_density := 0.38

var _texture_rect: TextureRect
var _fog: ColorRect
var _fog_mat: ShaderMaterial
var _dim_rect: ColorRect
var _use_fallback := false
var _far: Array[Rect2] = []
var _near: Array[Rect2] = []
var _windows: Array[Rect2] = []
var _flicker := 1.0
var _flicker_t := 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := Data.tex(BG_PATH)
	_use_fallback = tex == null
	if tex:
		_texture_rect = TextureRect.new()
		_texture_rect.texture = tex
		_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_texture_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_texture_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_texture_rect)
	else:
		_build_skyline()
	if fog_density > 0.0 and ResourceLoader.exists(FOG_SHADER_PATH):
		_fog = ColorRect.new()
		_fog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fog_mat = ShaderMaterial.new()
		_fog_mat.shader = load(FOG_SHADER_PATH) as Shader
		_fog_mat.set_shader_parameter(&"density", fog_density)
		_fog.material = _fog_mat
		add_child(_fog)
	if left_shade:
		add_child(_left_gradient())
	_dim_rect = ColorRect.new()
	_dim_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim_rect.color = Color(0, 0, 0, dim)
	add_child(_dim_rect)
	resized.connect(_on_resized)
	_on_resized()
	apply_motion_preference()
	set_process(_use_fallback)


## Re-reads the reduced-motion setting (freezes fog drift and lamp flicker).
func apply_motion_preference() -> void:
	var still := UIUtil.reduce_motion()
	if _fog_mat:
		_fog_mat.set_shader_parameter(&"motion_scale", 0.0 if still else 1.0)
	set_process(_use_fallback and not still)
	_flicker = 1.0
	queue_redraw()


func _on_resized() -> void:
	if _fog_mat and size.y > 0.0:
		_fog_mat.set_shader_parameter(&"aspect", size.x / size.y)
	queue_redraw()


func _left_gradient() -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.82))
	g.set_color(1, Color(0, 0, 0, 0.0))
	g.add_point(0.35, Color(0, 0, 0, 0.55))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0.62, 0)
	var tr := TextureRect.new()
	tr.texture = gt
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


# --- Procedural fallback ------------------------------------------------------------

## Builds normalised (0..1) building rectangles once; drawn scaled to size.
func _build_skyline() -> void:
	_rng.seed = SKYLINE_SEED
	var x := -0.02
	while x < 1.02:
		var w := _rng.randf_range(0.03, 0.085)
		var h := _rng.randf_range(0.10, 0.34)
		_far.append(Rect2(x, HORIZON - h, w, h))
		x += w + _rng.randf_range(0.0, 0.012)
	x = -0.03
	while x < 1.03:
		var w2 := _rng.randf_range(0.05, 0.12)
		var h2 := _rng.randf_range(0.06, 0.2)
		var r := Rect2(x, HORIZON - h2, w2, h2)
		_near.append(r)
		# A few lit windows (most of the town is dark).
		var wins := _rng.randi_range(0, 3)
		for i in wins:
			var wx := r.position.x + _rng.randf_range(0.1, 0.8) * r.size.x
			var wy := r.position.y + _rng.randf_range(0.1, 0.7) * r.size.y
			if _rng.randf() < 0.35:
				_windows.append(Rect2(wx, wy, 0.006, 0.012))
		x += w2 + _rng.randf_range(0.004, 0.03)


func _process(delta: float) -> void:
	# Street lamp flicker: mostly steady, occasional short drop-outs.
	_flicker_t -= delta
	if _flicker_t <= 0.0:
		_flicker = 1.0 if _rng.randf() > 0.18 else _rng.randf_range(0.15, 0.6)
		_flicker_t = _rng.randf_range(0.05, 0.9) if _flicker >= 1.0 else _rng.randf_range(0.04, 0.12)
		queue_redraw()


func _draw() -> void:
	if not _use_fallback:
		return
	var w := size.x
	var h := size.y
	var hy := h * HORIZON
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, hy), Vector2(0, hy)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_HORIZON, SKY_HORIZON]))
	draw_rect(Rect2(0, hy, w, h - hy), GROUND)
	for r: Rect2 in _far:
		draw_rect(Rect2(r.position * Vector2(w, h), r.size * Vector2(w, h)), FAR_BUILDINGS)
	for r: Rect2 in _near:
		draw_rect(Rect2(r.position * Vector2(w, h), r.size * Vector2(w, h)), NEAR_BUILDINGS)
	for r: Rect2 in _windows:
		draw_rect(Rect2(r.position * Vector2(w, h), r.size * Vector2(w, h)), WINDOW_LIT)
	# Street lamp on the right third, glow scaled by the flicker.
	var base := Vector2(w * 0.74, h * 0.93)
	var top := Vector2(base.x, h * 0.52)
	var pole_w := maxf(2.0, h * 0.005)
	draw_line(base, top, NEAR_BUILDINGS.darkened(0.3), pole_w)
	draw_line(top, top + Vector2(h * 0.05, 0), NEAR_BUILDINGS.darkened(0.3), pole_w)
	var head := top + Vector2(h * 0.05, h * 0.008)
	for i in 6:
		var rad := h * (0.02 + 0.035 * i)
		draw_circle(head, rad, Color(LAMP_LIGHT, 0.05 * _flicker * (1.0 - i / 6.0)))
	draw_circle(head, h * 0.006, Color(LAMP_LIGHT, 0.9 * _flicker))
	# Light pool on the ground.
	var pool := PackedVector2Array()
	var cx := head.x
	var gy := base.y
	for i in 24:
		var a := TAU * i / 24.0
		pool.append(Vector2(cx + cos(a) * h * 0.16, gy + sin(a) * h * 0.025))
	draw_colored_polygon(pool, Color(LAMP_LIGHT, 0.06 * _flicker))
	# Abandoned car silhouette left of the lamp.
	var car := Rect2(w * 0.56, h * 0.865, h * 0.2, h * 0.05)
	draw_rect(car, NEAR_BUILDINGS)
	draw_rect(Rect2(car.position + Vector2(car.size.x * 0.2, -h * 0.035), Vector2(car.size.x * 0.55, h * 0.04)), NEAR_BUILDINGS)
