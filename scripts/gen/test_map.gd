class_name TestMap
extends RefCounted
## Hand-authored map for Phase 1 (ARPG_SPEC.md section 5).
##
## Deliberately not procedural. Phase 3 brings the real room-and-corridor and
## cellular-automata generators; until then a fixed layout gives the renderer,
## pathfinder and camera something known to work against, and gives the tests a
## grid whose correct answers can be reasoned about by hand.
##
## Layout: two rooms joined by a dog-leg corridor, plus a free-standing pillar
## block that a path has to route around and a wall seam that a diagonal step
## must not squeeze through.

const WIDTH: int = 32
const HEIGHT: int = 32

const SPAWN := Vector2i(4, 4)

## Phase 2 monster placements. Hand-placed for the same reason the map is:
## Phase 3 spawns packs procedurally by area level, and until then these give
## combat something reproducible to happen against.
##
## The first three sit inside the west room with the player. (10,3) and (3,10)
## are 6.08 tiles from SPAWN, inside Monster.aggro_radius of 7.0, so they engage
## on their own within the first second — that is deliberate, and it is what
## makes monster AI, damage numbers and the death cycle visible on launch
## without touching the mouse. (10,10) is 8.49 away and holds still until
## approached, which is the one that shows the idle state.
##
## Tests that need a guaranteed-idle monster build their own arena instead of
## relying on this layout (see tests/test_combat.gd).
const MONSTER_SPAWNS: Array[Vector2i] = [
	Vector2i(10, 3),
	Vector2i(3, 10),
	Vector2i(10, 10),
	Vector2i(21, 25),
	Vector2i(27, 19),
]


static func build() -> TileGrid:
	var grid := TileGrid.new(WIDTH, HEIGHT, TileGrid.Cell.WALL)

	# West room.
	grid.fill_rect(Rect2i(2, 2, 10, 10), TileGrid.Cell.FLOOR)
	# East room.
	grid.fill_rect(Rect2i(19, 17, 11, 12), TileGrid.Cell.FLOOR)

	# Dog-leg corridor joining them.
	grid.fill_rect(Rect2i(11, 6, 10, 2), TileGrid.Cell.FLOOR)
	grid.fill_rect(Rect2i(20, 7, 2, 11), TileGrid.Cell.FLOOR)

	# Pillars inside the west room, so a route across it has to bend.
	grid.fill_rect(Rect2i(5, 5, 2, 2), TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(8, 8, 2, 2), TileGrid.Cell.WALL)

	# Two wall blocks meeting at a single corner inside the east room. A
	# diagonal step must not slip through the seam between them; PathFinder's
	# corner rule is what stops it, and test_path_finder asserts it here.
	grid.fill_rect(Rect2i(23, 20, 3, 3), TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(26, 23, 3, 3), TileGrid.Cell.WALL)

	return grid
