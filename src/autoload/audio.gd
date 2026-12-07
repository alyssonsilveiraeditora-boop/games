extends Node
## Audio service: buses, pooled one-shot sound effects (positional and UI),
## crossfaded music and layered ambient loops. Sound ids come from
## assets/audio/audio.json; missing sounds are ignored silently.

const POOL_SIZE := 24
const BUSES := ["Music", "SFX", "Ambient", "UI"]

var listener_world := Vector2.ZERO

var _pool2d: Array[AudioStreamPlayer2D] = []
var _pool_ui: Array[AudioStreamPlayer] = []
var _next2d := 0
var _next_ui := 0
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_current_id := ""
var _ambient: Dictionary = {}
var _streams: Dictionary = {}
var _tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, b)
			AudioServer.set_bus_send(idx, "Master")
	for i in POOL_SIZE:
		var p := AudioStreamPlayer2D.new()
		p.bus = "SFX"
		p.max_distance = 1400.0
		p.attenuation = 1.6
		add_child(p)
		_pool2d.append(p)
	for i in 6:
		var u := AudioStreamPlayer.new()
		u.bus = "UI"
		add_child(u)
		_pool_ui.append(u)
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for m in [_music_a, _music_b]:
		m.bus = "Music"
		add_child(m)
	Settings.apply_all()


## Loads (cached) the stream for a file path relative to assets/audio/.
func _stream(rel: String, loop: bool = false) -> AudioStream:
	var key := rel + ("#l" if loop else "")
	if _streams.has(key):
		return _streams[key]
	var path := "res://assets/audio/" + rel
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path)
		if loop and s is AudioStreamWAV:
			s = (s as AudioStreamWAV).duplicate()
			var w := s as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(w.get_length() * w.mix_rate)
	_streams[key] = s
	return s


## Gameplay sound ids that reuse another recorded effect.
const ALIASES := {
	"dodge": "push", "reload": "reload_pistol", "stomp": "hit_blunt", "zombie_die": "zombie_death",
	"cloth_tear": "zipper", "glass_hit": "zombie_bash", "door_bang": "zombie_bash", "wood_hit": "zombie_bash",
	"wood_break": "door_break", "click": "ui_click", "death": "player_death", "power_down": "notify",
	"gun_hunting_rifle": "gun_rifle", "craft": "saw_wood", "build": "barricade_hammer", "read": "book_page",
	"loot": "pickup", "equip": "zipper", "window_close": "window_open", "door_unlock": "door_open",
	"ui_open": "ui_confirm", "ui_close": "ui_back", "splash": "fishing_splash",
}


func _pick_sfx(id: String) -> AudioStream:
	var sfx: Dictionary = Data.audio_meta.get("sfx", {})
	var files: Variant = sfx.get(id)
	if files == null and ALIASES.has(id):
		files = sfx.get(ALIASES[id])
	if files == null:
		return null
	if files is Array:
		if files.is_empty():
			return null
		return _stream(files[randi() % files.size()])
	return _stream(str(files))


## Plays a positional sound effect at a world position (tiles).
func play_at(id: String, world_pos: Vector2, volume_db: float = 0.0, pitch_var: float = 0.08) -> void:
	var s := _pick_sfx(id)
	if s == null:
		return
	var p := _pool2d[_next2d]
	_next2d = (_next2d + 1) % _pool2d.size()
	p.stream = s
	p.global_position = Iso.to_screen(world_pos)
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	p.play()


## Plays a non-positional sound (UI or player-centred).
func play_ui(id: String, volume_db: float = 0.0) -> void:
	var s := _pick_sfx(id)
	if s == null:
		return
	var p := _pool_ui[_next_ui]
	_next_ui = (_next_ui + 1) % _pool_ui.size()
	p.stream = s
	p.volume_db = volume_db
	p.play()


## Crossfades to the music track [param id] ("" stops music).
func play_music(id: String, fade: float = 2.5) -> void:
	if id == _music_current_id:
		return
	_music_current_id = id
	var rel: String = str(Data.audio_meta.get("music", {}).get(id, ""))
	var incoming := _music_b if _music_a.playing else _music_a
	var outgoing := _music_a if incoming == _music_b else _music_b
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel(true)
	if rel != "":
		incoming.stream = _stream(rel, true)
		incoming.volume_db = -40.0
		incoming.play()
		_tween.tween_property(incoming, "volume_db", 0.0, fade)
	if outgoing.playing:
		_tween.tween_property(outgoing, "volume_db", -40.0, fade)
		_tween.chain().tween_callback(outgoing.stop)


## Sets an ambient loop layer (e.g. "weather", "env", "body") to [param id]
## at linear [param volume] (0 stops it).
func set_ambient(layer: String, id: String, volume: float = 1.0) -> void:
	var p: AudioStreamPlayer = _ambient.get(layer)
	if p == null:
		p = AudioStreamPlayer.new()
		p.bus = "Ambient"
		add_child(p)
		_ambient[layer] = p
	var rel: String = str(Data.audio_meta.get("ambient", {}).get(id, ""))
	if id == "" or rel == "" or volume <= 0.001:
		if p.playing:
			p.stop()
		p.set_meta("id", "")
		return
	if str(p.get_meta("id", "")) != id:
		p.stream = _stream(rel, true)
		p.set_meta("id", id)
		p.play()
	elif not p.playing:
		p.play()
	p.volume_db = linear_to_db(clampf(volume, 0.0001, 1.0))


## Stops every ambient layer (used when leaving the game scene).
func stop_all_ambient() -> void:
	for layer in _ambient.keys():
		set_ambient(layer, "", 0.0)
