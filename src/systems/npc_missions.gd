class_name NpcMissions
extends RefCounted
## Missions that safe-zone survivors hand out. A mission is a plain
## dictionary so it saves as JSON:
## [codeblock]
## {"type": "fetch"|"kill"|"visit", "n": count, "id": item (fetch),
##  "btype": building type (visit), "accepted": bool, "start": kills when
##  accepted (kill), "visited": bool (visit), "reward": [item instances]}
## [/codeblock]
## Progress reads a small state dictionary the caller fills in:
## [code]{"kills": total kills, "count": how many of the fetch item the
## player carries}[/code]. Reward values come from the "missions" block of
## assets/data/npcs.json.


static func _cfg() -> Dictionary:
	return Data.npcs.get("missions", {})


## Most reward rolls a mission makes.
static func max_rolls() -> int:
	return int(_cfg().get("reward_rolls", 8))


## New (not yet accepted) mission from role template [param t]. Rewards are
## rolled with [param roller] ([code]func(table, salt) -> Array[/code]) from
## [param reward_tables] until they reach [method target_value].
static func make(t: Dictionary, reward_tables: Array, rng: RandomNumberGenerator, roller: Callable, salt: int) -> Dictionary:
	var m := {"type": str(t.get("type", "kill")), "accepted": false, "start": 0, "visited": false, "reward": []}
	var r: Array = t.get("n", [1, 1])
	match str(m["type"]):
		"fetch":
			m["id"] = str(t.get("id", ""))
			m["n"] = rng.randi_range(int(r[0]), int(r[1]))
		"kill":
			m["n"] = rng.randi_range(int(r[0]), int(r[1]))
		_:
			m["type"] = "visit"
			m["btype"] = str(t.get("btype", "house"))
			m["n"] = 1
	var target := target_value(m)
	var got := 0.0
	var i := 0
	while got < target and i < max_rolls() and not reward_tables.is_empty():
		var table := str(reward_tables[rng.randi() % reward_tables.size()])
		for it: Dictionary in roller.call(table, salt * 31 + i):
			if Trade.tradable(it):
				(m["reward"] as Array).append(it)
				got += Trade.item_value(it, int(it.get("n", 1)))
		i += 1
	return m


## What the reward of [param m] should be worth.
static func target_value(m: Dictionary) -> float:
	match str(m.get("type", "")):
		"fetch":
			return Trade.unit_price(str(m.get("id", ""))) * int(m.get("n", 1)) * float(_cfg().get("fetch_mult", 1.6)) \
				+ float(_cfg().get("fetch_bonus", 10))
		"kill":
			return float(_cfg().get("per_kill", 6)) * int(m.get("n", 1))
	return float(_cfg().get("visit_value", 50))


## Marks [param m] accepted; kills start counting from [param state].kills.
static func accept(m: Dictionary, state: Dictionary) -> void:
	m["accepted"] = true
	m["start"] = int(state.get("kills", 0))


## Progress towards [code]m.n[/code] (0 while not accepted).
static func progress(m: Dictionary, state: Dictionary) -> int:
	if not bool(m.get("accepted", false)):
		return 0
	var n := int(m.get("n", 1))
	match str(m.get("type", "")):
		"fetch":
			return mini(int(state.get("count", 0)), n)
		"kill":
			return clampi(int(state.get("kills", 0)) - int(m.get("start", 0)), 0, n)
	return 1 if bool(m.get("visited", false)) else 0


## True when an accepted mission can be handed in.
static func is_done(m: Dictionary, state: Dictionary) -> bool:
	return bool(m.get("accepted", false)) and progress(m, state) >= int(m.get("n", 1))


## Records that the player entered a building of type [param btype]; true
## when that completes an accepted visit mission.
static func note_building(m: Dictionary, btype: String) -> bool:
	if not bool(m.get("accepted", false)) or str(m.get("type", "")) != "visit" or bool(m.get("visited", false)):
		return false
	if str(m.get("btype", "")) != btype:
		return false
	m["visited"] = true
	return true


## Player-facing task text, e.g. "Bring 4 × Bandage."
static func describe(m: Dictionary) -> String:
	match str(m.get("type", "")):
		"fetch":
			return Data.t("npc_m_fetch", [int(m.get("n", 1)), Data.item_name(str(m.get("id", "")))])
		"kill":
			return Data.t("npc_m_kill", [int(m.get("n", 1))])
	return Data.t("npc_m_visit", [Data.t("bt_" + str(m.get("btype", ""))).to_lower()])
