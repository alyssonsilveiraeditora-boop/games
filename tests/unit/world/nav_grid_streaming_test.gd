extends "res://tests/framework/test_case.gd"
## NavGrid with sector streaming: links are built over several frames, and a
## sector removed lazily and then loaded again keeps its points (regression:
## a pending removal must not delete the points of the re-added sector).

const K := Vector2i(10, 10)
const O := Vector2i(640, 640)
const EAST := Vector2i(11, 10)


func _world() -> WorldData:
	var w := WorldData.new()
	for k: Vector2i in [K, EAST]:
		var c := MapCanvas.new()
		c.setup(WorldData.SECTOR, WorldData.SECTOR)
		c.fill_floor(Rect2i(0, 0, WorldData.SECTOR, WorldData.SECTOR), "grass_0")
		var recs := w.stamp(c, k * WorldData.SECTOR)
		w.insert_sector(recs[k])
	return w


func test_links_are_built_over_frames_then_path_crosses_sectors() -> void:
	var w := _world()
	var nav := NavGrid.new(w)
	nav.add_sector(K)
	nav.add_sector(EAST)
	assert_true(nav.is_busy(), "links pending after adding")
	# Partial paths are allowed: with no links the path is just the start.
	assert_lt(nav.find_path(O + Vector2i(2, 2), O + Vector2i(100, 10)).size(), 2, "no path before links exist")
	var frames := 0
	while nav.is_busy() and frames < 1000:
		nav.process(500)
		frames += 1
	assert_gt(frames, 1, "work spread over more than one frame")
	assert_false(nav.is_busy(), "all links built")
	var path := nav.find_path(O + Vector2i(2, 2), O + Vector2i(100, 10))
	assert_gt(path.size(), 50, "path crosses the sector border")


func test_reloaded_sector_keeps_points_despite_pending_removal() -> void:
	var w := _world()
	var nav := NavGrid.new(w)
	nav.add_sector(K, true)
	nav.add_sector(EAST, true)
	nav.remove_sector(EAST, true)
	assert_true(nav.is_busy(), "removal pending")
	nav.add_sector(EAST, true)
	nav.flush()
	var tile := O + Vector2i(100, 10)
	assert_true(nav.astar.has_point(w.idx(tile.x, tile.y)), "point of the re-added sector still there")
	assert_gt(nav.find_path(O + Vector2i(2, 2), tile).size(), 50, "path into the re-added sector")
