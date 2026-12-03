class_name TownGen
extends RefCounted
## The town hub. ARPG_SPEC.md section 4.3 sends the player here on death, and
## section 4.5 puts the stash and the vendor here.
##
## Hand-authored rather than generated, and deliberately so: the one place the
## player returns to over and over should be the one place they can learn the
## shape of. A procedurally different town every visit would make "where is the
## stash" a question the player has to re-answer each time.
##
## Depth 0, so a town is distinguishable from floor 1 by number alone and
## LevelCurve/area-level maths never sees it as a dungeon floor.

const WIDTH: int = 26
const HEIGHT: int = 22

const TOWN_DEPTH: int = 0

## Where the player stands on arrival, and where the portal down sits.
## The town's painted ground, a sheet in resources/tiles/. The owner asked for
## "cobblestones throughout" (2026-11-12).
const GROUND: StringName = &"town_cobblestone"

const SPAWN := Vector2i(13, 15)
const PORTAL := Vector2i(13, 5)

const STASH := Vector2i(8, 9)
const VENDOR := Vector2i(18, 9)


## Builds the town. Takes no seed: it is the same every time, on purpose.
static func build() -> Level:
	var grid := TileGrid.new(WIDTH, HEIGHT, TileGrid.Cell.WALL)

	# One open plaza with a solid border.
	grid.fill_rect(Rect2i(2, 3, WIDTH - 4, HEIGHT - 6), TileGrid.Cell.FLOOR)

	# Two blocks flanking the plaza, so the space reads as built rather than as
	# an empty box, and so the stash and vendor have something to stand against.
	grid.fill_rect(Rect2i(5, 6, 3, 2), TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(WIDTH - 8, 6, 3, 2), TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(6, 13, 4, 3), TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(WIDTH - 10, 13, 4, 3), TileGrid.Cell.WALL)

	# The portal alcove at the top.
	grid.fill_rect(Rect2i(11, 3, 5, 4), TileGrid.Cell.FLOOR)

	var level := Level.new(grid, 1)
	level.kind = Level.Kind.TOWN
	level.depth = TOWN_DEPTH
	level.area_level = 1
	level.entrance = SPAWN
	# The portal is the level's "exit" so walking onto it descends, exactly the
	# way a staircase does on a dungeon floor. One transition path, not two.
	level.exit = PORTAL
	level.stash_tile = STASH
	level.vendor_tile = VENDOR
	# The town is the first level with a painted ground (2026-11-12): paved,
	# ahead of the forest and desert floors the owner asked for.
	level.ground = GROUND
	# No monsters, ever. This is the safe level.
	level.monster_spawns = []
	level.spawn_packs = []
	return level


## True when `tile` is close enough to interact with a fixture. Standing exactly
## on the tile would mean walking onto a wall for the stash, which is the block
## it leans against.
static func in_reach(tile: Vector2i, fixture: Vector2i) -> bool:
	return absi(tile.x - fixture.x) <= 1 and absi(tile.y - fixture.y) <= 1
