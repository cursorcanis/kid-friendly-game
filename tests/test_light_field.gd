extends GutTest
## Ambient lighting: where the pools go and how they flicker. `LightField` is
## Node-free, so both are asserted headlessly rather than judged by eye.


func _grid() -> TileGrid:
	var grid := TileGrid.new(40, 40, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 40, 40), TileGrid.Cell.FLOOR)
	return grid


func _level_with_rooms(count: int) -> Level:
	var level := Level.new(_grid(), 1)
	level.entrance = Vector2i(2, 2)
	level.exit = Vector2i(35, 35)
	for i: int in range(count):
		level.rooms.append(Rect2i(i * 3, 0, 6, 6))
	return level


# --- placement ---------------------------------------------------------------

func test_the_stairs_are_always_lit() -> void:
	var level := Level.new(_grid(), 1)
	level.entrance = Vector2i(4, 4)
	level.exit = Vector2i(20, 20)
	var field: LightField = LightField.for_level(level)

	assert_eq(field.sources.size(), 2, "both staircases should be lit")
	assert_eq(field.sources[0].tile, Vector2(4.0, 4.0), "the entrance is not lit")
	assert_eq(field.sources[1].tile, Vector2(20.0, 20.0), "the exit is not lit")


## A cavern reports no rooms. It must still be lit rather than pitch black.
func test_a_level_with_no_rooms_still_lights_its_stairs() -> void:
	var level := Level.new(_grid(), 1)
	level.entrance = Vector2i(1, 1)
	level.exit = Vector2i(9, 9)
	var field: LightField = LightField.for_level(level)
	assert_eq(field.sources.size(), 2, "a cavern lost its lighting entirely")


## Town's entrance and exit are the same tile — the portal. One light, not two
## stacked on the same spot burning at double brightness.
func test_a_shared_entrance_and_exit_is_lit_once() -> void:
	var level := Level.new(_grid(), 1)
	level.entrance = Vector2i(6, 6)
	level.exit = Vector2i(6, 6)
	var field: LightField = LightField.for_level(level)
	assert_eq(field.sources.size(), 1,
		"one tile that is both stairs got two lights stacked on it")


func test_every_room_gets_a_light() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(5))
	assert_eq(field.sources.size(), 7, "expected two stairs plus five rooms")


func test_the_number_of_lights_is_capped() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(200))
	assert_lte(field.sources.size(), LightField.MAX_SOURCES,
		"the light count is unbounded, so the cost scales with the generator")


func test_a_room_light_reaches_past_its_own_walls_but_is_bounded() -> void:
	var level := Level.new(_grid(), 1)
	level.entrance = Vector2i(0, 0)
	level.exit = Vector2i(1, 1)
	level.rooms.append(Rect2i(0, 0, 4, 4))
	level.rooms.append(Rect2i(0, 0, 60, 60))
	var field: LightField = LightField.for_level(level)

	var small: float = field.sources[2].radius
	var huge: float = field.sources[3].radius
	assert_gte(small, LightField.ROOM_RADIUS_MIN, "a small room went dark")
	assert_lte(huge, LightField.ROOM_RADIUS_MAX,
		"a large room lit the whole floor from one point")
	assert_gt(huge, small, "a bigger room should throw a bigger pool")


## The index of a light decides its flicker phase, so the order has to be stable
## across calls or the fires jump about between frames.
func test_placement_order_is_stable() -> void:
	var first: LightField = LightField.for_level(_level_with_rooms(4))
	var second: LightField = LightField.for_level(_level_with_rooms(4))
	assert_eq(first.sources.size(), second.sources.size(), "different counts")
	for i: int in range(first.sources.size()):
		assert_eq(first.sources[i].tile, second.sources[i].tile,
			"light %d moved between two reads of the same level" % i)


func test_a_null_level_is_survivable() -> void:
	var field: LightField = LightField.for_level(null)
	assert_eq(field.sources.size(), 0, "a null level should light nothing")


# --- flicker -----------------------------------------------------------------

func test_the_flicker_stays_within_its_stated_depth() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(3))
	var low: float = 1.0 - LightField.FLICKER_DEPTH
	var high: float = 1.0 + LightField.FLICKER_DEPTH
	for i: int in range(field.sources.size()):
		for step: int in range(600):
			var value: float = field.flicker(i, float(step) * 0.05)
			assert_between(value, low, high,
				"light %d left its brightness range at t=%.2f" % [i, float(step) * 0.05])


func test_the_flicker_is_deterministic() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(2))
	assert_eq(field.flicker(1, 3.25), field.flicker(1, 3.25),
		"the same light at the same time gave two different brightnesses")


## Every fire on the same rate and phase reads as the whole dungeon breathing in
## time, which is worse than no flicker at all.
func test_two_lights_do_not_flicker_in_lockstep() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(3))
	var apart: bool = false
	for step: int in range(200):
		var t: float = float(step) * 0.05
		if absf(field.flicker(0, t) - field.flicker(1, t)) > 0.01:
			apart = true
			break
	assert_true(apart, "two lights flickered in lockstep")


func test_the_flicker_actually_moves() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(1))
	var moved: bool = false
	for step: int in range(200):
		if absf(field.flicker(0, float(step) * 0.05) - 1.0) > 0.02:
			moved = true
			break
	assert_true(moved, "the flicker never left full brightness")


# --- creatures light what is round them --------------------------------------

func test_a_room_fire_flares_while_something_awake_stands_in_its_light() -> void:
	var field: LightField = LightField.for_level(_level_with_rooms(1))
	var room: LightField.Source = field.sources[2]
	var inside: Array[Vector2] = [room.tile + Vector2(1.0, 0.0)]
	var outside: Array[Vector2] = [room.tile + Vector2(room.radius + 2.0, 0.0)]
	var nobody: Array[Vector2] = []
	assert_almost_eq(field.kindled(2, inside), 1.0 + LightField.KINDLE, 0.0001)
	assert_almost_eq(field.kindled(2, outside), 1.0, 0.0001, "out of its reach, it burns as before")
	assert_almost_eq(field.kindled(2, nobody), 1.0, 0.0001)


func test_a_flare_never_whites_the_floor_out() -> void:
	# Additive light: AmbienceView's own note puts white near twice its STRENGTH.
	var peak: float = AmbienceView.STRENGTH * (1.0 + LightField.KINDLE) * (1.0 + LightField.FLICKER_DEPTH)
	assert_lt(peak, AmbienceView.STRENGTH * 2.0)


func test_the_pools_drawn_are_the_nearest_and_are_capped() -> void:
	var points: Array[Vector2] = []
	for i: int in range(LightField.MAX_STIRRED + 6):
		points.append(Vector2(float(30 - i), 0.0))
	var picked: Array[Vector2] = LightField.nearest(points, Vector2.ZERO)
	assert_eq(picked.size(), LightField.MAX_STIRRED)
	assert_eq(picked[0], points[points.size() - 1], "nearest first")
	for i: int in range(1, picked.size()):
		assert_gte(picked[i].length(), picked[i - 1].length())


func test_nearest_keeps_everything_under_the_cap() -> void:
	var points: Array[Vector2] = [Vector2(5.0, 5.0), Vector2(1.0, 1.0)]
	assert_eq(LightField.nearest(points, Vector2.ZERO), [Vector2(1.0, 1.0), Vector2(5.0, 5.0)] as Array[Vector2])


func test_light_rises_and_falls_at_a_rate_and_stops_on_its_target() -> void:
	var half: float = LightField.ease(0.0, 1.0, 0.5 / LightField.STIR_RATE)
	assert_almost_eq(half, 0.5, 0.0001)
	assert_almost_eq(LightField.ease(0.9, 1.0, 10.0), 1.0, 0.0001, "never past the target")
	assert_almost_eq(LightField.ease(0.1, 0.0, 10.0), 0.0, 0.0001)
	assert_almost_eq(LightField.ease(0.4, 1.0, -1.0), 0.4, 0.0001, "a negative step does nothing")

