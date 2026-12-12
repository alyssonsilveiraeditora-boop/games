class_name Zombie
extends RefCounted
## Simulation state of one zombie. Behaviour lives in [ZombieManager];
## the optional [member node] draws it while it is near the player.

enum Tier { SHAMBLER = 0, FAST_SHAMBLER = 1, SPRINTER = 2 }

var zid := 0
var pos := Vector2.ZERO
var facing := Vector2(0, 1)
var hp := 2.0
var max_hp := 2.0
var tier := Tier.SHAMBLER
var crawler := false
## idle, wander, investigate, chase, attack, bash, climb, down, dead, migrate
var state := "idle"
var state_t := 0.0
var target := Vector2.ZERO
## 0-1 awareness of the player; >= 1 starts a chase.
var awareness := 0.0
var last_seen := Vector2.ZERO
var lost_t := 0.0
var path: PackedVector2Array = PackedVector2Array()
var path_i := 0
var repath_t := 0.0
var think_t := 0.0
var attack_t := 0.0
var down_t := 0.0
## Edge being attacked/climbed: [side, x, y] or [].
var bash_edge: Array = []
var climb_from := Vector2.ZERO
var climb_to := Vector2.ZERO
var seed := 0
var outfit := ""
var gore := 0.0
var horde := 0
## Story person this zombie is after in state "maul" (see [member ZombieManager.lures]).
var lure := ""
var node: ZombieNode = null
var stuck_t := 0.0
var _last_pos := Vector2.ZERO
## Items carried (generated on death from the "zombie_pockets" table).
var loot: Array = []


## Base chase speed in tiles/second for this zombie.
func chase_speed() -> float:
	if crawler:
		return float(Data.bal("zombie.speed_crawler", 0.3))
	match tier:
		Tier.SPRINTER:
			return float(Data.bal("zombie.speed_sprinter", 3.3))
		Tier.FAST_SHAMBLER:
			return float(Data.bal("zombie.speed_fast_shambler", 1.05))
	return float(Data.bal("zombie.speed_shambler", 0.62))


func is_alive() -> bool:
	return state != "dead"


func tile() -> Vector2i:
	return Vector2i(int(floor(pos.x)), int(floor(pos.y)))


## Compact save form.
func to_save() -> Array:
	return [zid, snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(hp, 0.01), max_hp, int(tier),
		crawler, seed, outfit, snappedf(gore, 0.01), state if state in ["idle", "wander", "migrate"] else "idle",
		snappedf(target.x, 0.1), snappedf(target.y, 0.1), horde]


static func from_save(a: Array) -> Zombie:
	var z := Zombie.new()
	z.zid = int(a[0])
	z.pos = Vector2(float(a[1]), float(a[2]))
	z.hp = float(a[3])
	z.max_hp = float(a[4])
	z.tier = int(a[5]) as Tier
	z.crawler = bool(a[6])
	z.seed = int(a[7])
	z.outfit = str(a[8])
	z.gore = float(a[9])
	z.state = str(a[10])
	z.target = Vector2(float(a[11]), float(a[12]))
	z.horde = int(a[13]) if a.size() > 13 else 0
	z._last_pos = z.pos
	return z
