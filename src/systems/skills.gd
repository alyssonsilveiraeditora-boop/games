class_name Skills
extends RefCounted
## Practice-based skill progression (levels 0-10). XP is earned by doing
## things (swinging an axe trains melee, bandaging trains medicine, ...), never
## by a kill counter. Profession/trait multipliers and skill books speed it up.
##
## Usage:
## [codeblock]
## var sk := Skills.new()
## sk.add_xp("carpentry", 12.0)
## sk.level("carpentry")
## [/codeblock]

const IDS := ["carpentry", "mechanics", "medicine", "farming", "cooking", "electrical",
	"stealth", "sprinting", "strength", "aiming", "melee", "fishing", "construction", "survival"]
const MAX_LEVEL := 10

## skill -> {"lvl": int, "xp": float}
var data: Dictionary = {}
## skill -> permanent multiplier (profession, traits)
var mult: Dictionary = {}
## skill -> {"mult": float, "max_level": int} from books read
var book_boost: Dictionary = {}
var global_mult: float = 1.0


func _init() -> void:
	for s in IDS:
		data[s] = {"lvl": 0, "xp": 0.0}


## XP required to go from [param lvl] to lvl + 1.
static func xp_to_next(lvl: int) -> float:
	return 50.0 * float((lvl + 1) * (lvl + 2)) / 2.0


func level(skill: String) -> int:
	return int(data.get(skill, {"lvl": 0})["lvl"])


func set_level(skill: String, lvl: int) -> void:
	data[skill] = {"lvl": clampi(lvl, 0, MAX_LEVEL), "xp": 0.0}


## Progress towards the next level, 0-1.
func progress(skill: String) -> float:
	var d: Dictionary = data[skill]
	if int(d["lvl"]) >= MAX_LEVEL:
		return 1.0
	return clampf(float(d["xp"]) / xp_to_next(int(d["lvl"])), 0.0, 1.0)


## Effective multiplier for [param skill] at its current level.
func xp_multiplier(skill: String) -> float:
	var m := global_mult * float(mult.get(skill, 1.0))
	var b: Dictionary = book_boost.get(skill, {})
	if not b.is_empty() and level(skill) < int(b.get("max_level", 0)):
		m *= float(b.get("mult", 1.0))
	return m


## Adds practice XP. Returns the number of levels gained.
func add_xp(skill: String, amount: float) -> int:
	if not data.has(skill) or amount <= 0.0:
		return 0
	var d: Dictionary = data[skill]
	if int(d["lvl"]) >= MAX_LEVEL:
		return 0
	d["xp"] = float(d["xp"]) + amount * xp_multiplier(skill)
	var gained := 0
	while int(d["lvl"]) < MAX_LEVEL and float(d["xp"]) >= xp_to_next(int(d["lvl"])):
		d["xp"] = float(d["xp"]) - xp_to_next(int(d["lvl"]))
		d["lvl"] = int(d["lvl"]) + 1
		gained += 1
	if int(d["lvl"]) >= MAX_LEVEL:
		d["xp"] = 0.0
	return gained


## Applies a skill book: multiplies XP until the skill reaches the book's level cap.
func read_book(skill: String, book_mult: float, max_level: int) -> void:
	var cur: Dictionary = book_boost.get(skill, {})
	if cur.is_empty() or int(cur.get("max_level", 0)) < max_level or float(cur.get("mult", 1.0)) < book_mult:
		book_boost[skill] = {"mult": book_mult, "max_level": max_level}


## Sum of levels (shown on the death screen).
func total_levels() -> int:
	var t := 0
	for s in IDS:
		t += level(s)
	return t


func to_dict() -> Dictionary:
	return {"data": data, "mult": mult, "book": book_boost, "global": global_mult}


func from_dict(d: Dictionary) -> void:
	data = d.get("data", data)
	mult = d.get("mult", {})
	book_boost = d.get("book", {})
	global_mult = float(d.get("global", 1.0))
	for s in IDS:
		if not data.has(s):
			data[s] = {"lvl": 0, "xp": 0.0}
