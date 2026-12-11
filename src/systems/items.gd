class_name Items
extends RefCounted
## Helpers for item instances. An item instance is a plain Dictionary so it
## serialises trivially:
## {"id", "n" count, "c" condition 0-1, "age" hours, "ts" last-aged time,
##  "u" uses left, "ammo", "fl" litres, "ft" fluid type, "key", "mem", "inv"}.
##
## Usage:
## [codeblock]
## var beans := Items.make("canned_beans", 2)
## Items.weight(beans)
## Items.freshness(beans)   # "fresh" | "stale" | "rotten" | "none"
## [/codeblock]


## Creates a new instance of [param id] with sensible defaults from its definition.
static func make(id: String, n: int = 1, now: float = 0.0) -> Dictionary:
	var def := Data.item(id)
	var it := {"id": id, "n": maxi(n, 1), "c": 1.0}
	if def.has("food"):
		it["age"] = 0.0
		it["ts"] = now
		var uses := int(def["food"].get("uses", 1))
		if uses > 1:
			it["u"] = uses
	if def.has("drink"):
		var du := int(def["drink"].get("uses", 1))
		if du > 1:
			it["u"] = du
	if def.has("medical"):
		var mu := int(def["medical"].get("uses", 1))
		if mu > 1:
			it["u"] = mu
	if def.has("firearm"):
		it["ammo"] = 0
	if def.has("fluid_container"):
		var fc: Dictionary = def["fluid_container"]
		var kind := str(fc.get("default", "empty"))
		it["ft"] = kind
		it["fl"] = 0.0 if kind == "empty" else float(fc.get("capacity", 1.0))
	if def.has("fuel"):
		it["fl"] = float(def["fuel"].get("liters", 10.0))
		it["ft"] = "gasoline"
	if def.has("bag"):
		it["inv"] = []
	if def.has("electronics") and int(def.get("stack", 1)) <= 1:
		# Devices carry a charge; spare batteries (which stack) do not.
		it["bat"] = float(def["electronics"].get("battery_hours", 8.0))
	return it


## Largest stack of [param id]. Containers only stack while empty (see
## [method can_stack]); devices with a charge have a stack of 1.
static func stack_max(id: String) -> int:
	return maxi(1, int(Data.item(id).get("stack", 1)))


## Uses of a full [param id] (1 for single-use items).
static func full_uses(id: String) -> int:
	var def := Data.item(id)
	for k in ["food", "drink", "medical"]:
		if def.has(k) and int(def[k].get("uses", 1)) > 1:
			return int(def[k]["uses"])
	return 1


## True when [param it] is untouched: all its uses left and, for a filled
## container, filled to the top. Recipes, trades and missions only count
## whole items.
static func is_whole(it: Dictionary) -> bool:
	var id := str(it.get("id", ""))
	if bool(it.get("half", false)) or (it.has("u") and int(it["u"]) < full_uses(id)):
		return false
	var def := Data.item(id)
	if it.has("fl") and str(it.get("ft", "empty")) != "empty":
		var cap := float(def.get("fluid_container", {}).get("capacity", def.get("fuel", {}).get("liters", 0.0)))
		if cap > 0.0 and float(it["fl"]) < cap - 0.001:
			return false
	return true


## Weight of the whole stack in kg (fluids count 1 kg/litre, bags include contents).
static func weight(it: Dictionary) -> float:
	var def := Data.item(str(it.get("id", "")))
	var w := float(def.get("weight", 0.1)) * int(it.get("n", 1))
	if it.has("u") and def.has("food"):
		var full := maxi(1, int(def["food"].get("uses", 1)))
		w *= clampf(float(it["u"]) / full, 0.2, 1.0)
	if bool(it.get("half", false)):
		w *= 0.5
	if it.has("fl"):
		w += float(it["fl"]) * int(it.get("n", 1))
	if it.has("inv"):
		var inner := 0.0
		for sub in it["inv"]:
			inner += weight(sub)
		var red := float(def.get("bag", {}).get("reduction", 0.0))
		w += inner * (1.0 - red)
	return w


## True if [param a] and [param b] can merge into one stack.
static func can_stack(a: Dictionary, b: Dictionary) -> bool:
	if a.get("id") != b.get("id"):
		return false
	if stack_max(str(a["id"])) <= 1:
		return false
	# Unopened multi-use items stack; opened ones keep their own count.
	var full := full_uses(str(a["id"]))
	if int(a.get("u", full)) != full or int(b.get("u", full)) != full:
		return false
	# Containers stack only while empty: a filled one keeps its own level.
	if float(a.get("fl", 0.0)) > 0.0 or float(b.get("fl", 0.0)) > 0.0:
		return false
	if str(a.get("ft", "empty")) != str(b.get("ft", "empty")):
		return false
	for k in ["ammo", "key", "mem", "inv", "half", "look"]:
		if a.has(k) or b.has(k):
			return false
	if absf(float(a.get("c", 1.0)) - float(b.get("c", 1.0))) > 0.001:
		return false
	return true


## Ages a perishable item to [param now]. [param cold_hours] of the elapsed
## time were spent refrigerated (aging at a quarter speed).
static func age_to(it: Dictionary, now: float, cold_hours: float = 0.0) -> void:
	if not it.has("age"):
		return
	var ts := float(it.get("ts", now))
	var dt := maxf(0.0, now - ts)
	var cold := clampf(cold_hours, 0.0, dt)
	it["age"] = float(it["age"]) + (dt - cold) + cold * 0.25
	it["ts"] = now


## "none" (never spoils), "fresh", "stale" or "rotten".
static func freshness(it: Dictionary) -> String:
	var food: Dictionary = Data.item(str(it.get("id", ""))).get("food", {})
	var spoil := float(food.get("spoil_hours", 0.0))
	if spoil <= 0.0 or not it.has("age"):
		return "none"
	var age := float(it["age"])
	if age < spoil:
		return "fresh"
	if age < float(food.get("rot_hours", spoil * 2.0)):
		return "stale"
	return "rotten"


## Display name including count/condition/freshness hints.
static func label(it: Dictionary) -> String:
	var s := Wardrobe.look_name(it)
	if s == "":
		s = Data.item_name(str(it.get("id", "")))
	var n := int(it.get("n", 1))
	if n > 1:
		s += " (%d)" % n
	var fr := freshness(it)
	if fr == "stale":
		s += " · " + Data.t("item.stale")
	elif fr == "rotten":
		s += " · " + Data.t("item.rotten")
	if it.has("fl") and it.has("ft"):
		if str(it["ft"]) == "empty" or float(it["fl"]) <= 0.001:
			s += " · " + Data.t("item.empty")
		else:
			s += " · %.1f L %s" % [float(it["fl"]), Data.t("fluid." + str(it["ft"]))]
	if it.has("ammo"):
		s += " [%d]" % int(it["ammo"])
	return s


## Category string from the definition.
static func category(it: Dictionary) -> String:
	return str(Data.item(str(it.get("id", ""))).get("category", "misc"))


## Equipment slot for wearable/holdable items ("" when not equippable).
static func wear_slot(id: String) -> String:
	var def := Data.item(id)
	if def.has("clothing"):
		return str(def["clothing"].get("slot", ""))
	if def.has("bag"):
		# Hand bags (duffel, sack, toolbox...) are carried in the off hand.
		return "back" if str(def["bag"].get("slot", "back")) == "back" else "secondary"
	return ""
