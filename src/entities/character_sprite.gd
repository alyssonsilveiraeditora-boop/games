class_name CharacterSprite
extends Node2D
## Layered, palette-swapped character renderer used by the player, zombies
## and corpses: body (shader palette), hair/beard/cap/backpack overlays
## (modulated grey), a held weapon placed at the per-frame hand grip, and a
## ground shadow. Node origin = character's feet on the ground.
##
## Usage:
## [codeblock]
## var cs := CharacterSprite.new()
## cs.set_appearance(Appearance.random_zombie(rng))
## cs.play("zwalk", Iso.dir8_from_world(vel), 1.0)
## cs.tick(delta)
## [/codeblock]

const CHAR_DIR := "res://assets/sprites/characters/"
const PART_SKIN := [1, 5, 6]

var body: Sprite2D
var hair: Sprite2D
var beard: Sprite2D
var cap: Sprite2D
var backpack: Sprite2D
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
var _hair_style := ""
var _appearance: Dictionary = {}

static var _shader: Shader
static var _sheets: Dictionary = {}


func _init() -> void:
	shadow = Sprite2D.new()
	shadow.texture = Data.tex("res://assets/sprites/fx/shadow_blob.png")
	shadow.modulate = Color(1, 1, 1, 0.55)
	add_child(shadow)
	body = _layer()
	hair = _layer()
	beard = _layer()
	cap = _layer()
	backpack = _layer()
	weapon = Sprite2D.new()
	weapon.centered = false
	add_child(weapon)
	weapon.visible = false
	if _shader == null:
		_shader = load("res://src/shaders/canvas_char_palette.gdshader")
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


func _apply_sheet(sheet: String) -> void:
	_sheet = sheet
	var m := _meta(sheet)
	var fr: Array = m.get("frame", [48, 72] if sheet == "stand" else [96, 72])
	var an: Array = m.get("anchor", [24, 66] if sheet == "stand" else [48, 56])
	var off := Vector2(-float(an[0]), -float(an[1]))
	body.texture = _sheet_tex("body_" + sheet)
	for s in [body, hair, beard, cap, backpack]:
		(s as Sprite2D).offset = off
		(s as Sprite2D).region_rect = Rect2(0, 0, fr[0], fr[1])
	_refresh_overlays()


## Sets skin/clothes/hair colours. See [Appearance] for the dictionary keys.
func set_appearance(app: Dictionary) -> void:
	_appearance = app
	var skin: Color = app.get("skin", Color(0.8, 0.62, 0.5))
	var top: Color = app.get("top", Color(0.35, 0.37, 0.3))
	var bottom: Color = app.get("bottom", Color(0.22, 0.25, 0.32))
	var shoes: Color = app.get("shoes", Color(0.15, 0.13, 0.12))
	var top_style := str(app.get("top_style", "tshirt"))
	var bottom_style := str(app.get("bottom_style", "pants"))
	var gloves: Variant = app.get("gloves")
	var cols := PackedColorArray()
	cols.resize(12)
	cols[0] = Color.BLACK
	cols[1] = skin
	cols[2] = skin.darkened(0.6)
	cols[3] = top if top_style != "none" else skin
	cols[4] = top if top_style != "none" else skin
	cols[5] = top if top_style in ["longsleeve", "jacket", "coat"] else skin
	cols[6] = gloves if gloves is Color else skin
	cols[7] = bottom
	cols[8] = bottom
	cols[9] = bottom if bottom_style != "shorts" else skin
	cols[10] = shoes
	cols[11] = Color(0.05, 0.045, 0.04)
	material_body.set_shader_parameter("part_colors", cols)
	material_body.set_shader_parameter("gore_amount", float(app.get("gore", 0.0)))
	_hair_style = str(app.get("hair", "short"))
	hair.modulate = app.get("hair_color", Color(0.2, 0.15, 0.1))
	beard.modulate = hair.modulate
	cap.modulate = app.get("cap_color", Color(0.3, 0.3, 0.32))
	backpack.modulate = app.get("backpack_color", Color(0.3, 0.32, 0.25))
	_refresh_overlays()


func _refresh_overlays() -> void:
	var app := _appearance
	_set_overlay(hair, "hair_%s" % _hair_style if _hair_style != "" and _hair_style != "bald" else "")
	_set_overlay(beard, "beard" if bool(app.get("beard", false)) else "")
	_set_overlay(cap, "cap" if bool(app.get("cap", false)) else "")
	_set_overlay(backpack, "backpack" if bool(app.get("backpack", false)) and _sheet == "stand" else "")


func _set_overlay(s: Sprite2D, base: String) -> void:
	if base == "":
		s.visible = false
		return
	var t := _sheet_tex("%s_%s" % [base, _sheet])
	s.texture = t
	s.visible = t != null


## Sets gore level 0-1 (blood on the body).
func set_gore(v: float) -> void:
	material_body.set_shader_parameter("gore_amount", clampf(v, 0.0, 1.0))


## Brief white/red flash when hit.
func flash(color: Color = Color(1, 0.85, 0.85), amount: float = 0.6) -> void:
	material_body.set_shader_parameter("flash_color", color)
	material_body.set_shader_parameter("flash_amount", amount)
	var tw := create_tween()
	tw.tween_method(func(v: float): material_body.set_shader_parameter("flash_amount", v), amount, 0.0, 0.15)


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


## Starts an animation. [param spd] multiplies its fps.
func play(a: String, d: int, spd: float = 1.0, loop: bool = true) -> void:
	var sheet := "ground" if a in ["fall", "crawl", "dead"] else "stand"
	if sheet != _sheet:
		_apply_sheet(sheet)
	if a != anim:
		frame_f = 0.0
		finished = false
	anim = a
	dir = posmod(d, 8)
	speed = spd
	looping = loop
	_update_frame()


func _anim_info() -> Dictionary:
	var name := "fall" if anim == "dead" else anim
	return _meta(_sheet).get("anims", {}).get(name, {"start": 0, "count": 1, "fps": 1})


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
	var m := _meta(_sheet)
	var fr: Array = m.get("frame", [48, 72])
	var col := int(info.get("start", 0)) + mini(int(frame_f), int(info.get("count", 1)) - 1)
	var rect := Rect2(col * float(fr[0]), dir * float(fr[1]), fr[0], fr[1])
	for s in [body, hair, beard, cap, backpack]:
		(s as Sprite2D).region_rect = rect
	_update_weapon(col - int(info.get("start", 0)))


func _update_weapon(local_frame: int) -> void:
	if _weapon_name == "" or weapon.texture == null or _sheet != "stand":
		weapon.visible = false
		return
	var hands: Dictionary = Data.chars_meta.get("hand", {})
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
