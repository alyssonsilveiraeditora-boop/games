class_name Trade
extends RefCounted
## Bartering with the safe-zone survivors. Pure functions over item
## instances; numbers come from the "trade" block of assets/data/npcs.json.
##
## A trade is two lists of lines, [code]{"it": item instance, "n": units}[/code]:
## what the player gives and what they take. Survivors pay
## [code]buy_rate[/code] of the price for what they receive and charge the
## full price for what they hand over; the swap goes through when the first
## total covers the second.
## [codeblock]
## var give := [{"it": my_knife, "n": 1}]
## var take := [{"it": their_beans, "n": 2}]
## if Trade.is_fair(give, take):
##     var got := Trade.swap(give, my_items, take, their_items)
## [/codeblock]


static func _cfg() -> Dictionary:
	return Data.npcs.get("trade", {})


## Price of one unit of item [param id]: its value tier's price divided by
## how many units that price buys (ammo, nails...).
static func unit_price(id: String) -> float:
	var def := Data.item(id)
	var tiers: Array = _cfg().get("tier_price", [0, 3, 8, 20, 50, 120])
	var v := clampi(int(def.get("value", 1)), 0, tiers.size() - 1)
	var by_cat: Dictionary = _cfg().get("bundle_by_category", {})
	var by_item: Dictionary = _cfg().get("bundle_by_item", {})
	var bundle := float(by_item.get(id, by_cat.get(str(def.get("category", "")), 1)))
	return float(tiers[v]) / maxf(bundle, 1.0)


## Worth of [param n] units of instance [param it], after wear and spoilage.
## How much of [param it] is left (0-1): uses left, half eaten, or how full a
## container of water or fuel is. Empty containers count as whole.
static func fill_fraction(it: Dictionary) -> float:
	var id := str(it.get("id", ""))
	var f := 1.0
	if it.has("u"):
		f *= clampf(float(it["u"]) / float(Items.full_uses(id)), 0.0, 1.0)
	if bool(it.get("half", false)):
		f *= 0.5
	var def := Data.item(id)
	if it.has("fl") and str(it.get("ft", "empty")) != "empty":
		var cap := float(def.get("fluid_container", {}).get("capacity", def.get("fuel", {}).get("liters", 0.0)))
		if cap > 0.0:
			f *= clampf(float(it["fl"]) / cap, 0.0, 1.0)
	return f


static func item_value(it: Dictionary, n: int) -> float:
	var f := 1.0
	match Items.freshness(it):
		"stale":
			f = float(_cfg().get("stale_factor", 0.5))
		"rotten":
			return 0.0
	var c := clampf(float(it.get("c", 1.0)), 0.0, 1.0)
	f *= 1.0 - float(_cfg().get("wear_loss", 0.7)) * (1.0 - c)
	f *= fill_fraction(it)
	return unit_price(str(it.get("id", ""))) * n * f


## True when a survivor would take [param it] in a trade: not a memory or
## a key, worth something, and not a bag with things still inside.
static func tradable(it: Dictionary) -> bool:
	var cat := Items.category(it)
	if cat in (_cfg().get("no_trade_categories", []) as Array):
		return false
	if it.has("inv") and not (it["inv"] as Array).is_empty():
		return false
	return item_value(it, 1) > 0.0


static func _sum(lines: Array) -> float:
	var t := 0.0
	for l: Dictionary in lines:
		t += item_value(l["it"], int(l["n"]))
	return t


## What a survivor pays for the lines the player gives (rounded down).
static func give_total(lines: Array) -> int:
	return int(floor(_sum(lines) * float(_cfg().get("buy_rate", 0.6)) + 0.0001))


## What the lines the player takes cost (rounded up).
static func take_total(lines: Array) -> int:
	return int(ceil(_sum(lines) - 0.0001))


## True when [param give] covers [param take] and something changes hands.
static func is_fair(give: Array, take: Array) -> bool:
	if give.is_empty() and take.is_empty():
		return false
	return give_total(give) >= take_total(take)


## Removes [param n] units of instance [param it] from [param list] and
## returns them as their own instance (the instance itself when all go).
static func take_units(list: Array, it: Dictionary, n: int) -> Dictionary:
	var have := int(it.get("n", 1))
	if n >= have:
		for i in list.size():
			if is_same(list[i], it):
				list.remove_at(i)
				break
		return it
	it["n"] = have - n
	var part := it.duplicate(true)
	part["n"] = n
	return part


## Carries out a trade: the take lines leave [param theirs] and are
## returned; the give lines leave [param mine] and stack into [param theirs].
static func swap(give: Array, mine: Array, take: Array, theirs: Array) -> Array:
	var got: Array = []
	for l: Dictionary in take:
		got.append(take_units(theirs, l["it"], int(l["n"])))
	var stock := Inventory.new(theirs, 1.0e9)
	for l: Dictionary in give:
		stock.add(take_units(mine, l["it"], int(l["n"])))
	return got
