extends GutTest
## ARPG_SPEC.md section 7: A* on a hand-authored grid.


func _open_room(size: int = 8) -> TileGrid:
	var grid := TileGrid.new(size, size, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, size, size), TileGrid.Cell.FLOOR)
	return grid


func test_straight_line_across_open_ground() -> void:
	var grid: TileGrid = _open_room()
	var path: Array[Vector2i] = PathFinder.find_path(grid, Vector2i(0, 0), Vector2i(7, 0))
	assert_false(path.is_empty(), "no path across an empty room")
	assert_eq(path[0], Vector2i(0, 0), "path must start on the start tile")
	assert_eq(path[path.size() - 1], Vector2i(7, 0), "path must end on the goal tile")


func test_same_tile_returns_single_step() -> void:
	var grid: TileGrid = _open_room()
	var path: Array[Vector2i] = PathFinder.find_path(grid, Vector2i(2, 2), Vector2i(2, 2))
	assert_eq(path.size(), 1, "pathing to the current tile should be one step")


func test_unreachable_goal_returns_empty() -> void:
	var grid := TileGrid.new(9, 5, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 4, 5), TileGrid.Cell.FLOOR)
	grid.fill_rect(Rect2i(5, 0, 4, 5), TileGrid.Cell.FLOOR)
	# Column 4 is solid wall, so the two halves are disconnected.
	var path: Array[Vector2i] = PathFinder.find_path(grid, Vector2i(1, 2), Vector2i(7, 2))
	assert_true(path.is_empty(), "found a path through a solid partition")


func test_wall_goal_returns_empty() -> void:
	# ARPG_SPEC.md section 7: clicking a wall must do nothing.
	var grid: TileGrid = _open_room()
	grid.set_cell(Vector2i(4, 4), TileGrid.Cell.WALL)
	var path: Array[Vector2i] = PathFinder.find_path(grid, Vector2i(0, 0), Vector2i(4, 4))
	assert_true(path.is_empty(), "routed onto a wall tile")


func test_path_never_enters_a_wall() -> void:
	var grid: TileGrid = TestMap.build()
	var path: Array[Vector2i] = PathFinder.find_path_raw(grid, TestMap.SPAWN, Vector2i(24, 27))
	assert_false(path.is_empty(), "no route between the two rooms")
	for tile: Vector2i in path:
		assert_true(grid.is_walkable(tile), "path crosses wall tile %s" % str(tile))


func test_path_steps_are_adjacent() -> void:
	var grid: TileGrid = TestMap.build()
	var path: Array[Vector2i] = PathFinder.find_path_raw(grid, TestMap.SPAWN, Vector2i(24, 27))
	for i: int in range(1, path.size()):
		var step: Vector2i = path[i] - path[i - 1]
		assert_lte(absi(step.x), 1, "step %d jumped in x" % i)
		assert_lte(absi(step.y), 1, "step %d jumped in y" % i)
		assert_ne(step, Vector2i.ZERO, "step %d did not move" % i)


func test_diagonal_cannot_squeeze_between_two_wall_corners() -> void:
	# The classic corner-cut bug: two walls meeting at a point leave a seam that
	# a naive 8-way A* will happily slip through. ARPG_SPEC.md section 7 says the
	# character never clips through walls.
	var grid: TileGrid = _open_room(5)
	grid.set_cell(Vector2i(2, 1), TileGrid.Cell.WALL)
	grid.set_cell(Vector2i(1, 2), TileGrid.Cell.WALL)
	var path: Array[Vector2i] = PathFinder.find_path_raw(grid, Vector2i(1, 1), Vector2i(2, 2))
	assert_false(path.is_empty(), "should still route the long way round")
	for i: int in range(1, path.size()):
		var step: Vector2i = path[i] - path[i - 1]
		if step.x != 0 and step.y != 0:
			var side_a: Vector2i = path[i - 1] + Vector2i(step.x, 0)
			var side_b: Vector2i = path[i - 1] + Vector2i(0, step.y)
			assert_true(grid.is_walkable(side_a) and grid.is_walkable(side_b),
				"diagonal at step %d cut a wall corner" % i)


func test_result_is_reproducible() -> void:
	# Deterministic tie-breaking: the same request must return the identical
	# path every time, or replays and saved seeds stop matching.
	var grid: TileGrid = TestMap.build()
	var first: Array[Vector2i] = PathFinder.find_path(grid, TestMap.SPAWN, Vector2i(24, 27))
	for _i: int in range(5):
		var again: Array[Vector2i] = PathFinder.find_path(grid, TestMap.SPAWN, Vector2i(24, 27))
		assert_eq(again, first, "pathfinding is not reproducible")


func test_smoothing_shortens_without_crossing_walls() -> void:
	var grid: TileGrid = TestMap.build()
	var raw: Array[Vector2i] = PathFinder.find_path_raw(grid, TestMap.SPAWN, Vector2i(24, 27))
	var smoothed: Array[Vector2i] = PathFinder.find_path(grid, TestMap.SPAWN, Vector2i(24, 27))
	assert_lte(smoothed.size(), raw.size(), "smoothing added waypoints")
	assert_eq(smoothed[0], raw[0], "smoothing moved the start")
	assert_eq(smoothed[smoothed.size() - 1], raw[raw.size() - 1], "smoothing moved the goal")
	for i: int in range(1, smoothed.size()):
		assert_true(PathFinder.has_line_of_sight(grid, smoothed[i - 1], smoothed[i]),
			"smoothed leg %d passes through a wall" % i)


func test_line_of_sight_rejects_a_blocked_run() -> void:
	var grid: TileGrid = _open_room()
	assert_true(PathFinder.has_line_of_sight(grid, Vector2i(0, 3), Vector2i(7, 3)),
		"clear run reported as blocked")
	grid.set_cell(Vector2i(4, 3), TileGrid.Cell.WALL)
	assert_false(PathFinder.has_line_of_sight(grid, Vector2i(0, 3), Vector2i(7, 3)),
		"wall in the middle of the run was not seen")


# --- standing half a tile over a wall (see PathFinder.walkable_tile_at) -------

## The exact case the balance probe stalled on: a Barbed Slinger resting at
## x=37.52 rounds to tile 38, which is wall, while its body is in tile 37. A*
## cannot enter a wall, so the order to attack it was dropped every tick and the
## floor could never be cleared.
func test_a_position_straddling_a_wall_routes_to_the_tile_it_is_really_in() -> void:
	var grid: TileGrid = _open_room()
	grid.set_cell(Vector2i(4, 3), TileGrid.Cell.WALL)

	var straddling := Vector2(3.52, 3.0)
	assert_eq(Vector2i(roundi(straddling.x), roundi(straddling.y)), Vector2i(4, 3),
		"fixture is wrong: this position should round onto the wall")
	assert_eq(PathFinder.walkable_tile_at(grid, straddling), Vector2i(3, 3),
		"a position beside a wall was not resolved to the floor tile holding it")


func test_a_position_over_open_floor_is_left_exactly_where_rounding_put_it() -> void:
	var grid: TileGrid = _open_room()
	for at: Vector2 in [Vector2(3.0, 3.0), Vector2(3.49, 2.51), Vector2(5.5, 4.5)]:
		assert_eq(PathFinder.walkable_tile_at(grid, at),
			Vector2i(roundi(at.x), roundi(at.y)),
			"rounding was overridden somewhere it was already legal: %s" % str(at))


## Only ever one of the four tiles the position actually touches — never a
## teleport to some distant floor tile.
func test_the_repaired_tile_is_always_one_the_position_touches() -> void:
	var grid: TileGrid = _open_room()
	grid.set_cell(Vector2i(4, 3), TileGrid.Cell.WALL)
	grid.set_cell(Vector2i(4, 4), TileGrid.Cell.WALL)
	for step: int in range(20):
		var at := Vector2(3.2 + float(step) * 0.05, 3.4)
		var got: Vector2i = PathFinder.walkable_tile_at(grid, at)
		assert_lte(absf(float(got.x) - at.x), 1.0,
			"resolved tile %s is more than a tile from %s" % [str(got), str(at)])
		assert_lte(absf(float(got.y) - at.y), 1.0,
			"resolved tile %s is more than a tile from %s" % [str(got), str(at)])


## Walled in on every side, there is nothing honest to return, so the rounded
## tile stands rather than the search wandering off looking for floor.
func test_a_position_with_no_walkable_corner_keeps_the_rounded_tile() -> void:
	var grid := TileGrid.new(8, 8, TileGrid.Cell.WALL)
	assert_eq(PathFinder.walkable_tile_at(grid, Vector2(3.52, 3.0)), Vector2i(4, 3),
		"with no floor anywhere the rounded tile should be returned unchanged")
