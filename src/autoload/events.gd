extends Node
## Global signal bus. Systems emit here instead of holding references to each
## other, keeping gameplay systems decoupled and individually testable.

## A sound was produced in the world. [param radius] is the hearing radius in tiles.
signal noise_emitted(pos: Vector2, radius: float, kind: String)
## Short message for the HUD log. [param kind]: info, good, warn, bad.
signal message(text: String, kind: String)
## Floating world-space text (e.g. "+1 Carpentry").
signal world_text(pos: Vector2, text: String, color: Color)
signal player_hurt(part: String, wound: String)
signal player_died(cause: String)
signal zombie_killed(pos: Vector2, weapon_id: String)
signal item_picked(item_id: String, count: int)
signal memory_found(fragment_id: String)
signal construction_built(build_id: String)
signal skill_level_up(skill: String, level: int)
signal hour_passed(hour: int)
signal day_passed(day: int)
## A tile/edge/object changed; the renderer rebuilds the chunk containing it.
signal world_changed(tile: Vector2i)
signal achievement_unlocked(id: String)
signal tutorial_hint(id: String)
signal utilities_changed(power_on: bool, water_on: bool)
signal ui_window_toggled(window_name: String, open: bool)
