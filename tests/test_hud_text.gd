extends GutTest
## The HUD's text corner and the `--profile` frame report, both split out of
## `main.gd` on 2026-11-11 so they could be asserted without a window.


func _town() -> World:
	return World.create_game(4242)


func _stand(world: World, tile: Vector2i) -> void:
	world.player.stop()
	world.player.pos = Vector2(tile)
	world.player.previous_pos = world.player.pos


# --- HudText -------------------------------------------------------------------

func test_the_corner_speaks_plainly_to_a_child() -> void:
	var lines: PackedStringArray = HudText.lines(_town(), 60)
	assert_string_starts_with(lines[0], "The Squire  ·  level 1")
	assert_eq(lines[1], "Town")
	for line: String in lines:
		assert_false(line.contains("fps") or line.contains("tick") or line.contains("dmg"),
			"no grown-up numbers in the corner: %s" % line)


func test_a_floor_is_named_with_its_number() -> void:
	var world: World = _town()
	assert_true(world.descend())
	assert_eq(HudText.lines(world, 60)[1], "Forest  ·  floor 1")


func test_a_tumble_says_how_long_until_he_is_back_up() -> void:
	var world: World = _town()
	var alive: int = HudText.lines(world, 60).size()
	world.player.stats.life = 0
	world.respawn_countdown = World.TICK_RATE * 3
	var lines: PackedStringArray = HudText.lines(world, 60)
	assert_eq(lines.size(), alive + 1)
	assert_eq(lines[0], "Oops!  Back up in 3.0s")


func test_beside_the_stash_the_prompt_says_so() -> void:
	var world: World = _town()
	_stand(world, world.level.stash_tile + Vector2i(1, 0))
	assert_eq(HudText.prompt(world), "[F] open the stash")


func test_beside_the_trader_the_prompt_says_so() -> void:
	var world: World = _town()
	_stand(world, world.level.vendor_tile + Vector2i(0, 1))
	assert_eq(HudText.prompt(world), "[F] talk to the trader")


func test_after_a_death_the_portal_says_where_it_goes() -> void:
	var world: World = _town()
	_stand(world, world.level.entrance)
	assert_string_contains(HudText.prompt(world), "descend to depth 1")
	world.return_depth = 5
	assert_string_contains(HudText.prompt(world), "back to depth 5")


func test_on_a_floor_the_prompt_is_only_the_menu() -> void:
	var world: World = _town()
	assert_true(world.descend())
	assert_eq(HudText.prompt(world), "[Esc] menu")


# --- FrameProfiler ---------------------------------------------------------------

func test_a_run_of_one_frame_reports_nothing() -> void:
	var profiler := FrameProfiler.new()
	profiler.record(16.0)
	assert_true(profiler.summary().is_empty())
	assert_eq(profiler.report(1.0, 60.0, true, true, 0).size(), 0)


func test_the_warmup_is_a_quarter_of_a_short_run_and_capped_on_a_long_one() -> void:
	var short := FrameProfiler.new()
	for _i: int in range(40):
		short.record(16.0)
	assert_eq(short.warmup(), 10)
	var long := FrameProfiler.new()
	for _i: int in range(1000):
		long.record(16.0)
	assert_eq(long.warmup(), FrameProfiler.WARMUP_MAX)


func test_warmup_frames_are_dropped_and_the_one_percent_low_is_the_worst_frames() -> void:
	var profiler := FrameProfiler.new()
	for _i: int in range(FrameProfiler.WARMUP_MAX):
		profiler.record(500.0)  # startup: must not reach the figures
	for _i: int in range(337):
		profiler.record(10.0)
	for _i: int in range(3):
		profiler.record(40.0)
	var s: Dictionary = profiler.summary()
	var count: int = s["count"]
	var cut: int = s["warmup"]
	var worst: float = s["worst"]
	var low1: float = s["low1"]
	var median: float = s["median"]
	var mean: float = s["mean"]
	assert_eq(count, 340)
	assert_eq(cut, FrameProfiler.WARMUP_MAX)
	assert_almost_eq(worst, 40.0, 0.001)
	assert_almost_eq(low1, 40.0, 0.001, "the mean of the worst 1%: three frames of 340")
	assert_almost_eq(median, 10.0, 0.001)
	assert_almost_eq(mean, (337.0 * 10.0 + 3.0 * 40.0) / 340.0, 0.001)


func test_the_report_names_the_conditions_it_was_measured_in() -> void:
	var profiler := FrameProfiler.new()
	for _i: int in range(100):
		profiler.record(5.0)
	var text: String = "\n".join(profiler.report(0.5, 200.0, false, false, 12))
	assert_string_contains(text, "vsync off, window UNFOCUSED")
	assert_string_contains(text, "monsters on the floor: 12")
	assert_string_contains(text, "100 frames in 0.50 s = 200.0 fps")
