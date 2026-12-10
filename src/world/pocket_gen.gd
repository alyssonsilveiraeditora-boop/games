class_name PocketGen
extends RefCounted
## Generates one level (upper floor or basement) of a building into its
## pocket sector (see [Levels]): a 64 x 64 canvas of "void" (dark,
## impassable) with the level built in the middle by
## [method BuildingGen.build_level].
##
## The result is a pure function of the world seed, the building and the
## level, so a level can be regenerated the same way.
##
## Usage:
## [codeblock]
## var canvas := PocketGen.new().generate(slot, ground_info, base_bid, level, seed)
## world.stamp(canvas, WorldData.sector_rect(Levels.slot_key(slot)).position)
## [/codeblock]

## Floor name of the dark space around a level.
const VOID := "void"


func generate(slot: int, ground: Dictionary, base_bid: int, level: int, seed_v: int) -> MapCanvas:
	var c := MapCanvas.new()
	c.setup(WorldData.SECTOR, WorldData.SECTOR)
	c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), VOID)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(base_bid, level, seed_v))
	var r: Array = ground["rect"]
	var size := Vector2i(int(r[2]), int(r[3]))
	var rect := Levels.pocket_rect(slot, size)
	rect.position -= WorldData.sector_rect(Levels.slot_key(slot)).position
	BuildingGen.new(c, rng).build_level(ground, level, rect, base_bid)
	return c
