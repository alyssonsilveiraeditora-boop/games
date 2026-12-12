class_name ActorNode
extends Node2D
## Base visual node for anything that walks on the iso grid (player, zombies).
## The node's own position.y is the depth-sort key (see [method Iso.sort_key_actor]);
## the child [member sprite] is offset so it is drawn at the real screen point.
## Simulation state lives in plain variables so subclasses stay testable.

## Position in world tiles (x east, y south).
var world_pos := Vector2.ZERO
## Height above the ground in metres-ish units (jumps, vehicles) — mostly 0.
var height := 0.0
var sprite: CharacterSprite
## Screen-space position of the feet (cached each [method sync]).
var screen_pos := Vector2.ZERO
## When not NAN, the depth key used instead of the one from [member world_pos]
## (a rider is drawn just in front of the motorbike it sits on).
var sort_override := NAN


func _init() -> void:
	sprite = CharacterSprite.new()
	add_child(sprite)


## Places the node for drawing. Call after changing [member world_pos].
func sync() -> void:
	screen_pos = Iso.to_screen(world_pos, height)
	var key := Iso.sort_key_actor(world_pos) if is_nan(sort_override) else sort_override
	position = Vector2(screen_pos.x, key)
	sprite.position = Vector2(0.0, screen_pos.y - key)


## World tile the actor stands on.
func tile() -> Vector2i:
	return Vector2i(int(floor(world_pos.x)), int(floor(world_pos.y)))
