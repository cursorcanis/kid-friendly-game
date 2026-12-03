class_name RoomCorridorGen
extends RefCounted
## Room-and-corridor dungeon generator: BSP split, one room per leaf, corridors
## along the split tree. ARPG_SPEC.md section 4.6's first required generator.
##
## Connectivity is guaranteed by construction rather than repaired afterwards.
## Every BSP node joins its two children with a corridor, so the recursion tree
## is itself a spanning tree over the rooms — there is no way to produce an
## orphan. LevelValidator still checks, because "guaranteed by construction" is
## a claim about code that can rot, but the check should never fire here.
##
## Everything is driven by the passed-in Rng and nothing else, so a seed
## reproduces a floor exactly (section 3).

const WIDTH: int = 56
const HEIGHT: int = 56

## A leaf stops splitting below this, which sets the coarse room grain.
const MIN_LEAF: int = 12

## Leave at least this much wall between a room and its leaf edge, so two rooms
## in adjacent leaves never end up flush against each other.
const ROOM_MARGIN: int = 1

const MIN_ROOM: int = 4

## How far off-centre a split may land, as a fraction of the axis. Splitting
## exactly in half every time produces a visibly regular grid of rooms.
const SPLIT_JITTER: float = 0.18

## Recursion depth cap. With MIN_LEAF at 12 on a 56-wide map this is never the
## binding constraint; it exists so a future size change cannot recurse away.
const MAX_DEPTH: int = 6


static func generate(rng: Rng, depth: int) -> Level:
	var grid := TileGrid.new(WIDTH, HEIGHT, TileGrid.Cell.WALL)
	var level := Level.new(grid, depth)
	level.kind = Level.Kind.ROOMS

	var rooms: Array[Rect2i] = []
	_split(grid, rng, Rect2i(0, 0, WIDTH, HEIGHT), 0, rooms)
	level.rooms = rooms

	if rooms.is_empty():
		# Cannot happen with the constants above, but a caller that shrinks the
		# map should get an obviously empty level rather than a crash.
		return level

	_place_stairs(level, rooms)
	return level


## Recursively halves `area`, carving a room once it stops. Returns the centre
## of the room (or sub-tree) carved inside, so the caller can join its two
## children with a corridor.
static func _split(
	grid: TileGrid,
	rng: Rng,
	area: Rect2i,
	level_depth: int,
	rooms: Array[Rect2i]
) -> Vector2i:
	var can_split_x: bool = area.size.x >= MIN_LEAF * 2
	var can_split_y: bool = area.size.y >= MIN_LEAF * 2

	if level_depth >= MAX_DEPTH or (not can_split_x and not can_split_y):
		var room: Rect2i = _carve_room(grid, rng, area)
		rooms.append(room)
		return room.get_center()

	# Split the longer axis, so rooms stay roughly square rather than degrading
	# into slivers. Only fall back to a coin flip when both axes are equal.
	var split_vertically: bool
	if can_split_x and can_split_y:
		if area.size.x > area.size.y:
			split_vertically = true
		elif area.size.y > area.size.x:
			split_vertically = false
		else:
			split_vertically = rng.next_range_i(0, 1) == 0
	else:
		split_vertically = can_split_x

	var axis_length: int = area.size.x if split_vertically else area.size.y
	var jitter: int = int(float(axis_length) * SPLIT_JITTER)
	# Halved in float space on purpose: integer_division is an error project-wide
	# (see tile_grid.gd), so the accidental truncations stay catchable.
	var middle: int = int(float(axis_length) * 0.5)
	var cut: int = middle + rng.next_range_i(-jitter, jitter)
	cut = clampi(cut, MIN_LEAF, axis_length - MIN_LEAF)

	var first: Rect2i
	var second: Rect2i
	if split_vertically:
		first = Rect2i(area.position, Vector2i(cut, area.size.y))
		second = Rect2i(
			Vector2i(area.position.x + cut, area.position.y),
			Vector2i(area.size.x - cut, area.size.y))
	else:
		first = Rect2i(area.position, Vector2i(area.size.x, cut))
		second = Rect2i(
			Vector2i(area.position.x, area.position.y + cut),
			Vector2i(area.size.x, area.size.y - cut))

	var a: Vector2i = _split(grid, rng, first, level_depth + 1, rooms)
	var b: Vector2i = _split(grid, rng, second, level_depth + 1, rooms)
	_carve_corridor(grid, rng, a, b)
	# Either child's centre identifies this sub-tree; the corridor just joined
	# them, so a corridor to one reaches both.
	return a


static func _carve_room(grid: TileGrid, rng: Rng, area: Rect2i) -> Rect2i:
	var max_w: int = area.size.x - ROOM_MARGIN * 2
	var max_h: int = area.size.y - ROOM_MARGIN * 2
	# A leaf smaller than MIN_ROOM gets whatever it has rather than a room that
	# overflows its own leaf and merges with the neighbour.
	var min_w: int = mini(MIN_ROOM, max_w)
	var min_h: int = mini(MIN_ROOM, max_h)
	var w: int = rng.next_range_i(min_w, maxi(min_w, max_w))
	var h: int = rng.next_range_i(min_h, maxi(min_h, max_h))

	var x: int = area.position.x + ROOM_MARGIN
	var y: int = area.position.y + ROOM_MARGIN
	if max_w > w:
		x += rng.next_range_i(0, max_w - w)
	if max_h > h:
		y += rng.next_range_i(0, max_h - h)

	# Keep a solid wall ring around the whole map. A room flush to the border
	# would let the player walk the outer edge, and the view culls walls that
	# border floor, which would leave the map looking cut off.
	x = clampi(x, 1, maxi(1, grid.width - w - 1))
	y = clampi(y, 1, maxi(1, grid.height - h - 1))
	w = mini(w, grid.width - x - 1)
	h = mini(h, grid.height - y - 1)

	var room := Rect2i(x, y, maxi(w, 1), maxi(h, 1))
	grid.fill_rect(room, TileGrid.Cell.FLOOR)
	return room


## L-shaped corridor between two points, with the elbow order randomised so the
## dog-legs do not all bend the same way.
static func _carve_corridor(grid: TileGrid, rng: Rng, from_tile: Vector2i, to_tile: Vector2i) -> void:
	if rng.next_range_i(0, 1) == 0:
		_carve_h(grid, from_tile.x, to_tile.x, from_tile.y)
		_carve_v(grid, from_tile.y, to_tile.y, to_tile.x)
	else:
		_carve_v(grid, from_tile.y, to_tile.y, from_tile.x)
		_carve_h(grid, from_tile.x, to_tile.x, to_tile.y)


static func _carve_h(grid: TileGrid, x0: int, x1: int, y: int) -> void:
	var clamped_y: int = clampi(y, 1, grid.height - 2)
	for x: int in range(mini(x0, x1), maxi(x0, x1) + 1):
		grid.set_cell(Vector2i(clampi(x, 1, grid.width - 2), clamped_y), TileGrid.Cell.FLOOR)


static func _carve_v(grid: TileGrid, y0: int, y1: int, x: int) -> void:
	var clamped_x: int = clampi(x, 1, grid.width - 2)
	for y: int in range(mini(y0, y1), maxi(y0, y1) + 1):
		grid.set_cell(Vector2i(clamped_x, clampi(y, 1, grid.height - 2)), TileGrid.Cell.FLOOR)


## Entrance and exit go in the two rooms furthest apart, so descending always
## means crossing the floor rather than stepping sideways onto the next stair.
static func _place_stairs(level: Level, rooms: Array[Rect2i]) -> void:
	var best_a: int = 0
	var best_b: int = rooms.size() - 1
	var best_distance: float = -1.0
	for i: int in range(rooms.size()):
		for j: int in range(i + 1, rooms.size()):
			var distance: float = Vector2(rooms[i].get_center()).distance_to(
				Vector2(rooms[j].get_center()))
			if distance > best_distance:
				best_distance = distance
				best_a = i
				best_b = j

	level.entrance = rooms[best_a].get_center()
	level.exit = rooms[best_b].get_center()
