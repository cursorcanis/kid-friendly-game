class_name Actor
extends RefCounted
## A moving entity. Plain object — no Node, no scene tree.
##
## Position is held in *fractional tile* coordinates rather than pixels, so the
## simulation never has to know about the isometric projection. The view
## converts on the way out (ARPG_SPEC.md section 3).

## Previous tick's position, kept so the view can interpolate between ticks
## instead of snapping at 60 Hz (ARPG_SPEC.md section 3).
var previous_pos: Vector2

var pos: Vector2

## Tiles per second.
var speed: float = 4.5

## Transient multiplier on `speed`, rebuilt each tick from status effects
## (ARPG_SPEC.md section 4.3's chill). Separate from `speed` so a slow that
## expires cannot leave the actor permanently slower — restoring a scaled value
## by dividing it back out drifts, and a slow applied twice would compound.
var speed_multiplier: float = 1.0

var _path: Array[Vector2i] = []
var _waypoint: int = 0


func _init(start_tile: Vector2i = Vector2i.ZERO) -> void:
	pos = Vector2(start_tile)
	previous_pos = pos


## The tile the actor currently occupies.
func tile() -> Vector2i:
	return Vector2i(roundi(pos.x), roundi(pos.y))


func is_moving() -> bool:
	return _waypoint < _path.size()


## Replaces the current route. An empty path stops the actor where it stands.
func set_path(new_path: Array[Vector2i]) -> void:
	_path = new_path
	_waypoint = 0
	# The first waypoint is the tile we are already on; skip it so the actor
	# does not stutter backwards to its own centre before setting off.
	if _path.size() > 0 and _path[0] == tile():
		_waypoint = 1


func stop() -> void:
	_path = []
	_waypoint = 0


func remaining_path() -> Array[Vector2i]:
	return _path.slice(_waypoint)


## Advances one fixed tick. `delta` is the fixed timestep, never a frame time.
func step(delta: float) -> void:
	previous_pos = pos
	if not is_moving():
		return

	var budget: float = speed * maxf(speed_multiplier, 0.0) * delta
	# Consume waypoints within this tick's travel budget, so a high speed or a
	# long tick cannot overshoot a corner and cut through a wall.
	while budget > 0.0 and _waypoint < _path.size():
		var target := Vector2(_path[_waypoint])
		var to_target: Vector2 = target - pos
		var distance: float = to_target.length()
		if distance <= 0.0001:
			_waypoint += 1
			continue
		if distance <= budget:
			pos = target
			budget -= distance
			_waypoint += 1
		else:
			pos += to_target / distance * budget
			budget = 0.0
