class_name Weather
extends RefCounted
## Weather simulation: clear/cloudy/rain/storm/fog states with smooth
## intensities, seasonal temperature with a daily cycle, and multi-day heat
## waves / cold snaps. Rates come from balance.json ("weather").
##
## Usage:
## [codeblock]
## var wx := Weather.new(rng)
## wx.update(game_hours_elapsed, clock)
## wx.temperature(clock)   # °C outdoors
## [/codeblock]

signal lightning()
signal front_started(kind: String)

const SEASON_TEMP := {"summer": 27.0, "autumn": 20.0, "winter": 11.0, "spring": 19.0}
## Transition weights [clear, cloudy, rain, storm, fog] per season.
const TRANSITIONS := {
	"summer": [4.0, 3.0, 2.0, 1.2, 0.3],
	"autumn": [4.0, 3.0, 2.0, 0.5, 1.2],
	"winter": [4.0, 3.5, 1.6, 0.3, 1.6],
	"spring": [4.0, 3.0, 2.4, 0.8, 0.8],
}
const KINDS := ["clear", "cloudy", "rain", "storm", "fog"]

var kind := "clear"
var rain := 0.0
var fog := 0.0
var cloud := 0.0
var wind := 0.15
var front := ""
var front_hours := 0.0
## Multiplier from game mode / sandbox (0 = always clear, 2 = harsh).
var intensity := 1.0

## Weather fixed by the story mode: no changes and no fronts until released.
var held := false

var _target_rain := 0.0
var _target_fog := 0.0
var _target_cloud := 0.0
var _next_change := 6.0
var _lightning_cd := 0.0
var rng: RandomNumberGenerator


func _init(r: RandomNumberGenerator = null) -> void:
	rng = r if r else RandomNumberGenerator.new()


## Advances the weather by [param dh] game hours.
func update(dh: float, clock: GameClock) -> void:
	_next_change -= dh
	if _next_change <= 0.0 and not held:
		_pick_next(clock.season())
	if held:
		pass
	elif front_hours > 0.0:
		front_hours -= dh
		if front_hours <= 0.0:
			front = ""
	elif rng.randf() < dh * 0.004 * intensity:
		var s := clock.season()
		front = "heat" if (s == "summer" or (s == "spring" and rng.randf() < 0.4)) else ("cold" if s == "winter" or s == "autumn" else ("heat" if rng.randf() < 0.5 else "cold"))
		front_hours = rng.randf_range(36.0, 96.0)
		front_started.emit(front)
	var k := clampf(dh * 1.2, 0.0, 1.0)
	rain = lerpf(rain, _target_rain, k)
	if absf(rain - _target_rain) < 0.01:
		rain = _target_rain
	fog = lerpf(fog, _target_fog, k)
	cloud = lerpf(cloud, _target_cloud, k)
	if kind == "storm":
		_lightning_cd -= dh
		if _lightning_cd <= 0.0:
			_lightning_cd = rng.randf_range(0.05, 0.35)
			lightning.emit()


func _pick_next(season: String) -> void:
	var weights: Array = TRANSITIONS.get(season, TRANSITIONS["spring"]).duplicate()
	# Harsher modes shift weight from clear towards rain/storm/fog.
	weights[0] = float(weights[0]) / maxf(intensity, 0.1)
	for i in range(2, 5):
		weights[i] = float(weights[i]) * intensity
	var total := 0.0
	for wv in weights:
		total += float(wv)
	var roll := rng.randf() * total
	var idx := 0
	for i in weights.size():
		roll -= float(weights[i])
		if roll <= 0.0:
			idx = i
			break
	set_kind(KINDS[idx])
	_next_change = rng.randf_range(3.0, 14.0)


## Forces a weather state (used by events, sandbox and tests).
func set_kind(k: String) -> void:
	kind = k
	match k:
		"clear":
			_target_rain = 0.0; _target_fog = 0.0; _target_cloud = 0.05; wind = rng.randf_range(0.05, 0.25)
		"cloudy":
			_target_rain = 0.0; _target_fog = 0.05; _target_cloud = 0.6; wind = rng.randf_range(0.2, 0.45)
		"rain":
			_target_rain = rng.randf_range(0.35, 0.7); _target_fog = 0.15; _target_cloud = 0.85; wind = rng.randf_range(0.25, 0.55)
		"storm":
			_target_rain = 1.0; _target_fog = 0.2; _target_cloud = 1.0; wind = rng.randf_range(0.65, 1.0)
		"fog":
			_target_rain = 0.0; _target_fog = rng.randf_range(0.55, 0.9); _target_cloud = 0.5; wind = 0.05


## Holds weather [param k] (one of [constant KINDS]) at full strength until
## [method release] (the story mode sets each scene's weather).
func hold(k: String) -> void:
	set_kind(k if k in KINDS else "clear")
	held = true
	front = ""
	front_hours = 0.0
	rain = _target_rain
	fog = _target_fog
	cloud = _target_cloud


## Lets the weather change on its own again.
func release() -> void:
	held = false
	_next_change = rng.randf_range(3.0, 14.0)


## Outdoor air temperature in °C.
func temperature(clock: GameClock) -> float:
	var base: float = SEASON_TEMP.get(clock.season(), 20.0)
	var h := clock.hour_of_day()
	var daily := -cos((h - 3.0) / 24.0 * TAU) * 5.0
	var t := base + daily
	if front == "heat":
		t += 8.0
	elif front == "cold":
		t -= 9.0
	t -= rain * 3.0 + wind * 2.0
	return t


## Multiplier (0.25-1) applied to visual ranges by rain/fog.
func visibility() -> float:
	return clampf(1.0 - fog * 0.6 - rain * 0.25, 0.25, 1.0)


## Icon id for the HUD.
func icon() -> String:
	match kind:
		"rain": return "rain"
		"storm": return "storm"
		"fog": return "fog"
	return "sun"


func to_dict() -> Dictionary:
	return {"kind": kind, "rain": rain, "fog": fog, "cloud": cloud, "wind": wind, "front": front,
		"front_hours": front_hours, "next": _next_change, "intensity": intensity, "held": held}


func from_dict(d: Dictionary) -> void:
	set_kind(str(d.get("kind", "clear")))
	rain = float(d.get("rain", 0.0))
	fog = float(d.get("fog", 0.0))
	cloud = float(d.get("cloud", 0.0))
	wind = float(d.get("wind", 0.2))
	front = str(d.get("front", ""))
	front_hours = float(d.get("front_hours", 0.0))
	_next_change = float(d.get("next", 4.0))
	intensity = float(d.get("intensity", 1.0))
	held = bool(d.get("held", false))
