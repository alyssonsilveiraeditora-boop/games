class_name Payphones
extends RefCounted
## Orelhões (payphones) of the Brazilian regions: now and then one rings as
## the player walks by. The ring comes from the phone itself (a positional
## loop) and zombies hear it; the player can answer it ("Atender o orelhão")
## and hears a short line: static, a recording, a voice that hangs up.
## Whether a phone rings on a given day is fixed by its id and the day (no
## rng state), so loading a save does not reroll it, and each phone rings at
## most once a day. Numbers and lines: balance_br.json "payphone".

const PROP := "orelhao"
const SOUND := "orelhao_toque"

var game: GameSession
## Phones ringing now: oid -> seconds of ringing left.
var ringing: Dictionary = {}
## Phones already decided: oid -> the day they were decided for.
var _decided: Dictionary = {}


func _init(g: GameSession) -> void:
	game = g


static func _bal(key: String, def: Variant) -> Variant:
	return Data.bal("payphone." + key, def)


## True when phone [param oid] rings on day [param day]: a share
## [param chance] of the phones, fixed by the id and the day.
static func rings_on(oid: int, day: int, chance: float) -> bool:
	var h := hash(Vector2i(oid, day * 7919 + 13)) & 0x7FFFFFFF
	return float(h % 10000) / 10000.0 < chance


## Audio loop key of phone [param oid].
static func loop_key(oid: int) -> String:
	return "orelhao_%d" % oid


## Called every half second: counts the rings down, then lets a phone near
## the player ring if today is its day (one phone at a time).
func tick(dt: float) -> void:
	for oid: int in ringing.keys():
		ringing[oid] = float(ringing[oid]) - dt
		if float(ringing[oid]) <= 0.0 or not game.world.objects.has(oid):
			stop(oid)
	if not ringing.is_empty():
		return
	var day := game.clock.days_survived_int()
	var chance := float(_bal("chance", 0.3))
	var r := int(_bal("radius", 12))
	var p := game.player.tile()
	for y in range(p.y - r, p.y + r + 1):
		for x in range(p.x - r, p.x + r + 1):
			for o: Dictionary in game.world.objects_at(x, y):
				if str(o.get("type", "")) != PROP:
					continue
				var oid := int(o["oid"])
				if int(_decided.get(oid, -1)) == day:
					continue
				_decided[oid] = day
				if rings_on(oid, day, chance):
					ring(oid)
					return


## Starts phone [param oid] ringing for "ring_s" seconds: the loop from the
## phone, a noise zombies hear and a line in the log.
func ring(oid: int) -> void:
	var o: Dictionary = game.world.objects.get(oid, {})
	if o.is_empty():
		return
	var pos := Vector2(float(o["x"]) + 0.5, float(o["y"]) + 0.5)
	ringing[oid] = float(_bal("ring_s", 9.0))
	Audio.loop_at(loop_key(oid), SOUND, pos, float(_bal("volume_db", -4.0)))
	game.emit_noise(pos, float(_bal("noise", 14.0)), "phone")
	game.message(Data.t("msg_orelhao_tocando"), "info")


## Stops phone [param oid] ringing.
func stop(oid: int) -> void:
	ringing.erase(oid)
	Audio.stop_loop(loop_key(oid))


## Menu options of phone [param oid]: answering it while it rings.
func options(oid: int) -> Array:
	if not ringing.has(oid):
		return []
	return [{"label": Data.t("act_atender_orelhao"), "fn": func() -> void: answer(oid)}]


## Answers phone [param oid]: the ring stops and one of the lines plays out
## (picked by the phone and the day, like the ring itself).
func answer(oid: int) -> void:
	stop(oid)
	var lines: Array = _bal("lines", [])
	if lines.is_empty():
		return
	var day := game.clock.days_survived_int()
	var key := str(lines[(hash(Vector2i(day, oid)) & 0x7FFFFFFF) % lines.size()])
	game.survivor.survival.boredom = maxf(game.survivor.survival.boredom - float(_bal("boredom", 4.0)), 0.0)
	game.message(Data.t(key), "dim")
