extends GutTest
## ARPG_SPEC.md section 7: the simulation steps correctly in a headless test
## with no scene tree present. Nothing in this file instantiates a Node.


func _world() -> World:
	return World.new(1337, TestMap.build(), TestMap.SPAWN)


func test_world_builds_without_a_scene_tree() -> void:
	var world: World = _world()
	assert_not_null(world.grid, "grid missing")
	assert_not_null(world.player, "player missing")
	assert_not_null(world.rng, "rng missing")
	assert_eq(world.player.tile(), TestMap.SPAWN, "player did not spawn on the spawn tile")
	assert_eq(world.tick, 0, "fresh world should be at tick 0")


func test_stepping_advances_the_tick_counter() -> void:
	var world: World = _world()
	world.step_many(120)
	assert_eq(world.tick, 120, "tick counter drifted")


func test_idle_player_does_not_move() -> void:
	var world: World = _world()
	var before: Vector2 = world.player.pos
	world.step_many(60)
	assert_eq(world.player.pos, before, "player drifted with no path set")


func test_move_request_reaches_the_target() -> void:
	var world: World = _world()
	var target := Vector2i(9, 3)
	assert_true(world.request_move(target), "route was refused")
	# Generous budget: the point is that it arrives and then stops, not how fast.
	world.step_many(World.TICK_RATE * 12)
	assert_eq(world.player.tile(), target, "player did not arrive")
	assert_false(world.player.is_moving(), "player still moving after arrival")


func test_clicking_a_wall_is_refused_and_changes_nothing() -> void:
	# ARPG_SPEC.md section 7.
	var world: World = _world()
	var before: Vector2 = world.player.pos
	assert_false(world.request_move(Vector2i(0, 0)), "wall click was accepted")
	world.step_many(30)
	assert_eq(world.player.pos, before, "refused click still moved the player")


func test_clicking_out_of_bounds_is_refused() -> void:
	var world: World = _world()
	assert_false(world.request_move(Vector2i(-5, -5)), "out-of-bounds click accepted")
	assert_false(world.request_move(Vector2i(999, 999)), "out-of-bounds click accepted")


func test_unreachable_target_is_refused() -> void:
	var grid := TileGrid.new(9, 5, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 4, 5), TileGrid.Cell.FLOOR)
	grid.fill_rect(Rect2i(5, 0, 4, 5), TileGrid.Cell.FLOOR)
	var world := World.new(1, grid, Vector2i(1, 2))
	assert_false(world.request_move(Vector2i(7, 2)), "sealed-off target accepted")


func test_player_never_occupies_a_wall_while_travelling() -> void:
	# The core no-clipping guarantee, checked every tick rather than only at the
	# endpoints — a corner cut would only show up mid-journey.
	var world: World = _world()
	assert_true(world.request_move(Vector2i(24, 27)), "cross-map route refused")
	for _i: int in range(World.TICK_RATE * 25):
		world.step()
		assert_true(world.grid.is_walkable(world.player.tile()),
			"player entered wall tile %s at tick %d" % [str(world.player.tile()), world.tick])
		if not world.player.is_moving():
			break
	assert_eq(world.player.tile(), Vector2i(24, 27), "player never arrived")


func test_previous_position_trails_by_exactly_one_tick() -> void:
	# The view interpolates between previous_pos and pos; if they are ever the
	# same object or updated out of order, motion renders as a stutter.
	var world: World = _world()
	assert_true(world.request_move(Vector2i(9, 3)), "route refused")
	world.step()
	var captured: Vector2 = world.player.pos
	world.step()
	assert_eq(world.player.previous_pos, captured, "previous_pos did not trail by one tick")
	assert_ne(world.player.pos, world.player.previous_pos, "player failed to advance")


func test_retargeting_mid_route_replaces_the_path() -> void:
	var world: World = _world()
	# (10,10), not (9,9) -- the latter is inside the west room's second pillar.
	assert_true(world.request_move(Vector2i(10, 10)), "first route refused")
	world.step_many(20)
	assert_true(world.request_move(Vector2i(3, 9)), "second route refused")
	world.step_many(World.TICK_RATE * 12)
	assert_eq(world.player.tile(), Vector2i(3, 9), "player went to the stale target")


func test_two_worlds_with_one_seed_stay_identical() -> void:
	# ARPG_SPEC.md section 3: same seed, same everything.
	var a := World.new(4242, TestMap.build(), TestMap.SPAWN)
	var b := World.new(4242, TestMap.build(), TestMap.SPAWN)
	assert_true(a.request_move(Vector2i(24, 27)), "route refused in world a")
	assert_true(b.request_move(Vector2i(24, 27)), "route refused in world b")
	for i: int in range(World.TICK_RATE * 5):
		a.step()
		b.step()
		assert_eq(a.player.pos, b.player.pos, "worlds diverged at tick %d" % i)
		assert_eq(a.rng.next_u32(), b.rng.next_u32(), "rng diverged at tick %d" % i)


func test_tick_delta_matches_the_declared_rate() -> void:
	# World.TICK_RATE must stay in step with physics_ticks_per_second in
	# project.godot, or the simulation runs at a different speed than it thinks.
	assert_eq(World.TICK_RATE, 60, "tick rate changed without updating the spec")
	assert_almost_eq(World.TICK_DELTA, 1.0 / 60.0, 0.000001, "tick delta inconsistent")
	var configured_rate: int = ProjectSettings.get_setting("physics/common/physics_ticks_per_second")
	assert_eq(configured_rate, World.TICK_RATE,
		"project.godot physics tick rate does not match World.TICK_RATE")


## A player parked half a tile over a wall could not move at all.
##
## `_step_player_intent` calls `player.stop()` the instant the player is in
## attack range, which leaves it at a fractional position mid-step. Fighting
## alongside a wall, that position can round onto the wall — and `request_move`
## then asked A* to start inside solid rock, which fails, so every click
## anywhere on the map was refused. The character stood still with nothing on
## screen to explain it, and no way out of it.
func test_a_player_straddling_a_wall_can_still_be_ordered_to_move() -> void:
	var grid := TileGrid.new(12, 12, TileGrid.Cell.FLOOR)
	for y: int in range(12):
		grid.set_cell(Vector2i(0, y), TileGrid.Cell.WALL)
		grid.set_cell(Vector2i(11, y), TileGrid.Cell.WALL)
	for x: int in range(12):
		grid.set_cell(Vector2i(x, 0), TileGrid.Cell.WALL)
		grid.set_cell(Vector2i(x, 11), TileGrid.Cell.WALL)
	grid.set_cell(Vector2i(5, 5), TileGrid.Cell.WALL)

	var world := World.new(3, grid, Vector2i(4, 5))
	# Standing in tile (4,5), but leaning far enough towards the wall at (5,5)
	# that rounding reports the wall.
	world.player.pos = Vector2(4.52, 5.0)
	assert_eq(world.player.tile(), Vector2i(5, 5),
		"fixture is wrong: this position should round onto the wall")
	assert_false(grid.is_walkable(world.player.tile()),
		"fixture is wrong: the rounded tile should be a wall")

	assert_true(world.request_move(Vector2i(8, 8)),
		"a move order was refused because the player was leaning against a wall")
	world.step_many(240)
	assert_lt(world.player.pos.distance_to(Vector2(8, 8)), 1.5,
		"the player never travelled anywhere after the order was accepted")


## The same lean, but as the thing being chased.
func test_a_monster_straddling_a_wall_can_still_be_attacked() -> void:
	var grid := TileGrid.new(12, 12, TileGrid.Cell.FLOOR)
	grid.set_cell(Vector2i(5, 5), TileGrid.Cell.WALL)

	var world := World.new(3, grid, Vector2i(2, 5))
	var monster: Monster = Monster.make_shambler(Vector2i(4, 5), 1)
	monster.pos = Vector2(4.52, 5.0)
	monster.state = Monster.State.IDLE
	monster.aggro_radius = 0.0
	world.add_monster(monster)
	assert_eq(monster.tile(), Vector2i(5, 5),
		"fixture is wrong: this position should round onto the wall")

	assert_true(world.request_attack(monster), "the order itself was refused")
	world.step_many(240)
	assert_lt(world.player.pos.distance_to(monster.pos), 2.5,
		"the player never closed on a monster leaning against a wall")
