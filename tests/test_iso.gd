extends GutTest
## ARPG_SPEC.md section 7: screen<->world coordinate round-tripping.


func test_origin_maps_to_origin() -> void:
	assert_eq(Iso.tile_to_world(Vector2i.ZERO), Vector2.ZERO, "tile 0,0 should sit on the origin")
	assert_eq(Iso.world_to_tile(Vector2.ZERO), Vector2i.ZERO, "origin should resolve to tile 0,0")


func test_round_trip_over_a_wide_range() -> void:
	# Includes negatives: the map is authored from 0,0 but the camera and cursor
	# both stray outside it, and floor-vs-round bugs only show up below zero.
	for y: int in range(-24, 25):
		for x: int in range(-24, 25):
			var tile := Vector2i(x, y)
			var back: Vector2i = Iso.world_to_tile(Iso.tile_to_world(tile))
			assert_eq(back, tile, "round trip failed for %s" % str(tile))


func test_axes_run_the_expected_directions() -> void:
	# +x is down-right on screen, +y is down-left. Getting these backwards makes
	# clicks land on the mirrored tile, which is easy to miss by eye.
	var right: Vector2 = Iso.tile_to_world(Vector2i(1, 0))
	assert_gt(right.x, 0.0, "+x should move right")
	assert_gt(right.y, 0.0, "+x should move down")

	var down_left: Vector2 = Iso.tile_to_world(Vector2i(0, 1))
	assert_lt(down_left.x, 0.0, "+y should move left")
	assert_gt(down_left.y, 0.0, "+y should move down")


func test_tiles_are_two_to_one_diamonds() -> void:
	var a: Vector2 = Iso.tile_to_world(Vector2i(1, 0))
	var b: Vector2 = Iso.tile_to_world(Vector2i(0, 1))
	assert_almost_eq(absf(a.x - b.x), float(Iso.TILE_W), 0.001, "diamond width")
	assert_almost_eq(absf(a.y + b.y), float(Iso.TILE_H), 0.001, "diamond height")


func test_points_inside_a_tile_resolve_to_it() -> void:
	# Sample well inside the diamond rather than on its edge; edges are exactly
	# where half-up rounding decides, and that is asserted separately below.
	var tile := Vector2i(3, 5)
	var centre: Vector2 = Iso.tile_to_world(tile)
	var offsets: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(8.0, 0.0), Vector2(-8.0, 0.0),
		Vector2(0.0, 4.0), Vector2(0.0, -4.0),
	]
	for offset: Vector2 in offsets:
		assert_eq(Iso.world_to_tile(centre + offset), tile,
			"offset %s escaped its tile" % str(offset))


func test_boundaries_behave_the_same_either_side_of_the_origin() -> void:
	# roundi() rounds half away from zero, which would make the tile boundary
	# land differently for negative coordinates. world_to_tile uses floor(v+0.5)
	# specifically to avoid that, so the two sides must stay symmetrical.
	var positive: Vector2 = Iso.tile_to_world_f(Vector2(2.5, 2.0))
	var negative: Vector2 = Iso.tile_to_world_f(Vector2(-2.5, -2.0))
	assert_eq(Iso.world_to_tile(positive), Vector2i(3, 2), "positive boundary")
	assert_eq(Iso.world_to_tile(negative), Vector2i(-2, -2), "negative boundary")


func test_fractional_projection_matches_integer_projection() -> void:
	for y: int in range(-6, 7):
		for x: int in range(-6, 7):
			var tile := Vector2i(x, y)
			assert_eq(Iso.tile_to_world_f(Vector2(tile)), Iso.tile_to_world(tile),
				"fractional and integer projection disagree at %s" % str(tile))


func test_corners_form_a_closed_diamond_around_the_centre() -> void:
	var tile := Vector2i(2, 3)
	var centre: Vector2 = Iso.tile_to_world(tile)
	var corners: PackedVector2Array = Iso.tile_corners(tile)
	assert_eq(corners.size(), 4, "a diamond has four corners")
	# Opposite corners must average back to the centre.
	assert_almost_eq((corners[0] + corners[2]) * 0.5, centre, Vector2(0.001, 0.001), "vertical pair")
	assert_almost_eq((corners[1] + corners[3]) * 0.5, centre, Vector2(0.001, 0.001), "horizontal pair")


func test_tile_map_layer_agrees_with_iso_projection() -> void:
	# WorldView paints the static map into a TileMapLayer, but everything drawn
	# on top of it -- entities, the camera, the tile under the cursor -- projects
	# through Iso instead. Godot anchors isometric cell (0,0) half a tile
	# down-right of where Iso centres tile (0,0), so align_to_iso translates the
	# layer to reconcile them. That correction only works because the two
	# projections are otherwise identical, which is what this sweep pins: if it
	# ever stops holding, the floor slides out from under the actors standing on
	# it with no error raised anywhere.
	var layer := TileMapLayer.new()
	layer.tile_set = TileAtlas.build()
	TileAtlas.align_to_iso(layer)
	for y: int in range(-8, 9):
		for x: int in range(-8, 9):
			var tile := Vector2i(x, y)
			var placed: Vector2 = layer.position + layer.map_to_local(tile)
			assert_almost_eq(placed, Iso.tile_to_world(tile),
				Vector2(0.001, 0.001),
				"TileMapLayer and Iso disagree at %s" % str(tile))
	layer.free()


# --- occluders ----------------------------------------------------------------
#
# ARPG_SPEC.md section 4.1 wants entities and terrain to interleave. Terrain
# already sorts against itself; what these pin is the narrow case that was still
# wrong, which is a wall standing between an actor and the camera.

func _walled_grid() -> TileGrid:
	var grid := TileGrid.new(12, 12, TileGrid.Cell.FLOOR)
	return grid


func test_a_wall_in_front_of_an_actor_is_an_occluder() -> void:
	var grid: TileGrid = _walled_grid()
	grid.set_cell(Vector2i(5, 4), TileGrid.Cell.WALL)
	var found: Array[Vector2i] = OccluderView.occluders_for(grid, [Vector2i(4, 4)])
	assert_eq(found, [Vector2i(5, 4)] as Array[Vector2i],
		"the wall one step nearer the camera should be redrawn over the actor")


func test_a_wall_behind_an_actor_is_not_an_occluder() -> void:
	# The whole point: a wall further from the camera must stay behind, and the
	# tile layer already draws it there. Redrawing it here would put a wall on
	# top of a character standing in front of it.
	var grid: TileGrid = _walled_grid()
	for behind: Vector2i in [Vector2i(3, 4), Vector2i(4, 3), Vector2i(3, 3)]:
		grid.set_cell(behind, TileGrid.Cell.WALL)
	assert_eq(OccluderView.occluders_for(grid, [Vector2i(4, 4)]).size(), 0,
		"a wall behind the actor was redrawn in front of it")


func test_the_diagonal_in_front_is_not_an_occluder() -> void:
	# +(1,1) is nearer the camera but its drawn top starts below the actor's
	# feet, so it covers none of them. Including it would darken a corner of the
	# floor for no reason.
	var grid: TileGrid = _walled_grid()
	grid.set_cell(Vector2i(5, 5), TileGrid.Cell.WALL)
	assert_eq(OccluderView.occluders_for(grid, [Vector2i(4, 4)]).size(), 0,
		"the diagonal tile covers nothing and should not be redrawn")


func test_only_walls_occlude() -> void:
	var grid: TileGrid = _walled_grid()
	assert_eq(OccluderView.occluders_for(grid, [Vector2i(4, 4)]).size(), 0,
		"open floor is not an occluder")


func test_an_actor_at_the_edge_does_not_read_out_of_bounds() -> void:
	var grid: TileGrid = _walled_grid()
	var corner := Vector2i(grid.width - 1, grid.height - 1)
	var found: Array[Vector2i] = OccluderView.occluders_for(grid, [corner])
	assert_eq(found.size(), 0, "an actor in the far corner has nothing in front of it")


func test_two_actors_sharing_an_occluder_report_it_once() -> void:
	# The wall is stamped into a TileMapLayer, so a duplicate is harmless — but
	# it would mean the change check compares unequal arrays every frame and
	# restamps the whole layer forever.
	var grid: TileGrid = _walled_grid()
	grid.set_cell(Vector2i(5, 4), TileGrid.Cell.WALL)
	var found: Array[Vector2i] = OccluderView.occluders_for(
		grid, [Vector2i(4, 4), Vector2i(5, 3)])
	assert_eq(found.size(), 1, "the shared wall should appear once")


func test_the_result_is_stable_regardless_of_actor_order() -> void:
	# Same reason: the caller compares this against last frame's list, and a set
	# that reordered as monsters moved would restamp the layer every frame.
	var grid: TileGrid = _walled_grid()
	grid.set_cell(Vector2i(5, 4), TileGrid.Cell.WALL)
	grid.set_cell(Vector2i(8, 7), TileGrid.Cell.WALL)
	var a: Array[Vector2i] = OccluderView.occluders_for(
		grid, [Vector2i(4, 4), Vector2i(7, 7)])
	var b: Array[Vector2i] = OccluderView.occluders_for(
		grid, [Vector2i(7, 7), Vector2i(4, 4)])
	assert_eq(a, b, "occluder order depends on which actor was seen first")


func test_a_wall_is_not_restamped_over_an_actor_standing_in_front_of_it() -> void:
	# The restamped wall is drawn over everything. With one monster behind the
	# wall and another in front of it, stamping it to hide the first paints it
	# straight across the second. Each overlapped offset is checked separately.
	for in_front: Vector2i in [Vector2i(6, 4), Vector2i(5, 5), Vector2i(6, 5)]:
		var grid: TileGrid = _walled_grid()
		grid.set_cell(Vector2i(5, 4), TileGrid.Cell.WALL)
		var found: Array[Vector2i] = OccluderView.occluders_for(
			grid, [Vector2i(4, 4), in_front])
		assert_eq(found.size(), 0,
			"wall (5,4) was drawn over an actor standing in front of it at %s" % str(in_front))


func test_a_wall_two_steps_ahead_is_still_stamped() -> void:
	# The guard is narrow: something far enough in front that the wall cannot
	# reach it does not stop the wall hiding the actor behind.
	var grid: TileGrid = _walled_grid()
	grid.set_cell(Vector2i(5, 4), TileGrid.Cell.WALL)
	var found: Array[Vector2i] = OccluderView.occluders_for(
		grid, [Vector2i(4, 4), Vector2i(7, 4)])
	assert_eq(found, [Vector2i(5, 4)] as Array[Vector2i])


func test_a_wall_in_front_of_the_stairs_covers_them() -> void:
	# NOTES.md "Still not interleaved": the stairs are painted under the whole
	# tile layer's contents, so a wall in front of them did not hide them.
	var grid: TileGrid = _walled_grid()
	grid.set_cell(Vector2i(5, 4), TileGrid.Cell.WALL)
	var level := Level.new(grid, 2)
	level.entrance = Vector2i(1, 1)
	level.exit = Vector2i(4, 4)
	var found: Array[Vector2i] = OccluderView.occluders_for(
		grid, OccluderView.fixture_tiles(level))
	assert_eq(found, [Vector2i(5, 4)] as Array[Vector2i])


func test_fixture_tiles_match_what_the_world_view_draws() -> void:
	var grid: TileGrid = _walled_grid()
	var level := Level.new(grid, 4)
	level.entrance = Vector2i(1, 1)
	level.exit = Vector2i(2, 2)
	level.set_pieces.append(SetPiece.new(
		SetPiece.Kind.SHRINE, Rect2i(5, 5, 3, 3), Vector2i(6, 6)))
	level.set_pieces.append(SetPiece.new(
		SetPiece.Kind.BOSS_ARENA, Rect2i(8, 8, 3, 3), Vector2i(9, 9)))
	var tiles: Array[Vector2i] = OccluderView.fixture_tiles(level)
	assert_true(tiles.has(Vector2i(1, 1)), "the up staircase is drawn on a dungeon floor")
	assert_true(tiles.has(Vector2i(2, 2)), "the down staircase is drawn")
	assert_true(tiles.has(Vector2i(6, 6)), "a shrine is drawn")
	assert_false(tiles.has(Vector2i(9, 9)), "a boss arena has no focus mark")
	assert_false(tiles.has(Vector2i(-1, -1)), "an absent fixture is not a tile")

	level.kind = Level.Kind.TOWN
	assert_false(OccluderView.fixture_tiles(level).has(Vector2i(1, 1)),
		"the town draws no up staircase")
