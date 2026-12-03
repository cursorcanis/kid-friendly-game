class_name Iso
extends RefCounted
## Isometric projection: tile grid <-> world pixels.
##
## ARPG_SPEC.md section 4.1: 2:1 diamond tiles, with conversion utilities that
## are unit tested. These are written against the grid directly rather than
## going through TileMapLayer.map_to_local(), so the simulation and its tests
## never need a scene tree.
##
## Tile (0,0) is centred on world origin. +x runs down-right on screen, +y runs
## down-left.

const TILE_W: int = 64
const TILE_H: int = 32

const _HALF_W: float = TILE_W / 2.0
const _HALF_H: float = TILE_H / 2.0


## Centre of `tile` in world pixels.
static func tile_to_world(tile: Vector2i) -> Vector2:
	return Vector2(
		(tile.x - tile.y) * _HALF_W,
		(tile.x + tile.y) * _HALF_H
	)


## Same as tile_to_world but for a fractional tile position, so an actor part
## way between two tiles projects smoothly instead of snapping.
static func tile_to_world_f(tile: Vector2) -> Vector2:
	return Vector2(
		(tile.x - tile.y) * _HALF_W,
		(tile.x + tile.y) * _HALF_H
	)


## Tile containing the given world point.
static func world_to_tile(world: Vector2) -> Vector2i:
	var fractional: Vector2 = world_to_tile_f(world)
	# floori(v + 0.5), not roundi(): roundi rounds half *away from zero*, which
	# would make the tile boundary behave differently on either side of the
	# origin. Half-up keeps every boundary consistent.
	return Vector2i(floori(fractional.x + 0.5), floori(fractional.y + 0.5))


## Fractional tile coordinate of a world point. Kept separate from
## world_to_tile so callers that need sub-tile precision do not round twice.
static func world_to_tile_f(world: Vector2) -> Vector2:
	var half_x: float = world.x / _HALF_W
	var half_y: float = world.y / _HALF_H
	return Vector2((half_y + half_x) * 0.5, (half_y - half_x) * 0.5)


## The four corners of a tile's diamond, clockwise from the top. Used by the
## view layer to draw placeholder tiles.
static func tile_corners(tile: Vector2i) -> PackedVector2Array:
	var c: Vector2 = tile_to_world(tile)
	return PackedVector2Array([
		c + Vector2(0.0, -_HALF_H),
		c + Vector2(_HALF_W, 0.0),
		c + Vector2(0.0, _HALF_H),
		c + Vector2(-_HALF_W, 0.0),
	])
