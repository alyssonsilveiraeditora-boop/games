extends Node
## Carnival costume sheets (v0.9; needs a display, e.g. xvfb-run):
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/tools/carnaval_lineup.gd -- --out=/abs/dir
## Writes <out>/<outfit>.png for every carnival outfit of Appearance.OUTFITS:
## one row per body (both unless the costume has one, Appearance.OUTFIT_SEX),
## one column per view (--views=dir:anim:frame,... default front idle, 3/4
## idle, 3/4 shamble x2, front shamble, back). Options: --outfits=a,b
## --scale=<n> --seed=<n>. With --player=item:look:variant,... it draws the
## player (default survivor) wearing those found items instead, both bodies,
## into <out>/player.png.

const BG := Color(0.42, 0.44, 0.4)
## Cell in logical px: the 48 x 78 frame plus room for plumes above and at the sides.
const CELL := Vector2(80, 104)
## Where the feet stand in a cell.
const FEET := Vector2(40, 88)
const VIEWS := "2:idle:0,1:idle:0,1:zwalk:2,1:zwalk:6,2:zwalk:2,6:idle:0"


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.substr(name.length() + 3)
	return def


func _views() -> Array:
	var out := []
	for v in _arg("views", VIEWS).split(",", false):
		var p := v.split(":")
		out.append([int(p[0]), p[1], int(p[2])])
	return out


## Looks of one costume: [label, appearance] per body.
func _costume_looks(key: String, seed: int) -> Array:
	var sexes: Array = ["m", "f"]
	if Appearance.OUTFIT_SEX.has(key):
		sexes = [str(Appearance.OUTFIT_SEX[key])]
	var out := []
	for i in sexes.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = seed + i * 7919
		var a := Appearance.random_zombie(rng, key)
		a["sex"] = sexes[i]
		if sexes[i] == "f":
			a["beard"] = "none"
		out.append([key + " (" + sexes[i] + ")", a])
	return out


## The default survivor of each body wearing the found items [param spec]
## ("item:look:variant", look and variant optional), as Survivor does.
func _player_looks(spec: String) -> Array:
	var out := []
	for sx in ["m", "f"]:
		var a := Appearance.default_survivor(sx)
		var wear: Dictionary = a["wear"]
		for s in spec.split(",", false):
			var p := s.split(":")
			var it := Items.make(p[0])
			if p.size() > 1:
				it["look"] = Wardrobe.entry(p[1], int(p[2]) if p.size() > 2 else 0)
			var slot := str(Data.item(p[0]).get("clothing", {}).get("slot", ""))
			var lk := Wardrobe.item_look(it, slot)
			if not lk.is_empty():
				wear[str(lk["slot"])] = lk["e"]
		a["wear"] = wear
		out.append(["player (" + sx + ")", a])
	return out


func _render(looks: Array, path: String, sc: float) -> void:
	var root := get_tree().root
	var views := _views()
	var holder := Node2D.new()
	root.add_child(holder)
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = Vector2(root.size)
	holder.add_child(bg)
	for r in looks.size():
		for c in views.size():
			var v: Array = views[c]
			var cs := CharacterSprite.new()
			cs.scale = Vector2(sc, sc)
			cs.position = (Vector2(c, r) * CELL + FEET) * sc
			holder.add_child(cs)
			cs.set_appearance(looks[r][1])
			cs.play(str(v[1]), int(v[0]))
			cs.frame_f = float(v[2])
			cs.tick(0.0)
	for f in 6:
		await get_tree().process_frame
	var img := root.get_viewport().get_texture().get_image()
	img = img.get_region(Rect2i(0, 0, int(CELL.x * sc * views.size()), int(CELL.y * sc * looks.size())))
	img.save_png(path)
	print("carnaval_lineup: ", looks.size(), " x ", views.size(), " -> ", path)
	holder.queue_free()
	await get_tree().process_frame


func _ready() -> void:
	var root := get_tree().root
	var sc := float(_arg("scale", "3"))
	var out := _arg("out", "user://")
	var seed := int(_arg("seed", "2004"))
	# one logical px = sc screen px: no stretching to the project's 1280 x 720
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(int(CELL.x * sc * _views().size()), int(CELL.y * sc * 2))
	var player := _arg("player", "")
	if player != "":
		await _render(_player_looks(player), out.path_join(_arg("name", "player") + ".png"), sc)
		get_tree().quit()
		return
	var keys := []
	for k: String in Appearance.OUTFITS:
		if Appearance.is_carnival(k):
			keys.append(k)
	var only := _arg("outfits", "").split(",", false)
	for k: String in keys:
		if not only.is_empty() and not (k in only):
			continue
		await _render(_costume_looks(k, seed), out.path_join(k + ".png"), sc)
	get_tree().quit()
