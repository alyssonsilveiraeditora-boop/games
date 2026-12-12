extends "res://tests/framework/test_case.gd"
## audio.json: every sfx, ambient and music id points at an imported file, and the
## v0.9 Brazilian-region ids are present.

const BR_MUSIC := ["br_samba", "br_forro", "br_bossa", "br_axe", "br_tensao"]
const BR_SFX := ["rojao", "apito", "pandeiro", "trio_som", "radio_estatica", "radio_vinheta",
		"moto_engine_loop", "moto_start", "botijao_explosao", "orelhao_toque"]
const BR_AMBIENT := ["beach", "moto_engine"]


## Files of a manifest section that do not resolve to an imported resource.
func _missing(section: String) -> Array:
	var out: Array = []
	var sec: Dictionary = Data.audio_meta.get(section, {})
	for id: String in sec.keys():
		var entry: Variant = sec[id]
		var files: Array = entry if entry is Array else [entry]
		if files.is_empty():
			out.append(id + " (no files)")
		for rel: Variant in files:
			if not ResourceLoader.exists("res://assets/audio/" + str(rel)):
				out.append("%s -> %s" % [id, rel])
	return out


func test_every_sfx_file_exists() -> void:
	assert_gt(float((Data.audio_meta.get("sfx", {}) as Dictionary).size()), 0.0, "sfx ids loaded")
	assert_eq(_missing("sfx"), [], "missing sfx files")


func test_every_ambient_file_exists() -> void:
	assert_eq(_missing("ambient"), [], "missing ambient files")


func test_every_music_file_exists() -> void:
	assert_eq(_missing("music"), [], "missing music files")


func test_brazilian_ids_are_listed() -> void:
	var music: Dictionary = Data.audio_meta.get("music", {})
	var sfx: Dictionary = Data.audio_meta.get("sfx", {})
	var amb: Dictionary = Data.audio_meta.get("ambient", {})
	for id: String in BR_MUSIC:
		assert_true(music.has(id), "music id " + id)
	for id: String in BR_SFX:
		assert_true(sfx.has(id), "sfx id " + id)
	for id: String in BR_AMBIENT:
		assert_true(amb.has(id), "ambient id " + id)
