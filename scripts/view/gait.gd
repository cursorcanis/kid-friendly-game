class_name Gait
extends RefCounted
## A walk cycle for one actor, advanced by the distance it covers rather than by
## wall-clock time.
##
## Node-free on purpose (ARPG_SPEC.md section 3). This is the arithmetic behind
## the animation, so it can be stepped and asserted in a headless test and
## `EntityView` is left with nothing but paint — the same split that made
## `ItemGridView` and `OccluderView` testable. It is also the only way any of it
## is checked at all when the desktop is locked and no screenshot can be taken.
##
## **Distance, not time, is the whole trick.** A chilled actor at half speed
## takes the same strides half as often instead of moon-walking on the spot, and
## a hasted one speeds up, without either effect knowing this file exists. It
## also means the cycle is immune to frame rate: the same walk drawn at 30 and
## at 300 fps lands its feet in the same places.

## Tiles covered per complete cycle — two footfalls, left and right.
const STRIDE_TILES: float = 1.1

## Peak rise of the body at mid-step, in pixels.
const BOB_PIXELS: float = 2.4

## How far the body leans into its direction of travel, in pixels.
const LEAN_PIXELS: float = 1.8

## Squash at footfall as a fraction of the body radius: the body flattens as
## weight lands on it and stretches as it lifts off.
const SQUASH: float = 0.10

## Standing still is not standing frozen. A slow breath keeps an idle actor
## alive without competing with the walk for attention.
const BREATH_PIXELS: float = 0.7
const BREATH_RATE: float = 1.6

## How fast the walk blends in and out when the actor starts or stops, in units
## of blend per second. Without it a body that stops mid-stride snaps flat.
const SETTLE_RATE: float = 6.0

## Below this many tiles moved in a frame the actor counts as standing still.
## Not zero: an actor being nudged by collision resolution is not walking.
const MOVING_EPSILON: float = 0.0005

## Where in the two-footfall cycle this actor is, in radians.
var phase: float = 0.0

## Total tiles walked. A painted walk loop (`ActorSprite`) is longer than one
## `STRIDE_TILES` cycle -- it is scaled to the figure's height -- so it needs the
## distance itself rather than `phase`, which wraps at the capsule's stride.
var distance: float = 0.0

## Where in the breathing cycle it is, in radians.
var breath: float = 0.0

## 0 while standing, 1 while walking, and blending between the two.
var stride: float = 0.0

var _last_tile: Vector2 = Vector2.ZERO
var _seen: bool = false


## Feeds the actor's current position, in *tile* coordinates, and the frame's
## delta. Owning the previous position here rather than in the view keeps the
## caller to one line and makes the whole cycle reproducible from a list of
## positions in a test.
func observe(tile_pos: Vector2, delta: float) -> void:
	var moved: float = 0.0
	if _seen:
		moved = _last_tile.distance_to(tile_pos)
	_last_tile = tile_pos
	_seen = true
	advance(moved, delta)


## Advances the cycle by a distance in tiles and a frame time in seconds.
func advance(distance_tiles: float, delta: float) -> void:
	distance += distance_tiles
	if STRIDE_TILES > 0.0:
		phase = fposmod(phase + TAU * distance_tiles / STRIDE_TILES, TAU)
	breath = fposmod(breath + BREATH_RATE * delta, TAU)
	var walking: float = 1.0 if distance_tiles > MOVING_EPSILON else 0.0
	stride = move_toward(stride, walking, SETTLE_RATE * delta)


## Vertical offset of the body centre in pixels, negative being up the screen.
## Two rises per cycle, one per foot, blended against the idle breath.
func bob() -> float:
	var walk: float = -absf(sin(phase)) * BOB_PIXELS
	var idle: float = sin(breath) * BREATH_PIXELS
	return lerpf(idle, walk, stride)


## Scale to apply to the body, x then y. Widest and shortest at footfall, when
## `bob` is at its lowest, and tallest at mid-step.
func squash() -> Vector2:
	var k: float = cos(phase * 2.0) * SQUASH * stride
	return Vector2(1.0 + k, 1.0 - k)


## Screen-space offset leaning into the direction of travel. `facing` is a
## screen-space vector; its length is ignored.
func lean(facing: Vector2) -> Vector2:
	if facing.length_squared() < 0.000001:
		return Vector2.ZERO
	return facing.normalized() * LEAN_PIXELS * stride


## Multiplier on the shadow's radius. The shadow tightens as the body lifts,
## which is what sells the body leaving the ground rather than sliding along it.
func shadow_scale() -> float:
	return lerpf(1.0, 0.86, absf(sin(phase)) * stride)
