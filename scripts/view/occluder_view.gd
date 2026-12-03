class_name OccluderView
extends Node2D
## Re-draws the wall tiles that stand between an actor and the camera, so a
## character behind a wall is partly hidden by it. ARPG_SPEC.md section 4.1:
## "use `y_sort_enabled` so entities and terrain interleave correctly".
##
## **Why this is not just y-sorting.** Terrain already sorts against itself:
## `WorldView`'s `TileMapLayer` is y-sorted, which is what makes a lifted wall
## overlap the tiles behind it. The gap is that `EntityView` is a separate
## canvas item drawn after it, so every actor paints over every wall including
## the ones in front of them. Closing that properly means putting actors and
## tiles in one sorted tree, which means a node per actor and a rebuild of the
## most performance-sensitive code in the project — for an artefact that is
## measurably small (below).
##
## **How small.** A wall is lifted `TileAtlas.WALL_LIFT` (14 px) out of a
## 64x32 diamond, and a player body is 18x24 px. Working the overlaps out, only
## the two side-adjacent tiles can cover any of an actor at all, and each covers
## a 9x14 px corner — 29% of the body. The diagonal-forward tile at +(1,1)
## covers nothing: its drawn top starts 2 px *below* the actor's feet. So the
## complete set of possible occluders is two tiles per actor, which is what this
## draws, and the expensive general solution would buy nothing further.
##
## Drawn from a second `TileMapLayer` sharing `WorldView`'s tileset rather than
## by re-drawing the wall shape by hand. Hand-drawing would mean a second
## implementation of the wall's faces and shading, and any drift between the two
## would show as an adjacent wall that looks subtly unlike every other wall.

## The two tiles that can stand between an actor and the camera. Screen depth in
## a 2:1 diamond projection is `x + y`, so both of these are exactly one step
## nearer the camera, and they are the only two whose drawn rect reaches back
## far enough to touch the actor.
const OCCLUDING_OFFSETS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1)]

## The tiles in front of a wall whose occupant that wall's lifted faces reach.
## A restamped wall is drawn over *everything*, so stamping one with something
## standing on any of these would paint the wall across it. At +(1,0) a wall's
## south-east face crosses a body circle from x = -9 to 0 at y = -19.5 to
## -13.5; at +(1,1) its bottom corner reaches 5 px into the top of the body.
const OVERLAPPED_OFFSETS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1),
]

var _world: World = null
var _layer: TileMapLayer = null
## What was stamped last frame, so an unchanged set costs nothing. Actors move
## every frame but only change tile occasionally.
var _stamped: Array[Vector2i] = []


func _ready() -> void:
	_layer = TileMapLayer.new()
	_layer.name = "Occluders"
	_layer.tile_set = TileAtlas.build()
	TileAtlas.align_to_iso(_layer)
	# Deliberately *not* y-sorted: everything in here is one step nearer the
	# camera than the actor it hides, and it is drawn after the actors, so there
	# is nothing left to sort against.
	_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_layer)


var _wall_name: StringName = &""


func bind(world: World) -> void:
	_world = world
	_stamped = []
	if _layer != null:
		_layer.clear()


func _process(_delta: float) -> void:
	refresh()


## Restamps the occluder layer if the set of occluding tiles has changed.
func refresh() -> void:
	if _world == null or _layer == null:
		return
	var wanted: Array[Vector2i] = occluders_for(_world.grid, _actor_tiles())
	if wanted == _stamped:
		return
	_stamped = wanted
	_layer.clear()
	# Outdoors with props there are no wall blocks to restamp: the props sort
	# with the actors in EntityView, which handles who covers whom.
	if _world.level != null and PropField.has_art(_world.level.kind):
		return
	# The block the floor itself uses: a grove or an outcrop outdoors, stone
	# below, or a tree would turn to masonry whenever someone walked behind it.
	var kind: Level.Kind = _world.level.kind if _world.level != null else Level.Kind.ROOMS
	var wall: int = TileAtlas.obstacle_tiles(kind).y
	# The painted wall when the floor has one, so the block restamped over an
	# actor is the very block drawn under it.
	var painted_name: StringName = Level.wall_for(kind)
	if painted_name != _wall_name:
		_wall_name = painted_name
		_layer.tile_set = TileAtlas.build(null, null, TileAtlas.load_ground(painted_name))
	var painted: bool = _layer.tile_set.has_source(TileAtlas.WALL_SOURCE_ID)
	for tile: Vector2i in wanted:
		if painted:
			_layer.set_cell(tile, TileAtlas.WALL_SOURCE_ID, TileAtlas.ground_cell(tile))
		else:
			_layer.set_cell(tile, TileAtlas.SOURCE_ID, Vector2i(wall, 0))


## Every tile with something drawn on it beneath this layer. Corpses count: they
## lie on the floor and a wall in front of one should cover it too. So do the
## floor decals `WorldView` paints -- stairs, the portal, shrines, vaults, the
## stash and the vendor -- which are drawn under the whole tile layer's contents
## and were otherwise painted straight across any wall in front of them.
func _actor_tiles() -> Array[Vector2i]:
	var out: Array[Vector2i] = fixture_tiles(_world.level)
	if _world.player.is_alive():
		out.append(_world.player.tile())
	for monster: Monster in _world.monsters:
		out.append(monster.tile())
	return out


## The tiles `WorldView._draw()` paints a mark on. Mirrors what it draws: the
## up staircase is not drawn in town, and a boss arena has no focus mark.
static func fixture_tiles(level: Level) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if level == null:
		return out
	var candidates: Array[Vector2i] = [level.exit, level.stash_tile, level.vendor_tile]
	if not level.is_town():
		candidates.append(level.entrance)
	for piece: SetPiece in level.set_pieces:
		if piece.kind != SetPiece.Kind.BOSS_ARENA:
			candidates.append(piece.focus)
	for tile: Vector2i in candidates:
		if tile.x >= 0 and tile.y >= 0:
			out.append(tile)
	return out


## The wall tiles standing between any of `tiles` and the camera, in a stable
## order and without duplicates.
##
## `tiles` is everything drawn beneath this layer, and it plays two parts: each
## is a reason to stamp the walls in front of it, and each is a reason *not* to
## stamp a wall it is itself standing in front of. When both apply to one wall
## -- a monster behind it and another in front -- the one in front wins. Either
## choice is wrong for someone, since one layer cannot be both above and below
## a wall, and a corner of a body showing through is the smaller artefact than a
## wall painted across a character who is plainly standing before it.
##
## Static and Node-free so it can be tested headlessly: what this returns is the
## whole behaviour, and the drawing is a `set_cell` per entry.
static func occluders_for(grid: TileGrid, tiles: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if grid == null:
		return out
	var occupied: Dictionary[Vector2i, bool] = {}
	for tile: Vector2i in tiles:
		occupied[tile] = true
	for tile: Vector2i in tiles:
		for offset: Vector2i in OCCLUDING_OFFSETS:
			var candidate: Vector2i = tile + offset
			if not grid.in_bounds(candidate):
				continue
			if grid.get_cell(candidate) != TileGrid.Cell.WALL:
				continue
			if out.has(candidate) or _overlaps_something(candidate, occupied):
				continue
			out.append(candidate)
	out.sort()
	return out


static func _overlaps_something(wall: Vector2i, occupied: Dictionary[Vector2i, bool]) -> bool:
	for offset: Vector2i in OVERLAPPED_OFFSETS:
		if occupied.has(wall + offset):
			return true
	return false
