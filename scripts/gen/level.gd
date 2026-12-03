class_name Level
extends RefCounted
## One generated dungeon floor. Plain data — no Node, no TileMapLayer.
##
## ARPG_SPEC.md section 4.6 requires generators to output a tile grid that the
## view paints afterwards. This is that output: everything the simulation and
## the validator need to reason about a floor, and nothing about how it looks.

enum Kind {
	ROOMS,
	CAVERN,
	## The town hub (ARPG_SPEC.md sections 4.3 and 4.5). Hand-authored, never
	## generated, and the one level that holds no monsters — it is where death
	## sends the player and where the stash and vendor live.
	TOWN,
	## Outdoor floors (OutdoorGen, 2026-11-14): open ground edged by trees or
	## rock, in bands of depth between the dungeon ones. Appended, so the
	## existing values keep their numbers.
	FOREST,
	DESERT,
	## The owner's castles and mountains (2026-11-23), after the desert. A
	## castle is halls and courtyards built like the dungeon's rooms; a mountain
	## is open ground edged by crags, built like the desert.
	CASTLE,
	MOUNTAIN,
}

var grid: TileGrid

## Stairs up / where the player arrives. Stairs down / where they leave.
var entrance: Vector2i = Vector2i.ZERO
var exit: Vector2i = Vector2i.ZERO

## 1-based floor number. Depth 1 is the first floor.
var depth: int = 1

## Drives monster and loot tiers (section 4.6). Kept separate from `depth`
## because set-piece and boss floors in Phase 6 will want to push it above the
## floor number without pretending the player descended further than they did.
var area_level: int = 1

var kind: Kind = Kind.ROOMS

## Where monsters start. Validated to be floor and reachable, so a spawner can
## place a monster on any of them without re-checking.
var monster_spawns: Array[Vector2i] = []

## Which pack each spawn belongs to, parallel to `monster_spawns`. Recorded at
## placement rather than recovered afterwards from proximity, which would merge
## two packs that happened to be laid down near each other (section 4.7's pack
## cohesion depends on knowing which is which).
var spawn_packs: Array[int] = []

## Where the boss stands on a boss floor, or (-1,-1). Section 4.6.
var boss_tile: Vector2i = Vector2i(-1, -1)

## Set-piece rooms placed on this floor (section 4.6).
var set_pieces: Array[SetPiece] = []

## Rooms carved by the room-and-corridor generator, in carve order. Empty for
## caverns, which have no rectangular rooms to report.
var rooms: Array[Rect2i] = []


func _init(level_grid: TileGrid, level_depth: int = 1) -> void:
	grid = level_grid
	depth = maxi(level_depth, 1)
	area_level = depth


## The painted ground this level is floored with: the name of a tile sheet in
## `resources/tiles/` (made by `tools/ground_tiles.py --atlas`), or empty for
## the flat dungeon colours. A name, not a texture, because this is
## simulation-side data and must stay Node- and resource-free; `WorldView`
## loads it. Not part of any save: a level is regenerated from its seed.
var ground: StringName = &""

## A second painted ground for the trail on an outdoor floor, and the cells it
## covers: one byte per cell, 1 where the trail runs. Empty for every other
## level. Paint only -- a trail cell is ordinary floor to the simulation.
var trail_ground: StringName = &""
var trail: PackedByteArray = PackedByteArray()

## Where the stash and the vendor stand, in town. (-1,-1) on a dungeon floor.
var stash_tile: Vector2i = Vector2i(-1, -1)
var vendor_tile: Vector2i = Vector2i(-1, -1)


func kind_name() -> String:
	match kind:
		Kind.ROOMS: return "rooms"
		Kind.CAVERN: return "cavern"
		Kind.TOWN: return "town"
		Kind.FOREST: return "forest"
		Kind.DESERT: return "desert"
		Kind.CASTLE: return "castle"
		Kind.MOUNTAIN: return "mountain"
	return "unknown"


func is_outdoors() -> bool:
	return kind == Kind.FOREST or kind == Kind.DESERT or kind == Kind.MOUNTAIN


## The painted ground each outdoor kind is floored with (the owner's picks,
## 2026-11-12), or empty for the flat dungeon colours.
static func ground_for(of_kind: Kind) -> StringName:
	match of_kind:
		Kind.FOREST: return &"forest_grass"
		Kind.DESERT: return &"desert_sand"
		# The dungeon floors (2026-11-21), the last drawn as flat colour.
		Kind.ROOMS: return &"dungeon_flagstone"
		Kind.CAVERN: return &"cavern_floor"
		# Placeholders until the owner picks: the view falls back to flat colour
		# while these sheets are not baked.
		Kind.CASTLE: return &"castle_courtyard"
		Kind.MOUNTAIN: return &"mountain_scree"
	return &""


## The painted stone a kind's raised walls are wrapped in (2026-11-21), or none:
## outdoor floors have props instead of walls.
static func wall_for(of_kind: Kind) -> StringName:
	match of_kind:
		Kind.ROOMS: return &"dungeon_wall"
		Kind.CAVERN: return &"cavern_wall"
		Kind.TOWN: return &"dungeon_wall"
		Kind.CASTLE: return &"castle_wall"
	return &""


static func trail_ground_for(of_kind: Kind) -> StringName:
	match of_kind:
		Kind.FOREST: return &"forest_path"
		Kind.DESERT: return &"desert_hardpan"
	return &""


## True where the trail runs; false off the trail and on any level without one.
func on_trail(tile: Vector2i) -> bool:
	if trail.is_empty() or not grid.in_bounds(tile):
		return false
	return trail[grid.tile_to_index(tile)] == 1


func is_town() -> bool:
	return kind == Kind.TOWN


## Straight-line distance between the two staircases, in tiles. Generators use
## it to avoid putting the exit next to the entrance; tests assert on it.
func stair_separation() -> float:
	return Vector2(entrance).distance_to(Vector2(exit))
