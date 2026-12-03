class_name OutdoorGen
extends RefCounted
## Outdoor floors: a forest or a desert. The owner's layout (2026-11-14): open
## ground joined by winding paths and clearings, edged by dense trees or rock
## instead of dungeon walls, with monsters roaming the open ground.
##
## Built like a cavern -- noise, cellular-automata smoothing, a connectivity
## pass -- but tuned the other way round. A cavern is solid rock with a space
## carved out of it; an outdoor floor is open ground with obstacles standing in
## it: groves of trees in a forest, outcrops in a desert. A thick, ragged band
## round the edge stands in for the treeline or the cliffs, so the map never
## ends in a straight wall. Afterwards a trail is laid from the entrance to the
## exit by way of two waypoints, so it wanders instead of running straight, and
## `Level.trail` records it for the view to paint with the path ground.
##
## Nothing here touches the art: a WALL cell is a tree or a rock only because the
## view draws it as one.

const WIDTH: int = 60
const HEIGHT: int = 60

## The treeline. Cells within SOLID_BORDER of the edge are always obstacle; the
## next RAGGED_BORDER cells are obstacle with RAGGED_CHANCE, so after smoothing
## the edge reads as a forest margin rather than a ruled line.
const SOLID_BORDER: int = 3
const RAGGED_BORDER: int = 3
const RAGGED_CHANCE: float = 0.7

## Obstacles are placed as clusters rather than scattered: scattered cells are
## erased by the smoothing, which left an empty field with no groves at all
## (measured 2026-11-14). Each cluster is a ragged disc; between them lie the
## clearings, and the trail bends round them. Desert outcrops are fewer and
## smaller than forest groves, so the desert reads as the more open of the two.
const FOREST_GROVES: Vector2i = Vector2i(14, 20)
const DESERT_OUTCROPS: Vector2i = Vector2i(8, 12)
const GROVE_RADIUS: Vector2 = Vector2(1.5, 4.5)
const DESERT_RADIUS: Vector2 = Vector2(1.2, 3.5)
## How much a cluster's edge wobbles, in tiles.
const EDGE_NOISE: float = 1.2

const SMOOTHING_PASSES: int = 1

## An outdoor floor that came out mostly obstacle is not open ground; retry.
const MIN_OPEN_FRACTION: float = 0.5
const MAX_ATTEMPTS: int = 8

## Half-width of the painted trail, in tiles: 1 gives a three-wide path.
const TRAIL_RADIUS: int = 1


static func generate(rng: Rng, depth: int, kind: Level.Kind) -> Level:
	# A mountain is laid out like the desert: fewer, larger outcrops (crags).
	var grid: TileGrid = _build_grid(rng, kind == Level.Kind.DESERT or kind == Level.Kind.MOUNTAIN)
	var level := Level.new(grid, depth)
	level.kind = kind
	level.ground = Level.ground_for(kind)
	level.trail_ground = Level.trail_ground_for(kind)
	CavernGen._place_stairs(level)
	_lay_trail(level, rng)
	return level


static func _build_grid(rng: Rng, desert: bool) -> TileGrid:
	var grid: TileGrid = null
	for _attempt: int in range(MAX_ATTEMPTS):
		var cells: PackedByteArray = _border(rng)
		_stamp_clusters(cells, rng, desert)
		for _pass_index: int in range(SMOOTHING_PASSES):
			cells = _smooth(cells)
		grid = _to_grid(cells)
		CavernGen._connect(grid)
		if float(grid.floor_count()) / float(grid.cell_count()) >= MIN_OPEN_FRACTION:
			return grid
	# Every attempt came out crowded. The last one is still legal and connected.
	return grid


## Open ground inside a ragged treeline.
static func _border(rng: Rng) -> PackedByteArray:
	var cells := PackedByteArray()
	cells.resize(WIDTH * HEIGHT)
	cells.fill(TileGrid.Cell.WALL)
	for y: int in range(1, HEIGHT - 1):
		for x: int in range(1, WIDTH - 1):
			var edge: int = mini(mini(x, y), mini(WIDTH - 1 - x, HEIGHT - 1 - y))
			if edge < SOLID_BORDER:
				continue
			if edge < SOLID_BORDER + RAGGED_BORDER and rng.next_float() < RAGGED_CHANCE:
				continue
			cells[y * WIDTH + x] = TileGrid.Cell.FLOOR
	return cells


## Groves (or outcrops): ragged discs of obstacle dropped on the open ground.
static func _stamp_clusters(cells: PackedByteArray, rng: Rng, desert: bool) -> void:
	var count_range: Vector2i = DESERT_OUTCROPS if desert else FOREST_GROVES
	var radius_range: Vector2 = DESERT_RADIUS if desert else GROVE_RADIUS
	var inner: int = SOLID_BORDER + RAGGED_BORDER
	for _i: int in range(rng.next_range_i(count_range.x, count_range.y)):
		var centre := Vector2(rng.next_range_f(float(inner), float(WIDTH - inner)),
			rng.next_range_f(float(inner), float(HEIGHT - inner)))
		var radius: float = rng.next_range_f(radius_range.x, radius_range.y)
		var reach: int = ceili(radius + EDGE_NOISE)
		for y: int in range(maxi(1, int(centre.y) - reach), mini(HEIGHT - 1, int(centre.y) + reach + 1)):
			for x: int in range(maxi(1, int(centre.x) - reach), mini(WIDTH - 1, int(centre.x) + reach + 1)):
				if Vector2(x, y).distance_to(centre) < radius + rng.next_range_f(-EDGE_NOISE, EDGE_NOISE):
					cells[y * WIDTH + x] = TileGrid.Cell.WALL


## The same 4-5 rule as CavernGen, on this generator's own dimensions.
static func _smooth(source: PackedByteArray) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(source.size())
	result.fill(TileGrid.Cell.WALL)
	for y: int in range(1, HEIGHT - 1):
		var row: int = y * WIDTH
		var above: int = row - WIDTH
		var below: int = row + WIDTH
		for x: int in range(1, WIDTH - 1):
			var walls: int = (
				source[above + x - 1] + source[above + x] + source[above + x + 1]
				+ source[row + x - 1] + source[row + x + 1]
				+ source[below + x - 1] + source[below + x] + source[below + x + 1]
			)
			var solid: bool = source[row + x] == TileGrid.Cell.WALL
			var becomes_wall: bool = walls > CavernGen.DEATH_LIMIT if solid else walls >= CavernGen.BIRTH_LIMIT
			if not becomes_wall:
				result[row + x] = TileGrid.Cell.FLOOR
	return result


static func _to_grid(cells: PackedByteArray) -> TileGrid:
	var grid := TileGrid.new(WIDTH, HEIGHT, TileGrid.Cell.WALL)
	for y: int in range(1, HEIGHT - 1):
		for x: int in range(1, WIDTH - 1):
			if cells[y * WIDTH + x] == TileGrid.Cell.FLOOR:
				grid.set_cell(Vector2i(x, y), TileGrid.Cell.FLOOR)
	return grid


## A trail from the entrance to the exit by way of two waypoints in the open,
## so it bends instead of running as the crow flies. Only marks floor cells:
## the trail is paint, never a change to where anyone can walk.
static func _lay_trail(level: Level, rng: Rng) -> void:
	var grid: TileGrid = level.grid
	level.trail = PackedByteArray()
	level.trail.resize(grid.cell_count())
	var open: PackedInt32Array = PackedInt32Array()
	var walkable: PackedByteArray = grid.walkable_mask()
	for index: int in range(walkable.size()):
		if walkable[index] == 1:
			open.append(index)
	if open.size() < 2:
		return
	var stops: Array[Vector2i] = [level.entrance]
	for _i: int in range(2):
		stops.append(grid.index_to_tile(open[rng.next_range_i(0, open.size() - 1)]))
	stops.append(level.exit)
	for i: int in range(stops.size() - 1):
		for tile: Vector2i in PathFinder.find_path_raw(grid, stops[i], stops[i + 1]):
			for dy: int in range(-TRAIL_RADIUS, TRAIL_RADIUS + 1):
				for dx: int in range(-TRAIL_RADIUS, TRAIL_RADIUS + 1):
					var t: Vector2i = tile + Vector2i(dx, dy)
					if grid.is_walkable(t):
						level.trail[grid.tile_to_index(t)] = 1
