extends GutTest
## SwingClock: when the hero's attack strip plays.


func test_idle_until_the_cooldown_rises() -> void:
	var clock := SwingClock.new()
	clock.watch(0, 26, 100, Vector2.ZERO)
	assert_eq(clock.progress(100, 0.0), -1.0)


func test_a_swing_spans_one_interval_from_the_tick_it_landed() -> void:
	var clock := SwingClock.new()
	clock.watch(0, 26, 99, Vector2.ZERO)
	clock.watch(26, 26, 100, Vector2(3.0, -1.0))
	assert_almost_eq(clock.progress(100, 0.0), 0.0, 0.0001)
	assert_almost_eq(clock.progress(113, 0.0), 0.5, 0.0001)
	assert_eq(clock.progress(126, 0.0), -1.0, "over after one interval")
	assert_eq(clock.toward, Vector2(3.0, -1.0))


func test_a_swing_seen_late_is_dated_from_when_it_landed() -> void:
	var clock := SwingClock.new()
	clock.watch(24, 26, 102, Vector2.ZERO)
	assert_almost_eq(clock.progress(102, 0.0), 2.0 / 26.0, 0.0001)


func test_the_next_swing_restarts_the_strike() -> void:
	var clock := SwingClock.new()
	clock.watch(17, 17, 10, Vector2.ZERO)
	for t: int in range(11, 27):
		clock.watch(17 - (t - 10), 17, t, Vector2.ZERO)
	clock.watch(17, 17, 27, Vector2.ZERO)
	assert_almost_eq(clock.progress(27, 0.0), 0.0, 0.0001)


func test_a_cast_begins_a_swing_without_the_cooldown() -> void:
	var clock := SwingClock.new()
	clock.begin(50, 30, Vector2(1.0, 0.0))
	assert_almost_eq(clock.progress(65, 0.0), 0.5, 0.0001)
