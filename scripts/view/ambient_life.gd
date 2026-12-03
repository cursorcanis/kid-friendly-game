class_name AmbientLife
extends RefCounted
## Decorative movement over a floor (2026-11-25, the owner: "blowing leaves in
## the forests, sandstorms that pass, birds flying in formation above the
## characters, bats flying through the dungeons ... decorative moving elements
## and would not interact with the game characters").
##
## Node-free and presentation only: it reads nothing from the World but the kind
## of floor, owns its own random stream (never the simulation's), and nothing in
## `scripts/sim/` reads it. `AmbientLifeView` steps it every frame and draws what
## it holds. Positions are world pixels, inside the camera's view plus a margin,
## so everything enters and leaves at the edge of the screen.

enum Kind { LEAF, BIRD, BAT, SAND, SNOW }

class Mote extends RefCounted:
	var kind: Kind
	var pos: Vector2
	var vel: Vector2
	## Seconds alive; drives flapping, swaying and spin.
	var age: float = 0.0
	## Seconds before it is retired even if still on screen.
	var life: float = 30.0
	var size: float = 4.0
	var tint: Color = Color.WHITE
	## Per-mote offset so a flock does not flap in lockstep.
	var phase: float = 0.0
	## How high a flier is above its shadow, in pixels; 0 for things that are
	## not flying.
	var height: float = 0.0

	func _init(k: Kind, at: Vector2, velocity: Vector2) -> void:
		kind = k
		pos = at
		vel = velocity


## Off-screen margin the motes spawn in and are retired past.
const MARGIN: float = 90.0
## Caps, so a long session cannot pile up motes.
const MAX_MOTES: int = 140

## Brighter than the leaves painted on the forest floor, or a blown leaf
## vanishes into the ones lying still (first try, 2026-11-25).
const LEAF_COLOURS: Array[Color] = [Color(0.62, 0.78, 0.22), Color(0.92, 0.66, 0.18),
	Color(0.95, 0.42, 0.14), Color(0.98, 0.82, 0.30)]

var motes: Array[Mote] = []
## 0 to 1: how thick the sandstorm's haze is now.
var haze: float = 0.0
## Seconds left in the current sandstorm, or 0 between storms.
var storm_left: float = 0.0

var _kind: Level.Kind = Level.Kind.ROOMS
var _rng := RandomNumberGenerator.new()
var _next_flock: float = 6.0
var _next_storm: float = 25.0


func _init(seed_value: int = 0) -> void:
	_rng.seed = seed_value


## Starts over for a new floor: what moves over a desert is not what flits
## through a dungeon.
func set_kind(kind: Level.Kind) -> void:
	_kind = kind
	motes.clear()
	haze = 0.0
	storm_left = 0.0
	_next_flock = _rng.randf_range(3.0, 8.0)
	# The first storm comes soon after arriving, so a desert is met with one;
	# later ones are spaced out.
	_next_storm = _rng.randf_range(8.0, 15.0)


func floor_kind() -> Level.Kind:
	return _kind


## Advances everything by `delta` seconds inside `view` (world pixels).
func step(delta: float, view: Rect2) -> void:
	_spawn(delta, view)
	var area: Rect2 = view.grow(MARGIN * 2.0)
	var kept: Array[Mote] = []
	for m: Mote in motes:
		m.age += delta
		_move(m, delta)
		if m.age < m.life and area.has_point(m.pos):
			kept.append(m)
	motes = kept
	if storm_left > 0.0:
		storm_left = maxf(0.0, storm_left - delta)
	var target: float = 1.0 if storm_left > 1.5 else 0.0
	haze = move_toward(haze, target, delta * 0.45)


func count(of_kind: Kind) -> int:
	var n: int = 0
	for m: Mote in motes:
		if m.kind == of_kind:
			n += 1
	return n


# --- spawning -------------------------------------------------------------------

func _spawn(delta: float, view: Rect2) -> void:
	if motes.size() >= MAX_MOTES:
		return
	match _kind:
		Level.Kind.FOREST:
			_drift(delta, view, Kind.LEAF, 3.5)
			_flock(delta, view, Kind.BIRD, Vector2(14.0, 24.0), 5, 7)
		Level.Kind.DESERT:
			_next_storm -= delta
			if _next_storm <= 0.0 and storm_left <= 0.0:
				storm_left = _rng.randf_range(9.0, 14.0)
				_next_storm = _rng.randf_range(35.0, 60.0)
			_drift(delta, view, Kind.SAND, 26.0 if storm_left > 0.0 else 1.6)
			_flock(delta, view, Kind.BIRD, Vector2(28.0, 45.0), 3, 4)
		Level.Kind.MOUNTAIN:
			_drift(delta, view, Kind.SNOW, 7.0)
			_flock(delta, view, Kind.BIRD, Vector2(18.0, 30.0), 2, 3)
		Level.Kind.CASTLE:
			_flock(delta, view, Kind.BIRD, Vector2(16.0, 28.0), 3, 5)
			_flock(delta, view, Kind.BAT, Vector2(30.0, 55.0), 2, 3)
		Level.Kind.TOWN:
			_drift(delta, view, Kind.LEAF, 0.8)
			_flock(delta, view, Kind.BIRD, Vector2(15.0, 25.0), 4, 6)
		_:
			_flock(delta, view, Kind.BAT, Vector2(9.0, 18.0), 2, 4)


## A steady trickle of `kind` at `per_second`, blown in from the upwind edge.
func _drift(delta: float, view: Rect2, kind: Kind, per_second: float) -> void:
	var expected: float = per_second * delta
	while expected > 0.0:
		if _rng.randf() < minf(expected, 1.0):
			motes.append(_make_drifter(kind, view))
		expected -= 1.0


func _make_drifter(kind: Kind, view: Rect2) -> Mote:
	var m: Mote
	match kind:
		Kind.LEAF:
			# Blown from the left edge, or dropped from above.
			var from_side: bool = _rng.randf() < 0.65
			var at := Vector2(view.position.x - MARGIN * 0.5, _rng.randf_range(view.position.y, view.end.y)) \
				if from_side else Vector2(_rng.randf_range(view.position.x, view.end.x), view.position.y - MARGIN * 0.5)
			m = Mote.new(kind, at, Vector2(_rng.randf_range(35.0, 80.0), _rng.randf_range(8.0, 30.0)))
			m.size = _rng.randf_range(4.5, 7.0)
			m.height = _rng.randf_range(18.0, 40.0)
			m.tint = LEAF_COLOURS[_rng.randi_range(0, LEAF_COLOURS.size() - 1)]
			m.life = 25.0
		Kind.SAND:
			var storm: bool = storm_left > 0.0
			var at := Vector2(view.position.x - MARGIN * 0.5, _rng.randf_range(view.position.y - 40.0, view.end.y + 40.0))
			var speed: float = _rng.randf_range(260.0, 420.0) if storm else _rng.randf_range(60.0, 120.0)
			m = Mote.new(kind, at, Vector2(speed, _rng.randf_range(-12.0, 18.0)))
			m.size = _rng.randf_range(6.0, 16.0) if storm else _rng.randf_range(3.0, 7.0)
			m.tint = Color(0.86, 0.72, 0.50, _rng.randf_range(0.25, 0.55))
			m.life = 12.0
		_:
			var at := Vector2(_rng.randf_range(view.position.x - MARGIN, view.end.x), view.position.y - MARGIN * 0.5)
			m = Mote.new(kind, at, Vector2(_rng.randf_range(10.0, 35.0), _rng.randf_range(25.0, 50.0)))
			m.size = _rng.randf_range(1.2, 2.4)
			m.tint = Color(0.95, 0.96, 1.0, _rng.randf_range(0.55, 0.9))
			m.life = 30.0
	m.phase = _rng.randf_range(0.0, TAU)
	return m


## Now and then, a flock of `kind` crossing the view: birds in a V formation
## high above, bats in a loose, jittering group.
func _flock(delta: float, view: Rect2, kind: Kind, every: Vector2, least: int, most: int) -> void:
	_next_flock -= delta
	if _next_flock > 0.0:
		return
	_next_flock = _rng.randf_range(every.x, every.y)
	var going_right: bool = _rng.randf() < 0.5
	var start_x: float = view.position.x - MARGIN * 0.6 if going_right else view.end.x + MARGIN * 0.6
	var start_y: float = _rng.randf_range(view.position.y + view.size.y * 0.1, view.position.y + view.size.y * 0.7)
	var speed: float = _rng.randf_range(90.0, 130.0) if kind == Kind.BIRD else _rng.randf_range(150.0, 220.0)
	var heading := Vector2(1.0 if going_right else -1.0, _rng.randf_range(-0.25, 0.25)).normalized()
	var n: int = _rng.randi_range(least, most)
	for i: int in range(n):
		var at := Vector2(start_x, start_y)
		if kind == Kind.BIRD:
			# The V: a leader, then pairs set back and to either side.
			@warning_ignore("integer_division")
			var rank: int = (i + 1) / 2
			var side: float = 1.0 if i % 2 == 1 else -1.0
			var back: Vector2 = -heading * 22.0 * float(rank)
			var across: Vector2 = Vector2(-heading.y, heading.x) * 16.0 * float(rank) * side
			at += back + across
		else:
			at += Vector2(_rng.randf_range(-40.0, 40.0), _rng.randf_range(-30.0, 30.0)) - heading * float(i) * 18.0
		var m := Mote.new(kind, at, heading * speed)
		# Sized to read at game zoom, and the bats a dusky grey: black bats
		# vanished into the dungeon's gloom (first try, 2026-11-25).
		m.size = _rng.randf_range(9.0, 12.0) if kind == Kind.BIRD else _rng.randf_range(8.0, 10.0)
		m.tint = Color(0.10, 0.09, 0.10) if kind == Kind.BIRD else Color(0.46, 0.40, 0.50)
		m.height = _rng.randf_range(140.0, 190.0) if kind == Kind.BIRD else _rng.randf_range(40.0, 70.0)
		m.phase = _rng.randf_range(0.0, TAU)
		m.life = 40.0
		motes.append(m)


# --- motion -----------------------------------------------------------------------

func _move(m: Mote, delta: float) -> void:
	match m.kind:
		Kind.LEAF:
			# Tumbling: a sideways sway on top of the drift, and gusts.
			var sway: float = sin(m.age * 2.3 + m.phase) * 22.0
			m.pos += (m.vel + Vector2(0.0, sway)) * delta
		Kind.BAT:
			# Erratic: the heading wobbles quickly up and down.
			var jitter: float = sin(m.age * 9.0 + m.phase) * 70.0 + sin(m.age * 3.1 + m.phase * 2.0) * 40.0
			m.pos += (m.vel + Vector2(0.0, jitter)) * delta
		Kind.SNOW:
			m.pos += (m.vel + Vector2(sin(m.age * 1.4 + m.phase) * 14.0, 0.0)) * delta
		_:
			m.pos += m.vel * delta
