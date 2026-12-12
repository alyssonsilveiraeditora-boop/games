extends Node
## Prints an ASCII view of generated Brazilian-region sectors (debug tool).
## Usage: godot --headless --path . -s res://tests/tools/br_ascii.gd -- <seed> <sx> <sy> [<sx> <sy> ...]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var seed_v := int(args[0]) if args.size() > 0 else 12345
	var keys: Array[Vector2i] = []
	var i := 1
	while i + 1 < args.size():
		keys.append(Vector2i(int(args[i]), int(args[i + 1])))
		i += 2
	if keys.is_empty():
		for y in 3:
			for x in 3:
				keys.append(BrRegions.FIRST + Vector2i(x, y))
	for k in keys:
		var t0 := Time.get_ticks_msec()
		var c := SectorGen.new().generate_sector(k, seed_v)
		print("== sector %s district=%s (%d ms) buildings=%d objects=%d vehicles=%d" % [k, SectorGen.district(k, seed_v),
			Time.get_ticks_msec() - t0, c.buildings.size(), c.objects.size(), c.vehicles.size()])
		var types := {}
		for b: Dictionary in c.buildings:
			types[b["type"]] = int(types.get(b["type"], 0)) + 1
		print("   types: ", types)
		var props := {}
		for o: Dictionary in c.objects.values():
			props[o["type"]] = int(props.get(o["type"], 0)) + 1
		print("   props: ", props)
		for y in c.h:
			var line := ""
			for x in c.w:
				line += _ch(c, x, y)
			print(line)
	get_tree().quit()


func _ch(c: MapCanvas, x: int, y: int) -> String:
	var bid := c.building_at(x, y)
	if bid != 0:
		var t := str(c.buildings[bid - 1]["type"])
		var m := {"casa_favela": "c", "padaria": "P", "boteco": "B", "estacao_metro": "E", "vagao_metro": "V"}
		var ch: String = m.get(t, "H")
		if (c.obj_at.get(c.idx(x, y), []) as Array).size() > 0:
			ch = ch.to_lower() if ch != ch.to_lower() else "*"
		return ch
	var i := c.idx(x, y)
	if (c.obj_at.get(i, []) as Array).size() > 0:
		return "o" if c.solid[i] != 0 else "~" if c.is_water(x, y) else "+"
	if c.is_water(x, y):
		return "~"
	var f := c.floor_name_at(x, y)
	for p: Array in [["trilho_cruz", "#"], ["trilho", "="], ["brita", ":"], ["plataforma", "_"], ["calcadao", "w"],
			["asphalt", " "], ["beco", ","], ["contrapiso", ";"], ["sand", "s"], ["sidewalk", "-"], ["mosaic", "-"],
			["pavers", "-"], ["grass", "."], ["dirt", "."]]:
		if f.begins_with(str(p[0])):
			return str(p[1])
	return "?"
