extends Node
## See wardrobe_run.gd.

const SEED := 5151
var game: GameSession
var failed := 0
var passed := 0
var _records := ""
var _settings := ""
var _platform := ""
var _slots_before: PackedStringArray = []


func _ready() -> void:
	_run.call_deferred()


func _check(id: String, ok: bool, detail: String = "") -> void:
	if ok:
		passed += 1
		print("WARDROBE: PASS ", id)
	else:
		failed += 1
		print("WARDROBE: FAIL ", id, "  ", detail)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _slots() -> PackedStringArray:
	var d := DirAccess.open("user://saves")
	return d.get_directories() if d else PackedStringArray()


func _body_key(cs: CharacterSprite) -> String:
	return str(cs._layer_key.get(cs.body, ""))


func _run() -> void:
	_backup_user_files()
	await _creation_to_game()
	await _save_and_load()
	await _helmet_over_hat()
	_zombies()
	await _legacy_look()
	_finish()


# --- creation screen -> game -------------------------------------------------------

func _creation_to_game() -> void:
	var opts: Dictionary = (Data.modes["survivor"]["options"] as Dictionary).duplicate(true)
	Router.pending_world = {"mode": "survivor", "options": opts, "seed": SEED}
	Router.pending_character = {}
	Router.pending_load_slot = ""
	get_tree().change_scene_to_file("res://src/scenes/character_creation.tscn")
	await _frames(4)
	var cc: Node = get_tree().current_scene
	cc.call("set_row", "sex", 1)
	cc.call("apply_wear", Appearance.preset_wear("biker", "f"))
	cc.call("_select_profession", "unemployed", false)
	var app: Dictionary = cc.get("_app")
	app["hair"] = "bob"
	app["wear"]["head"] = Wardrobe.entry("beanie", 3)
	# the biker look plus the pieces this check needs (not part of the preset)
	app["wear"]["ears"] = Wardrobe.entry("earrings", 0)
	app["wear"]["eyes"] = Wardrobe.entry("sunglasses", 0)
	app["wear"]["arm_lower"] = Wardrobe.entry("tattoo_forearm", 0)
	cc.call("set_row", "color:torso", 2)
	# shoes: a free main colour and sole colour, kept when the model changes
	cc.call("set_row", "wear:feet", 1)
	cc.call("set_row", "color:feet", 3)
	cc.call("set_row", "color2:feet", 2)
	var shoe_c: Array = (app["wear"]["feet"]["c"] as Array).duplicate()
	cc.call("set_row", "wear:feet", 2)
	_check("only three shoe models are offered", Wardrobe.choices("feet") == ["sneakers", "high_tops", "work_boots"],
		str(Wardrobe.choices("feet")))
	_check("the shoe colour and sole picked on the screen are used",
		shoe_c == ["#b02a2e", "#1c1c1f"], str(shoe_c))
	_check("changing the shoe model keeps its colours", app["wear"]["feet"]["c"] == shoe_c and
		str(app["wear"]["feet"]["g"]) == "high_tops", str(app["wear"]["feet"]))
	cc.call("_refresh_pickers")
	var preview: CharacterSprite = cc.get("_sprite")
	_check("the preview uses the female body", _body_key(preview).begins_with("body_f_"), _body_key(preview))
	_check("the preview shows hair, glasses and the beanie",
		preview.overlay_sheets() == ["earrings", "hair_bob", "sunglasses", "beanie"], str(preview.overlay_sheets()))
	var torso_c: Array = app["wear"]["torso"]["c"]
	cc.call("_on_start")
	await _frames(8)
	game = get_tree().current_scene as GameSession
	var s := game.survivor
	_check("the creation look is saved in the profile", str(s.profile["appearance"].get("sex", "")) == "f")
	_check("the tank top became the starting shirt with its look",
		str(s.equip["torso"].get("id", "")) == "tshirt" and str(s.equip["torso"]["look"]["g"]) == "tank_top",
		str(s.equip["torso"]))
	_check("the chosen colour came along", s.equip["torso"]["look"]["c"] == torso_c, str(s.equip["torso"]["look"]["c"]))
	_check("the leather jacket is equipped", str(s.equip["torso_outer"].get("id", "")) == "leather_jacket")
	_check("the coloured high-tops are the starting shoes", str(s.equip["feet"].get("id", "")) == "sneakers" and
		str(s.equip["feet"]["look"]["g"]) == "high_tops" and s.equip["feet"]["look"]["c"] == shoe_c,
		str(s.equip["feet"]))
	var ps := game.player.sprite
	_check("the survivor is drawn with the female body", _body_key(ps).begins_with("body_f_"), _body_key(ps))
	_check("the survivor shows the chosen overlays",
		ps.overlay_sheets() == ["earrings", "hair_bob", "sunglasses", "beanie"], str(ps.overlay_sheets()))
	var tat: Color = (ps.material_body.get_shader_parameter("decal_color") as PackedColorArray)[5]
	_check("the forearm tattoo is painted", is_equal_approx(tat.a, 3.0), str(tat))


func _save_and_load() -> void:
	var before := game.player.sprite.overlay_sheets()
	var wear_before: Dictionary = game.survivor.sprite_appearance()["wear"]
	game.save()
	var slot := game.slot
	Router.pending_load_slot = slot
	get_tree().change_scene_to_file("res://src/scenes/game.tscn")
	await _frames(8)
	game = get_tree().current_scene as GameSession
	_check("the look survives save and load", game.player.sprite.overlay_sheets() == before,
		str(game.player.sprite.overlay_sheets()))
	_check("the clothes keep their looks after loading", game.survivor.sprite_appearance()["wear"] == wear_before)
	_check("the female body survives save and load", _body_key(game.player.sprite).begins_with("body_f_"))


func _helmet_over_hat() -> void:
	var s := game.survivor
	s.equip_item(Items.make("military_helmet"))
	game.player.refresh_look()
	_check("a found helmet covers the cosmetic beanie", "helmet_tactical" in game.player.sprite.overlay_sheets()
		and not "beanie" in game.player.sprite.overlay_sheets(), str(game.player.sprite.overlay_sheets()))
	s.unequip("head")
	game.player.refresh_look()
	_check("taking the helmet off brings the beanie back", "beanie" in game.player.sprite.overlay_sheets())
	s.equip_item(Items.make("police_vest"))
	game.player.refresh_look()
	_check("a found police vest is drawn as a vest on the female torso",
		"vest_ballistic_f" in game.player.sprite.overlay_sheets(), str(game.player.sprite.overlay_sheets()))
	s.unequip("torso")
	game.player.refresh_look()
	var ip: PackedVector4Array = game.player.sprite.material_body.get_shader_parameter("inner_pattern")
	_check("without a shirt the female torso shows the bra band",
		Vector2(ip[3].y, ip[3].z) == Wardrobe.BRA_V, str(ip[3]))


func _zombies() -> void:
	var bodies := {}
	var n := 0
	for z in game.zombies.zombies:
		if z.node != null and z.node.get("sprite") is CharacterSprite:
			bodies[_body_key(z.node.get("sprite")).begins_with("body_f_")] = true
			n += 1
	if n == 0:
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		for i in 12:
			var cs2 := CharacterSprite.new()
			cs2.set_appearance(Appearance.random_zombie(rng))
			bodies[_body_key(cs2).begins_with("body_f_")] = true
			cs2.free()
			n += 1
	_check("zombies use both bodies (%d checked)" % n, bodies.size() == 2, str(bodies))


func _legacy_look() -> void:
	var old := {"skin": "c68863", "hair": "short", "hair_color": "3b2a1e", "beard": true, "top": "4a4f3d",
		"top_style": "tshirt", "bottom": "2c3648", "bottom_style": "pants", "shoes": "1f1b18", "cap": true,
		"cap_color": "3a3a3a", "gore": 0.0}
	game.survivor.profile["appearance"] = old
	game.player.refresh_look()
	var ps := game.player.sprite
	_check("a look saved before v0.7 is drawn with the male body", _body_key(ps).begins_with("body_") \
		and not _body_key(ps).begins_with("body_f_"), _body_key(ps))
	_check("its beard and cap are shown", "beard" in ps.overlay_sheets() and "cap" in ps.overlay_sheets(),
		str(ps.overlay_sheets()))


# --- user files ---------------------------------------------------------------------

func _backup_user_files() -> void:
	_records = FileAccess.get_file_as_string("user://records.json") if FileAccess.file_exists("user://records.json") else ""
	_platform = FileAccess.get_file_as_string("user://platform.json") if FileAccess.file_exists("user://platform.json") else ""
	_settings = FileAccess.get_file_as_string(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else ""
	_slots_before = _slots()


func _restore_user_files() -> void:
	for p: Array in [["user://records.json", _records], ["user://platform.json", _platform], [Settings.PATH, _settings]]:
		if str(p[1]) == "":
			if FileAccess.file_exists(str(p[0])):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(str(p[0])))
		else:
			var f := FileAccess.open(str(p[0]), FileAccess.WRITE)
			f.store_string(str(p[1]))
	for sl in _slots():
		if not sl in _slots_before:
			SaveManager.delete_slot(sl)


func _finish() -> void:
	get_tree().paused = false
	print("WARDROBE: %d passed, %d failed" % [passed, failed])
	_restore_user_files()
	get_tree().quit(1 if failed > 0 else 0)
