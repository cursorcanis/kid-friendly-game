class_name TileGrid
extends RefCounted
## A plain tile grid. No Node, no TileMapLayer, no scene tree.
##
## ARPG_SPEC.md section 3: this is what the generators produce and what the
## simulation reasons about. The view paints it afterwards. Keeping it a plain
## object is what lets Phase 3's "generate 500 levels and assert invariants"
## test run headlessly.

enum Cell {
	FLOOR = 0,
	WALL = 1,
}

var width: int
var height: int

var _cells: PackedByteArray


func _init(grid_width: int, grid_height: int, fill: Cell = Cell.WALL) -> void:
	width = maxi(grid_width, 0)
	height = maxi(grid_height, 0)
	_cells = PackedByteArray()
	_cells.resize(width * height)
	_cells.fill(fill)


func in_bounds(tile: Vector2i) -> bool:
	return tile.x >= 0 and tile.y >= 0 and tile.x < width and tile.y < height


func get_cell(tile: Vector2i) -> Cell:
	if not in_bounds(tile):
		return Cell.WALL
	return _cells[tile.y * width + tile.x] as Cell


func set_cell(tile: Vector2i, value: Cell) -> void:
	if not in_bounds(tile):
		return
	_cells[tile.y * width + tile.x] = value


func is_walkable(tile: Vector2i) -> bool:
	# Out of bounds reads as wall, so callers never need their own bounds check.
	return get_cell(tile) == Cell.FLOOR


## Flat array index for a tile. Pathfinding works in indices rather than
## Vector2i to keep its scratch arrays as packed arrays.
func tile_to_index(tile: Vector2i) -> int:
	return tile.y * width + tile.x


func index_to_tile(index: int) -> Vector2i:
	# The one deliberate integer division in the grid layer. It is centralised
	# here so the project-wide integer_division=error setting keeps catching the
	# accidental cases (truncating damage or stat maths) everywhere else.
	@warning_ignore("integer_division")
	var row: int = index / width
	return Vector2i(index - row * width, row)


func cell_count() -> int:
	return width * height


## Rectangle fill, inclusive of both corners. Clipped to bounds.
func fill_rect(rect: Rect2i, value: Cell) -> void:
	var x0: int = maxi(rect.position.x, 0)
	var y0: int = maxi(rect.position.y, 0)
	var x1: int = mini(rect.position.x + rect.size.x - 1, width - 1)
	var y1: int = mini(rect.position.y + rect.size.y - 1, height - 1)
	for y: int in range(y0, y1 + 1):
		for x: int in range(x0, x1 + 1):
			_cells[y * width + x] = value


## One byte per cell: 1 where walkable, 0 where solid.
##
## Exists so connectivity analysis can read walkability straight out of an array
## instead of calling is_walkable() eight times per cell. A flood fill over a
## 56x56 cavern makes tens of thousands of those calls, and the 500-level
## invariant sweep runs several fills per level.
func walkable_mask() -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(_cells.size())
	for i: int in range(_cells.size()):
		mask[i] = 1 if _cells[i] == Cell.FLOOR else 0
	return mask


## Count of walkable cells. Used by tests and by Phase 3's connectivity checks.
func floor_count() -> int:
	var total: int = 0
	for i: int in range(_cells.size()):
		if _cells[i] == Cell.FLOOR:
			total += 1
	return total
