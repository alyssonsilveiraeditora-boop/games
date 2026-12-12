class_name VehicleModels
extends RefCounted
## Per-model vehicle data (v0.9 Brazilian vehicles), read from
## assets/data/vehicle_models.json: kind (car, moto, truck), seats, trunk and
## glovebox, handling multipliers, fuel tank, engine noise; the rules of the
## motorbikes (a rider thrown off when hitting a zombie fast, grabbed when
## slow) and of the trio eletrico's sound system (a lure that switches itself
## off); and the spawn picks for the Brazilian regions.
## A model missing from the file is an ordinary car: every lookup returns the
## caller's default, so the original vehicles behave exactly as before.
## All functions are static; tests inject data with [method set_data].

const PATH := "res://assets/data/vehicle_models.json"
## Contexts of [method pick_br_model].
const CONTEXTS: Array[String] = ["rua", "favela", "orla", "carnaval"]
## Vehicles longer than this (tiles) are drawn in screen strips, reached
## along their length and pushed out over their whole length.
const LONG_VEHICLE := 6.0

static var _data: Dictionary = {}
static var _loaded := false
## Sectors are generated on worker threads: the first load is locked so no
## thread sees the cache half filled.
static var _lock := Mutex.new()


## The whole data file (loaded once, cached).
static func data() -> Dictionary:
	if _loaded:
		return _data
	_lock.lock()
	if not _loaded:
		var d := {}
		if FileAccess.file_exists(PATH):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
			if parsed is Dictionary:
				d = parsed
			else:
				push_error("VehicleModels: %s is not a JSON object" % PATH)
		_data = d
		_loaded = true
	_lock.unlock()
	return _data


## Replaces the data (tests); [method reload] goes back to the file.
static func set_data(d: Dictionary) -> void:
	_lock.lock()
	_data = d
	_loaded = true
	_lock.unlock()


## Forgets the cached data: the next lookup reads the file again.
static func reload() -> void:
	_lock.lock()
	_data = {}
	_loaded = false
	_lock.unlock()


## The entry of [param model] in "models" ({} when the model is not listed).
static func entry(model: String) -> Dictionary:
	return (data().get("models", {}) as Dictionary).get(model, {})


## True when [param model] has an entry in the data file.
static func has_model(model: String) -> bool:
	return not entry(model).is_empty()


## "car", "moto" or "truck" ("car" for models not in the file).
static func kind(model: String) -> String:
	return str(entry(model).get("kind", "car"))


## Value of [param key] for [param model]: the model's own, else its kind's,
## else [param default]. Models not in the file always get the default.
static func param(model: String, key: String, default: Variant) -> Variant:
	var e := entry(model)
	if e.is_empty():
		return default
	if e.has(key):
		return e[key]
	var k: Dictionary = (data().get("kinds", {}) as Dictionary).get(str(e.get("kind", "car")), {})
	return k.get(key, default)


## [method param] as a float.
static func num(model: String, key: String, default: float) -> float:
	return float(param(model, key, default))


## True for motorbikes.
static func is_moto(model: String) -> bool:
	return kind(model) == "moto"


## True for vehicles with a sound system (the trio eletrico).
static func has_sound_system(model: String) -> bool:
	return bool(param(model, "sound_system", false))


## Whether the vehicle has a trunk (or a bau): models not in the file do.
static func has_trunk(model: String) -> bool:
	return num(model, "trunk_kg", 1.0) > 0.0


## Whether the vehicle has a glovebox: models not in the file do.
static func has_glovebox(model: String) -> bool:
	return bool(param(model, "glovebox", true))


## Whether doors can be locked (and windows smashed): motorbikes cannot.
static func lockable(model: String) -> bool:
	return bool(param(model, "lockable", true)) and bool(param(model, "windows", true))


## Applies the model's data to a vehicle record made by
## [method WorldGen.add_vehicle]: tank size (the fuel keeps its share), trunk
## capacity and loot table, glovebox, locks, alarm and tyre count. Idempotent
## (marks the record with "vm"); records of models not in the file are left
## alone. The lead may call it right after add_vehicle; VehicleSystem calls it
## again lazily for every vehicle it sees.
static func init_record(v: Dictionary) -> void:
	var model := str(v.get("model", ""))
	if v.has("vm") or not has_model(model):
		return
	v["vm"] = 1
	var fuel_l := num(model, "fuel_l", 50.0)
	var old_max := maxf(float(v.get("fuel_max", 50.0)), 0.01)
	v["fuel"] = clampf(float(v.get("fuel", 0.0)) / old_max * fuel_l, 0.0, fuel_l)
	v["fuel_max"] = fuel_l
	if v.get("trunk") is Dictionary:
		var t: Dictionary = v["trunk"]
		t["cap"] = num(model, "trunk_kg", float(t.get("cap", 30.0)))
		var loot := str(param(model, "trunk_loot", ""))
		if loot != "" and not bool(t.get("gen", false)):
			t["loot"] = loot
	if not has_glovebox(model) and v.get("glove") is Dictionary:
		(v["glove"] as Dictionary)["cap"] = 0.0
	if not lockable(model):
		v["locked"] = false
	# Keys left in the ignition (bikes: often); fixed per vehicle, no rng.
	var kc := num(model, "key_in_chance", 0.0)
	if kc > 0.0 and posmod(hash(int(v.get("vid", 0)) * 7919 + 17), 1000) < int(kc * 1000.0):
		v["key_in"] = true
	if not bool(param(model, "alarm", true)):
		v["alarm"] = false
	var nt := int(param(model, "tires", 4))
	if v.get("tires") is Array and (v["tires"] as Array).size() > nt:
		v["tires"] = (v["tires"] as Array).slice(0, nt)


## Driving tuning [param p] (VehicleSystem.drive_params) adjusted for
## [param model]: accel_mult on the acceleration, steer_mult on the grip, the
## steering rate and the tangent of the steering lock. Unlisted models get
## [param p] back untouched.
static func tune(p: Dictionary, model: String) -> Dictionary:
	if not has_model(model):
		return p
	var q := p.duplicate()
	var sm := num(model, "steer_mult", 1.0)
	q["accel"] = float(p["accel"]) * num(model, "accel_mult", 1.0)
	q["grip"] = float(p["grip"]) * sm
	q["steer_rate"] = float(p["steer_rate"]) * sm
	q["max_steer"] = minf(atan(tan(float(p["max_steer"])) * sm), deg_to_rad(70.0))
	return q


# --- Motorbikes ----------------------------------------------------------------

## What hitting a zombie at [param speed] tiles/s does on a motorbike:
## "throw" (the rider is knocked off), "shove" (the zombie is pushed aside and
## the bike slows) or "" (too slow to matter).
static func moto_hit(model: String, speed: float) -> String:
	var s := absf(speed)
	if s >= num(model, "knock_speed", 4.5):
		return "throw"
	if s > 1.5:
		return "shove"
	return ""


## Health damage of a rider thrown off at [param speed]: knock_damage at the
## knock speed, growing with speed up to 3x, times helmet_mult with a helmet.
static func throw_damage(model: String, speed: float, helmet: bool) -> float:
	var ks := maxf(num(model, "knock_speed", 4.5), 0.1)
	var d := num(model, "knock_damage", 8.0) * clampf(absf(speed) / ks, 1.0, 3.0)
	return d * (num(model, "helmet_mult", 0.4) if helmet else 1.0)


## Wound of a rider thrown off at [param speed]: "laceration" from
## laceration_speed (a scratch with a helmet below twice that), else "scratch".
static func throw_wound(model: String, speed: float, helmet: bool) -> String:
	var ls := num(model, "laceration_speed", 7.0)
	if absf(speed) >= ls * (2.0 if helmet else 1.0):
		return "laceration"
	return "scratch"


## Whether a chasing zombie [param dist] tiles from a rider going
## [param speed] tiles/s can grab them.
static func can_grab(model: String, speed: float, dist: float) -> bool:
	return absf(speed) <= num(model, "grab_speed", 1.6) and dist <= num(model, "grab_radius", 1.1)


## Grab timer step: [param t] seconds a zombie has been on the slow rider,
## after [param delta] more. Returns {t, bite}: bite is true when it bites
## now (after grab_time, then every grab_interval).
static func grab_step(model: String, t: float, delta: float) -> Dictionary:
	var nt := t + delta
	var gt := num(model, "grab_time", 1.0)
	if nt >= gt:
		return {"t": gt - num(model, "grab_interval", 1.4), "bite": true}
	return {"t": nt, "bite": false}


# --- Trio eletrico sound system ------------------------------------------------

## A value of the "trio" section.
static func trio(key: String, default: Variant) -> Variant:
	return (data().get("trio", {}) as Dictionary).get(key, default)


## Switches the sound system of [param v] on at game hour [param now_h].
## Returns "" when it is on, else the message key saying why not.
static func som_start(v: Dictionary, now_h: float) -> String:
	if not has_sound_system(str(v.get("model", ""))):
		return "brv_msg_trio_no_som"
	if float(v.get("battery", 0.0)) < float(trio("min_battery", 0.15)):
		return "brv_msg_trio_no_battery"
	v["som_on"] = true
	v["som_until"] = now_h + float(trio("som_minutes", 40.0)) / 60.0
	v["som_h"] = now_h
	v["som_lure_t"] = 0.0
	return ""


## Switches the sound system off.
static func som_stop(v: Dictionary) -> void:
	v["som_on"] = false
	v.erase("som_until")
	v.erase("som_h")
	v.erase("som_lure_t")


## Advances a playing sound system to game hour [param now_h]: drains the
## battery and switches it off after som_minutes or with a flat battery.
## Returns "" while it plays, "timeout" or "battery" when it just stopped,
## "off" when it was not playing.
static func som_tick(v: Dictionary, now_h: float) -> String:
	if not bool(v.get("som_on", false)):
		return "off"
	var last := float(v.get("som_h", now_h))
	var dh := maxf(now_h - last, 0.0)
	v["som_h"] = now_h
	v["battery"] = maxf(float(v.get("battery", 0.0)) - dh * float(trio("battery_per_hour", 0.24)), 0.0)
	if now_h >= float(v.get("som_until", 0.0)):
		som_stop(v)
		return "timeout"
	if float(v["battery"]) < float(trio("off_battery", 0.03)):
		som_stop(v)
		return "battery"
	return ""


## Lure pulse timer of a playing sound system: true (and the timer restarts)
## every lure_interval_s real seconds, starting with the first call.
static func som_lure_due(v: Dictionary, delta: float) -> bool:
	var t := float(v.get("som_lure_t", 0.0)) - delta
	if t <= 0.0:
		v["som_lure_t"] = float(trio("lure_interval_s", 4.0))
		return true
	v["som_lure_t"] = t
	return false


## Volume (0..1) of a playing trio heard [param dist] tiles away.
static func som_volume(dist: float) -> float:
	var hr := maxf(float(trio("hear_radius", 50.0)), 1.0)
	return float(trio("volume", 1.0)) * clampf(1.0 - dist / hr, 0.0, 1.0)


# --- Spawning -------------------------------------------------------------------

## A model id for a vehicle in a Brazilian region. [param context]: "rua"
## (populares, peruas, motos), "favela" (mostly motos and populares), "orla"
## (populares and peruas), "carnaval" (rarely the trio, otherwise the rest);
## unknown contexts pick like "rua". Draws exactly one randf() from
## [param rng], so the result is fixed by the rng state.
static func pick_br_model(rng: RandomNumberGenerator, context: String) -> String:
	var sp: Dictionary = data().get("spawn", {})
	var table: Dictionary = sp.get(context, sp.get("rua", {}))
	var ids: Array = table.keys()
	ids.sort()
	var total := 0.0
	for id in ids:
		total += maxf(float(table[id]), 0.0)
	var r := rng.randf() * total
	if total <= 0.0:
		return ""
	for id in ids:
		r -= maxf(float(table[id]), 0.0)
		if r < 0.0:
			return str(id)
	return str(ids[ids.size() - 1])


## Models narrow enough to park in 1-2 tile wide alleys (the motorbikes).
static func alley_models() -> Array:
	return (data().get("alley_models", []) as Array).duplicate()


# --- Size -------------------------------------------------------------------------

## Length (tiles) of the vehicle's sprite model (vehicles.json).
static func length_of(v: Dictionary) -> float:
	var m: Dictionary = Data.vehicles_meta.get("models", {}).get(str(v.get("model", "")), {})
	return float(m.get("length", 4.3))


## The point of [param v] to measure interaction reach from for a player at
## [param p]: the centre for ordinary cars, the nearest point of the axis for
## long vehicles (the 12 m trio), so it can be used from anywhere along it.
static func reach_point(v: Dictionary, p: Vector2) -> Vector2:
	var c := Vector2(float(v["x"]), float(v["y"]))
	var hl := length_of(v) * 0.5
	if hl * 2.0 <= LONG_VEHICLE:
		return c
	var f := Vector2.from_angle(float(v.get("heading", 0.0)))
	return c + f * clampf((p - c).dot(f), -(hl - 0.8), hl - 0.8)
