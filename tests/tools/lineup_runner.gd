extends Node
## Renders a grid of characters for checking clothes and accessories by eye
## (needs a display, e.g. xvfb-run):
##   xvfb-run -a -s "-screen 0 1600x900x24" godot --path . --rendering-driver opengl3 \
##       -s res://tests/tools/lineup.gd -- --set=presets --out=/abs/path.png
## Options: --set=presets|professions|hair|beards|garments|accessories|zombies
##          --slot=<garment slot> (with --set=garments: only that slot)
##          --sex=m|f|both  --dir=<0-7>  --scale=<n>  --cols=<n>  --anim=idle|walk|fall
##          --size=WxH (window size)

const BG := Color(0.42, 0.44, 0.4)


func _arg(name: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--%s=" % name):
			return a.substr(name.length() + 3)
	return def


## The name the creation screen shows for a piece, with its id when asked.
func _garment_name(id: String) -> String:
	var d := Wardrobe.def(id)
	var n := id
	if d.has("name"):
		n = Data.l(d["name"])
	elif Data.items.has(str(d.get("item", ""))):
		n = Data.l(Data.items[str(d["item"])]["name"])
	return n if _arg("show_ids", "0") == "0" else "%s\n(%s)" % [n, id]


func _looks(set_name: String, sexes: Array) -> Array:
	var out := []
	var base := Appearance.default_survivor()
	match set_name:
		"presets":
			for p in Data.wardrobe.get("presets", []):
				for sx in sexes:
					var a := Appearance.default_survivor(sx)
					a["wear"] = Appearance.preset_wear(str(p["id"]), sx)
					out.append([Data.l(p["name"]), a])
		"professions":
			for id in Data.wardrobe.get("professions", {}).keys():
				for sx in sexes:
					var a := Appearance.default_survivor(sx)
					a["wear"] = Appearance.profession_wear(id, sx)
					out.append([Data.l(Data.professions_by_id[id]["name"]) if Data.professions_by_id.has(id) else id, a])
		"hair":
			for h in Wardrobe.hair_styles():
				var a := base.duplicate(true)
				a["sex"] = sexes[0]
				a["hair"] = h
				out.append([h, a])
		"beards":
			for b in Wardrobe.beard_styles():
				var a := base.duplicate(true)
				a["beard"] = b
				a["hair"] = "short"
				out.append([b, a])
		"garments":
			var only_slot := _arg("slot", "")
			for slot in Wardrobe.GARMENT_SLOTS:
				if only_slot != "" and slot != only_slot:
					continue
				var only_ids := _arg("ids", "").split(",", false)
				for id in Wardrobe.choices(slot):
					if not only_ids.is_empty() and not (id in only_ids):
						continue
					for sx in sexes:
						var a := Appearance.default_survivor(sx)
						# a plain outfit around the piece shown, so it reads as worn
						a["wear"] = {"torso": Wardrobe.entry("tshirt", 1), "legs": Wardrobe.entry("jeans", 1),
							"feet": Wardrobe.entry("sneakers", 0)}
						if slot == "feet":
							a["wear"]["legs"] = Wardrobe.entry("shorts", 3)
						if slot == "legs":
							# a light shirt so dark trousers stand out at the waist
							a["wear"]["torso"] = Wardrobe.entry("tshirt", 0)
						a["wear"][slot] = Wardrobe.entry(id, int(_arg("variant", "0")))
						out.append([_garment_name(id), a])
		"accessories":
			for slot in Wardrobe.ACCESSORY_SLOTS + Wardrobe.DECAL_SLOTS:
				for id in Wardrobe.choices(slot):
					for sx in sexes:
						var a := Appearance.default_survivor(sx)
						a["wear"] = {"torso": Wardrobe.entry("tank_top", 0), "legs": Wardrobe.entry("jeans", 0)}
						a["wear"][slot] = Wardrobe.entry(id, 0)
						out.append([_garment_name(id), a])
		"zombies":
			var rng := RandomNumberGenerator.new()
			rng.seed = 7
			for i in 24:
				var outfit: String = ["", "", "", "police", "doctor", "worker", "soldier", "firefighter"][i % 8]
				out.append([outfit, Appearance.random_zombie(rng, outfit)])
	return out


func _ready() -> void:
	var root := get_tree().root
	var set_name := _arg("set", "presets")
	var sx := _arg("sex", "both")
	var sexes: Array = ["m", "f"] if sx == "both" else [sx]
	var sc := float(_arg("scale", "2"))
	var cols := int(_arg("cols", "10"))
	var dir := int(_arg("dir", "2"))
	var anim := _arg("anim", "idle")
	var size := _arg("size", "1600x900").split("x")
	root.size = Vector2i(int(size[0]), int(size[1]))
	var bg := ColorRect.new()
	bg.color = BG
	bg.size = Vector2(root.size)
	root.add_child(bg)
	var looks := _looks(set_name, sexes)
	if set_name != "hair":
		for lk in looks:
			# long hair tells the female body apart from the front
			if str(lk[1].get("sex", "m")) == "f" and str(lk[1].get("hair", "")) == "ponytail":
				lk[1]["hair"] = "long"
	var title := _arg("title", "")
	if title != "":
		var t := Label.new()
		t.text = title
		t.position = Vector2(12, 8)
		t.add_theme_font_size_override("font_size", 26)
		root.add_child(t)
	var cw := 48.0 * sc * float(_arg("cellw", "1"))
	var ch := 84.0 * sc
	for i in looks.size():
		var cs := CharacterSprite.new()
		cs.scale = Vector2(sc, sc)
		cs.position = Vector2((i % cols) * cw + cw * 0.5, (i / cols) * ch + 70.0 * sc + float(_arg("top", "0")))
		root.add_child(cs)
		cs.set_appearance(looks[i][1])
		cs.play(anim, dir)
		cs.tick(0.0)
		var l := Label.new()
		l.text = str(looks[i][0])
		l.position = cs.position + Vector2(-cw * 0.5, 4.0 * sc)
		l.size = Vector2(cw, 12.0 * sc)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", int(_arg("font", "11")))
		root.add_child(l)
	for f in 8:
		await get_tree().process_frame
	var img := root.get_viewport().get_texture().get_image()
	var out := _arg("out", "user://lineup.png")
	img.save_png(out)
	print("lineup: ", looks.size(), " looks -> ", out)
	get_tree().quit()
