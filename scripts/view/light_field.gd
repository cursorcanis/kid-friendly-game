class_name LightField
extends RefCounted
## Where the light on a floor comes from, and how it flickers.
##
## Node-free (ARPG_SPEC.md section 3): placement and flicker are arithmetic, so
## they can be asserted headlessly and `AmbienceView` is left with nothing but
## paint.
##
## Lights are **derived** from the level rather than generated into it. Adding
## braziers as real props would mean drawing from the level RNG, and the order
## of draws is part of the seed contract exactly as much as the array order in
## `resources/` is — every existing seed would roll a different floor. A
## preliminary lighting pass is not worth invalidating every saved game for. The
## room centres and the two staircases are already in `Level`, and they are
## where a dungeon would put a brazier anyway.


## One light source, in tile coordinates.
class Source extends RefCounted:
	var tile: Vector2 = Vector2.ZERO
	## Reach in tiles, on the ground plane.
	var radius: float = 4.0
	var colour: Color = Color.WHITE

	func _init(at: Vector2, reach: float, tint: Color) -> void:
		tile = at
		radius = reach
		colour = tint


## Ember, not daylight. Warm enough to read as fire against the cold floor
## palette without turning the tiles orange.
const FIRE := Color(1.0, 0.68, 0.34)

## The stairs are always lit: they are the two places a player looks for.
const STAIR_RADIUS: float = 4.5

## A room's light reaches a little past its own walls so the doorways read.
const ROOM_MARGIN: float = 1.5
const ROOM_RADIUS_MIN: float = 3.0
const ROOM_RADIUS_MAX: float = 7.5

## Ceiling on how many pools get drawn. Each one is a textured quad, so the cost
## is bounded and predictable rather than a function of how many rooms the
## generator happened to carve.
const MAX_SOURCES: int = 24

## How far the flicker swings either side of full brightness.
const FLICKER_DEPTH: float = 0.14

## Two incommensurate rates, so the sum never repeats on a short loop and the
## fire does not read as a pulsing sine.
const RATE_A: float = 6.1
const RATE_B: float = 11.3

## Golden angle in radians. Stepping each light's phase by it keeps consecutive
## lights out of sync — with a round number they blink together, which reads as
## the whole dungeon breathing rather than as separate fires.
const PHASE_STEP: float = 2.399963

## --- creatures light what is round them ---------------------------------------
##
## A dark creature on a dark floor is a hole in the picture: the mireling is
## near-black, and an outline round the sprite was tried and rejected as too
## prominent (2026-11-10). So the *place* answers instead. A room's fire flares
## while something awake stands in its light, and every awake creature carries a
## pale pool of its own, which is what makes its shape read in a corridor or a
## cave, where no room fire reaches. Neither assumes a ceiling or a brazier, so
## both carry over to a forest or a mountainside.

## Pale and a little cold, so it reads as the creature being *seen* and never as
## another fire.
const STIR := Color(0.80, 0.86, 0.76)

## Reach of a creature's own pool, in tiles: its footprint and a tile or so of
## floor to stand against.
const STIR_RADIUS: float = 3.2

## Most pools drawn at once, nearest the player first. A boss room can hold a
## dozen awake at a time; each pool is one textured quad.
const MAX_STIRRED: int = 16

## How much brighter a room's fire burns while something awake is in its light.
## `AmbienceView.STRENGTH` is 0.32 and additive light whites out near 0.64, so
## this stops well short of doubling.
const KINDLE: float = 0.5

## Units per second that a pool or a flare moves towards where it is going:
## about half a second to come up, the length of a monster's alerted beat, so
## the light rises as the pack wakes rather than snapping on.
const STIR_RATE: float = 2.2

var sources: Array[Source] = []


## Reads the lights off a level. Order is stable: stairs first, then rooms in
## carve order, so a light's index — and therefore its flicker phase — does not
## change between frames or between runs on the same seed.
static func for_level(level: Level) -> LightField:
	var field := LightField.new()
	if level == null:
		return field

	field.sources.append(Source.new(Vector2(level.entrance), STAIR_RADIUS, FIRE))
	if level.exit != level.entrance:
		field.sources.append(Source.new(Vector2(level.exit), STAIR_RADIUS, FIRE))

	for room: Rect2i in level.rooms:
		if field.sources.size() >= MAX_SOURCES:
			break
		var shortest: float = float(mini(room.size.x, room.size.y))
		var reach: float = clampf(shortest * 0.5 + ROOM_MARGIN,
			ROOM_RADIUS_MIN, ROOM_RADIUS_MAX)
		field.sources.append(Source.new(Vector2(room.get_center()), reach, FIRE))

	return field


## Brightness multiplier for one source at a moment in time. Deterministic in
## both arguments — no RNG state — so two frames drawn at the same time are
## identical and a test can assert an exact number.
func flicker(index: int, time: float) -> float:
	var phase: float = float(index) * PHASE_STEP
	var a: float = sin(time * RATE_A + phase)
	var b: float = sin(time * RATE_B + phase * 1.7)
	return 1.0 + (a * 0.6 + b * 0.4) * FLICKER_DEPTH


## 1.0, or `1.0 + KINDLE` while any of `awake` (tile positions) stands inside
## this source's reach. The view eases towards it; this is only the target.
func kindled(index: int, awake: Array[Vector2]) -> float:
	var source: Source = sources[index]
	for at: Vector2 in awake:
		if at.distance_to(source.tile) <= source.radius:
			return 1.0 + KINDLE
	return 1.0


## The `cap` of `points` closest to `near`, nearest first. Deterministic: ties
## keep their order in `points`.
static func nearest(points: Array[Vector2], near: Vector2, cap: int = MAX_STIRRED) -> Array[Vector2]:
	var order: Array[int] = []
	for i: int in range(points.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var da: float = points[a].distance_squared_to(near)
		var db: float = points[b].distance_squared_to(near)
		return da < db if da != db else a < b)
	var out: Array[Vector2] = []
	for i: int in order:
		if out.size() >= cap:
			break
		out.append(points[i])
	return out


## One step of a level moving towards `target` at `STIR_RATE`, never past it.
static func ease(level: float, target: float, delta: float) -> float:
	return move_toward(level, target, STIR_RATE * maxf(delta, 0.0))
