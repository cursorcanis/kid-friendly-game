class_name PathFinder
extends RefCounted
## Deterministic 8-directional A* over a TileGrid, plus line-of-sight smoothing.
##
## ARPG_SPEC.md section 4.2 permits AStarGrid2D, but this is hand-rolled for two
## reasons: the simulation layer stays free of engine types (section 3), and tie
## breaking is under our control, so the same request always returns the exact
## same path. Monster packs in section 4.2 will share one budgeted queue on top
## of this.

const SQRT2: float = 1.4142135623730951

# Clockwise from north. Diagonals last so that, on an exact cost tie, the
# straight step is expanded first and paths look natural rather than staircased.
const _NEIGHBOURS: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
	Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1),
]


## The tile to route to for something standing at the float position `at`.
##
## `Actor.tile()` rounds, and an actor that stopped between two waypoints can
## round onto a *wall it is merely standing beside*: a Barbed Slinger resting at
## x=37.52 reports tile 38, which was solid rock, while its body is plainly in
## tile 37. Everything keyed off that tile then fails at once — A* has no route
## into a wall, so an order to attack it was silently dropped and the character
## stood still while the player clicked a monster four tiles away. The monster
## could not be reached at all, so the floor could never be cleared; the balance
## probe is what found it, as a floor that stalled with one monster left.
##
## Rounding is kept when it lands somewhere legal, so this changes nothing in
## the overwhelmingly common case. Only the half-tile straddle is repaired, and
## only ever into one of the four tiles the position actually touches — never
## somewhere the actor is not.
static func walkable_tile_at(grid: TileGrid, at: Vector2) -> Vector2i:
	var rounded := Vector2i(roundi(at.x), roundi(at.y))
	if grid.is_walkable(rounded):
		return rounded

	var low := Vector2i(floori(at.x), floori(at.y))
	var best: Vector2i = rounded
	var best_distance: float = INF
	for corner: Vector2i in [
		low, Vector2i(low.x + 1, low.y), Vector2i(low.x, low.y + 1),
		Vector2i(low.x + 1, low.y + 1),
	]:
		if not grid.is_walkable(corner):
			continue
		var distance: float = at.distance_squared_to(Vector2(corner))
		if distance < best_distance:
			best_distance = distance
			best = corner
	return best


## Path from `start` to `goal` inclusive of both, or an empty array if no route
## exists. The returned path is smoothed.
static func find_path(grid: TileGrid, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var raw: Array[Vector2i] = find_path_raw(grid, start, goal)
	return smooth(grid, raw)


## Unsmoothed A*. Exposed separately so tests can assert on the exact expansion
## result without smoothing hiding a bug.
static func find_path_raw(grid: TileGrid, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not grid.is_walkable(start) or not grid.is_walkable(goal):
		return result
	if start == goal:
		result.append(start)
		return result

	var count: int = grid.cell_count()
	var g_score := PackedFloat32Array()
	g_score.resize(count)
	g_score.fill(INF)
	var f_score := PackedFloat32Array()
	f_score.resize(count)
	f_score.fill(INF)
	var came_from := PackedInt32Array()
	came_from.resize(count)
	came_from.fill(-1)
	var closed := PackedByteArray()
	closed.resize(count)
	closed.fill(0)

	var start_index: int = grid.tile_to_index(start)
	var goal_index: int = grid.tile_to_index(goal)
	g_score[start_index] = 0.0
	f_score[start_index] = _heuristic(start, goal)

	var heap := PackedInt32Array()
	heap.append(start_index)

	while heap.size() > 0:
		var current: int = _heap_pop(heap, f_score)
		if current == goal_index:
			return _reconstruct(grid, came_from, current)
		if closed[current] == 1:
			continue
		closed[current] = 1

		var current_tile: Vector2i = grid.index_to_tile(current)
		for offset: Vector2i in _NEIGHBOURS:
			var next_tile: Vector2i = current_tile + offset
			if not grid.is_walkable(next_tile):
				continue
			var diagonal: bool = offset.x != 0 and offset.y != 0
			if diagonal and not can_cut(grid, current_tile, offset):
				continue
			var next_index: int = grid.tile_to_index(next_tile)
			if closed[next_index] == 1:
				continue
			var step: float = SQRT2 if diagonal else 1.0
			var tentative: float = g_score[current] + step
			if tentative < g_score[next_index]:
				came_from[next_index] = current
				g_score[next_index] = tentative
				f_score[next_index] = tentative + _heuristic(next_tile, goal)
				_heap_push(heap, next_index, f_score)

	return result


## Octile distance. Admissible for 8-way movement with SQRT2 diagonals, so A*
## stays optimal.
static func _heuristic(from_tile: Vector2i, to_tile: Vector2i) -> float:
	var dx: int = absi(from_tile.x - to_tile.x)
	var dy: int = absi(from_tile.y - to_tile.y)
	var short_side: int = mini(dx, dy)
	var long_side: int = maxi(dx, dy)
	return (SQRT2 - 1.0) * short_side + long_side


## A diagonal step is only legal when both orthogonal neighbours it passes
## between are open. Without this an actor slips through the seam between two
## touching wall corners -- ARPG_SPEC.md section 7 requires it never clips.
##
## Public because connectivity analysis (GridRegions) has to use the identical
## rule. If flood fill were more permissive than the pathfinder, the validator
## would certify a floor as fully reachable that the player cannot actually
## walk across.
static func can_cut(grid: TileGrid, from_tile: Vector2i, offset: Vector2i) -> bool:
	var side_a: Vector2i = from_tile + Vector2i(offset.x, 0)
	var side_b: Vector2i = from_tile + Vector2i(0, offset.y)
	return grid.is_walkable(side_a) and grid.is_walkable(side_b)


static func _reconstruct(grid: TileGrid, came_from: PackedInt32Array, current: int) -> Array[Vector2i]:
	var reversed_path: Array[Vector2i] = []
	var node: int = current
	while node != -1:
		reversed_path.append(grid.index_to_tile(node))
		node = came_from[node]
	reversed_path.reverse()
	return reversed_path


## Drops waypoints that a straight walk can skip. Keeps the first and last tile.
static func smooth(grid: TileGrid, path: Array[Vector2i]) -> Array[Vector2i]:
	if path.size() <= 2:
		return path
	var out: Array[Vector2i] = [path[0]]
	var anchor: int = 0
	for i: int in range(1, path.size()):
		if i == path.size() - 1:
			out.append(path[i])
			break
		# Look one past i: if the anchor can already see i+1 directly, i is
		# redundant and gets dropped.
		if not has_line_of_sight(grid, path[anchor], path[i + 1]):
			out.append(path[i])
			anchor = i
	return out


## Conservative walkability check along a straight line between tile centres.
## Steps in small increments and rejects the moment it lands on a wall, so it
## never approves a route the mover could not physically take.
static func has_line_of_sight(grid: TileGrid, from_tile: Vector2i, to_tile: Vector2i) -> bool:
	if not grid.is_walkable(from_tile) or not grid.is_walkable(to_tile):
		return false
	var delta: Vector2i = to_tile - from_tile
	var steps: int = maxi(absi(delta.x), absi(delta.y)) * 2
	if steps == 0:
		return true
	var previous: Vector2i = from_tile
	for i: int in range(1, steps + 1):
		var t: float = float(i) / float(steps)
		var sample := Vector2i(
			from_tile.x + roundi(delta.x * t),
			from_tile.y + roundi(delta.y * t)
		)
		if not grid.is_walkable(sample):
			return false
		# Guard the diagonal seam again: moving from `previous` to `sample`
		# diagonally must not squeeze between two wall corners.
		var move: Vector2i = sample - previous
		if move.x != 0 and move.y != 0 and not can_cut(grid, previous, move):
			return false
		previous = sample
	return true


# --- binary min-heap over tile indices, ordered by f_score ------------------
# Ties break on the lower index so the search is reproducible run to run.

static func _heap_push(heap: PackedInt32Array, value: int, scores: PackedFloat32Array) -> void:
	heap.append(value)
	var child: int = heap.size() - 1
	while child > 0:
		@warning_ignore("integer_division")
		var parent: int = (child - 1) / 2
		if _less(heap[child], heap[parent], scores):
			var swap: int = heap[child]
			heap[child] = heap[parent]
			heap[parent] = swap
			child = parent
		else:
			break


static func _heap_pop(heap: PackedInt32Array, scores: PackedFloat32Array) -> int:
	var top: int = heap[0]
	var last: int = heap[heap.size() - 1]
	heap.remove_at(heap.size() - 1)
	if heap.size() == 0:
		return top
	heap[0] = last
	var parent: int = 0
	while true:
		var left: int = parent * 2 + 1
		var right: int = left + 1
		var smallest: int = parent
		if left < heap.size() and _less(heap[left], heap[smallest], scores):
			smallest = left
		if right < heap.size() and _less(heap[right], heap[smallest], scores):
			smallest = right
		if smallest == parent:
			break
		var swap: int = heap[parent]
		heap[parent] = heap[smallest]
		heap[smallest] = swap
		parent = smallest
	return top


static func _less(a: int, b: int, scores: PackedFloat32Array) -> bool:
	if scores[a] == scores[b]:
		return a < b
	return scores[a] < scores[b]
