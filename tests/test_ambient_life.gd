extends GutTest
## AmbientLife (2026-11-25): decorative movement, by kind of floor.

const VIEW := Rect2(0, 0, 1280, 720)


func _run(kind: Level.Kind, seconds: float) -> AmbientLife:
	var life := AmbientLife.new(7)
	life.set_kind(kind)
	var t: float = 0.0
	while t < seconds:
		life.step(1.0 / 30.0, VIEW)
		t += 1.0 / 30.0
	return life


func test_the_forest_has_leaves_and_birds_in_formation() -> void:
	var life: AmbientLife = _run(Level.Kind.FOREST, 12.0)
	assert_gt(life.count(AmbientLife.Kind.LEAF), 3, "no leaves blowing")
	var seen_birds: bool = false
	var probe := AmbientLife.new(11)
	probe.set_kind(Level.Kind.FOREST)
	for _i: int in range(30 * 40):
		probe.step(1.0 / 30.0, VIEW)
		if probe.count(AmbientLife.Kind.BIRD) >= 5:
			seen_birds = true
			break
	assert_true(seen_birds, "no flock of five or more crossed in 40 s")
	assert_eq(life.count(AmbientLife.Kind.BAT), 0, "bats in the forest")


func test_dungeons_have_bats_and_nothing_blowing() -> void:
	var life: AmbientLife = _run(Level.Kind.ROOMS, 25.0)
	assert_eq(life.count(AmbientLife.Kind.LEAF), 0)
	assert_eq(life.count(AmbientLife.Kind.SAND), 0)
	var probe := AmbientLife.new(3)
	probe.set_kind(Level.Kind.CAVERN)
	var bats: int = 0
	for _i: int in range(30 * 25):
		probe.step(1.0 / 30.0, VIEW)
		bats = maxi(bats, probe.count(AmbientLife.Kind.BAT))
	assert_gt(bats, 1, "no bats flew through the cavern")


func test_a_sandstorm_comes_and_goes_in_the_desert() -> void:
	var life := AmbientLife.new(5)
	life.set_kind(Level.Kind.DESERT)
	var peak_haze: float = 0.0
	var peak_sand: int = 0
	for _i: int in range(30 * 120):
		life.step(1.0 / 30.0, VIEW)
		peak_haze = maxf(peak_haze, life.haze)
		peak_sand = maxi(peak_sand, life.count(AmbientLife.Kind.SAND))
	assert_gt(peak_haze, 0.5, "no sandstorm in two minutes")
	assert_gt(peak_sand, 30, "a sandstorm without much sand")
	assert_eq(_run(Level.Kind.FOREST, 60.0).haze, 0.0, "haze outside the desert")


func test_the_motes_stay_bounded_and_near_the_view() -> void:
	var life: AmbientLife = _run(Level.Kind.DESERT, 90.0)
	assert_lte(life.motes.size(), AmbientLife.MAX_MOTES)
	for m: AmbientLife.Mote in life.motes:
		assert_true(VIEW.grow(AmbientLife.MARGIN * 2.0).has_point(m.pos), "a mote wandered off")


func test_a_new_floor_starts_clean() -> void:
	var life: AmbientLife = _run(Level.Kind.FOREST, 10.0)
	life.set_kind(Level.Kind.ROOMS)
	assert_eq(life.motes.size(), 0)
	assert_eq(life.haze, 0.0)
