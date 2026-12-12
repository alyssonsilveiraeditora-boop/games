class_name RadioBroadcasts
extends RefCounted
## What a portable radio picks up: a broadcast for the day of the outbreak
## (balance radio.pools, one list of string keys per day, the last list for
## every later day), naming the bairro nearest to the listener ({0}) and the
## nearer beach ({1}). The local station still plays its jingle for the
## first days (balance radio.jingle_until_day); after that only static.
##
## Usage:
## [codeblock]
## var key := RadioBroadcasts.pick(days, randf())
## var text := Data.t(key, RadioBroadcasts.places(player_pos, seed))
## [/codeblock]


## String key of a broadcast heard on day [param day] (days survived),
## chosen from that day's list by [param roll] in [0, 1).
static func pick(day: int, roll: float) -> String:
	var pools: Array = Data.bal("radio.pools", [])
	if pools.is_empty():
		return "msg_radio_day%d" % clampi(day, 0, 4)
	var pool: Array = pools[clampi(day, 0, pools.size() - 1)]
	return str(pool[clampi(int(roll * pool.size()), 0, pool.size() - 1)])


## [bairro name, beach name] for a listener at world tile [param pos]: the
## nearest bairro of the map and the beach on the nearer coast.
static func places(pos: Vector2, seed_v: int) -> Array:
	var best := BrRegions.FIRST
	var best_d := INF
	for o: Vector2i in BrRegions.all_bairros(seed_v):
		var d := pos.distance_squared_to(BrRegions.bairro_center(o))
		if d < best_d:
			best_d = d
			best = o
	var beach: String = BrRegions.ORLA_NAMES[0 if pos.x < WorldData.SIZE * 0.5 else 1]
	return [BrRegions.bairro_name(best, seed_v), beach]


## True while the local station is still on the air on day [param day].
static func station_on_air(day: int) -> bool:
	return day <= int(Data.bal("radio.jingle_until_day", 2))
