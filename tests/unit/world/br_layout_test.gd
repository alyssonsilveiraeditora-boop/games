extends "res://tests/framework/test_case.gd"
## The props of the Brazilian regions do not pile up: two solid props never
## share a tile (a bench drawn through a bench, a counter through a fridge).
## A non-solid prop over a solid one (an awning or a shelter roof over a
## bench) is fine.

const SEEDS := [12345, 777]


func _sectors() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in BrRegions.SIZE:
		for x in BrRegions.SIZE:
			out.append(BrRegions.FIRST + Vector2i(x, y))
	out.append(Vector2i(1, 120))
	out.append(Vector2i(WorldData.SECTORS - 2, 126))
	return out


func test_no_two_solid_props_share_a_tile() -> void:
	# Arrange
	var piles := {}
	# Act
	for s: int in SEEDS:
		for k in _sectors():
			var c := SectorGen.new().generate_sector(k, s)
			for i: int in c.obj_at:
				var solid: Array = []
				for oid: int in c.obj_at[i]:
					var o: Dictionary = c.objects.get(oid, {})
					if bool(o.get("solid", true)):
						solid.append(str(o.get("type", "?")))
				if solid.size() > 1:
					solid.sort()
					var key := "+".join(solid)
					piles[key] = int(piles.get(key, 0)) + 1
	# Assert
	assert_eq(piles, {}, "solid props stacked on one tile (pair: tiles)")
