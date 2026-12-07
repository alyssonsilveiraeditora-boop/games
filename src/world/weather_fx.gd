class_name WeatherFX
extends CanvasLayer
## Screen-space rain, fog and lightning driven by [Weather]. Indoors the
## rain overlay fades out (you hear it on the roof instead).

var game: GameSession
var rect: ColorRect
var mat: ShaderMaterial
var _lightning := 0.0
var _time := 0.0
var _rain_vis := 0.0


func setup(g: GameSession) -> void:
	game = g
	layer = 1
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = load("res://src/shaders/canvas_fx_weather.gdshader")
	rect.material = mat
	add_child(rect)


func lightning() -> void:
	_lightning = 1.0


func update_fx(delta: float) -> void:
	_time += delta
	var w := game.weather
	var pt := game.player.tile()
	var inside := game.world.building_at(pt.x, pt.y) != 0 and game.world.roof[game.world.idx(pt.x, pt.y)] != 0
	var density := float(Settings.get_value("graphics", "rain_density"))
	var target := w.rain * density * (0.0 if inside else 1.0)
	_rain_vis = move_toward(_rain_vis, target, delta * 0.8)
	_lightning = maxf(_lightning - delta * 3.5, 0.0)
	var flash := _lightning * (0.6 + 0.4 * sin(_time * 60.0))
	mat.set_shader_parameter("viewport_size", game.get_viewport().get_visible_rect().size)
	mat.set_shader_parameter("rain", _rain_vis)
	mat.set_shader_parameter("slant", 0.15 + w.wind * 0.35)
	mat.set_shader_parameter("time_s", _time)
	mat.set_shader_parameter("camera_offset", game.camera.position * game.camera.zoom.x)
	mat.set_shader_parameter("fog", w.fog * (0.5 if inside else 1.0))
	mat.set_shader_parameter("lightning", clampf(flash, 0.0, 1.0) * (0.35 if inside else 1.0))
	rect.visible = _rain_vis > 0.005 or w.fog > 0.01 or _lightning > 0.0
