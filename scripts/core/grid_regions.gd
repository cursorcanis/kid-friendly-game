class_name GridRegions
extends RefCounted
## Connectivity analysis over a TileGrid: what is reachable from where, and how
## many disconnected pockets of floor a level has.
##
## Used by the cavern generator's connectivity pass and by LevelValidator.
## ARPG_SPEC.md section 4.6 requires every generated level to be checked for
## orphaned regions, and this is the machinery that answers it.
##
## Movement rules are taken from PathFinder, not reimplemented: 8-directional,
## with diagonals refused where two wall corners touch. A flood fill that was
## even slightly more permissive than the pathfinder would report a level as
## fully connected that the player cannot actually cross -- the validator would
## then certify exactly the levels it exists to reject.

## Same order as PathFinder's, though order is irrelevant to a flood fill.
const _NEIGHBOURS: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
	Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1),
]


## Byte per cell: 1 where reachable from `start`, 0 elsewhere. Walls are always
## 0. An unwalkable `start` yields an all-zero result.
static func reachable_mask(grid: TileGrid, start: Vector2i) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(grid.cell_count())
	seen.fill(0)
	if not grid.is_walkable(start):
		return seen
	_fill_from(grid, grid.walkable_mask(), seen, grid.tile_to_index(start))
	return seen


## Flood fill from `start_index`, marking `seen`. Walkability is read from the
## pre-built `walkable` mask rather than through grid.is_walkable(), and the
## diagonal rule is inlined rather than calling PathFinder.can_cut(): both are
## hit eight times per cell, and the method-call overhead dominated the sweep.
##
## The inlined rule must stay identical to PathFinder.can_cut() — a diagonal is
## legal only when both orthogonal cells it passes between are open.
## test_generation.gd asserts the two agree on a corner-seam grid.
static func _fill_from(
	grid: TileGrid,
	walkable: PackedByteArray,
	seen: PackedByteArray,
	start_index: int
) -> PackedInt32Array:
	var width: int = grid.width
	var height: int = grid.height
	var members := PackedInt32Array()

	# Explicit stack rather than recursion: a 56x56 cavern can chain thousands
	# of cells deep and GDScript has no tail calls.
	var stack := PackedInt32Array()
	stack.append(start_index)
	seen[start_index] = 1
	members.append(start_index)

	while stack.size() > 0:
		var index: int = stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		var tile: Vector2i = grid.index_to_tile(index)
		var x: int = tile.x
		var y: int = tile.y

		for offset: Vector2i in _NEIGHBOURS:
			var nx: int = x + offset.x
			var ny: int = y + offset.y
			if nx < 0 or ny < 0 or nx >= width or ny >= height:
				continue
			var next_index: int = ny * width + nx
			if walkable[next_index] == 0 or seen[next_index] == 1:
				continue
			if offset.x != 0 and offset.y != 0:
				if walkable[y * width + nx] == 0 or walkable[ny * width + x] == 0:
					continue
			seen[next_index] = 1
			members.append(next_index)
			stack.append(next_index)

	return members


static func count_reachable(grid: TileGrid, start: Vector2i) -> int:
	var mask: PackedByteArray = reachable_mask(grid, start)
	var total: int = 0
	for i: int in range(mask.size()):
		if mask[i] == 1:
			total += 1
	return total


## True when every floor cell in the grid can be reached from `start`. This is
## the "no orphaned regions" invariant from section 4.6.
static func is_fully_connected(grid: TileGrid, start: Vector2i) -> bool:
	return count_reachable(grid, start) == grid.floor_count()


## Every disconnected pocket of floor, as arrays of cell indices, largest first.
## Sorting makes "keep the biggest, discard the rest" a slice.
static func regions(grid: TileGrid) -> Array[PackedInt32Array]:
	var found: Array[PackedInt32Array] = []
	var walkable: PackedByteArray = grid.walkable_mask()
	var visited := PackedByteArray()
	visited.resize(grid.cell_count())
	visited.fill(0)

	# One flood fill total, collecting members as it goes. The obvious version --
	# calling reachable_mask() per region and scanning it for set bits -- costs a
	# full-grid allocation and a full-grid scan for every region found, and a
	# rough cavern has dozens.
	for start_index: int in range(grid.cell_count()):
		if visited[start_index] == 1:
			continue
		if walkable[start_index] == 0:
			visited[start_index] = 1
			continue
		found.append(_fill_from(grid, walkable, visited, start_index))

	found.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool:
		return a.size() > b.size())
	return found


## The largest connected pocket of floor, or an empty array for a solid grid.
static func largest_region(grid: TileGrid) -> PackedInt32Array:
	var found: Array[PackedInt32Array] = regions(grid)
	if found.is_empty():
		return PackedInt32Array()
	return found[0]
