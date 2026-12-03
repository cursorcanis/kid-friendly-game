extends GutTest
## ARPG_SPEC.md section 4.6: two distinct generators, and every generated level
## validated for reachability, orphaned regions and monsters inside walls.
##
## All headless — generators return a plain TileGrid and never touch a Node.

## Section 4.6 asks for 500 levels across random seeds. Seeds are taken from a
## fixed sequence rather than Godot's randi() so a failure is reproducible: the
## message prints the seed and depth that broke.
const SWEEP_LEVELS: int = 500


func _seed_for(i: int) -> int:
	# Spread the sweep across the 32-bit seed space instead of walking 0..499,
	# which would only ever exercise one corner of the PRNG's state.
	return int((i * 2654435761) & 0xFFFFFFFF)


# --- the invariant sweep -----------------------------------------------------

func test_500_generated_levels_all_satisfy_the_invariants() -> void:
	var failures: Array[String] = []
	var rooms_seen: int = 0
	var caverns_seen: int = 0
	var outdoors_seen: int = 0

	for i: int in range(SWEEP_LEVELS):
		var world_seed: int = _seed_for(i)
		# Cycle depth 1..16 so every band -- forest, both dungeon generators,
		# desert -- and a range of area levels are covered, rather than
		# validating 500 copies of floor 1.
		var depth: int = 1 + (i % 24)  # every band, castle and mountain included
		var level: Level = Dungeon.generate(world_seed, depth)

		if level.kind == Level.Kind.ROOMS:
			rooms_seen += 1
		elif level.kind == Level.Kind.CAVERN:
			caverns_seen += 1
		else:
			outdoors_seen += 1

		var problems: Array[String] = LevelValidator.problems(level)
		if not problems.is_empty():
			failures.append("seed %d depth %d (%s): %s" % [
				world_seed, depth, level.kind_name(), "; ".join(problems)])
			# A systematic generator bug would otherwise print 500 near-identical
			# lines and bury the useful one.
			if failures.size() >= 5:
				break

	assert_eq(failures.size(), 0,
		"invalid levels generated:\n  %s" % "\n  ".join(failures))
	assert_gt(rooms_seen, 0, "sweep never exercised the room generator")
	assert_gt(caverns_seen, 0, "sweep never exercised the cavern generator")
	assert_gt(outdoors_seen, 0, "sweep never exercised the outdoor generator")


# --- determinism -------------------------------------------------------------

func test_same_seed_and_depth_reproduce_an_identical_floor() -> void:
	for depth: int in [1, 2, 5, 6]:
		var a: Level = Dungeon.generate(4242, depth)
		var b: Level = Dungeon.generate(4242, depth)
		assert_eq(a.entrance, b.entrance, "depth %d entrance drifted" % depth)
		assert_eq(a.exit, b.exit, "depth %d exit drifted" % depth)
		assert_eq(a.monster_spawns, b.monster_spawns, "depth %d spawns drifted" % depth)
		for index: int in range(a.grid.cell_count()):
			if a.grid.get_cell(a.grid.index_to_tile(index)) \
					!= b.grid.get_cell(b.grid.index_to_tile(index)):
				fail_test("depth %d grid differs at index %d" % [depth, index])
				return


## A floor must not depend on how the player got there. Generating floor 5
## directly has to match generating it after floors 1-4 drew from the stream.
func test_a_floor_does_not_depend_on_the_floors_before_it() -> void:
	var direct: Level = Dungeon.generate(777, 5)
	for depth: int in range(1, 5):
		var _walked: Level = Dungeon.generate(777, depth)
	var after_walking: Level = Dungeon.generate(777, 5)
	assert_eq(direct.entrance, after_walking.entrance, "entrance depends on history")
	assert_eq(direct.exit, after_walking.exit, "exit depends on history")


func test_different_seeds_produce_different_floors() -> void:
	var a: Level = Dungeon.generate(1, 1)
	var b: Level = Dungeon.generate(2, 1)
	var same: bool = a.entrance == b.entrance and a.exit == b.exit
	assert_false(same, "two seeds produced the same floor layout")


# --- the two generators are actually distinct --------------------------------

## Section 4.6 wants "visibly different results". Rooms are axis-aligned
## rectangles, so their walls run in long straight runs; caverns have almost
## none. Measuring straightness separates them without asserting on art.
func test_the_two_generators_look_different() -> void:
	var rooms: Level = Dungeon.generate(31337, 5)
	var cavern: Level = Dungeon.generate(31337, 6)
	assert_eq(rooms.kind, Level.Kind.ROOMS, "depth 5 should be rooms")
	assert_eq(cavern.kind, Level.Kind.CAVERN, "depth 6 should be a cavern")

	var room_straightness: float = _straight_edge_fraction(rooms.grid)
	var cavern_straightness: float = _straight_edge_fraction(cavern.grid)
	assert_gt(room_straightness, cavern_straightness,
		"room floor edges (%.2f) should be straighter than cavern ones (%.2f)" % [
			room_straightness, cavern_straightness])

	assert_gt(rooms.rooms.size(), 1, "room generator reported no rooms")
	assert_eq(cavern.rooms.size(), 0, "cavern generator should report no rooms")


## Fraction of floor cells whose horizontal neighbours are both floor and whose
## vertical neighbours are both wall, or vice versa — i.e. cells sitting on a
## straight wall face.
func _straight_edge_fraction(grid: TileGrid) -> float:
	var straight: int = 0
	var total: int = 0
	for y: int in range(1, grid.height - 1):
		for x: int in range(1, grid.width - 1):
			var tile := Vector2i(x, y)
			if not grid.is_walkable(tile):
				continue
			total += 1
			var left: bool = grid.is_walkable(tile + Vector2i(-1, 0))
			var right: bool = grid.is_walkable(tile + Vector2i(1, 0))
			var up: bool = grid.is_walkable(tile + Vector2i(0, -1))
			var down: bool = grid.is_walkable(tile + Vector2i(0, 1))
			if (left and right and not up and not down) \
					or (up and down and not left and not right):
				straight += 1
	if total == 0:
		return 0.0
	return float(straight) / float(total)


# --- per-generator properties ------------------------------------------------

func test_room_generator_carves_every_room_it_reports() -> void:
	var level: Level = RoomCorridorGen.generate(Rng.new(99), 1)
	assert_gt(level.rooms.size(), 1, "expected several rooms")
	for room: Rect2i in level.rooms:
		for y: int in range(room.position.y, room.position.y + room.size.y):
			for x: int in range(room.position.x, room.position.x + room.size.x):
				assert_true(level.grid.is_walkable(Vector2i(x, y)),
					"reported room %s contains wall %s" % [str(room), str(Vector2i(x, y))])


func test_room_generator_leaves_a_solid_border() -> void:
	var level: Level = RoomCorridorGen.generate(Rng.new(5), 1)
	_assert_solid_border(level.grid)


func test_cavern_generator_leaves_a_solid_border() -> void:
	var level: Level = CavernGen.generate(Rng.new(5), 2)
	_assert_solid_border(level.grid)


func _assert_solid_border(grid: TileGrid) -> void:
	for x: int in range(grid.width):
		assert_false(grid.is_walkable(Vector2i(x, 0)), "top border open at x=%d" % x)
		assert_false(grid.is_walkable(Vector2i(x, grid.height - 1)),
			"bottom border open at x=%d" % x)
	for y: int in range(grid.height):
		assert_false(grid.is_walkable(Vector2i(0, y)), "left border open at y=%d" % y)
		assert_false(grid.is_walkable(Vector2i(grid.width - 1, y)),
			"right border open at y=%d" % y)


## GridRegions inlines PathFinder's corner rule for speed. If the two ever drift
## apart, the validator starts certifying levels the player cannot cross — which
## is the exact failure it exists to prevent, and it would pass silently. This
## builds the corner seam from Phase 1's pathfinder test and asserts both agree
## that the diagonal is blocked.
func test_connectivity_uses_the_same_corner_rule_as_the_pathfinder() -> void:
	# Two sealed rooms touching only at a corner, so the diagonal seam between
	# (2,2) and (3,3) is the single candidate connection. Anything less than
	# fully sealed leaves a way around and the test proves nothing.
	var grid := TileGrid.new(6, 6, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(1, 1, 2, 2), TileGrid.Cell.FLOOR)
	grid.fill_rect(Rect2i(3, 3, 2, 2), TileGrid.Cell.FLOOR)

	assert_false(PathFinder.can_cut(grid, Vector2i(2, 2), Vector2i(1, 1)),
		"pathfinder should refuse the corner seam")

	var reachable: PackedByteArray = GridRegions.reachable_mask(grid, Vector2i(1, 1))
	assert_eq(reachable[grid.tile_to_index(Vector2i(2, 2))], 1,
		"flood fill lost its own room")
	assert_eq(reachable[grid.tile_to_index(Vector2i(3, 3))], 0,
		"flood fill squeezed through a seam the pathfinder refuses")
	assert_eq(PathFinder.find_path(grid, Vector2i(1, 1), Vector2i(3, 3)).size(), 0,
		"pathfinder found a route through the seam after all")
	assert_eq(GridRegions.regions(grid).size(), 2,
		"corner-touching rooms should count as two regions")


## CavernGen's smoothing counts wall neighbours by summing raw cell bytes, which
## is only a wall count while WALL is 1 and FLOOR is 0. Swapping the enum values
## would invert the automaton's rule and quietly produce inside-out caves, so the
## assumption is pinned here rather than left as a comment.
func test_cavern_cell_encoding_is_what_smoothing_assumes() -> void:
	assert_eq(int(TileGrid.Cell.FLOOR), 0, "CavernGen._smooth() sums bytes to count walls")
	assert_eq(int(TileGrid.Cell.WALL), 1, "CavernGen._smooth() sums bytes to count walls")


## The connectivity pass is the whole point of the cavern generator being
## legal — cellular automata routinely strand islands.
func test_cavern_connectivity_pass_leaves_exactly_one_region() -> void:
	for seed_value: int in [1, 2, 3, 11, 404]:
		var level: Level = CavernGen.generate(Rng.new(seed_value), 2)
		var regions: Array[PackedInt32Array] = GridRegions.regions(level.grid)
		assert_eq(regions.size(), 1,
			"seed %d left %d disconnected regions" % [seed_value, regions.size()])


# --- the validator itself ----------------------------------------------------
#
# A validator that always passes is indistinguishable from one that works, so
# each invariant gets a level deliberately broken in that one way.

func test_validator_rejects_an_unreachable_exit() -> void:
	var level: Level = Dungeon.generate(8, 1)
	assert_true(LevelValidator.is_valid(level), "fixture should start valid")
	# Wall off the exit completely.
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			level.grid.set_cell(level.exit + Vector2i(dx, dy), TileGrid.Cell.WALL)
	assert_false(LevelValidator.is_valid(level), "sealed exit was accepted")


func test_validator_rejects_an_orphaned_region() -> void:
	var level: Level = Dungeon.generate(8, 1)
	# Carve an isolated pocket in solid rock, far from anything.
	var grid: TileGrid = level.grid
	var pocket := Vector2i(2, grid.height - 3)
	grid.set_cell(pocket, TileGrid.Cell.FLOOR)
	var problems: Array[String] = LevelValidator.problems(level)
	assert_gt(problems.size(), 0, "orphaned floor cell was accepted")
	assert_string_contains(problems[0], "orphaned")


func test_validator_rejects_a_monster_inside_a_wall() -> void:
	var level: Level = Dungeon.generate(8, 1)
	# Vector2i.ZERO is the map corner, which is always solid border.
	level.monster_spawns.append(Vector2i.ZERO)
	var problems: Array[String] = LevelValidator.problems(level)
	assert_gt(problems.size(), 0, "monster inside a wall was accepted")
	assert_string_contains("; ".join(problems), "inside a wall")


func test_validator_rejects_stairs_on_the_same_tile() -> void:
	var level: Level = Dungeon.generate(8, 1)
	level.exit = level.entrance
	assert_false(LevelValidator.is_valid(level), "coincident stairs were accepted")


# --- outdoor floors (OutdoorGen) ------------------------------------------------

func test_the_first_band_is_forest_and_the_third_desert() -> void:
	for depth: int in range(1, 5):
		assert_eq(Dungeon.generator_for(depth), Level.Kind.FOREST, "depth %d" % depth)
	for depth: int in range(9, 13):
		assert_eq(Dungeon.generator_for(depth), Level.Kind.DESERT, "depth %d" % depth)
	for depth: int in range(13, 17):
		assert_eq(Dungeon.generator_for(depth), Level.Kind.CASTLE, "depth %d" % depth)
	for depth: int in range(17, 21):
		assert_eq(Dungeon.generator_for(depth), Level.Kind.MOUNTAIN, "depth %d" % depth)
	assert_eq(Dungeon.generator_for(25), Level.Kind.FOREST, "the bands repeat")


func test_every_band_ends_on_a_boss_floor() -> void:
	# A band is a run of FLOORS_PER_BOSS floors, so its last floor is a boss and
	# the setting changes on the floor after it.
	var next_setting: Dictionary = {4: Level.Kind.ROOMS, 8: Level.Kind.DESERT,
		12: Level.Kind.CASTLE, 16: Level.Kind.MOUNTAIN, 20: Level.Kind.ROOMS, 24: Level.Kind.FOREST}
	for depth: int in next_setting:
		assert_true(BossRules.is_boss_floor(depth), "depth %d closes a band" % depth)
		var after: Level.Kind = next_setting[depth]
		assert_eq(Dungeon.generator_for(depth + 1), after, "the setting after depth %d" % depth)


func test_an_outdoor_floor_is_mostly_open_ground_and_names_its_grounds() -> void:
	var forest: Level = Dungeon.generate(4242, 1)
	var desert: Level = Dungeon.generate(4242, 9)
	var cavern: Level = Dungeon.generate(4242, 6)
	# "Open" is open space round you, not the share of the map that is floor:
	# that mostly measures the width of the treeline. A cavern is passages; open
	# ground is room to move in every direction.
	var cave: float = _open_ground_share(cavern.grid)
	for level: Level in [forest, desert]:
		var open: float = _open_ground_share(level.grid)
		assert_gt(open, cave, "%s (%.2f) should be more open than a cavern (%.2f)" % [
			level.kind_name(), open, cave])
		assert_true(level.is_outdoors())
	assert_eq(forest.ground, &"forest_grass")
	assert_eq(forest.trail_ground, &"forest_path")
	assert_eq(desert.ground, &"desert_sand")
	assert_eq(desert.trail_ground, &"desert_hardpan")
	assert_false(cavern.is_outdoors())
	# Painted since 2026-11-21, but no trail: a dungeon has no path to follow.
	assert_eq(cavern.ground, Level.ground_for(cavern.kind))
	assert_eq(cavern.trail_ground, &"")


func test_the_trail_runs_on_floor_from_entrance_to_exit() -> void:
	for depth: int in [1, 2, 9, 10]:
		var level: Level = Dungeon.generate(90210 + depth, depth)
		assert_eq(level.trail.size(), level.grid.cell_count(), "depth %d trail mask" % depth)
		assert_true(level.on_trail(level.entrance), "depth %d: the trail starts at the entrance" % depth)
		assert_true(level.on_trail(level.exit), "depth %d: the trail reaches the exit" % depth)
		var on_obstacles: int = 0
		var painted: int = 0
		for index: int in range(level.trail.size()):
			if level.trail[index] == 1:
				painted += 1
				if not level.grid.is_walkable(level.grid.index_to_tile(index)):
					on_obstacles += 1
		assert_gt(painted, 20, "depth %d: hardly any trail" % depth)
		assert_eq(on_obstacles, 0, "depth %d: trail painted on obstacles" % depth)


func test_an_outdoor_floor_is_edged_by_obstacles() -> void:
	var level: Level = Dungeon.generate(5150, 2)
	for i: int in range(level.grid.width):
		for edge: Vector2i in [Vector2i(i, 0), Vector2i(i, OutdoorGen.SOLID_BORDER - 1),
				Vector2i(0, i), Vector2i(OutdoorGen.SOLID_BORDER - 1, i)]:
			if level.grid.in_bounds(edge):
				assert_false(level.grid.is_walkable(edge), "the treeline is open at %s" % str(edge))


## Share of floor cells with nothing but floor within two tiles: standing in
## the open rather than in a passage.
func _open_ground_share(grid: TileGrid) -> float:
	var floors: int = 0
	var open: int = 0
	for y: int in range(grid.height):
		for x: int in range(grid.width):
			if not grid.is_walkable(Vector2i(x, y)):
				continue
			floors += 1
			var clear: bool = true
			for dy: int in range(-2, 3):
				for dx: int in range(-2, 3):
					if not grid.is_walkable(Vector2i(x + dx, y + dy)):
						clear = false
			if clear:
				open += 1
	return float(open) / float(maxi(floors, 1))

