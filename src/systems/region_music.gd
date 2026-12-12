class_name RegionMusic
extends RefCounted
## Music of the Brazilian regions (see [BrRegions]). Each region role lists
## its calm tracks for the day and for the night, and the regions share a
## chase track (balance "music"). A track that is not in the audio manifest is
## skipped, so the regions fall back to the usual score when it is missing.


## Calm track for region [param role] ("" outside the regions) at night or
## by day, picked by [param roll] in [0, 1). [param have] holds the music ids
## of the audio manifest. Returns [param fallback] when the region has no
## track available.
static func pick(role: String, night: bool, roll: float, have: Dictionary, fallback: String) -> String:
	var tracks := _available(Data.bal("music.regions", {}).get(role, {}).get("night" if night else "day", []), have)
	if tracks.is_empty():
		return fallback
	return str(tracks[clampi(floori(roll * tracks.size()), 0, tracks.size() - 1)])


## Chase track inside the regions (role not ""), or [param fallback].
static func tension(role: String, have: Dictionary, fallback: String) -> String:
	if role == "":
		return fallback
	var id := str(Data.bal("music.tension", ""))
	return id if have.has(id) else fallback


## Ambient loop for the open air of region [param role] (e.g. the waves on
## the beach), or [param fallback] when it has none in [param have].
static func ambient(role: String, have: Dictionary, fallback: String) -> String:
	var id := str(Data.bal("music.ambient", {}).get(role, ""))
	return id if id != "" and have.has(id) else fallback


static func _available(ids: Array, have: Dictionary) -> Array:
	return ids.filter(func(id: Variant) -> bool: return have.has(str(id)))
