class_name LightingOverlay
extends CanvasLayer
## Day/night lighting: drives the darkness shader (ambient darkness, light
## pools, flashlight, vision cone) and a CanvasModulate that tints the world
## for dawn, dusk, storms and night.

const MAX_LIGHTS := 24

var game: GameSession
var rect: ColorRect
var mat: ShaderMaterial
var tint: CanvasModulate
var _flashes: Array = []   # [world_pos, time_left]
var _lamp_cache: Array = []
var _lamp_t := 0.0


func setup(g: GameSession) -> void:
	game = g
	layer = 2
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = load("res://src/shaders/canvas_fx_darkness.gdshader")
	rect.material = mat
	add_child(rect)
	tint = CanvasModulate.new()
	g.add_child(tint)


## Brief light at [param p] (muzzle flash, explosion).
func add_flash(p: Vector2, dur: float) -> void:
	_flashes.append([p, dur])


func _world_to_px(p: Vector2, z: float = 0.0) -> Vector2:
	return game.get_viewport().get_canvas_transform() * Iso.to_screen(p, z)


func update_overlay(delta: float) -> void:
	var clock := game.clock
	var day := clock.daylight()
	var w := game.weather
	var vp := game.get_viewport().get_visible_rect().size
	# Ambient darkness: night plus heavy cloud / storm.
	var dark := (1.0 - day) * float(Data.bal("light.night_darkness", 0.86))
	dark += day * (w.cloud * 0.12 + w.rain * 0.08)
	var pt := game.player.tile()
	# Under a roof (an open laje or a base without its roof is outdoors).
	var inside := game.world.building_at(pt.x, pt.y) != 0 and game.world.roof_at(pt.x, pt.y) != 0
	if inside:
		dark = maxf(dark, 0.18 if game.power_on else 0.3)
		if game.power_on and day < 0.5:
			dark = minf(dark, 0.35)
	if game.player.state == "sleep":
		dark = 0.95
	mat.set_shader_parameter("viewport_size", vp)
	mat.set_shader_parameter("darkness", clampf(dark, 0.0, 0.95))
	var ppx := _world_to_px(game.player.world_pos, 0.6)
	mat.set_shader_parameter("player_px", ppx)
	var fs := Iso.world_dir_to_screen(game.player.facing) * Vector2(1, 2)
	mat.set_shader_parameter("facing", fs.normalized() if fs.length() > 0.0 else Vector2(0, 1))
	var zoom := game.camera.zoom.x
	var cone_on := bool(Settings.get_value("graphics", "vision_cone"))
	var half := deg_to_rad(float(Data.bal("player.vision_cone_deg", 150.0)) * 0.5)
	mat.set_shader_parameter("cone_cos", cos(half))
	mat.set_shader_parameter("cone_dark", (0.45 + 0.35 * (1.0 - day)) if cone_on and game.player.state != "dead" else 0.0)
	mat.set_shader_parameter("near_radius", 70.0 * zoom)
	mat.set_shader_parameter("flash_on", 1.0 if game.player.flashlight_on else 0.0)
	mat.set_shader_parameter("flash_range", 13.0 * Iso.HALF_W * 2.0 * zoom)
	mat.set_shader_parameter("flash_cos", cos(deg_to_rad(24.0)))
	# Lights
	var lights: Array[Vector4] = []
	var keep: Array = []
	for f in _flashes:
		f[1] = float(f[1]) - delta
		if float(f[1]) > 0.0:
			keep.append(f)
			var sp := _world_to_px(f[0], 0.8)
			lights.append(Vector4(sp.x, sp.y, 260.0 * zoom, 1.0))
	_flashes = keep
	if dark > 0.15 and bool(Settings.get_value("graphics", "lights")):
		_lamp_t -= delta
		if _lamp_t <= 0.0:
			_lamp_t = 0.5
			_collect_lamps()
		for l in _lamp_cache:
			if lights.size() >= MAX_LIGHTS:
				break
			var lp: Vector2 = l[0]
			var sp2 := _world_to_px(lp, 0.0)
			if sp2.x < -300 or sp2.y < -300 or sp2.x > vp.x + 300 or sp2.y > vp.y + 300:
				continue
			var flick := 1.0
			if bool(l[3]):
				flick = 0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.013 + lp.x)
			lights.append(Vector4(sp2.x, sp2.y, float(l[1]) * zoom, float(l[2]) * flick))
	while lights.size() < MAX_LIGHTS:
		lights.append(Vector4.ZERO)
	mat.set_shader_parameter("lights", lights)
	mat.set_shader_parameter("light_count", mini(lights.size(), MAX_LIGHTS))
	var count := 0
	for l in lights:
		if l.w > 0.0:
			count += 1
	mat.set_shader_parameter("light_count", count)
	tint.color = _tint_color(clock, w)


func _collect_lamps() -> void:
	_lamp_cache.clear()
	var pp := game.player.world_pos
	var w := game.world
	var pt := game.player.tile()
	for y in range(pt.y - 22, pt.y + 23):
		for x in range(pt.x - 22, pt.x + 23):
			if not w.in_bounds(x, y):
				continue
			for oid in w.obj_at.get(w.idx(x, y), []):
				var o: Dictionary = w.objects[oid]
				if int(o["x"]) != x or int(o["y"]) != y:
					continue
				var t := str(o.get("type", ""))
				var data: Dictionary = o.get("data", {}) if o.get("data", {}) is Dictionary else {}
				if (o.has("light") or t == "street_lamp") and game.power_on:
					_lamp_cache.append([Vector2(x + 0.5, y + 0.5), 230.0, 0.9, false])
				elif t == "campfire_lit" or (t in ["campfire", "fire_barrel", "bbq"] and bool(data.get("lit", false))):
					_lamp_cache.append([Vector2(x + 0.5, y + 0.5), 200.0, 1.0, true])
				elif t in ["lamp_post_generator", "work_light"] and bool(data.get("on", false)):
					_lamp_cache.append([Vector2(x + 0.5, y + 0.5), 220.0, 0.9, false])
	_lamp_cache.append_array(game.fires.lights(8))
	for v in w.vehicles:
		if bool(v.get("headlights_on", false)) and Vector2(float(v["x"]), float(v["y"])).distance_to(pp) < 30.0:
			var hd := Vector2.from_angle(float(v["heading"]))
			_lamp_cache.append([Vector2(float(v["x"]), float(v["y"])) + hd * 3.0, 260.0, 1.0, false])


func _tint_color(clock: GameClock, w: Weather) -> Color:
	var h := clock.hour_of_day()
	var dl := clock.daylight_hours()
	var c := Color(1, 1, 1)
	# Warm dawn / dusk.
	var dawn := 1.0 - clampf(absf(h - dl.x) / 1.5, 0.0, 1.0)
	var dusk := 1.0 - clampf(absf(h - dl.y) / 1.5, 0.0, 1.0)
	var warm := maxf(dawn, dusk)
	c = c.lerp(Color(1.0, 0.78, 0.6), warm * 0.45)
	var day := clock.daylight()
	c = c.lerp(Color(0.55, 0.62, 0.8), (1.0 - day) * 0.6)
	c = c.lerp(Color(0.72, 0.75, 0.78), w.cloud * 0.35 + w.rain * 0.2)
	if w.fog > 0.0:
		c = c.lerp(Color(0.8, 0.82, 0.84), w.fog * 0.3)
	return c
