class_name Catalog
extends RefCounted
## Item catalog: every item in the game, how to get it and what it is for.
##
## Everything is worked out from the game data: recipes and buildables
## (outputs, inputs, tools), loot tables (grouped into readable places by
## assets/data/catalog.json), seeds and crops, and guns and their ammo. What
## the game gives out in code (felling trees, mining, fishing, traps) is listed
## in catalog.json as "methods". Pure lookups over Data, no game state.
##
## Source entries: {"kind": "recipe"|"place"|"method"|"harvest"|"harvest_seed", "id": String}
## (places also carry "chance" 0..1 and "rarity").
## Use entries: {"kind": "input"|"tool"|"build_input"|"build_tool"|"plant"|"ammo_for"|"fires"|"tag", "id": String}.

## Display order of item categories; any category not listed goes last.
const CATEGORY_ORDER := ["food", "drink", "medical", "melee", "firearm", "ammo", "tool", "material",
	"clothing", "bag", "fluid_container", "electronics", "fuel", "seed", "book", "misc", "memory", "key"]

const _ACCENTS := {"á": "a", "à": "a", "â": "a", "ã": "a", "ä": "a", "é": "e", "è": "e", "ê": "e", "ë": "e",
	"í": "i", "ì": "i", "î": "i", "ï": "i", "ó": "o", "ò": "o", "ô": "o", "õ": "o", "ö": "o",
	"ú": "u", "ù": "u", "û": "u", "ü": "u", "ç": "c", "ñ": "n"}


## Lower case without accents, for searching ("Feijão" -> "feijao").
static func normalize(text: String) -> String:
	var low := text.to_lower()
	var out := ""
	for ch in low:
		out += str(_ACCENTS.get(ch, ch))
	return out


## Item categories present in the data, in display order.
static func categories() -> Array[String]:
	var present := {}
	for it: Dictionary in Data.items.values():
		if it.get("story", false):
			continue
		present[str(it.get("category", "misc"))] = true
	var out: Array[String] = []
	for c: String in CATEGORY_ORDER:
		if present.has(c):
			out.append(c)
	var rest: Array = present.keys().filter(func(c: Variant) -> bool: return not (str(c) in CATEGORY_ORDER))
	rest.sort()
	for c: Variant in rest:
		out.append(str(c))
	return out


## Item ids whose name contains every word of [param query] (case and accents
## ignored), optionally only of [param category]. Sorted by name.
static func search(query: String, category: String = "") -> Array[String]:
	var words := normalize(query).split(" ", false)
	var found: Array = []
	for id: String in Data.items.keys():
		var it: Dictionary = Data.items[id]
		if it.has("retired") or it.get("story", false):
			continue
		if category != "" and str(it.get("category", "")) != category:
			continue
		var name := normalize(Data.item_name(id))
		var ok := true
		for w in words:
			if not name.contains(w):
				ok = false
				break
		if ok:
			found.append([name, id])
	found.sort_custom(func(a: Array, b: Array) -> bool: return str(a[0]) < str(b[0]))
	var out: Array[String] = []
	for e: Array in found:
		out.append(str(e[1]))
	return out


## Chance (0..1) that one container rolled from [param table] holds at least
## one [param id], following LootSystem.roll_table: a whole number of rolls
## between rolls[0] and rolls[1], each picking one entry by weight.
static func chance_in(table: Dictionary, id: String) -> float:
	var entries: Array = table.get("entries", [])
	var total := 0.0
	var w := 0.0
	for e: Dictionary in entries:
		total += float(e.get("w", 1))
		if str(e.get("id", "")) == id:
			w += float(e.get("w", 1))
	if total <= 0.0 or w <= 0.0:
		return 0.0
	var p := w / total
	var rolls: Array = table.get("rolls", [1, 2])
	var lo := int(rolls[0])
	var hi := int(rolls[1]) if rolls.size() > 1 else lo
	var sum := 0.0
	for n in range(lo, hi + 1):
		sum += 1.0 - pow(1.0 - p, n)
	return sum / float(hi - lo + 1)


## "common", "uncommon" or "rare" for a container chance (thresholds in catalog.json).
static func rarity(chance: float) -> String:
	var r: Dictionary = Data.catalog.get("rarity", {})
	if chance >= float(r.get("common", 0.25)):
		return "common"
	if chance >= float(r.get("uncommon", 0.08)):
		return "uncommon"
	return "rare"


## Ways to get item [param id]: recipes, harvests, gathering methods, then
## the places it is found in, most likely first.
static func sources(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: Dictionary in Data.recipes:
		for o: Dictionary in r.get("outputs", []):
			if str(o.get("id", "")) == id:
				out.append({"kind": "recipe", "id": str(r["id"])})
				break
	for sid: String in Data.items.keys():
		var seed: Dictionary = Data.items[sid].get("seed", {})
		if seed.is_empty():
			continue
		var crop := str(seed.get("crop", ""))
		if crop == id:
			out.append({"kind": "harvest", "id": sid})
		elif sid == id:
			out.append({"kind": "harvest_seed", "id": crop})
	for m: Variant in Data.catalog.get("extra_sources", {}).get(id, []):
		out.append({"kind": "method", "id": str(m)})
	var places: Array[Dictionary] = []
	var unused: Array = Data.catalog.get("unused_tables", [])
	var place_defs: Dictionary = Data.catalog.get("places", {})
	for pid: String in place_defs.keys():
		var best := 0.0
		for t: Variant in (place_defs[pid] as Dictionary).get("tables", []):
			if str(t) in unused:
				continue
			best = maxf(best, chance_in(Data.loot_tables.get(str(t), {}), id))
		if best > 0.0:
			places.append({"kind": "place", "id": pid, "chance": best, "rarity": rarity(best)})
	places.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(float(a["chance"]), float(b["chance"])):
			return float(a["chance"]) > float(b["chance"])
		return str(a["id"]) < str(b["id"]))
	out.append_array(places)
	return out


## True when item [param id] satisfies a tool requirement [param tag]
## (a knife also counts as a sharp tool, as in Crafting.check).
static func fits_tool(id: String, tag: String) -> bool:
	return Data.item_has_tag(id, tag) or (tag == "sharp" and Data.item_has_tag(id, "knife"))


## What item [param id] is for: recipes and buildings it goes into or is a
## tool for, the crop a seed grows, gun/ammo pairs and tag uses.
static func uses(id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for r: Dictionary in Data.recipes:
		_add_uses(out, id, r, "input", "tool")
	for b: Dictionary in Data.buildables:
		_add_uses(out, id, b, "build_input", "build_tool")
	var it := Data.item(id)
	var seed: Dictionary = it.get("seed", {})
	if not seed.is_empty():
		out.append({"kind": "plant", "id": str(seed.get("crop", ""))})
	var fa: Dictionary = it.get("firearm", {})
	if str(fa.get("ammo", "")) != "":
		out.append({"kind": "fires", "id": str(fa["ammo"])})
	if it.has("ammo"):
		for gid: String in Data.items.keys():
			if str((Data.items[gid] as Dictionary).get("firearm", {}).get("ammo", "")) == id:
				out.append({"kind": "ammo_for", "id": gid})
	var tag_uses: Dictionary = Data.catalog.get("tag_uses", {})
	for t: Variant in it.get("tags", []):
		if tag_uses.has(str(t)):
			out.append({"kind": "tag", "id": str(t)})
	return out


static func _add_uses(out: Array[Dictionary], id: String, r: Dictionary, input_kind: String, tool_kind: String) -> void:
	for e: Dictionary in r.get("inputs", []):
		if (e.has("id") and str(e["id"]) == id) or (e.has("tag") and Data.item_has_tag(id, str(e["tag"]))):
			out.append({"kind": input_kind, "id": str(r["id"])})
			return
	for t: Variant in r.get("tools", []):
		if fits_tool(id, str(t)):
			out.append({"kind": tool_kind, "id": str(r["id"])})
			return


## Item ids that satisfy an input or tool entry: {"id"} gives that item,
## {"tag"} (or a tool tag) gives every item with the tag. Sorted by name.
static func items_for(entry: Dictionary) -> Array[String]:
	if entry.has("id"):
		return [str(entry["id"])]
	var tag := str(entry.get("tag", ""))
	var out: Array[String] = []
	for id: String in Data.items.keys():
		if fits_tool(id, tag):
			out.append(id)
	out.sort_custom(func(a: String, b: String) -> bool: return Data.item_name(a) < Data.item_name(b))
	return out
