class_name CharacterSprite
extends Node2D
## Layered, palette-swapped character renderer used by the player, zombies,
## survivors and corpses: a male or female body painted with clothes by the
## palette shader, clothing shells that give garments their volume (drawn by
## the same shader, see [method Wardrobe.shells]), coloured overlays (hair, beard, hats, glasses, masks,
## scarves, vests, belt, backpack; see [Wardrobe]), a held weapon placed at
## the per-frame hand grip, and a ground shadow. Node origin = character's
## feet on the ground.
##
## Usage:
## [codeblock]
## var cs := CharacterSprite.new()
## cs.set_appearance(Appearance.random_zombie(rng))
## cs.play("zwalk", Iso.dir8_from_world(vel), 1.0)
## cs.tick(delta)
## [/codeblock]
##
## The sheets are packed (characters.json "layers"): each layer shows its own
## crop of the current frame, at the crop's place inside the frame.

const CHAR_DIR := "res://assets/sprites/characters/"

var body: Sprite2D
var weapon: Sprite2D
var shadow: Sprite2D
var material_body: ShaderMaterial

var anim := "idle"
var dir := 2
var frame_f := 0.0
var speed := 1.0
var looping := true
var finished := false

var _sheet := "stand"
var _weapon_name := ""
var _appearance: Dictionary = {}
## "m" or "f": which body sheet and hand grips are used.
var _sex := "m"
## Overlay sprites by layer name (created on first use, hidden when unused).
var _overlay_sprites: Dictionary = {}
## Overlay sheet base name each visible overlay sprite shows.
var _overlay_base: Dictionary = {}
## Sheet file (without .png) each visible layer sprite shows.
var _layer_key: Dictionary = {}
## Clothing shell sprites by Wardrobe.SHELL_ORDER key (created on first use).
var _shell_sprites: Dictionary = {}
## Shell sheet base name each visible shell sprite shows.
var _shell_base: Dictionary = {}
## Last body shader parameters, copied to every shell material.
var _palette_params: Dictionary = {}

static var _shader: Shader
static var _overlay_shader: Shader
static var _print_shader: Shader
static var _sheets: Dictionary = {}


func _init() -> void:
	shadow = Sprite2D.new()
	shadow.texture = Data.tex("res://assets/sprites/fx/shadow_blob.png")
	shadow.modulate = Color(1, 1, 1, 0.55)
	add_child(shadow)
	body = _layer()
	weapon = Sprite2D.new()
	weapon.centered = false
	add_child(weapon)
	weapon.visible = false
	if _shader == null:
		_shader = load("res://src/shaders/canvas_char_palette.gdshader")
		_overlay_shader = load("res://src/shaders/canvas_char_overlay.gdshader")
		_print_shader = load("res://src/shaders/canvas_char_print.gdshader")
	material_body = ShaderMaterial.new()
	material_body.shader = _shader
	body.material = material_body
	_apply_sheet("stand")


func _layer() -> Sprite2D:
	var s := Sprite2D.new()
	s.centered = false
	s.region_enabled = true
	add_child(s)
	return s


static func _sheet_tex(name: String) -> Texture2D:
	if not _sheets.has(name):
		_sheets[name] = Data.tex(CHAR_DIR + name + ".png")
	return _sheets[name]


func _meta(sheet: String) -> Dictionary:
	return Data.chars_meta.get(sheet, {})


func _body_base() -> String:
	return "body_f" if _sex == "f" else "body"


func _apply_sheet(sheet: String) -> void:
	_sheet = sheet
	var key := "%s_%s" % [_body_base(), sheet]
	body.texture = _sheet_tex(key)
	_layer_key[body] = key
	_refresh_overlays()


## Shows cell ([param col], [param row]) of the current sheet on every layer.
func _place_layers(col: int, row: int) -> void:
	var m := _meta(_sheet)
	var fr: Array = m.get("frame", [48, 78] if _sheet == "stand" else [96, 72])
	var an: Array = m.get("anchor", [24, 66] if _sheet == "stand" else [48, 56])
	var idx := row * int(m.get("cols", 0)) + col
	var layers: Dictionary = Data.chars_meta.get("layers", {})
	for sp: Sprite2D in _layer_key.keys():
		if not sp.visible:
			continue
		var lay: Dictionary = layers.get(_layer_key[sp], {})
		var frames: Array = lay.get("frames", [])
		if frames.is_empty():
			# grid sheet (no packing data): the whole cell
			sp.offset = Vector2(-float(an[0]), -float(an[1]))
			sp.region_rect = Rect2(col * float(fr[0]), row * float(fr[1]), fr[0], fr[1])
			continue
		var f: Array = frames[clampi(idx, 0, frames.size() - 1)]
		sp.offset = Vector2(float(f[4]) - float(an[0]), float(f[5]) - float(an[1]))
		sp.region_rect = Rect2(f[0], f[1], f[2], f[3])


## The (column, row) of the sheet cell shown now.
func cell() -> Vector2i:
	var info := _anim_info()
	return Vector2i(int(info.get("start", 0)) + mini(int(frame_f), int(info.get("count", 1)) - 1), dir)


## Sets sex, skin, hair, beard and what is worn. See [Appearance] and
## [Wardrobe] for the dictionary; looks saved before v0.7 are converted.
func set_appearance(app: Dictionary) -> void:
	_appearance = Appearance.normalize(app)
	var sex := "f" if str(_appearance.get("sex", "m")) == "f" else "m"
	_palette_params = Wardrobe.body_params(_appearance)
	_palette_params["gore_amount"] = float(_appearance.get("gore", 0.0))
	for mat in _palette_materials():
		_apply_palette(mat)
	if sex != _sex:
		_sex = sex
		_apply_sheet(_sheet)
	else:
		_refresh_overlays()


## The normalised look shown now (see [method set_appearance]).
func appearance() -> Dictionary:
	return _appearance


func _apply_palette(mat: ShaderMaterial) -> void:
	for k in _palette_params.keys():
		mat.set_shader_parameter(k, _palette_params[k])


## The body material and every shell material (they share the palette).
func _palette_materials() -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = [material_body]
	for sp: Sprite2D in _shell_sprites.values():
		var m := sp.material as ShaderMaterial
		if m.shader == _shader:
			out.append(m)
	return out


## Names of the clothing shell sheets shown now, back to front (for tests).
func shell_sheets() -> Array:
	var out := []
	for k in Wardrobe.SHELL_ORDER:
		var sp: Sprite2D = _shell_sprites.get(k)
		if sp != null and sp.visible:
			out.append(str(_shell_base.get(k, "")))
	return out


func _shell_sprite(key: String) -> Sprite2D:
	if _shell_sprites.has(key):
		return _shell_sprites[key]
	var s := _layer()
	var mat := ShaderMaterial.new()
	mat.shader = _print_shader if key.begins_with("print_") else _shader
	s.material = mat
	if mat.shader == _shader:
		_apply_palette(mat)
	_shell_sprites[key] = s
	# keep the draw order: body, shells in Wardrobe.SHELL_ORDER, then overlays
	var idx := body.get_index() + 1
	for k in Wardrobe.SHELL_ORDER:
		if k == key:
			break
		if _shell_sprites.has(k):
			idx = maxi(idx, (_shell_sprites[k] as Sprite2D).get_index() + 1)
	move_child(s, idx)
	return s


func _refresh_shells() -> void:
	var shown := {}
	var list: Array = [] if _appearance.is_empty() else Wardrobe.shells(_appearance)
	var order := {}
	for o: Dictionary in list:
		order[str(o["key"])] = o
	for key: String in order.keys():
		var o2: Dictionary = order[key]
		var sheet := "%s_%s" % [str(o2["sheet"]), _sheet]
		var t := _sheet_tex(sheet)
		if t == null:
			continue
		var sp := _shell_sprite(key)
		sp.texture = t
		sp.visible = true
		if o2.has("print"):
			(sp.material as ShaderMaterial).set_shader_parameter("print_tex", Data.tex(str(o2["print"])))
		else:
			(sp.material as ShaderMaterial).set_shader_parameter("shell_layer", float(o2["layer"]))
		_layer_key[sp] = sheet
		_shell_base[key] = str(o2["sheet"])
		shown[key] = true
	for key2 in _shell_sprites.keys():
		if not shown.has(key2):
			var sp2: Sprite2D = _shell_sprites[key2]
			sp2.visible = false
			_layer_key.erase(sp2)
			_shell_base.erase(key2)


## Names of the overlay sheets shown now, back to front (for tests).
func overlay_sheets() -> Array:
	var out := []
	for layer in Wardrobe.OVERLAY_ORDER:
		var sp: Sprite2D = _overlay_sprites.get(layer)
		if sp != null and sp.visible:
			out.append(str(_overlay_base.get(layer, "")))
	return out


func _overlay_sprite(layer: String) -> Sprite2D:
	if _overlay_sprites.has(layer):
		return _overlay_sprites[layer]
	var s := _layer()
	var mat := ShaderMaterial.new()
	mat.shader = _print_shader if layer.begins_with("print_") else _overlay_shader
	s.material = mat
	_overlay_sprites[layer] = s
	# keep the draw order: body, shells, overlays in Wardrobe.OVERLAY_ORDER, weapon on top
	var idx := body.get_index() + 1
	for sh: Sprite2D in _shell_sprites.values():
		idx = maxi(idx, sh.get_index() + 1)
	for l in Wardrobe.OVERLAY_ORDER:
		if l == layer:
			break
		if _overlay_sprites.has(l):
			idx = maxi(idx, (_overlay_sprites[l] as Sprite2D).get_index() + 1)
	move_child(s, idx)
	return s


func _refresh_overlays() -> void:
	_refresh_shells()
	var shown := {}
	var list: Array = [] if _appearance.is_empty() else Wardrobe.overlays(_appearance)
	for o: Dictionary in list:
		var layer := str(o["layer"])
		var key := "%s_%s" % [str(o["sheet"]), _sheet]
		var t := _sheet_tex(key)
		if t == null:
			continue
		var sp := _overlay_sprite(layer)
		sp.texture = t
		sp.visible = true
		var mat := sp.material as ShaderMaterial
		if o.has("print"):
			mat.set_shader_parameter("print_tex", Data.tex(str(o["print"])))
		else:
			mat.set_shader_parameter("sub_colors", o["colors"])
			mat.set_shader_parameter("clip_height", float(o["clip"]))
		_layer_key[sp] = key
		_overlay_base[layer] = str(o["sheet"])
		shown[layer] = true
	for layer in _overlay_sprites.keys():
		if not shown.has(layer):
			var sp2: Sprite2D = _overlay_sprites[layer]
			sp2.visible = false
			_layer_key.erase(sp2)
			_overlay_base.erase(layer)
	var c := cell()
	_place_layers(c.x, c.y)


## Sets gore level 0-1 (blood on the body).
func set_gore(v: float) -> void:
	_palette_params["gore_amount"] = clampf(v, 0.0, 1.0)
	for mat in _palette_materials():
		mat.set_shader_parameter("gore_amount", clampf(v, 0.0, 1.0))


## Brief white/red flash when hit.
func flash(color: Color = Color(1, 0.85, 0.85), amount: float = 0.6) -> void:
	for mat in _palette_materials():
		mat.set_shader_parameter("flash_color", color)
		mat.set_shader_parameter("flash_amount", amount)
	var tw := create_tween()
	var mats := _palette_materials()
	tw.tween_method(func(v: float):
		for m: ShaderMaterial in mats:
			m.set_shader_parameter("flash_amount", v), amount, 0.0, 0.15)


## Shows a held weapon by its sprite name ("" hides it).
func set_weapon(name: String) -> void:
	_weapon_name = name
	if name == "":
		weapon.visible = false
		return
	var t := Data.tex("res://assets/sprites/weapons/%s.png" % name)
	weapon.texture = t
	var grip: Array = Data.weapons_meta.get(name, {}).get("grip", [2, 2])
	weapon.offset = Vector2(-float(grip[0]), -float(grip[1]))
	weapon.visible = t != null


## Starts an animation. [param spd] multiplies its fps. With
## [param keep_phase], switching between two looping animations on the same
## sheet (walk to run, say) carries the stride over instead of restarting
## the cycle, so the feet do not jump.
func play(a: String, d: int, spd: float = 1.0, loop: bool = true, keep_phase: bool = false) -> void:
	var sheet := "ground" if a in ["fall", "crawl", "dead"] else "stand"
	var same_sheet := sheet == _sheet
	if not same_sheet:
		_apply_sheet(sheet)
	if a != anim:
		if keep_phase and looping and loop and same_sheet:
			var old := _anim_info()
			var new := anim_meta(a)
			frame_f = Locomotion.carry_phase(frame_f, int(old.get("count", 1)), old.get("steps", []),
				int(new.get("count", 1)), new.get("steps", []))
		else:
			frame_f = 0.0
		finished = false
	anim = a
	dir = posmod(d, 8)
	speed = spd
	looping = loop
	_update_frame()


func _anim_info() -> Dictionary:
	return anim_meta(anim)


## The characters.json entry of animation [param a] ("start", "count",
## "fps", and for walk/run/sneak "speed" and "steps").
func anim_meta(a: String) -> Dictionary:
	var name := "fall" if a == "dead" else a
	var sheet := "ground" if name in ["fall", "crawl"] else "stand"
	return _meta(sheet).get("anims", {}).get(name, {"start": 0, "count": 1, "fps": 1})


## Advances the animation by [param delta] seconds.
func tick(delta: float) -> void:
	var info := _anim_info()
	var count := int(info.get("count", 1))
	if anim == "dead":
		frame_f = float(count - 1)
	else:
		frame_f += delta * float(info.get("fps", 8)) * speed
		if frame_f >= count:
			if looping:
				frame_f = fmod(frame_f, float(count))
			else:
				frame_f = float(count) - 0.001
				finished = true
	_update_frame()


## Normalised animation progress 0-1.
func progress() -> float:
	var count := int(_anim_info().get("count", 1))
	return clampf(frame_f / float(count), 0.0, 1.0)


func _update_frame() -> void:
	var info := _anim_info()
	var c := cell()
	_place_layers(c.x, c.y)
	_update_weapon(c.x - int(info.get("start", 0)))


func _update_weapon(local_frame: int) -> void:
	if _weapon_name == "" or weapon.texture == null or _sheet != "stand":
		weapon.visible = false
		return
	var hands: Dictionary = Data.chars_meta.get("hand_f" if _sex == "f" else "hand", {})
	var frames: Array = hands.get(anim, [])
	if frames.is_empty() or dir >= frames.size():
		weapon.visible = false
		return
	var per_dir: Array = frames[dir]
	if per_dir.is_empty():
		weapon.visible = false
		return
	var h: Array = per_dir[clampi(local_frame, 0, per_dir.size() - 1)]
	weapon.visible = true
	weapon.position = Vector2(float(h[0]), float(h[1]))
	var ang := float(h[2])
	weapon.rotation = deg_to_rad(ang)
	var a := fposmod(ang, 360.0)
	weapon.flip_v = a > 90.0 and a < 270.0
	if weapon.flip_v:
		var grip: Array = Data.weapons_meta.get(_weapon_name, {}).get("grip", [2, 2])
		var th := weapon.texture.get_height()
		weapon.offset = Vector2(-float(grip[0]), -(th - float(grip[1])))
	else:
		var grip2: Array = Data.weapons_meta.get(_weapon_name, {}).get("grip", [2, 2])
		weapon.offset = Vector2(-float(grip2[0]), -float(grip2[1]))
	var behind := int(h[3]) == 1 if h.size() > 3 else false
	move_child(weapon, 1 if behind else get_child_count() - 1)
