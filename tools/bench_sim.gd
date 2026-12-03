extends SceneTree
## Simulation cost probe for ARPG_SPEC.md section 2's "60fps with 60+ active
## entities" target.
##
##   godot --headless --path . --script res://tools/bench_sim.gd
##
## Deliberately NOT a GUT test. Every number here is wall-clock, so an assertion
## would fail on a slower machine for reasons that have nothing to do with the
## code — and a perf test that is muted after its third false alarm is worse
## than no perf test. This reports; a human reads it.
##
## It measures the simulation only. The renderer needs a window and is measured
## separately by running the game on a staged deep floor (see tools/stage_floor.gd).
## So the figure to read here is *headroom*: whatever fraction of the frame the
## tick does not spend is what the view has left to draw 60+ entities in.

const WORLD_SEED: int = 20260811

## Depth drives pack count: MonsterSpawner caps at MAX_PACKS (14) of 2-5 each,
## which is reached around area level 21. So the deep rows are where section 2's
## "60+ entities" actually happens — floor 1 cannot produce it.
const DEPTHS: Array[int] = [1, 5, 10, 15, 20, 25, 30]

const WARMUP_TICKS: int = 60
const MEASURE_TICKS: int = 600

## One 60 Hz frame. Section 3 fixes the tick rate, so this is the whole budget
## for simulation *and* rendering together, not just for the tick.
const FRAME_BUDGET_MS: float = 1000.0 / 60.0


func _initialize() -> void:
	print("")
	print("ARPG simulation cost per tick")
	print("frame budget %.2f ms at 60 Hz, shared with the renderer" % FRAME_BUDGET_MS)
	print("%d warmup ticks, %d measured" % [WARMUP_TICKS, MEASURE_TICKS])
	print("")
	print("depth  monsters  state   avg ms   p99 ms   max ms   share of frame")
	print("-----  --------  ------  -------  -------  -------  --------------")

	for depth: int in DEPTHS:
		_measure(depth, false)
		_measure(depth, true)

	# Generation cannot actually reach section 2's headline number: MAX_PACKS is
	# 14 and a pack averages 3.5, so a floor plateaus around 45-49 monsters no
	# matter how deep it goes. The target is stated in entities, not packs, so
	# these rows force the count past it to find where the tick actually breaks.
	print("")
	print("forced counts on a depth 25 floor (generation itself plateaus at ~45)")
	print("")
	print("       monsters  state   avg ms   p99 ms   max ms   share of frame")
	print("       --------  ------  -------  -------  -------  --------------")
	for extra: int in [60, 100, 150, 250]:
		_measure_forced(25, extra)

	print("")
	quit(0)


## Builds a world sitting on `depth` with a player who cannot die. A dead player
## short-circuits most of step(), so letting 60 monsters kill him would flatter
## every number underneath.
func _world_at_depth(depth: int) -> World:
	var world: World = World.create_game(WORLD_SEED)
	while world.depth < depth:
		if not world.descend():
			return null
	world.player.stats.max_life = 100000000
	world.player.stats.life = world.player.stats.max_life
	return world


## Tops the floor up to `target` living monsters, all of them awake and pathing.
## They are packed around the player rather than scattered, which is both the
## worst case for the re-path budget and the only case where 60+ entities are
## genuinely "on screen" at once, as section 2 words it.
func _measure_forced(depth: int, target: int) -> void:
	var world: World = _world_at_depth(depth)
	if world == null:
		return

	var area_level: int = world.level.area_level if world.level != null else 1
	var here: Vector2i = world.player.tile()
	var radius: int = 1
	while world.living_monsters().size() < target:
		var placed: bool = false
		for dx: int in range(-radius, radius + 1):
			for dy: int in range(-radius, radius + 1):
				if world.living_monsters().size() >= target:
					break
				var at := Vector2i(here.x + dx, here.y + dy)
				if at == here or not world.grid.is_walkable(at):
					continue
				world.add_monster(Monster.make_shambler(at, area_level))
				placed = true
		radius += 1
		# A cramped floor can run out of reachable ground before the target.
		if not placed and radius > 40:
			break

	for m: Monster in world.living_monsters():
		m.state = Monster.State.APPROACH

	world.step_many(WARMUP_TICKS)
	var count: int = world.living_monsters().size()

	var samples := PackedInt32Array()
	samples.resize(MEASURE_TICKS)
	var total: int = 0
	for i: int in range(MEASURE_TICKS):
		var started: int = Time.get_ticks_usec()
		world.step()
		var elapsed: int = Time.get_ticks_usec() - started
		samples[i] = elapsed
		total += elapsed

	samples.sort()
	var avg_ms: float = float(total) / float(MEASURE_TICKS) / 1000.0
	print("       %8d  %-6s  %7.3f  %7.3f  %7.3f  %13.1f%s" % [
		count,
		"aggro",
		avg_ms,
		float(samples[int(float(MEASURE_TICKS) * 0.99)]) / 1000.0,
		float(samples[MEASURE_TICKS - 1]) / 1000.0,
		avg_ms / FRAME_BUDGET_MS * 100.0,
		"%",
	])


func _measure(depth: int, aggro: bool) -> void:
	var world: World = _world_at_depth(depth)
	if world == null:
		print("%5d  (could not reach this depth)" % depth)
		return

	# IDLE monsters only run a radius check; APPROACH ones path every tick and
	# contend for the shared re-path budget. The second row is the one that
	# matters, because a floor the player is fighting through is the case the
	# 60 fps target is about.
	if aggro:
		for m: Monster in world.living_monsters():
			m.state = Monster.State.APPROACH

	world.step_many(WARMUP_TICKS)
	var count: int = world.living_monsters().size()

	var samples := PackedInt32Array()
	samples.resize(MEASURE_TICKS)
	var total: int = 0
	for i: int in range(MEASURE_TICKS):
		var started: int = Time.get_ticks_usec()
		world.step()
		var elapsed: int = Time.get_ticks_usec() - started
		samples[i] = elapsed
		total += elapsed

	samples.sort()
	var avg_ms: float = float(total) / float(MEASURE_TICKS) / 1000.0
	var p99_ms: float = float(samples[int(float(MEASURE_TICKS) * 0.99)]) / 1000.0
	var max_ms: float = float(samples[MEASURE_TICKS - 1]) / 1000.0

	print("%5d  %8d  %-6s  %7.3f  %7.3f  %7.3f  %13.1f%s" % [
		depth,
		count,
		"aggro" if aggro else "idle",
		avg_ms,
		p99_ms,
		max_ms,
		avg_ms / FRAME_BUDGET_MS * 100.0,
		"%",
	])
