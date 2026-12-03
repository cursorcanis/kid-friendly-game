extends GutTest
## The walk cycle. `Gait` is Node-free, so the whole animation can be stepped
## and asserted headlessly instead of being judged from a screenshot.

const DELTA: float = 1.0 / 60.0


## Walks `tiles` in a straight line at `tiles_per_second`, one frame at a time.
func _walk(gait: Gait, tiles: float, tiles_per_second: float) -> void:
	var travelled: float = 0.0
	var step: float = tiles_per_second * DELTA
	while travelled < tiles:
		var move: float = minf(step, tiles - travelled)
		gait.advance(move, DELTA)
		travelled += move


func _stand(gait: Gait, seconds: float) -> void:
	var frames: int = int(seconds / DELTA)
	for _i: int in range(frames):
		gait.advance(0.0, DELTA)


# --- the cycle is driven by distance, not by time ----------------------------

## The point of the whole file. Two actors covering the same ground at different
## speeds must put their feet in the same places; only the cadence differs.
func test_the_same_distance_gives_the_same_phase_at_any_speed() -> void:
	var slow := Gait.new()
	var fast := Gait.new()
	_walk(slow, 3.0, 2.0)
	_walk(fast, 3.0, 8.0)
	assert_almost_eq(slow.phase, fast.phase, 0.001,
		"the walk cycle is being driven by time rather than by distance")


## And it must not care how finely the distance was chopped up, which is what
## makes it frame-rate independent.
func test_phase_does_not_depend_on_the_frame_rate() -> void:
	var coarse := Gait.new()
	var fine := Gait.new()
	coarse.advance(1.0, DELTA)
	for _i: int in range(100):
		fine.advance(0.01, DELTA / 100.0)
	assert_almost_eq(coarse.phase, fine.phase, 0.001,
		"the same distance in more steps produced a different phase")


func test_a_full_stride_returns_to_the_start_of_the_cycle() -> void:
	var gait := Gait.new()
	gait.advance(Gait.STRIDE_TILES, DELTA)
	assert_almost_eq(gait.phase, 0.0, 0.001,
		"one stride should be one full cycle")


# --- standing still ----------------------------------------------------------

func test_standing_still_does_not_advance_the_walk() -> void:
	var gait := Gait.new()
	_stand(gait, 2.0)
	assert_eq(gait.phase, 0.0, "a stationary actor advanced its walk cycle")


func test_standing_still_still_breathes() -> void:
	var gait := Gait.new()
	_stand(gait, 1.0)
	assert_gt(gait.breath, 0.0, "an idle actor should still be breathing")
	assert_ne(gait.bob(), 0.0, "an idle actor should still move a little")


func test_the_walk_blends_out_after_stopping() -> void:
	var gait := Gait.new()
	_walk(gait, 3.0, 4.0)
	assert_almost_eq(gait.stride, 1.0, 0.001, "walking should raise the blend")
	_stand(gait, 1.0)
	assert_almost_eq(gait.stride, 0.0, 0.001,
		"the walk should have blended out a second after stopping")


## A body that stops mid-stride must not snap flat on the frame it stops.
func test_the_walk_does_not_snap_out_on_the_stopping_frame() -> void:
	var gait := Gait.new()
	_walk(gait, 3.0, 4.0)
	gait.advance(0.0, DELTA)
	# One frame at SETTLE_RATE takes it to exactly 0.9; the assertion is that it
	# is still mostly walking, not the precise rate, which is free to be tuned.
	assert_gt(gait.stride, 0.5,
		"one idle frame flattened the whole walk instead of blending it")


# --- the shapes themselves ---------------------------------------------------

## Footfall is where `sin(phase)` is zero and the body is lowest; mid-step is
## where it peaks. The body must be widest at the first and tallest at the
## second, or the squash is inverted and reads as a limp.
func test_the_body_squashes_at_footfall_and_stretches_at_mid_step() -> void:
	var gait := Gait.new()
	gait.stride = 1.0

	gait.phase = 0.0
	var footfall: Vector2 = gait.squash()
	assert_gt(footfall.x, 1.0, "the body should widen as weight lands on it")
	assert_lt(footfall.y, 1.0, "the body should flatten as weight lands on it")

	gait.phase = PI * 0.5
	var mid: Vector2 = gait.squash()
	assert_lt(mid.x, 1.0, "the body should narrow as it lifts")
	assert_gt(mid.y, 1.0, "the body should stretch as it lifts")


func test_the_body_is_highest_at_mid_step() -> void:
	var gait := Gait.new()
	gait.stride = 1.0
	gait.phase = 0.0
	var at_footfall: float = gait.bob()
	gait.phase = PI * 0.5
	var at_mid_step: float = gait.bob()
	assert_lt(at_mid_step, at_footfall,
		"the body should rise between footfalls (negative y is up)")


func test_the_shadow_tightens_as_the_body_lifts() -> void:
	var gait := Gait.new()
	gait.stride = 1.0
	gait.phase = 0.0
	var grounded: float = gait.shadow_scale()
	gait.phase = PI * 0.5
	var lifted: float = gait.shadow_scale()
	assert_lt(lifted, grounded, "the shadow should shrink as the body rises")
	assert_almost_eq(grounded, 1.0, 0.001,
		"the shadow should be full size with the body on the ground")


func test_a_standing_actor_casts_a_full_shadow_and_does_not_squash() -> void:
	var gait := Gait.new()
	_stand(gait, 1.0)
	assert_almost_eq(gait.shadow_scale(), 1.0, 0.001,
		"an idle actor's shadow should be full size")
	assert_almost_eq(gait.squash().x, 1.0, 0.001,
		"an idle actor should not be squashing")


# --- lean --------------------------------------------------------------------

func test_the_lean_follows_the_direction_of_travel() -> void:
	var gait := Gait.new()
	gait.stride = 1.0
	var right: Vector2 = gait.lean(Vector2(10.0, 0.0))
	assert_gt(right.x, 0.0, "the lean should follow the facing")
	assert_almost_eq(right.length(), Gait.LEAN_PIXELS, 0.001,
		"the lean should not depend on how fast the actor is going")


func test_a_still_actor_does_not_lean() -> void:
	var gait := Gait.new()
	assert_eq(gait.lean(Vector2.ZERO), Vector2.ZERO,
		"an actor with no facing should not lean")
	gait.stride = 0.0
	assert_eq(gait.lean(Vector2(1.0, 0.0)), Vector2.ZERO,
		"an actor that is not walking should not lean")


# --- observe() owns the previous position ------------------------------------

func test_observe_measures_the_distance_between_frames() -> void:
	var observed := Gait.new()
	var advanced := Gait.new()
	observed.observe(Vector2(0.0, 0.0), DELTA)
	observed.observe(Vector2(0.5, 0.0), DELTA)
	advanced.advance(0.0, DELTA)
	advanced.advance(0.5, DELTA)
	assert_almost_eq(observed.phase, advanced.phase, 0.001,
		"observe() should advance by the gap between the positions it is given")


## The first position is a starting point, not a walk from the origin — an actor
## spawning at (30, 30) has not just sprinted there.
func test_the_first_observation_does_not_count_as_movement() -> void:
	var gait := Gait.new()
	gait.observe(Vector2(30.0, 30.0), DELTA)
	assert_eq(gait.phase, 0.0,
		"the first position seen was treated as a walk from the origin")


func test_distance_is_the_total_walked_and_does_not_wrap() -> void:
	var gait := Gait.new()
	_walk(gait, Gait.STRIDE_TILES * 3.5, 4.0)
	assert_almost_eq(gait.distance, Gait.STRIDE_TILES * 3.5, 0.0001)
	_stand(gait, 1.0)
	assert_almost_eq(gait.distance, Gait.STRIDE_TILES * 3.5, 0.0001, "standing adds nothing")
