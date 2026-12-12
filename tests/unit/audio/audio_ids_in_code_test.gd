extends "res://tests/framework/test_case.gd"
## Every sound the game code asks for by name is in the audio manifest
## (assets/audio/audio.json) or is one of Audio.ALIASES. An unknown id plays
## nothing at all: until v0.9 the stairs asked for "footstep_wood_%d"
## (footstep_wood_1..3), which never existed, so climbing was silent.
## A name built with % (a format string) must match at least one listed id,
## and a quoted start joined with + ("footstep_" + surface) must begin one.

const SRC := "res://src"

## [regex, section the id belongs to]. The id is the first quoted argument of
## play_at / play_ui / play_music and the second of loop_at / set_ambient;
## group 2 catches a + right after it (the quoted text is only the start).
const CALLS := [
	["Audio\\.(?:play_at|play_ui)\\(\\s*\"([^\"]*)\"(\\s*\\+)?", "sfx"],
	["Audio\\.loop_at\\([^,()]+,\\s*\"([^\"]*)\"(\\s*\\+)?", "loop"],
	["Audio\\.set_ambient\\([^,()]+,\\s*\"([^\"]*)\"(\\s*\\+)?", "ambient"],
	["Audio\\.play_music\\(\\s*\"([^\"]*)\"(\\s*\\+)?", "music"],
]


func test_every_sound_named_in_the_code_exists() -> void:
	# Arrange
	var files := _scripts(SRC)
	var known := _known_ids()
	# Act
	var unknown: Array = []
	var found := 0
	for path: String in files:
		var text := FileAccess.get_file_as_string(path)
		for c: Array in CALLS:
			var re := RegEx.create_from_string(str(c[0]))
			for m: RegExMatch in re.search_all(text):
				var id := m.get_string(1)
				var joined := m.get_string(2) != ""
				if id == "" and not joined and str(c[1]) in ["ambient", "music"]:
					continue  # set_ambient(layer, "") and play_music("") stop the sound
				found += 1
				if not _matches(id, known[str(c[1])], joined):
					var line := text.substr(0, m.get_start()).count("\n") + 1
					unknown.append("%s:%d %s (%s)" % [path.trim_prefix("res://"), line, id, c[1]])
	# Assert
	assert_gt(float(found), 20.0, "sound names found in the code")
	assert_eq(unknown, [], "sounds the code asks for that the manifest does not have")


func test_a_numbered_name_matches_only_ids_that_exist() -> void:
	# Arrange: the shape of the old stairs call against the real manifest.
	var sfx: Array = _known_ids()["sfx"]
	# Act / Assert
	assert_false(_matches("footstep_wood_%d", sfx), "footstep_wood_1..3 do not exist")
	assert_true(_matches("footstep_wood", sfx), "footstep_wood does")
	assert_true(_matches("footstep_", sfx, true), "a start joined with + that begins listed ids")
	assert_false(_matches("footstep_lava_", sfx, true), "a start no listed id begins with")


## Ids each kind of call can play: sfx ids and aliases (play_at, play_ui),
## those plus ambient ids (loop_at), ambient ids, music ids.
func _known_ids() -> Dictionary:
	var sfx: Dictionary = Data.audio_meta.get("sfx", {})
	var amb: Dictionary = Data.audio_meta.get("ambient", {})
	var music: Dictionary = Data.audio_meta.get("music", {})
	var s: Array = sfx.keys()
	for alias: String in Audio.ALIASES:
		if sfx.has(str(Audio.ALIASES[alias])):
			s.append(alias)
	return {"sfx": s, "loop": s + amb.keys(), "ambient": amb.keys(), "music": music.keys()}


## True when [param id] is listed; for a format string such as
## "footstep_%s_%d", when some listed id has its shape; when [param joined]
## (more text is added with +), when some listed id begins with it.
func _matches(id: String, ids: Array, joined := false) -> bool:
	if joined:
		for k: Variant in ids:
			if str(k).begins_with(id.left(id.find("%")) if "%" in id else id):
				return true
		return false
	if not "%" in id:
		return ids.has(id)
	var pattern := "^" + _escape(id).replace("%d", "[0-9]+").replace("%s", ".+") + "$"
	var re := RegEx.create_from_string(pattern)
	for k: Variant in ids:
		if re.search(str(k)) != null:
			return true
	return false


func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if ch in ".^$*+?()[]{}|\\" else ch
	return out


## Every .gd file under [param dir], recursively.
func _scripts(dir: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(_scripts(dir.path_join(sub)))
	return out
