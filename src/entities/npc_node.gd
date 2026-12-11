class_name NpcNode
extends ActorNode
## Visual for a safe-zone survivor (see [NpcSystem]). Stands idle, turns
## to face the player when they come close and fades with the player's
## line of sight like zombies do.

## The survivor's state dictionary (shared with [member NpcSystem.npcs]).
var npc: Dictionary
var _vis := 0.0
var _target_vis := 0.0
var _facing := Vector2(0, 1)
## Where the body faces on screen: turns toward [member _facing] instead of
## snapping to it.
var _face := Vector2(0, 1)


## Shows survivor [param n]: a living survivor look from its seed, with its
## role's outfit (an [constant Appearance.OUTFITS] key or a colour dict).
func bind(n: Dictionary) -> void:
	npc = n
	sprite.set_appearance(NpcSystem.appearance_for(n))
	sprite.set_gore(0.0)
	world_pos = NpcSystem.pos_of(n)
	_face = _facing
	# Survivors breathe out of step with each other.
	sprite.play("idle", Iso.dir8_from_world(_face), 1.0, true)
	sprite.frame_f = randf() * float(sprite.anim_meta("idle").get("count", 1))
	modulate.a = 0.0
	sync()


## Whether the player can see this survivor now (fades smoothly).
func set_seen(seen: bool) -> void:
	_target_vis = 1.0 if seen else 0.0


func update_visual(delta: float, player_pos: Vector2) -> void:
	world_pos = NpcSystem.pos_of(npc)
	var to_p := player_pos - world_pos
	if to_p.length() < 5.0 and to_p.length() > 0.2:
		_facing = to_p.normalized()
	_vis = move_toward(_vis, _target_vis, delta * 3.0)
	modulate.a = _vis
	var rate := deg_to_rad(float(Data.bal("npc.turn_rate_deg", 300.0)))
	_face = Locomotion.turn_toward(_face, _facing, rate * delta)
	sprite.play("idle", Iso.dir8_from_world(_face), 1.0, true)
	sprite.tick(delta)
	sync()
