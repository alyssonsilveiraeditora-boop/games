class_name BodyHealth
extends RefCounted
## Region-based medical model: 12 body parts with individual wounds
## (scratch, laceration, bite, deep wound, fracture, burn, bullet, glass),
## bleeding, wound infection, bandages/splints/sutures, pain, and systemic
## conditions (zombie infection, food poisoning, dehydration, hypo/hyperthermia,
## common cold). Tuning values: balance.json "medical".
##
## Usage:
## [codeblock]
## var body := BodyHealth.new(rng)
## var w := body.inflict("arm_l", "bite", 0.7, 12.0, 0.9)
## body.update(game_hours, needs_snapshot)
## body.bandage("arm_l", 0, true)
## [/codeblock]

const PARTS := ["head", "neck", "torso", "abdomen", "arm_l", "arm_r", "hand_l", "hand_r",
	"leg_l", "leg_r", "foot_l", "foot_r"]
## Relative chance a zombie attack lands on each part (from the front).
const HIT_WEIGHTS := {"head": 6, "neck": 7, "torso": 15, "abdomen": 10, "arm_l": 14, "arm_r": 14,
	"hand_l": 9, "hand_r": 9, "leg_l": 6, "leg_r": 6, "foot_l": 2, "foot_r": 2}
## Clothing slot -> covered parts.
const SLOT_COVERS := {
	"head": ["head"], "torso": ["torso", "abdomen", "arm_l", "arm_r"],
	"torso_outer": ["torso", "abdomen", "arm_l", "arm_r", "neck"],
	"legs": ["leg_l", "leg_r"], "feet": ["foot_l", "foot_r"], "hands": ["hand_l", "hand_r"],
	"neck": ["neck"], "vest": ["torso", "abdomen"],
}
## Defaults (overridable from balance.json medical.<type>).
const WOUND_DEFAULTS := {
	"scratch": {"bleed": 1.2, "heal": 30.0, "pain": 6.0},
	"laceration": {"bleed": 3.5, "heal": 80.0, "pain": 12.0},
	"bite": {"bleed": 5.0, "heal": 130.0, "pain": 22.0},
	"deep": {"bleed": 7.0, "heal": 110.0, "pain": 25.0},
	"fracture": {"bleed": 0.0, "heal": 420.0, "pain": 40.0},
	"burn": {"bleed": 0.0, "heal": 110.0, "pain": 22.0},
	"bullet": {"bleed": 7.0, "heal": 110.0, "pain": 26.0},
	"glass": {"bleed": 2.5, "heal": 60.0, "pain": 10.0},
}

signal infection_started()

var rng: RandomNumberGenerator
## 0-100 overall health. Death at 0.
var health: float = 100.0
## part -> Array of wound dictionaries
var wounds: Dictionary = {}
## Systemic conditions
var zombie_infection: float = 0.0      # 0 none; >0 infected, grows to 1 (death)
var infected: bool = false
var food_poison: float = 0.0           # 0-1
var sickness: float = 0.0              # common cold 0-1
var painkiller: float = 0.0            # 0-1 remaining effect
var antibiotic_hours: float = 0.0
var healing_rate: float = 1.0          # trait multiplier
var wound_infection_mult: float = 1.0  # trait multiplier
var last_damage_cause: String = ""


func _init(r: RandomNumberGenerator = null) -> void:
	rng = r if r else RandomNumberGenerator.new()
	for p in PARTS:
		wounds[p] = []


func _wd(kind: String, key: String) -> float:
	return float(Data.bal("medical.%s.%s" % [kind, key], WOUND_DEFAULTS[kind][key]))


## Picks a body part for an incoming zombie attack.
func random_hit_part(from_behind: bool = false) -> String:
	var total := 0.0
	for p in PARTS:
		var wgt := float(HIT_WEIGHTS[p])
		if from_behind and (p == "neck" or p == "head" or p == "torso"):
			wgt *= 1.8
		total += wgt
	var roll := rng.randf() * total
	for p in PARTS:
		var wgt2 := float(HIT_WEIGHTS[p])
		if from_behind and (p == "neck" or p == "head" or p == "torso"):
			wgt2 *= 1.8
		roll -= wgt2
		if roll <= 0.0:
			return p
	return "torso"


## Adds a wound to [param part]. [param zombie_chance] is the chance this wound
## transmits the zombie infection. Returns the wound dictionary.
func inflict(part: String, kind: String, severity: float, damage: float, zombie_chance: float = 0.0) -> Dictionary:
	var sev := clampf(severity, 0.05, 1.0)
	var bleed := _wd(kind, "bleed") * (0.5 + sev)
	if part == "neck":
		bleed *= 2.0
	var w := {"type": kind, "sev": sev, "bleed": bleed, "bandage": 0, "band_age": 0.0, "disinf": false,
		"infect": 0.0, "splint": false, "suture": false, "heal": _wd(kind, "heal") * (0.6 + sev * 0.8),
		"embedded": kind == "glass" or kind == "bullet"}
	(wounds[part] as Array).append(w)
	health -= damage
	last_damage_cause = kind
	if zombie_chance > 0.0 and not infected and rng.randf() < zombie_chance:
		infected = true
		zombie_infection = 0.001
		infection_started.emit()
	return w


## Advances all conditions by [param dh] game hours. [param ctx] keys:
## hunger, thirst (0-100), body_temp (°C), wetness (0-100), sleeping (bool).
## Returns the dominant cause of damage this step ("" if none).
func update(dh: float, ctx: Dictionary) -> String:
	if dh <= 0.0:
		return ""
	var cause := ""
	var dmg := 0.0
	var bleeding := false
	for p in PARTS:
		var arr: Array = wounds[p]
		var i := arr.size() - 1
		while i >= 0:
			var w: Dictionary = arr[i]
			var b := float(w["bleed"])
			if b > 0.0:
				var eff := b * (0.08 if int(w["bandage"]) > 0 else 1.0)
				if bool(w["suture"]):
					eff = 0.0
				if eff > 0.01:
					bleeding = true
					dmg += eff * dh
					cause = "bleeding"
				# Bleeding naturally slows over time.
				w["bleed"] = maxf(0.0, b - dh * (0.15 if int(w["bandage"]) > 0 else 0.04))
			if int(w["bandage"]) > 0:
				w["band_age"] = float(w["band_age"]) + dh
				if float(w["band_age"]) > 20.0:
					w["bandage"] = 2
			# Wound infection risk.
			if not bool(w["disinf"]) and str(w["type"]) != "fracture":
				var risk := 0.0
				if int(w["bandage"]) == 0:
					risk = 0.006
				elif int(w["bandage"]) == 2:
					risk = 0.012
				if bool(w["embedded"]):
					risk += 0.01
				if rng.randf() < risk * dh * wound_infection_mult:
					w["infect"] = maxf(float(w["infect"]), 0.05)
			if float(w["infect"]) > 0.0:
				var growth := 0.01 if antibiotic_hours <= 0.0 else -0.08
				w["infect"] = clampf(float(w["infect"]) + growth * dh, 0.0, 1.0)
				if float(w["infect"]) > 0.5:
					dmg += 0.4 * dh
					if cause == "":
						cause = "wound_infection"
			# Healing.
			var rate := healing_rate * (2.0 if bool(ctx.get("sleeping", false)) else 1.0)
			if str(w["type"]) == "fracture" and not bool(w["splint"]):
				rate *= 0.25
			if str(w["type"]) == "deep" and not bool(w["suture"]):
				rate *= 0.4
			if bool(w["embedded"]):
				rate = 0.0
			if float(w["infect"]) > 0.2:
				rate *= 0.3
			if int(w["bandage"]) > 0 or float(w["bleed"]) <= 0.05:
				w["heal"] = float(w["heal"]) - dh * rate
			if float(w["heal"]) <= 0.0 and float(w["infect"]) <= 0.05:
				arr.remove_at(i)
			i -= 1
	painkiller = maxf(0.0, painkiller - dh / 6.0)
	antibiotic_hours = maxf(0.0, antibiotic_hours - dh)
	# Zombie infection: incubation then fatal decline.
	if infected:
		zombie_infection = minf(1.0, zombie_infection + dh / float(Data.bal("medical.zombie_infection_hours", 60.0)))
		if zombie_infection > 0.5:
			dmg += (zombie_infection - 0.5) * 6.0 * dh
			cause = "zombie_infection"
	if food_poison > 0.0:
		food_poison = maxf(0.0, food_poison - dh * 0.03)
		if food_poison > 0.4:
			dmg += food_poison * 1.5 * dh
			cause = "food_poisoning"
	# Common cold: caught when wet and chilled, fades otherwise.
	var chilled := float(ctx.get("wetness", 0.0)) > 50.0 and float(ctx.get("body_temp", 37.0)) < 36.6
	if chilled:
		sickness = minf(1.0, sickness + dh * float(Data.bal("medical.cold_catch_per_hour", 0.04)))
	elif sickness > 0.0:
		sickness = maxf(0.0, sickness - dh * 0.02)
	if sickness > 0.7:
		dmg += (sickness - 0.7) * 1.5 * dh
	var hunger := float(ctx.get("hunger", 0.0))
	var thirst := float(ctx.get("thirst", 0.0))
	var temp := float(ctx.get("body_temp", 37.0))
	if thirst >= 90.0:
		dmg += 2.0 * dh
		cause = "dehydration"
	if hunger >= 95.0:
		dmg += 1.0 * dh
		cause = "starvation"
	if temp < 35.0:
		dmg += (35.0 - temp) * 1.5 * dh
		cause = "hypothermia"
	elif temp > 39.5:
		dmg += (temp - 39.5) * 1.5 * dh
		cause = "hyperthermia"
	health -= dmg
	if dmg <= 0.001 and not bleeding and hunger < 70.0 and thirst < 70.0 and not infected:
		health = minf(100.0, health + 0.8 * dh * healing_rate * (2.0 if bool(ctx.get("sleeping", false)) else 1.0))
	if cause != "":
		last_damage_cause = cause
	return cause


func is_dead() -> bool:
	return health <= 0.0


## Total bleeding rate (health per hour) of unbandaged wounds.
func bleeding_rate() -> float:
	var r := 0.0
	for p in PARTS:
		for w in wounds[p]:
			if int(w["bandage"]) == 0 and not bool(w["suture"]):
				r += float(w["bleed"])
	return r


## Pain 0-100 after painkillers.
func pain() -> float:
	var total := 0.0
	for p in PARTS:
		for w in wounds[p]:
			var base := _wd(str(w["type"]), "pain") * (0.5 + float(w["sev"]))
			if str(w["type"]) == "fracture" and bool(w["splint"]):
				base *= 0.5
			total += base + float(w["infect"]) * 20.0
	return clampf(total * (1.0 - painkiller * 0.7), 0.0, 100.0)


## Pain coming from a group of parts (e.g. arms) 0-100.
func pain_in(parts: Array) -> float:
	var total := 0.0
	for p in parts:
		for w in wounds[p]:
			total += _wd(str(w["type"]), "pain") * (0.5 + float(w["sev"]))
	return clampf(total * (1.0 - painkiller * 0.7), 0.0, 100.0)


## Movement multiplier from leg/foot injuries.
func leg_factor() -> float:
	var f := 1.0
	for p in ["leg_l", "leg_r", "foot_l", "foot_r"]:
		for w in wounds[p]:
			match str(w["type"]):
				"fracture":
					f = minf(f, 0.75 if bool(w["splint"]) else 0.5)
				"deep", "bite", "bullet":
					f = minf(f, 0.8)
				"laceration", "glass", "burn":
					f = minf(f, 0.9)
	return f


## Attack/handling multiplier from arm/hand injuries.
func arm_factor() -> float:
	var f := 1.0
	for p in ["arm_l", "arm_r", "hand_l", "hand_r"]:
		for w in wounds[p]:
			match str(w["type"]):
				"fracture":
					f = minf(f, 0.7 if bool(w["splint"]) else 0.45)
				"deep", "bite", "bullet":
					f = minf(f, 0.8)
				"laceration", "glass", "burn":
					f = minf(f, 0.9)
	return f


func has_fracture() -> bool:
	for p in PARTS:
		for w in wounds[p]:
			if str(w["type"]) == "fracture":
				return true
	return false


func wound_count() -> int:
	var n := 0
	for p in PARTS:
		n += (wounds[p] as Array).size()
	return n


# --- Treatments (return true when applied) ---------------------------------

func _wound(part: String, index: int) -> Dictionary:
	var arr: Array = wounds.get(part, [])
	if index < 0 or index >= arr.size():
		return {}
	return arr[index]


## Kinds of dressing a wound can carry (shown on the HUD body):
## "gauze" (bandage roll, gauze, first-aid kit), "rag" (cloth strip) or
## "adhesive" (small adhesive strip, only on small wounds).
const DRESSINGS := ["gauze", "rag", "adhesive"]
## Wounds small enough for an adhesive strip.
const ADHESIVE_WOUNDS := ["scratch", "glass", "laceration"]
const ADHESIVE_MAX_SEV := 0.5


## True when an adhesive strip can cover wound [param w].
static func adhesive_fits(w: Dictionary) -> bool:
	return str(w.get("type", "")) in ADHESIVE_WOUNDS and float(w.get("sev", 1.0)) <= ADHESIVE_MAX_SEV


## Dresses a wound. [param kind] is one of [constant DRESSINGS].
func bandage(part: String, index: int, sterile: bool, kind: String = "gauze") -> bool:
	var w := _wound(part, index)
	if w.is_empty() or str(w["type"]) == "fracture":
		return false
	if kind == "adhesive" and not adhesive_fits(w):
		return false
	w["bandage"] = 1
	w["band_age"] = 0.0 if sterile else 8.0
	w["band_kind"] = kind if kind in DRESSINGS else "gauze"
	return true


## Cleans a wound. [param power] is the item's medical power: weak
## disinfectants (wild herbs) only lower the infection risk a little and do
## not count as a properly cleaned wound.
func disinfect(part: String, index: int, power: float = 1.0) -> bool:
	var w := _wound(part, index)
	if w.is_empty():
		return false
	if power >= 0.6:
		w["disinf"] = true
	w["infect"] = maxf(0.0, float(w["infect"]) - 0.5 * clampf(power, 0.0, 1.0))
	return true


func splint(part: String, index: int) -> bool:
	var w := _wound(part, index)
	if w.is_empty() or str(w["type"]) != "fracture" or bool(w["splint"]):
		return false
	w["splint"] = true
	return true


func suture(part: String, index: int) -> bool:
	var w := _wound(part, index)
	if w.is_empty() or not (str(w["type"]) in ["deep", "laceration", "bite", "bullet"]) or bool(w["suture"]):
		return false
	w["suture"] = true
	w["bleed"] = 0.0
	return true


func remove_embedded(part: String, index: int) -> bool:
	var w := _wound(part, index)
	if w.is_empty() or not bool(w["embedded"]):
		return false
	w["embedded"] = false
	w["bleed"] = float(w["bleed"]) + 0.5
	return true


func take_painkiller(power: float = 1.0) -> void:
	painkiller = clampf(painkiller + power, 0.0, 1.0)


func take_antibiotic(hours: float = 12.0) -> void:
	antibiotic_hours = maxf(antibiotic_hours, hours)


## Back to full health for a respawn: no wounds, infections or illness.
## Trait multipliers (healing, wound infection) are kept.
func reset() -> void:
	health = 100.0
	for p in PARTS:
		wounds[p] = []
	zombie_infection = 0.0
	infected = false
	food_poison = 0.0
	sickness = 0.0
	painkiller = 0.0
	antibiotic_hours = 0.0
	last_damage_cause = ""


func to_dict() -> Dictionary:
	return {"health": health, "wounds": wounds, "zinf": zombie_infection, "infected": infected,
		"food_poison": food_poison, "sickness": sickness, "painkiller": painkiller,
		"antibiotic": antibiotic_hours, "heal_rate": healing_rate, "winf": wound_infection_mult,
		"cause": last_damage_cause}


func from_dict(d: Dictionary) -> void:
	health = float(d.get("health", 100.0))
	wounds = d.get("wounds", wounds)
	for p in PARTS:
		if not wounds.has(p):
			wounds[p] = []
	zombie_infection = float(d.get("zinf", 0.0))
	infected = bool(d.get("infected", false))
	food_poison = float(d.get("food_poison", 0.0))
	sickness = float(d.get("sickness", 0.0))
	painkiller = float(d.get("painkiller", 0.0))
	antibiotic_hours = float(d.get("antibiotic", 0.0))
	healing_rate = float(d.get("heal_rate", 1.0))
	wound_infection_mult = float(d.get("winf", 1.0))
	last_damage_cause = str(d.get("cause", ""))
