class_name Survivor
extends RefCounted
## Data model of the player character: profile (name, appearance, profession,
## traits), needs, body, skills, inventory, equipment and hotbar. Pure data +
## rules, no nodes — fully serialisable and unit-testable.
##
## Usage:
## [codeblock]
## var s := Survivor.new(rng)
## s.create({"name": "Ana", "profession": "doctor", "traits": ["athletic"]})
## s.main.add(Items.make("bandage", 2))
## s.equip_item(bat_item)
## [/codeblock]

const EQUIP_SLOTS := ["primary", "secondary", "back", "head", "torso", "torso_outer", "legs", "feet", "hands",
	"eyes", "face", "ears", "neck", "necklace", "vest", "belt"]

var rng: RandomNumberGenerator
var profile: Dictionary = {"name": "", "profession": "unemployed", "traits": [], "appearance": {}}
var survival := Survival.new()
var body: BodyHealth
var skills := Skills.new()
var main := Inventory.new([], 20.0)
## slot -> item dictionary (empty dictionary when free)
var equip: Dictionary = {}
## 9 hotbar entries: item ids or "".
var hotbar: Array = ["", "", "", "", "", "", "", "", ""]
## Merged trait/profession effects (see traits.json effect keys).
var effects: Dictionary = {}
var known_recipes: Array = []
## Recipe or buildable shown as a goal on the HUD: "r:<recipe id>", "b:<buildable id>" or "".
var pinned := ""
## True once the town map has been read: military sites show on the map.
var knows_map := false
## Map marks made with a pen: [[x, y], ...] in world tiles.
var marks: Array = []
## Respawn point: the last bed slept in, {"x", "y", "type", "map": [x, y]}
## ({} = the world spawn). Tiles may be on another level (pocket tiles).
var spawn_bed: Dictionary = {}
## Where the inventory was left at the last death ("drop" death mode):
## {"x", "y", "map": [x, y]}, {} when there is nothing to collect.
var death_spot: Dictionary = {}
## Run statistics for the end screen.
var stats: Dictionary = {"kills": 0, "distance": 0.0, "built": 0, "crafted": 0, "memories": 0,
	"items_looted": 0, "shots": 0, "hours_slept": 0.0}


func _init(r: RandomNumberGenerator = null) -> void:
	rng = r if r else RandomNumberGenerator.new()
	body = BodyHealth.new(rng)
	for s in EQUIP_SLOTS:
		equip[s] = {}


## Builds a fresh character from creation options:
## {name, profession, traits: [ids], appearance: {...}}.
func create(opts: Dictionary) -> void:
	profile = {
		"name": str(opts.get("name", "Sobrevivente")),
		"profession": str(opts.get("profession", "unemployed")),
		"traits": opts.get("traits", []),
		"appearance": opts.get("appearance", Appearance.to_save(Appearance.default_survivor())),
	}
	effects = {}
	var prof: Dictionary = Data.professions_by_id.get(profile["profession"], {})
	for sk in prof.get("skills", {}).keys():
		skills.set_level(sk, int(prof["skills"][sk]))
	for sk in prof.get("xp_mult", {}).keys():
		skills.mult[sk] = float(prof["xp_mult"][sk])
	var all_traits: Array = (profile["traits"] as Array).duplicate()
	for t in prof.get("traits", []):
		if not t in all_traits:
			all_traits.append(t)
	profile["traits"] = all_traits
	for tid in all_traits:
		var t: Dictionary = Data.traits_by_id.get(tid, {})
		for k in t.get("effects", {}).keys():
			var v := float(t["effects"][k])
			if k == "carry_capacity":
				effects[k] = float(effects.get(k, 0.0)) + v
			else:
				effects[k] = float(effects.get(k, 1.0)) * v
	_apply_effects()
	# Starting kit: profession items + basic clothes.
	for id in prof.get("items", []):
		if Data.items.has(id):
			main.add(Items.make(id))
	_equip_starting_clothes()
	for id in ["water_bottle", "chips"]:
		if Data.items.has(id):
			main.add(Items.make(id))


## Equips the clothes of the creation look: each garment is its wardrobe
## item (stats) carrying the chosen look. Protective pieces (bite protection
## of at least "creation.protective_bite") start worn
## ("creation.protective_condition"), so the look is free but armour is not.
func _equip_starting_clothes() -> void:
	var wear: Dictionary = Appearance.from_save(profile.get("appearance", {})).get("wear", {})
	var any := false
	for slot in Wardrobe.GARMENT_SLOTS:
		if not wear.has(slot):
			continue
		var e: Dictionary = wear[slot]
		var item_id := str(Wardrobe.def(str(e.get("g", ""))).get("item", ""))
		if not Data.items.has(item_id):
			continue
		var it := Items.make(item_id)
		it["look"] = e.duplicate(true)
		var c: Dictionary = Data.item(item_id).get("clothing", {})
		if float(c.get("bite", 0.0)) >= float(Data.bal("creation.protective_bite", 0.15)):
			it["c"] = float(Data.bal("creation.protective_condition", 0.35))
		equip_item(it)
		any = true
	if not any:
		for id in ["tshirt", "jeans", "sneakers"]:
			if Data.items.has(id):
				equip_item(Items.make(id))


## Pushes trait effects into the survival, body and skill multipliers. On a
## load [param with_xp] is false: the saved skills already hold the XP
## multipliers (traits, profession and game mode), and applying them again
## would compound them.
func _apply_effects(with_xp: bool = true) -> void:
	var rate_keys := ["hunger_rate", "thirst_rate", "fatigue_rate", "endurance_regen", "endurance_cost",
		"panic_rate", "stress_rate", "boredom_rate", "sleep_need", "cold_resist", "heat_resist", "weight_gain"]
	for k in rate_keys:
		if effects.has(k):
			survival.rates[k] = effects[k]
	body.healing_rate = float(effects.get("healing_rate", 1.0))
	body.wound_infection_mult = float(effects.get("wound_infection", 1.0))
	if not with_xp:
		return
	skills.global_mult = float(effects.get("xp_all", 1.0))
	for sk in Skills.IDS:
		if effects.has("xp_" + sk):
			skills.mult[sk] = float(skills.mult.get(sk, 1.0)) * float(effects["xp_" + sk])


## Trait effect multiplier (1.0 when absent).
func fx(key: String) -> float:
	return float(effects.get(key, 1.0))


# --- Carrying --------------------------------------------------------------

## Comfortable carry limit in kg.
func carry_limit() -> float:
	return 12.0 + skills.level("strength") * 1.5 + float(effects.get("carry_capacity", 0.0))


## Equipped bag inventory or null.
## The bag item in use ({} when none), see [method bag].
func bag_item() -> Dictionary:
	var b: Dictionary = equip["back"]
	if b.has("inv"):
		return b
	for slot in ["secondary", "primary"]:
		var h: Dictionary = equip[slot]
		if h.has("inv"):
			return h
	return {}


## The bag in use: the one on the back, or else a hand bag held in either
## hand. Its contents count as carried.
func bag() -> Inventory:
	var b := bag_item()
	if b.is_empty():
		return null
	var cap := float(Data.item(str(b["id"])).get("bag", {}).get("capacity", 10.0))
	return Inventory.new(b["inv"], cap)


## All inventories the player can use directly (main, then bag).
func inventories() -> Array:
	var out: Array = [main]
	var b := bag()
	if b:
		out.append(b)
	return out


func carried_weight() -> float:
	var w := main.total_weight()
	var b: Dictionary = equip["back"]
	if not b.is_empty():
		w += Items.weight(b)
	for s in EQUIP_SLOTS:
		if s == "back":
			continue
		var it: Dictionary = equip[s]
		if not it.is_empty():
			w += Items.weight(it) * (0.5 if Items.wear_slot(str(it["id"])) != "" else 1.0)
	return w


## Carried weight / carry limit (>1 means encumbered).
func encumbrance() -> float:
	return carried_weight() / maxf(carry_limit(), 1.0)


# --- Items -----------------------------------------------------------------

## Finds a usable item with [param tag] in inventories or hands.
func find_tag(tag: String) -> Dictionary:
	for slot in ["primary", "secondary"]:
		var it: Dictionary = equip[slot]
		if not it.is_empty() and Data.item_has_tag(str(it["id"]), tag):
			return it
	for inv in inventories():
		var f: Dictionary = (inv as Inventory).find_tag(tag)
		if not f.is_empty():
			return f
	return {}


func has_tag(tag: String) -> bool:
	return not find_tag(tag).is_empty()


## Units of [param id] carried; [param whole_only] skips partly used ones.
func count_item(id: String, whole_only: bool = false) -> int:
	var n := 0
	for inv in inventories():
		n += (inv as Inventory).count_of(id, whole_only)
	return n


func count_tag(tag: String) -> int:
	var n := 0
	for inv in inventories():
		n += (inv as Inventory).count_tag(tag)
	return n


## Consumes [param count] of [param id] across inventories. Returns removed count.
func consume(id: String, count: int, whole_only: bool = false) -> int:
	var left := count
	for inv in inventories():
		left -= (inv as Inventory).take(id, left, whole_only)
		if left <= 0:
			break
	return count - left


func consume_tag(tag: String, count: int) -> int:
	var left := count
	for inv in inventories():
		left -= (inv as Inventory).take_tag(tag, left)
		if left <= 0:
			break
	return count - left


## Removes an exact item instance from wherever it is (inventories or equipment).
## True while [param it] (this very instance) is worn, held or carried in
## the main inventory or the bag.
func holds(it: Dictionary) -> bool:
	for s in EQUIP_SLOTS:
		if is_same(equip[s], it):
			return true
	for inv in inventories():
		for other in (inv as Inventory).items:
			if is_same(other, it):
				return true
	return false


## The inventory (main or bag) that holds [param it], or null.
func inventory_of(it: Dictionary) -> Inventory:
	for inv in inventories():
		for other in (inv as Inventory).items:
			if is_same(other, it):
				return inv
	return null


func remove_instance(it: Dictionary) -> bool:
	for s in EQUIP_SLOTS:
		if is_same(equip[s], it):
			equip[s] = {}
			return true
	for inv in inventories():
		if (inv as Inventory).remove(it):
			return true
	return false


## Picks up an item into the main inventory or bag. Returns false if too heavy.
func give(it: Dictionary) -> bool:
	var w := Items.weight(it)
	if main.total_weight() + w <= carry_limit() * 1.5:
		main.add(it)
		return true
	var b := bag()
	if b and b.can_fit(it):
		b.add(it)
		return true
	return false


# --- Equipment -------------------------------------------------------------

## Equips an item (removing it from inventories first). Previously equipped
## item in that slot goes back to the main inventory.
func equip_item(it: Dictionary, slot: String = "") -> bool:
	var id := str(it.get("id", ""))
	var def := Data.item(id)
	if def.is_empty():
		return false
	if slot == "":
		slot = Items.wear_slot(id)
		if slot == "":
			slot = "primary"
	remove_instance(it)
	var prev: Dictionary = equip[slot]
	if not prev.is_empty():
		main.add(prev)
	equip[slot] = it
	var two_handed := bool(def.get("melee", def.get("firearm", {})).get("two_handed", false))
	if slot == "primary" and two_handed and not (equip["secondary"] as Dictionary).is_empty():
		main.add(equip["secondary"])
		equip["secondary"] = {}
	return true


func unequip(slot: String) -> void:
	var it: Dictionary = equip.get(slot, {})
	if it.is_empty():
		return
	equip[slot] = {}
	main.add(it)


## Definition block of the weapon in the primary hand ({} when bare-handed).
func weapon_def() -> Dictionary:
	var it: Dictionary = equip["primary"]
	if it.is_empty():
		return {}
	return Data.item(str(it["id"]))


func is_firearm_equipped() -> bool:
	return weapon_def().has("firearm")


## True when the equipped firearm fires while the trigger is held
## (items.json firearm.auto).
func is_automatic_equipped() -> bool:
	return bool(weapon_def().get("firearm", {}).get("auto", false))


## Total insulation 0-1 from clothing.
func insulation() -> float:
	var t := 0.0
	for s in ["head", "torso", "torso_outer", "legs", "feet", "hands", "face", "neck", "vest"]:
		var it: Dictionary = equip[s]
		if not it.is_empty():
			t += float(Data.item(str(it["id"])).get("clothing", {}).get("insulation", 0.0))
	return clampf(t, 0.0, 1.0)


## Chance (0-1) clothing stops a wound of [param kind] ("bite"/"scratch") on [param part].
func protection(part: String, kind: String) -> float:
	var best := 0.0
	for s in BodyHealth.SLOT_COVERS.keys():
		if not part in BodyHealth.SLOT_COVERS[s]:
			continue
		var it: Dictionary = equip.get(s, {})
		if it.is_empty():
			continue
		var c: Dictionary = Data.item(str(it["id"])).get("clothing", {})
		var key := "bite" if kind == "bite" else "scratch"
		best = maxf(best, float(c.get(key, 0.0)) * float(it.get("c", 1.0)))
	return best


## Appearance for the sprite, with equipped clothes tinting the palette.
func sprite_appearance() -> Dictionary:
	var a := Appearance.from_save(profile.get("appearance", {}))
	if a.is_empty() or not a.has("wear"):
		a = Appearance.default_survivor()
	var wear: Dictionary = (a["wear"] as Dictionary).duplicate(true)
	# What is equipped decides the clothes; the profile's look decides how a
	# piece of clothing from the creation screen looks (its "look").
	for slot in Wardrobe.GARMENT_SLOTS:
		wear.erase(slot)
	for slot in Wardrobe.ITEM_SLOTS:
		var it: Dictionary = equip.get(slot, {})
		var look := Wardrobe.item_look(it, slot)
		if look.is_empty():
			continue
		wear[str(look["slot"])] = look["e"]
	a["wear"] = wear
	a["backpack"] = not (equip["back"] as Dictionary).is_empty()
	a["gore"] = clampf(survival.hygiene / 140.0, 0.0, 0.6)
	return a


func to_dict() -> Dictionary:
	return {"profile": profile, "survival": survival.to_dict(), "body": body.to_dict(),
		"skills": skills.to_dict(), "main": main.items, "equip": equip, "hotbar": hotbar,
		"effects": effects, "recipes": known_recipes, "stats": stats, "pinned": pinned,
		"knows_map": knows_map, "marks": marks, "spawn_bed": spawn_bed, "death_spot": death_spot}


func from_dict(d: Dictionary) -> void:
	profile = d.get("profile", profile)
	survival.from_dict(d.get("survival", {}))
	body.from_dict(d.get("body", {}))
	skills.from_dict(d.get("skills", {}))
	main = Inventory.new(d.get("main", []), 20.0)
	main.split_oversized()
	equip = d.get("equip", equip)
	for s in EQUIP_SLOTS:
		if not equip.has(s):
			equip[s] = {}
	hotbar = d.get("hotbar", hotbar)
	effects = d.get("effects", {})
	known_recipes = d.get("recipes", [])
	stats = d.get("stats", stats)
	pinned = str(d.get("pinned", ""))
	knows_map = bool(d.get("knows_map", false))
	marks = d.get("marks", [])
	spawn_bed = d.get("spawn_bed", {})
	death_spot = d.get("death_spot", {})
	_apply_effects(false)
