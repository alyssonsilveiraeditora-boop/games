class_name EventDirector
extends RefCounted
## World events that keep the city alive: distant alarms, gunshots, screams,
## helicopters that drag hordes behind them, horde migrations, building
## decay and vegetation creeping over the streets. Events are scheduled once
## per day and fired on the hour; their frequency scales with the mode's
## "horde_events" option.

var game: GameSession
## [{"h": absolute game hour, "kind": String, "x": float, "y": float}]
var scheduled: Array = []
var _alarm: Dictionary = {}


func _init(g: GameSession) -> void:
	game = g


func _freq() -> float:
	return float(game.options.get("horde_events", 1.0))


## Schedules tomorrow's events (called on each new day).
func daily(day: int) -> void:
	var rng := game.rng
	var base := game.clock.hours
	var kinds := {"gunshots": 0.35, "scream": 0.45, "dog": 0.3, "alarm": 0.18, "migration": 0.22, "helicopter": 0.0}
	if day >= 2 and day <= 12:
		kinds["helicopter"] = 0.12
	if day >= 1:
		kinds["fire"] = float(Data.bal("fire.event_chance_per_day", 0.15))
	if day < 3:
		kinds["gunshots"] = 0.7
		kinds["scream"] = 0.7
	for k in kinds.keys():
		var p := float(kinds[k]) * _freq()
		while p > 0.0:
			if rng.randf() < minf(p, 1.0):
				var pos := _far_point(25.0, 70.0)
				scheduled.append({"h": base + rng.randf_range(1.0, 23.0), "kind": k, "x": pos.x, "y": pos.y})
			p -= 1.0
	_decay(day)


func _far_point(min_d: float, max_d: float) -> Vector2:
	var w := game.world
	# On another level, measure from the building on the street, and never
	# land in the pocket area where the levels live.
	var pp := game.map_pos()
	for i in 40:
		var a := game.rng.randf() * TAU
		var d := game.rng.randf_range(min_d, max_d)
		var p := pp + Vector2.from_angle(a) * d
		if w.in_bounds(int(p.x), int(p.y)) and not Levels.is_pocket_tile(int(p.x), int(p.y)):
			return p
	return pp


## Fires due events (called every game hour).
func hourly() -> void:
	var now := game.clock.hours
	var keep: Array = []
	for e in scheduled:
		if float(e["h"]) <= now:
			_fire(e)
		else:
			keep.append(e)
	scheduled = keep
	if not _alarm.is_empty():
		var p := Vector2(float(_alarm["x"]), float(_alarm["y"]))
		game.emit_noise(p, 40.0, "alarm")
		if now > float(_alarm["until"]):
			_alarm = {}
			Audio.set_ambient("alarm", "", 0.0)


func _fire(e: Dictionary) -> void:
	var p := Vector2(float(e["x"]), float(e["y"]))
	var dist := p.distance_to(game.player.world_pos)
	var vol := clampf(1.0 - dist / 120.0, 0.15, 1.0)
	match str(e["kind"]):
		"gunshots":
			Audio.play_ui("distant_gunshots", linear_to_db(vol) - 4.0)
			game.emit_noise(p, 45.0, "gunshot")
			game.message(Data.t("ev_gunshots"), "dim")
		"scream":
			Audio.play_ui("distant_scream", linear_to_db(vol) - 6.0)
			game.emit_noise(p, 18.0, "scream")
			game.message(Data.t("ev_scream"), "dim")
		"dog":
			Audio.play_ui("dog_bark_far", linear_to_db(vol) - 8.0)
			game.emit_noise(p, 12.0, "dog")
		"alarm":
			_alarm = {"x": p.x, "y": p.y, "until": game.clock.hours + 1.5}
			Audio.set_ambient("alarm", "house_alarm", vol * 0.5)
			game.emit_noise(p, 40.0, "alarm")
			game.message(Data.t("ev_alarm"), "warn")
		"helicopter":
			Audio.play_ui("helicopter_far", linear_to_db(vol) - 2.0)
			# The helicopter crosses the map; everything below follows it.
			var to := _far_point(20.0, 60.0)
			for i in 6:
				game.emit_noise(p.lerp(to, float(i) / 5.0), 55.0, "helicopter")
			game.zombies.start_migration(p, to, 30.0, 60)
			game.message(Data.t("ev_helicopter"), "warn")
		"fire":
			var bid := _building_near(p)
			if bid > 0 and game.fires.ignite_building(bid):
				game.emit_noise(p, 20.0, "fire")
				if dist < 70.0:
					game.message(Data.t("ev_fire"), "warn")
		"migration":
			var to2 := _far_point(10.0, 60.0)
			var n := game.zombies.start_migration(p, to2, 22.0, int(35 * _freq()))
			if n > 10 and to2.distance_to(game.player.world_pos) < 35.0:
				game.message(Data.t("ev_migration"), "warn")


## Building (1-based id) whose centre is closest to [param p], 0 if none.
func _building_near(p: Vector2) -> int:
	var best := 0
	var best_d := INF
	for b: Dictionary in game.world.buildings:
		var r: Array = b.get("rect", [])
		# Events (fires, alarms...) never pick the player's own base.
		if r.size() < 4 or str(b.get("type", "")) == BuildSystem.BASE_TYPE or b.has("level"):
			continue
		var c := Vector2(float(r[0]) + float(r[2]) * 0.5, float(r[1]) + float(r[3]) * 0.5)
		var d := c.distance_squared_to(p)
		if d < best_d and c.distance_to(game.player.world_pos) > 20.0 and game.world.in_bounds(int(c.x), int(c.y)):
			best_d = d
			best = int(b.get("id", 0))
	return best


## Slow decay of the town: windows break, weeds grow over roads.
func _decay(day: int) -> void:
	var w := game.world
	var rng := game.rng
	var keys := w.windows.keys()
	if keys.is_empty():
		return
	for i in mini(day, 6):
		var k: int = keys[rng.randi() % keys.size()]
		var wi: Dictionary = w.windows[k]
		var e := w.key_to_edge(k)
		if Vector2(e.x, e.y).distance_to(game.player.world_pos) < 30.0:
			continue
		if str(wi.get("state", "closed")) == "closed" and rng.randf() < 0.5:
			wi["state"] = "broken"
			game.refresh_edge(e.z, e.x, e.y)
	# Vegetation: grass tufts appear on roads and sidewalks over time.
	var grow := mini(day * 3, 40)
	var secs: Array = w.sectors.keys()
	for i in grow:
		var r := WorldData.sector_rect(secs[rng.randi() % secs.size()])
		var x := rng.randi_range(r.position.x, r.end.x - 1)
		var y := rng.randi_range(r.position.y, r.end.y - 1)
		if w.zone_at(x, y) != WorldData.Zone.ROAD or not w.obj_at.get(w.idx(x, y), []).is_empty():
			continue
		if Vector2(x, y).distance_to(game.player.world_pos) < 25.0:
			continue
		w.add_object({"type": "grass_tuft_%d" % (rng.randi() % 3), "x": x, "y": y, "solid": false})


func to_save() -> Dictionary:
	return {"scheduled": scheduled, "alarm": _alarm}


func from_save(d: Dictionary) -> void:
	scheduled = d.get("scheduled", [])
	_alarm = d.get("alarm", {})
