class_name LootSystem
extends RefCounted
## Lazy, deterministic container loot. A container dictionary
## ({"loot": table, "gen": bool, "items": [], "cap", "cold"}) is filled the
## first time the player opens it, from loot.json, scaled by the mode's loot
## multiplier and by growing scarcity as days pass. A few containers also
## receive a "Memórias da Cidade" fragment matching the building type.

## Loot tables of desk-like containers (desks, filing cabinets): these count as
## the "office" memory location in addition to their building's key.
const OFFICE_TABLES := ["office_desk", "police_desk", "hospital_desk", "school_desk", "res_desk"]

var world_seed := 0
var loot_mult := 1.0
## Fragment ids already placed this run (each appears once).
var placed_memories: Array = []
var rng := RandomNumberGenerator.new()


func _init(seed_value: int = 0, mult: float = 1.0) -> void:
	world_seed = seed_value
	loot_mult = mult


## Rolls [param table] into a list of item instances. [param now] is world
## hours (perishables are stamped at the outbreak, hour 0, so they rot).
func roll_table(table: String, salt: int, now: float, scarcity: float = 1.0) -> Array:
	var t: Dictionary = Data.loot_tables.get(table, {})
	var out: Array = []
	if t.is_empty():
		return out
	rng.seed = hash(str(world_seed) + ":" + str(salt) + ":" + table)
	var rolls: Array = t.get("rolls", [1, 2])
	var lo := int(rolls[0])
	var hi := int(rolls[1]) if rolls.size() > 1 else lo
	var n := rng.randi_range(lo, hi)
	n = int(round(float(n) * loot_mult * scarcity))
	var entries: Array = t.get("entries", [])
	var total := 0.0
	for e in entries:
		total += float(e.get("w", 1))
	if total <= 0.0:
		return out
	for i in n:
		var r := rng.randf() * total
		for e in entries:
			r -= float(e.get("w", 1))
			if r <= 0.0:
				var id := str(e.get("id", ""))
				if not Data.items.has(id):
					break
				var cnt := rng.randi_range(int(e.get("min", 1)), int(e.get("max", 1)))
				# Items that do not stack (bottles, devices) come as separate
				# units, each with its own water level or charge.
				var per := mini(cnt, Items.stack_max(id))
				while cnt > 0:
					var it := Items.make(id, mini(cnt, per), 0.0)
					cnt -= int(it["n"])
					_randomise(it)
					if t.has("designs") and rng.randf() < float(t["designs"]):
						style(it, rng)
					_merge(out, it)
				break
	return out


## Gives a found piece of clothing one of the looks drawn for its item (a
## "Moletom Sina World" instead of a plain hoodie), in a random colour set.
## No-op for items with no designed looks.
static func style(it: Dictionary, r: RandomNumberGenerator) -> void:
	var looks := Wardrobe.finds(str(it.get("id", "")))
	if looks.is_empty():
		return
	var g := str(looks[r.randi() % looks.size()])
	var n := maxi(Wardrobe.variants(g).size(), 1)
	it["look"] = Wardrobe.entry(g, r.randi() % n)


func _randomise(it: Dictionary) -> void:
	var def := Data.item(str(it["id"]))
	if def.has("melee") or def.has("firearm") or def.has("clothing") or def.has("tool"):
		it["c"] = snappedf(rng.randf_range(0.35, 1.0), 0.01)
	if def.has("firearm") and rng.randf() < 0.35:
		it["ammo"] = rng.randi_range(0, int(def["firearm"].get("mag", 1)))
	if def.has("fluid_container") and it.has("fl") and float(it["fl"]) > 0.0:
		it["fl"] = snappedf(float(it["fl"]) * rng.randf_range(0.3, 1.0), 0.01)
	if it.has("bat"):
		it["bat"] = snappedf(float(it.get("bat", 8.0)) * rng.randf_range(0.0, 1.0), 0.1)
	if it.has("u"):
		it["u"] = rng.randi_range(1, int(it["u"]))


func _merge(out: Array, it: Dictionary) -> void:
	for o in out:
		if Items.can_stack(o, it):
			var room := Items.stack_max(str(o["id"])) - int(o["n"])
			if room > 0:
				var mv := mini(room, int(it["n"]))
				o["n"] = int(o["n"]) + mv
				it["n"] = int(it["n"]) - mv
				if int(it["n"]) <= 0:
					return
	out.append(it)


## Fills a container if it has not been generated yet.
## [param salt] makes each container unique (e.g. object id).
## [param where] is the memory location key list, comma-separated (see
## [method where_for_container]), e.g. "residential,office" or "street".
func ensure(cont: Dictionary, salt: int, now: float, days: float, where: String) -> void:
	if bool(cont.get("gen", true)):
		return
	cont["gen"] = true
	var scarcity := clampf(1.0 - days * float(Data.bal("loot.scarcity_per_day", 0.012)), float(Data.bal("loot.scarcity_min", 0.55)), 1.0)
	var items: Array = cont.get("items", [])
	for it in roll_table(str(cont.get("loot", "")), salt, now, scarcity):
		items.append(it)
	cont["items"] = items
	var mem := maybe_memory(salt, where)
	if not mem.is_empty():
		items.append(mem)


## Returns a memory item for [param where] with a small chance, or {}.
func maybe_memory(salt: int, where: String) -> Dictionary:
	rng.seed = hash(str(world_seed) + ":mem:" + str(salt))
	if rng.randf() > float(Data.bal("loot.memory_chance", 0.07)):
		return {}
	var pool: Array = []
	for id in Data.memory_fragments.keys():
		if id in placed_memories:
			continue
		var frag: Dictionary = Data.memory_fragments[id]
		var wh: Array = frag.get("where", ["any"])
		if "any" in wh:
			pool.append(id)
			continue
		for key in where.split(","):
			if key in wh:
				pool.append(id)
				break
	if pool.is_empty():
		return {}
	pool.sort()
	var fid: String = pool[rng.randi() % pool.size()]
	placed_memories.append(fid)
	var frag2: Dictionary = Data.memory_fragments[fid]
	var item_id := "memory_" + str(frag2.get("type", "note"))
	if not Data.items.has(item_id):
		item_id = "memory_note"
	var it := Items.make(item_id)
	it["mem"] = fid
	return it


## Maps a building type to a memory location key.
static func where_for_building(btype: String) -> String:
	match btype:
		"house", "apartments", "motel", "tower_apartments":
			return "residential"
		"supermarket", "clothing", "hardware":
			return "market"
		"clinic", "hospital":
			return "hospital"
		"bakery", "bar":
			return "restaurant"
		"office", "tower_office":
			return "office"
		"barn":
			return "farm"
		"gas_station", "police", "pharmacy", "school", "mechanic", "warehouse", "restaurant":
			return btype
	return "street"


## Memory location keys (comma-separated) for a container in a building of
## [param btype] whose loot table is [param table].
## Desks and filing cabinets also count as the "office" location, which is a
## room found in many building types rather than a building of its own.
static func where_for_container(btype: String, table: String) -> String:
	var where := where_for_building(btype)
	if table in OFFICE_TABLES:
		where += ",office"
	return where


func to_save() -> Dictionary:
	return {"placed": placed_memories}


func from_save(d: Dictionary) -> void:
	placed_memories = d.get("placed", [])
