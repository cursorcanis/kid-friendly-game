class_name LevelValidator
extends RefCounted
## Checks a generated level against ARPG_SPEC.md section 4.6's invariants:
## entrance reachable to exit, no orphaned regions, no monsters inside walls.
##
## Returns a list of human-readable problems rather than a bool. When the
## 500-level sweep in tests/test_generation.gd fails, "level 337 seed 91021:
## exit not reachable from entrance" is a bug report; `false` is a puzzle.
##
## Reachability is asked of GridRegions, which uses PathFinder's movement rules,
## so a level that validates is one the player can actually cross — not merely
## one whose floor cells happen to touch.

## Minimum tiles between the two staircases. A level whose exit is three steps
## from its entrance is technically valid and completely pointless.
const MIN_STAIR_SEPARATION: float = 12.0

## A level with almost no floor passes every structural check and is still
## unplayable, so treat it as a generator failure.
const MIN_FLOOR_CELLS: int = 120


## Empty array means the level is good.
static func problems(level: Level) -> Array[String]:
	var found: Array[String] = []
	var grid: TileGrid = level.grid

	if grid == null or grid.cell_count() == 0:
		found.append("level has no grid")
		return found

	var floors: int = grid.floor_count()
	if floors < MIN_FLOOR_CELLS:
		found.append("only %d floor cells, want at least %d" % [floors, MIN_FLOOR_CELLS])

	if not grid.is_walkable(level.entrance):
		found.append("entrance %s is not walkable" % str(level.entrance))
	if not grid.is_walkable(level.exit):
		found.append("exit %s is not walkable" % str(level.exit))
	# Everything below needs a foothold to flood fill from.
	if not found.is_empty():
		return found

	if level.entrance == level.exit:
		found.append("entrance and exit are the same tile %s" % str(level.entrance))
		return found

	var separation: float = level.stair_separation()
	if separation < MIN_STAIR_SEPARATION:
		found.append("stairs only %.1f tiles apart, want %.1f" % [
			separation, MIN_STAIR_SEPARATION])

	var reachable: PackedByteArray = GridRegions.reachable_mask(grid, level.entrance)

	if reachable[grid.tile_to_index(level.exit)] != 1:
		found.append("exit %s not reachable from entrance %s" % [
			str(level.exit), str(level.entrance)])

	# Orphaned regions: floor the player can see on the map but never stand on.
	var stranded: int = 0
	var example := Vector2i(-1, -1)
	for index: int in range(grid.cell_count()):
		if reachable[index] == 1:
			continue
		var tile: Vector2i = grid.index_to_tile(index)
		if grid.is_walkable(tile):
			stranded += 1
			if example.x < 0:
				example = tile
	if stranded > 0:
		found.append("%d floor cells orphaned from the entrance, e.g. %s" % [
			stranded, str(example)])

	for spawn: Vector2i in level.monster_spawns:
		if not grid.is_walkable(spawn):
			found.append("monster spawn %s is inside a wall" % str(spawn))
		elif reachable[grid.tile_to_index(spawn)] != 1:
			found.append("monster spawn %s is unreachable from the entrance" % str(spawn))

	return found


static func is_valid(level: Level) -> bool:
	return problems(level).is_empty()


## One-line summary for a test failure message.
static func describe(level: Level) -> String:
	var found: Array[String] = problems(level)
	if found.is_empty():
		return "valid"
	return "; ".join(found)
