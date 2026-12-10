class_name Survival
extends RefCounted
## Physical and psychological needs. All values 0-100 where higher is worse,
## except [member endurance] (100 = fresh) and [member body_temp] (°C) and
## [member weight] (kg). Rates per game hour come from balance.json "needs"
## and are scaled by traits (see [member rates]).
##
## Gameplay effects are derived in [method modifiers]: tired characters swing
## slower, frightened ones aim worse, injured ones move slower, etc.
##
## Usage:
## [codeblock]
## var s := Survival.new()
## s.update(dh, ctx)          # ctx: activity, indoors, temp, wet, ...
## var mods := s.modifiers(body)
## [/codeblock]

var hunger := 10.0
var thirst := 10.0
var sleepiness := 15.0      # need to sleep (sono)
var fatigue := 0.0          # accumulated physical fatigue (fadiga)
var endurance := 100.0      # short-term stamina (resistência)
var stress := 5.0
var anxiety := 5.0
var panic := 0.0
var boredom := 5.0
var unhappiness := 5.0      # mental health (inverse)
var hygiene := 0.0          # dirtiness
var wetness := 0.0
var body_temp := 37.0
var weight := 78.0          # kg
var calories := 0.0         # running balance this day (kcal)
var drunk := 0.0

## Trait/profession multipliers: hunger_rate, thirst_rate, fatigue_rate,
## endurance_regen, endurance_cost, panic_rate, stress_rate, boredom_rate,
## sleep_need, cold_resist, heat_resist, weight_gain.
var rates: Dictionary = {}
## Mode multiplier for all need rates.
var needs_mult := 1.0


func _r(key: String) -> float:
	return float(rates.get(key, 1.0))


func _b(key: String, default: float) -> float:
	return float(Data.bal("needs." + key, default))


## Advances needs by [param dh] game hours. [param ctx] keys:
## activity ("idle","walk","run","sneak","fight","sleep","drive"),
## indoors (bool), air_temp (°C), insulation (0-1), wind_protect (0-1),
## raining (rain intensity 0-1), threats (int visible zombies), threat_dist (float),
## heard_threat (bool), night (bool), safe_base (bool), pain (0-100),
## carrying_ratio (0-1.5), sleeping (bool), sleep_quality (bed 1, sofa 0.75).
func update(dh: float, ctx: Dictionary) -> void:
	if dh <= 0.0:
		return
	var m := needs_mult
	var act := str(ctx.get("activity", "idle"))
	var sleeping := bool(ctx.get("sleeping", false))
	var exertion := 1.0
	match act:
		"run": exertion = 1.8
		"fight": exertion = 1.6
		"sleep": exertion = 0.6
	hunger = clampf(hunger + _b("hunger_per_hour", 3.6) * exertion * _r("hunger_rate") * m * dh, 0.0, 100.0)
	thirst = clampf(thirst + _b("thirst_per_hour", 5.0) * exertion * _r("thirst_rate") * m * (1.0 + maxf(0.0, body_temp - 37.3) * 0.8) * dh, 0.0, 100.0)
	if sleeping:
		var q := clampf(float(ctx.get("sleep_quality", 1.0)), 0.1, 1.5)
		sleepiness = clampf(sleepiness - _b("sleep_recovery_per_hour", 11.0) * q * dh, 0.0, 100.0)
		fatigue = clampf(fatigue - _b("fatigue_recovery_sleep", 9.0) * q * dh, 0.0, 100.0)
	else:
		sleepiness = clampf(sleepiness + _b("sleepiness_per_hour", 4.2) * _r("sleep_need") * m * dh, 0.0, 100.0)
		var f_gain := 0.0
		match act:
			"run": f_gain = 3.0
			"fight": f_gain = 4.0
			"walk": f_gain = 0.4
			"idle", "drive": f_gain = -2.5
			"sneak": f_gain = 0.6
		f_gain += maxf(0.0, float(ctx.get("carrying_ratio", 0.0)) - 1.0) * 6.0
		fatigue = clampf(fatigue + f_gain * _r("fatigue_rate") * dh, 0.0, 100.0)
	# Psychological.
	var threats := int(ctx.get("threats", 0))
	var tdist := float(ctx.get("threat_dist", 99.0))
	if threats > 0:
		var p_gain := float(threats) * (12.0 / maxf(tdist, 1.0)) * _b("panic_gain", 30.0)
		panic = clampf(panic + p_gain * _r("panic_rate") * dh, 0.0, 100.0)
	else:
		panic = clampf(panic - _b("panic_decay", 60.0) * dh, 0.0, 100.0)
	var a_gain := -6.0
	if bool(ctx.get("heard_threat", false)):
		a_gain += 14.0
	if bool(ctx.get("night", false)) and not bool(ctx.get("indoors", false)):
		a_gain += 6.0
	if hunger > 60.0 or thirst > 60.0:
		a_gain += 3.0
	if bool(ctx.get("safe_base", false)):
		a_gain -= 6.0
	anxiety = clampf(anxiety + a_gain * dh, 0.0, 100.0)
	var s_gain := -1.5
	s_gain += float(ctx.get("pain", 0.0)) * 0.05 + panic * 0.04 + anxiety * 0.03
	if hunger > 70.0:
		s_gain += 1.5
	stress = clampf(stress + s_gain * _r("stress_rate") * dh, 0.0, 100.0)
	var b_gain := 2.5 if bool(ctx.get("indoors", false)) and act == "idle" else (0.8 if act != "sleep" else -1.0)
	if threats > 0:
		b_gain = -6.0
	boredom = clampf(boredom + b_gain * _r("boredom_rate") * dh, 0.0, 100.0)
	var u_gain := -0.6
	if boredom > 60.0:
		u_gain += 1.2
	if stress > 60.0:
		u_gain += 1.0
	if hygiene > 70.0:
		u_gain += 0.6
	unhappiness = clampf(unhappiness + u_gain * dh, 0.0, 100.0)
	var dirt := 0.6 + (2.5 if act == "fight" else 0.0) + (1.0 if act == "run" else 0.0)
	hygiene = clampf(hygiene + dirt * dh, 0.0, 100.0)
	drunk = maxf(0.0, drunk - 8.0 * dh)
	# Wetness and body temperature.
	# "raining" is the rain intensity (0-1); a remnant below 0.05 is a dry sky.
	if float(ctx.get("raining", 0.0)) > 0.05 and not bool(ctx.get("indoors", false)):
		wetness = clampf(wetness + 40.0 * (1.0 - float(ctx.get("rain_protect", 0.0))) * dh, 0.0, 100.0)
	else:
		wetness = clampf(wetness - (25.0 if bool(ctx.get("indoors", false)) else 12.0) * dh, 0.0, 100.0)
	# The caller already mixes in the indoor temperature (heated or not).
	var air := float(ctx.get("air_temp", 20.0))
	var ins := clampf(float(ctx.get("insulation", 0.2)), 0.0, 1.0)
	var heat_from_activity := 0.0
	match act:
		"run": heat_from_activity = 1.2
		"fight": heat_from_activity = 1.0
		"walk": heat_from_activity = 0.3
	var comfort := 20.0 - ins * 22.0
	var target := 37.0 + (air - comfort) * 0.06 * (1.0 - ins * 0.5) + heat_from_activity - wetness * 0.02
	if target < 37.0:
		target = 37.0 - (37.0 - target) / _r("cold_resist")
	else:
		target = 37.0 + (target - 37.0) / _r("heat_resist")
	body_temp = lerpf(body_temp, clampf(target, 30.0, 42.0), clampf(0.35 * dh, 0.0, 1.0))
	# Energy balance -> body weight (≈ 7700 kcal per kg).
	var burn := (75.0 if act == "idle" or act == "sleep" else 110.0) * exertion * dh
	calories -= burn
	weight = clampf(weight - burn / 7700.0, 35.0, 160.0)


## Called when food is eaten: adds calories to the body weight model.
func eat_calories(kcal: float) -> void:
	calories += kcal
	weight = clampf(weight + kcal / 7700.0 * _r("weight_gain"), 35.0, 160.0)


## Short-term endurance changes; [param drain_per_s] negative regenerates.
func use_endurance(amount: float) -> void:
	endurance = clampf(endurance - amount * _r("endurance_cost"), 0.0, 100.0)


func regen_endurance(real_dt: float, moving: bool) -> void:
	var rate := (6.0 if not moving else 3.0) * _r("endurance_regen") * (1.0 - fatigue / 160.0)
	endurance = clampf(endurance + rate * real_dt, 0.0, 100.0)


## Derived gameplay multipliers. [param body] supplies injury factors.
func modifiers(body: BodyHealth) -> Dictionary:
	var tired := maxf(sleepiness - 60.0, 0.0) / 40.0            # 0-1
	var fat := maxf(fatigue - 40.0, 0.0) / 60.0
	var endu := maxf(35.0 - endurance, 0.0) / 35.0
	var pain := body.pain() / 100.0
	var arm_pain := body.pain_in(["arm_l", "arm_r", "hand_l", "hand_r"]) / 100.0
	var weight_f := 1.0
	if weight < 55.0:
		weight_f = 0.85
	elif weight > 100.0:
		weight_f = 0.9
	var hypo := clampf((36.0 - body_temp) / 2.0, 0.0, 1.0)
	var move := body.leg_factor() * (1.0 - endu * 0.35) * (1.0 - fat * 0.15) * (1.0 - tired * 0.12) * weight_f * (1.0 - hypo * 0.25)
	var attack_speed := body.arm_factor() * (1.0 - endu * 0.45) * (1.0 - fat * 0.3) * (1.0 - tired * 0.25) * (1.0 - pain * 0.2)
	var melee_dmg := body.arm_factor() * (1.0 - endu * 0.3) * (1.0 - hunger / 400.0) * weight_f
	# Spread multiplier: >1 means less accurate.
	var spread := 1.0 + panic / 100.0 * 1.2 + stress / 100.0 * 0.35 + arm_pain * 0.8 + tired * 0.4 + fat * 0.3 + drunk / 100.0
	var action := (1.0 - pain * 0.3) * (1.0 - unhappiness / 250.0) * body.arm_factor()
	var vision := (1.0 - tired * 0.2) * (1.0 - drunk / 200.0)
	return {"move": clampf(move, 0.25, 1.2), "attack_speed": clampf(attack_speed, 0.3, 1.3),
		"melee_damage": clampf(melee_dmg, 0.3, 1.3), "spread": clampf(spread, 1.0, 4.0),
		"action_speed": clampf(action, 0.3, 1.2), "vision": clampf(vision, 0.5, 1.0),
		"can_run": endurance > 8.0 and body.leg_factor() > 0.55}


## Status (moodle) list: [[id, level 1-4], ...] for the HUD.
func statuses(body: BodyHealth) -> Array:
	var out: Array = []
	_lvl(out, "hunger", hunger, [25, 45, 70, 90])
	_lvl(out, "thirst", thirst, [20, 40, 65, 85])
	_lvl(out, "tired", sleepiness, [50, 65, 80, 92])
	_lvl(out, "exhausted_endurance", 100.0 - endurance, [50, 70, 85, 95])
	_lvl(out, "pain", body.pain(), [10, 30, 55, 80])
	_lvl(out, "bleeding", body.bleeding_rate() * 10.0, [1, 20, 45, 80])
	_lvl(out, "panic", panic, [20, 40, 65, 85])
	_lvl(out, "stress", stress, [30, 50, 70, 90])
	_lvl(out, "bored", boredom, [40, 60, 75, 90])
	_lvl(out, "unhappy", unhappiness, [30, 50, 70, 90])
	_lvl(out, "hygiene", hygiene, [50, 70, 85, 95])
	_lvl(out, "wet", wetness, [20, 45, 70, 90])
	_lvl(out, "sick", maxf(body.food_poison, body.sickness) * 100.0, [15, 35, 60, 85])
	if body.infected:
		_lvl(out, "zombie_infection", body.zombie_infection * 100.0, [1, 30, 55, 80])
	if body.has_fracture():
		out.append(["fracture", 3])
	if body_temp < 36.2:
		out.append(["cold", 1 if body_temp > 35.6 else (2 if body_temp > 35.0 else 4)])
	elif body_temp > 37.8:
		out.append(["hot", 1 if body_temp < 38.4 else (2 if body_temp < 39.2 else 4)])
	_lvl(out, "drunk", drunk, [10, 30, 55, 80])
	return out


func _lvl(out: Array, id: String, v: float, th: Array) -> void:
	var lvl := 0
	for t in th:
		if v >= float(t):
			lvl += 1
	if lvl > 0:
		out.append([id, lvl])


## Fresh needs for a respawn: [param fed_hunger] and [param fed_thirst]
## for hunger and thirst, everything else rested, dry and calm. Body weight
## and the day's calorie balance are kept.
func reset_needs(fed_hunger: float, fed_thirst: float) -> void:
	hunger = fed_hunger
	thirst = fed_thirst
	sleepiness = 15.0
	fatigue = 0.0
	endurance = 100.0
	stress = 5.0
	anxiety = 5.0
	panic = 0.0
	boredom = 5.0
	unhappiness = 5.0
	hygiene = 0.0
	wetness = 0.0
	body_temp = 37.0
	drunk = 0.0


func to_dict() -> Dictionary:
	return {"hunger": hunger, "thirst": thirst, "sleepiness": sleepiness, "fatigue": fatigue,
		"endurance": endurance, "stress": stress, "anxiety": anxiety, "panic": panic,
		"boredom": boredom, "unhappiness": unhappiness, "hygiene": hygiene, "wetness": wetness,
		"body_temp": body_temp, "weight": weight, "calories": calories, "drunk": drunk,
		"rates": rates, "needs_mult": needs_mult}


func from_dict(d: Dictionary) -> void:
	for k in ["hunger", "thirst", "sleepiness", "fatigue", "endurance", "stress", "anxiety", "panic",
			"boredom", "unhappiness", "hygiene", "wetness", "body_temp", "weight", "calories", "drunk"]:
		if d.has(k):
			set(k, float(d[k]))
	rates = d.get("rates", {})
	needs_mult = float(d.get("needs_mult", 1.0))
