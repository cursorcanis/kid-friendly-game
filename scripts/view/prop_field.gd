class_name PropField
extends RefCounted
## Which prop stands on which obstacle cell of an outdoor floor: trees and
## bushes in a forest, rocks and cacti in a desert (2026-11-14).
##
## Node-free, so where the props go is asserted headlessly; `EntityView` only
## draws what this lists, and `WorldView` / `OccluderView` ask it whether a
## floor's obstacles are props or blocks.
##
## Props are **derived, not generated**, for the same reason `LightField`'s
## braziers are: drawing them from the level RNG would change every seed's
## floor. A prop's kind comes from a hash of its tile, so the same floor always
## grows the same trees. Only obstacle cells that border open ground get one --
## the visible edge of a grove or the treeline; deeper cells are hidden behind
## them and stay a dark fill.

## (sprite id, weight). Weights are relative within a kind.
## Eight species since 2026-11-17 (the owner's picks: birch 4003, willow 4002,
## yew 4004, maple 4003, deadwood 4001, hawthorn 4002), weighted so the oak and
## pine still carry the treeline and the showier trees -- the red maple, the dead
## one -- stay accents rather than a pattern.
##
## Growth stages (2026-11-18, the owner's go-ahead on the suggested picks): a
## young tree of every species joins the treeline at about a third of its grown
## tree's weight, so the edge of a grove steps down in height instead of being
## one wall of crowns.
const FOREST: Array = [
	[&"forest_oak", 18], [&"forest_pine", 18], [&"forest_birch", 10], [&"forest_yew", 10],
	[&"forest_maple", 9], [&"forest_willow", 8], [&"forest_hawthorn", 8], [&"forest_deadwood", 6],
	[&"forest_bush", 13],
	[&"forest_oak_young", 6], [&"forest_pine_young", 6], [&"forest_birch_young", 4],
	[&"forest_yew_young", 3], [&"forest_maple_young", 3], [&"forest_willow_young", 3],
	[&"forest_hawthorn_young", 3], [&"forest_deadwood_young", 2],
]

## Saplings are undergrowth on the *open* ground, not obstacles: a sapling on a
## blocked edge cell would read as grass the player cannot step onto. They stand
## on a few walkable cells off the trail, and are walked past like the grass.
const UNDERGROWTH: Array = [
	[&"forest_oak_sapling", 18], [&"forest_pine_sapling", 18], [&"forest_birch_sapling", 14],
	[&"forest_yew_sapling", 10], [&"forest_maple_sapling", 10], [&"forest_willow_sapling", 10],
	[&"forest_hawthorn_sapling", 12], [&"forest_deadwood_sapling", 8],
]
## Share of open, off-trail forest cells that grow a sapling.
const UNDERGROWTH_SHARE: int = 3  # in 100
## Desert since 2026-11-21: boulder piles, sandstone spires, barrel cacti and
## palms join the rock and the cactus (picks boulders 4002, spire 4004, barrel
## 4001, palm 4001). Rock still carries the outcrops; the spire and palm are the
## tall accents. A small rock and a young cactus (Klein edits of the picked
## rock and cactus, like the forest's young trees) step the outcrops down.
const DESERT: Array = [
	[&"desert_rock", 34], [&"desert_cactus", 16], [&"desert_boulders", 20],
	[&"desert_barrel", 12], [&"desert_spire", 9], [&"desert_palm", 9],
	[&"desert_rock_small", 12], [&"desert_cactus_young", 6],
]

## Mountain crags, wind-bent pines and boulders (2026-11-23). Candidates are
## still being rendered; until all three have sprites the mountain keeps its
## grey blocks (all or nothing, see has_art).
const MOUNTAIN: Array = [[&"mountain_crag", 45], [&"mountain_boulder", 30], [&"mountain_pine", 25]]
## The owner's mountain picks: crag 4001, pine 4004, boulder 4004.

## A castle's halls (2026-11-23, the owner's picks: pillar 4001, banner 4004,
## statue 4004). Decoration on the floor along the walls, walked past; the
## castle's edges are its painted walls, so nothing stands on them.
const CASTLE_DECOR: Array = [[&"castle_pillar", 40], [&"castle_banner", 35], [&"castle_statue", 25]]


## True for an open cell with a wall on one of its four sides: where a castle
## stands its pillars, banners and statues.
static func against_wall(grid: TileGrid, tile: Vector2i) -> bool:
	for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if not grid.is_walkable(tile + step):
			return true
	return false


## Low things lying on the open sand, walked over like the forest's saplings:
## a beast's bones and dry scrub (picks bones 4002, scrub 4004).
const DESERT_UNDERGROWTH: Array = [[&"desert_scrub", 100]]


class Prop extends RefCounted:
	var tile: Vector2i
	var id: StringName

	func _init(at: Vector2i, sprite_id: StringName) -> void:
		tile = at
		id = sprite_id


## Every prop on `level`, in grid order. Empty for any level that is not
## outdoors, and for an outdoor kind whose art is not in the sprite table yet --
## its obstacles then stay blocks rather than turning invisible.
static func for_level(level: Level) -> Array[Prop]:
	var props: Array[Prop] = []
	if level != null and level.is_town():
		return town_fixtures(level)
	if level == null:
		return props
	var grid: TileGrid = level.grid
	# Obstacle props stand on the edge cells, all or nothing per kind. A castle
	# has none: its edges are painted walls, and its props are decoration.
	if has_art(level.kind):
		var table: Array = table_for(level.kind)
		for y: int in range(grid.height):
			for x: int in range(grid.width):
				var tile := Vector2i(x, y)
				if grid.is_walkable(tile) or not borders_floor(grid, tile):
					continue
				props.append(Prop.new(tile, pick(tile, table)))
	var low: Array = undergrowth_for(level.kind)
	if not low.is_empty() and _all_have_art(low):
		for y: int in range(grid.height):
			for x: int in range(grid.width):
				var tile := Vector2i(x, y)
				if grows_undergrowth(level, tile) and (level.kind != Level.Kind.CASTLE or against_wall(grid, tile)):
					props.append(Prop.new(tile, pick(tile + Vector2i(911, 577), low)))
		props.sort_custom(func(a: Prop, b: Prop) -> bool:
			return a.tile.y < b.tile.y or (a.tile.y == b.tile.y and a.tile.x < b.tile.x))
	return props


## True for the open cells that grow a sapling: walkable, off the trail, away
## from the stairs both ways, and picked by a hash of the tile so the same
## floor always grows the same undergrowth.
static func grows_undergrowth(level: Level, tile: Vector2i) -> bool:
	if not level.grid.is_walkable(tile) or level.on_trail(tile):
		return false
	if Vector2(tile).distance_to(Vector2(level.entrance)) < 3.0 or Vector2(tile).distance_to(Vector2(level.exit)) < 3.0:
		return false
	var h: int = absi((tile.x * 19349663) ^ (tile.y * 83492791) ^ 0x27d4eb2f) % 100
	return h < UNDERGROWTH_SHARE


## The town's fixtures as painted figures (2026-11-22): the stash chest, the
## travelling trader and the portal arch, in place of WorldView's flat boxes.
## The chest and the trader stand one tile *behind* the tile the player uses
## (TOWN_FIXTURE_BEHIND), so the player stands in front of them rather than
## inside them; the arch stands on the portal tile, which the player walks into.
## All or nothing, like the outdoor props: without every sprite the town keeps
## its boxes.
const TOWN_FIXTURE_BEHIND := Vector2i(-1, -1)
const TOWN_IDS: Array[StringName] = [&"town_stash", &"town_trader", &"town_portal"]


static func town_has_art() -> bool:
	var art: SpriteTable = ActorSprite.table()
	if art == null:
		return false
	for id: StringName in TOWN_IDS:
		if not art.entries.has(id):
			return false
	return true


## Where a fixture used from `tile` is drawn: one tile behind it, unless that
## tile is a wall -- a chest drawn there sat on top of the raised block.
static func fixture_tile(level: Level, tile: Vector2i) -> Vector2i:
	var behind: Vector2i = tile + TOWN_FIXTURE_BEHIND
	return behind if level.grid.is_walkable(behind) else tile


static func town_fixtures(level: Level) -> Array[Prop]:
	var props: Array[Prop] = []
	if not town_has_art():
		return props
	if level.stash_tile.x >= 0:
		props.append(Prop.new(fixture_tile(level, level.stash_tile), &"town_stash"))
	if level.vendor_tile.x >= 0:
		props.append(Prop.new(fixture_tile(level, level.vendor_tile), &"town_trader"))
	if level.exit.x >= 0:
		props.append(Prop.new(level.exit, &"town_portal"))
	return props


## What grows on a kind's open ground, or nothing.
static func undergrowth_for(kind: Level.Kind) -> Array:
	match kind:
		Level.Kind.FOREST: return UNDERGROWTH
		Level.Kind.DESERT: return DESERT_UNDERGROWTH
		Level.Kind.CASTLE: return CASTLE_DECOR
	return []


static func table_for(kind: Level.Kind) -> Array:
	match kind:
		Level.Kind.FOREST: return FOREST
		Level.Kind.DESERT: return DESERT
		Level.Kind.MOUNTAIN: return MOUNTAIN
	return []


## True when every prop of this kind has a sprite. All or nothing: a forest
## half drawn as trees and half as blocks would look broken, not unfinished.
static func has_art(kind: Level.Kind) -> bool:
	var table: Array = table_for(kind)
	if table.is_empty():
		return false
	return _all_have_art(table)


static func _all_have_art(table: Array) -> bool:
	var art: SpriteTable = ActorSprite.table()
	if art == null:
		return false
	for row: Array in table:
		var id: StringName = row[0]
		if not art.entries.has(id):
			return false
	return true


## A deterministic weighted pick for one tile. Spatial hashing (two large primes)
## rather than an RNG stream, so the result depends on the tile alone.
static func pick(tile: Vector2i, table: Array) -> StringName:
	var total: int = 0
	for row: Array in table:
		var weight: int = row[1]
		total += weight
	var h: int = absi((tile.x * 73856093) ^ (tile.y * 19349663) ^ 0x5bd1e995) % maxi(total, 1)
	for row: Array in table:
		var weight: int = row[1]
		if h < weight:
			var id: StringName = row[0]
			return id
		h -= weight
	var last: StringName = table[table.size() - 1][0]
	return last


## The same eight-way test `WorldView` uses to decide which walls are visible.
static func borders_floor(grid: TileGrid, tile: Vector2i) -> bool:
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if (dx != 0 or dy != 0) and grid.is_walkable(tile + Vector2i(dx, dy)):
				return true
	return false
