class_name CavernGen
extends RefCounted
## Open cavern generator: random fill, cellular-automata smoothing, then a
## connectivity pass. ARPG_SPEC.md section 4.6's second required generator, and
## deliberately nothing like RoomCorridorGen to look at — no straight walls, no
## rectangles, one big irregular space instead of a graph of rooms.
##
## Unlike the BSP generator, connectivity here is *not* free: smoothing routinely
## pinches a passage shut and leaves islands. The connectivity pass is what makes
## the level legal, and it is the reason section 4.6 asks for one.

const WIDTH: int = 56
const HEIGHT: int = 56

## Chance a cell starts solid. Below ~0.42 the automaton opens into one blob
## with no structure; above ~0.50 it collapses into disconnected pockets.
const INITIAL_WALL_CHANCE: float = 0.46

## Classic 4-5 rule: a cell becomes wall at 5+ solid neighbours, floor at 3 or
## fewer, and holds otherwise. Run this many times.
const SMOOTHING_PASSES: int = 5
const BIRTH_LIMIT: int = 5
const DEATH_LIMIT: int = 3

## Pockets smaller than this are filled in rather than tunnelled to. They are
## usually two or three cells wedged behind a wall and carving to them produces
## a corridor that visibly serves nothing.
const MIN_POCKET: int = 12

## Below this fraction of the map being open, the level is too cramped to be
## worth keeping and generation retries with a fresh roll.
const MIN_OPEN_FRACTION: float = 0.28
const MAX_ATTEMPTS: int = 8


static func generate(rng: Rng, depth: int) -> Level:
	var grid: TileGrid = _build_grid(rng)
	var level := Level.new(grid, depth)
	level.kind = Level.Kind.CAVERN
	_place_stairs(level)
	return level


static func _build_grid(rng: Rng) -> TileGrid:
	var grid: TileGrid = null
	for _attempt: int in range(MAX_ATTEMPTS):
		var cells: PackedByteArray = _noise(rng)
		for _pass_index: int in range(SMOOTHING_PASSES):
			cells = _smooth(cells)
		grid = _to_grid(cells)
		_connect(grid)
		if float(grid.floor_count()) / float(grid.cell_count()) >= MIN_OPEN_FRACTION:
			return grid
	# Every attempt came out cramped. Returning the last one keeps generation
	# total: it is still a legal, fully connected level, just a tight one, and a
	# caller that got here has far bigger problems than the floor being small.
	return grid


## The automaton runs on a raw byte buffer rather than a TileGrid, and only
## becomes a grid once it has settled. Five passes over 56x56 is ~125k
## neighbour reads per level, and the invariant sweep generates 500 of them —
## going through TileGrid.get_cell()'s bounds check for every one of those was
## most of the sweep's runtime on its own.
static func _noise(rng: Rng) -> PackedByteArray:
	var cells := PackedByteArray()
	cells.resize(WIDTH * HEIGHT)
	cells.fill(TileGrid.Cell.WALL)
	for y: int in range(1, HEIGHT - 1):
		for x: int in range(1, WIDTH - 1):
			# The border row and column are never rolled, so the map always ends
			# in solid rock instead of the player walking off the edge.
			if rng.next_float() >= INITIAL_WALL_CHANCE:
				cells[y * WIDTH + x] = TileGrid.Cell.FLOOR
	return cells


## One automaton step. Reads the old buffer and writes a new one — updating in
## place would let a cell see its neighbour's already-updated value and the rule
## would no longer be the 4-5 rule.
##
## Only the interior is visited, so every neighbour read is in bounds and needs
## no clamping; the border stays solid from the initial fill.
static func _smooth(source: PackedByteArray) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(source.size())
	result.fill(TileGrid.Cell.WALL)

	for y: int in range(1, HEIGHT - 1):
		var row: int = y * WIDTH
		var above: int = row - WIDTH
		var below: int = row + WIDTH
		for x: int in range(1, WIDTH - 1):
			# Summing the bytes counts walls only because Cell.WALL is 1 and
			# Cell.FLOOR is 0. test_cavern_cell_encoding_is_what_smoothing_assumes
			# pins that, since flipping the enum would silently invert the rule.
			var walls: int = (
				source[above + x - 1] + source[above + x] + source[above + x + 1]
				+ source[row + x - 1] + source[row + x + 1]
				+ source[below + x - 1] + source[below + x] + source[below + x + 1]
			)
			var solid: bool = source[row + x] == TileGrid.Cell.WALL
			var becomes_wall: bool = walls > DEATH_LIMIT if solid else walls >= BIRTH_LIMIT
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


## The connectivity pass. Keeps the largest pocket, tunnels the worthwhile
## others into it, and fills the scraps. Afterwards every floor cell is
## reachable from every other, which is the invariant LevelValidator enforces.
static func _connect(grid: TileGrid) -> void:
	var pockets: Array[PackedInt32Array] = GridRegions.regions(grid)
	if pockets.size() <= 1:
		return

	# regions() returns largest first, so index 0 is the trunk everything else
	# gets attached to.
	var main: PackedInt32Array = pockets[0]

	# Fill every scrap BEFORE carving anything. Doing both in one pass lets a
	# fill land on cells a tunnel has already carved through — a scrap pocket
	# lying between the trunk and a larger pocket gets walled back in on top of
	# the tunnel, severing the connection that was just made and orphaning the
	# region this pass exists to attach.
	for i: int in range(1, pockets.size()):
		if pockets[i].size() < MIN_POCKET:
			for index: int in pockets[i]:
				grid.set_cell(grid.index_to_tile(index), TileGrid.Cell.WALL)

	for i: int in range(1, pockets.size()):
		if pockets[i].size() >= MIN_POCKET:
			_tunnel(grid, pockets[i], main)


## Carves a straight tunnel from the closest cell of `from_pocket` to the
## closest cell of `to_pocket`.
##
## The nearest pair is found by sampling rather than by comparing every cell
## against every other: two 800-cell pockets would be 640k distance checks, and
## this runs 500 times in the invariant sweep. Sampling can pick a slightly
## longer tunnel, which costs nothing but a few extra carved cells.
static func _tunnel(grid: TileGrid, from_pocket: PackedInt32Array, to_pocket: PackedInt32Array) -> void:
	var best_from: Vector2i = grid.index_to_tile(from_pocket[0])
	var best_to: Vector2i = grid.index_to_tile(to_pocket[0])
	var best: float = INF

	var from_step: int = maxi(1, int(float(from_pocket.size()) / 24.0))
	var to_step: int = maxi(1, int(float(to_pocket.size()) / 24.0))
	var i: int = 0
	while i < from_pocket.size():
		var a: Vector2i = grid.index_to_tile(from_pocket[i])
		var j: int = 0
		while j < to_pocket.size():
			var b: Vector2i = grid.index_to_tile(to_pocket[j])
			var distance: float = Vector2(a).distance_squared_to(Vector2(b))
			if distance < best:
				best = distance
				best_from = a
				best_to = b
			j += to_step
		i += from_step

	_carve_line(grid, best_from, best_to)


## Carves a 3-wide L between two tiles. Width matters: a 1-wide diagonal tunnel
## can be legal to walk yet still blocked to the pathfinder, whose corner rule
## refuses the seam between two touching wall corners. GridRegions applies that
## same rule, so a thin tunnel would leave the level failing its own validation.
static func _carve_line(grid: TileGrid, from_tile: Vector2i, to_tile: Vector2i) -> void:
	var x: int = from_tile.x
	var y: int = from_tile.y
	while x != to_tile.x:
		x += signi(to_tile.x - x)
		_carve_blob(grid, Vector2i(x, y))
	while y != to_tile.y:
		y += signi(to_tile.y - y)
		_carve_blob(grid, Vector2i(x, y))


static func _carve_blob(grid: TileGrid, centre: Vector2i) -> void:
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var tile: Vector2i = centre + Vector2i(dx, dy)
			# Never breach the border ring.
			if tile.x <= 0 or tile.y <= 0 or tile.x >= grid.width - 1 or tile.y >= grid.height - 1:
				continue
			grid.set_cell(tile, TileGrid.Cell.FLOOR)


## Stairs go on the two open cells furthest apart, measured over the sampled
## floor rather than exhaustively, for the same cost reason as _tunnel.
static func _place_stairs(level: Level) -> void:
	var grid: TileGrid = level.grid
	# _connect() has already merged everything into one region, so a plain scan
	# of the floor is equivalent to asking GridRegions for the largest region
	# and costs one pass instead of a second full connectivity analysis.
	var walkable: PackedByteArray = grid.walkable_mask()
	var open := PackedInt32Array()
	for index: int in range(walkable.size()):
		if walkable[index] == 1:
			open.append(index)
	if open.is_empty():
		return

	var step: int = maxi(1, int(float(open.size()) / 40.0))
	var best_a: Vector2i = grid.index_to_tile(open[0])
	var best_b: Vector2i = grid.index_to_tile(open[open.size() - 1])
	var best: float = -1.0
	var i: int = 0
	while i < open.size():
		var a: Vector2i = grid.index_to_tile(open[i])
		var j: int = i + 1
		while j < open.size():
			var b: Vector2i = grid.index_to_tile(open[j])
			var distance: float = Vector2(a).distance_squared_to(Vector2(b))
			if distance > best:
				best = distance
				best_a = a
				best_b = b
			j += step
		i += step

	level.entrance = best_a
	level.exit = best_b
