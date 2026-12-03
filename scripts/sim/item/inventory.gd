class_name Inventory
extends RefCounted
## Grid bag where items occupy multiple cells. ARPG_SPEC.md section 4.5.
##
## Occupancy is a flat PackedInt32Array of slot indices, -1 for empty, rather
## than a per-cell object reference: the whole point of a grid bag is the
## overlap test, and testing a rectangle against an int array is one pass with
## no allocation.
##
## Phase 7 adds the town stash, which is this class with different dimensions.

const DEFAULT_WIDTH: int = 10
const DEFAULT_HEIGHT: int = 6

const EMPTY: int = -1

var width: int
var height: int

## Items in insertion order. Index into this is what `_cells` stores.
var items: Array[Item] = []

## Top-left cell of each item in `items`, same index.
var positions: Array[Vector2i] = []

var _cells: PackedInt32Array


func _init(bag_width: int = DEFAULT_WIDTH, bag_height: int = DEFAULT_HEIGHT) -> void:
	width = maxi(bag_width, 1)
	height = maxi(bag_height, 1)
	_cells = PackedInt32Array()
	_cells.resize(width * height)
	_cells.fill(EMPTY)


func cell_count() -> int:
	return width * height


func item_count() -> int:
	return items.size()


func is_empty() -> bool:
	return items.is_empty()


## Index of the item occupying `cell`, or EMPTY.
func index_at(cell: Vector2i) -> int:
	if not _in_bounds(cell):
		return EMPTY
	return _cells[cell.y * width + cell.x]


func item_at(cell: Vector2i) -> Item:
	var index: int = index_at(cell)
	if index == EMPTY:
		return null
	return items[index]


func position_of(item: Item) -> Vector2i:
	var index: int = items.find(item)
	if index < 0:
		return Vector2i(-1, -1)
	return positions[index]


func has(item: Item) -> bool:
	return items.has(item)


## True when `item`'s footprint fits at `origin` with nothing else in the way.
## `ignore_index` lets a move test against the bag as it would be *without* the
## item being moved, so an item can always be dropped back where it already is.
func fits(item: Item, origin: Vector2i, ignore_index: int = EMPTY) -> bool:
	var size: Vector2i = item.grid_size()
	if origin.x < 0 or origin.y < 0:
		return false
	if origin.x + size.x > width or origin.y + size.y > height:
		return false
	for y: int in range(origin.y, origin.y + size.y):
		for x: int in range(origin.x, origin.x + size.x):
			var occupant: int = _cells[y * width + x]
			if occupant != EMPTY and occupant != ignore_index:
				return false
	return true


## Places `item` at `origin`. Returns false and changes nothing if it does not
## fit, so a caller can try a position without having to undo.
func place(item: Item, origin: Vector2i) -> bool:
	if item == null or has(item):
		return false
	if not fits(item, origin):
		return false
	var index: int = items.size()
	items.append(item)
	positions.append(origin)
	_stamp(index, origin, item.grid_size())
	return true


## First position `item` fits, scanning rows top to bottom. Returns (-1,-1) when
## the bag is too full.
##
## Row-major so the bag fills the way a player reads it. A best-fit search would
## pack tighter and would also scatter related drops apart.
func first_fit(item: Item) -> Vector2i:
	var size: Vector2i = item.grid_size()
	for y: int in range(height - size.y + 1):
		for x: int in range(width - size.x + 1):
			var origin := Vector2i(x, y)
			if fits(item, origin):
				return origin
	return Vector2i(-1, -1)


## Places `item` in the first position it fits. This is what a pickup calls.
func add(item: Item) -> bool:
	var origin: Vector2i = first_fit(item)
	if origin.x < 0:
		return false
	return place(item, origin)


func can_add(item: Item) -> bool:
	return first_fit(item).x >= 0


## Removes `item`. Returns false if it was not in the bag.
##
## Removal reindexes: `_cells` stores positions in `items`, so deleting from the
## middle would leave every later item's stamp pointing one slot too high. The
## cells are rebuilt rather than patched, because patching this is exactly the
## kind of thing that works until the bag has three items in it.
func remove(item: Item) -> bool:
	var index: int = items.find(item)
	if index < 0:
		return false
	items.remove_at(index)
	positions.remove_at(index)
	_rebuild()
	return true


## Moves an item already in the bag to `origin`. Returns false and leaves it
## where it was if the new position does not fit.
func move(item: Item, origin: Vector2i) -> bool:
	var index: int = items.find(item)
	if index < 0:
		return false
	if not fits(item, origin, index):
		return false
	positions[index] = origin
	_rebuild()
	return true


func clear() -> void:
	items.clear()
	positions.clear()
	_cells.fill(EMPTY)


## Cells not covered by any item.
func free_cells() -> int:
	var total: int = 0
	for i: int in range(_cells.size()):
		if _cells[i] == EMPTY:
			total += 1
	return total


func _in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < height


func _stamp(index: int, origin: Vector2i, size: Vector2i) -> void:
	for y: int in range(origin.y, origin.y + size.y):
		for x: int in range(origin.x, origin.x + size.x):
			_cells[y * width + x] = index


func _rebuild() -> void:
	_cells.fill(EMPTY)
	for i: int in range(items.size()):
		_stamp(i, positions[i], items[i].grid_size())
