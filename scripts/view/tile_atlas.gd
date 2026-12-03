class_name TileAtlas
extends RefCounted
## Builds the isometric TileSet that WorldView paints the static map with.
##
## ARPG_SPEC.md section 1 forbids third-party assets, so the atlas texture is
## rasterised here from the same colour constants the old immediate-mode
## renderer used. The look is meant to be indistinguishable; only the way it
## reaches the screen changes.
##
## Why this exists at all: profiling (NOTES.md) found the static tile layer
## costing ~12 ms of a 16.67 ms frame. `WorldView._draw()` ran once, but Godot
## replays a canvas item's command list every frame, so a 56x56 floor re-issued
## ~3136 `draw_colored_polygon` calls 60 times a second with no viewport
## culling -- ~85% of them off screen. A TileMapLayer batches into a mesh and
## culls by viewport, which is exactly the two things that were missing.

## Every tile the atlas can paint, in atlas column order.
##
## Each floor kind is followed immediately by its checkerboard partner, which is
## what lets `floor_tile()` pick between them by adding one. Reordering breaks
## that, and means rebuilding the texture.
enum Tile {
	FLOOR,
	FLOOR_ALT,
	VAULT,
	VAULT_ALT,
	SHRINE,
	SHRINE_ALT,
	ARENA,
	ARENA_ALT,
	ROCK,
	WALL,
	## Outdoor obstacles (2026-11-14): the same lifted block and flat fill as a
	## dungeon wall and rock, coloured as a grove or an outcrop until tree and
	## rock sprites exist. Appended after WALL so the columns above keep their
	## places.
	FOREST_ROCK,
	FOREST_WALL,
	DESERT_ROCK,
	DESERT_WALL,
	## Mountain crags (2026-11-23), until the mountain props are picked.
	MOUNTAIN_ROCK,
	MOUNTAIN_WALL,
}

const TILE_COUNT: int = 16

const SOURCE_ID: int = 0

## A painted ground (`Level.ground`) is a second atlas source: `GROUND_TILES` x
## `GROUND_TILES` cells, one per tile position modulo that size, baked by
## `tools/ground_tiles.py --atlas` so neighbouring diamonds continue into each
## other and the pattern repeats only every ten tiles each way.
const GROUND_SOURCE_ID: int = 1
const GROUND_TILES: int = 10
const GROUND_DIR: String = "res://resources/tiles/"

## The atlas cell. Wider than a tile is tall because a wall is lifted out of its
## own cell: 32 px of diamond plus WALL_LIFT of headroom, rounded up to 48.
const CELL_W: int = Iso.TILE_W
const CELL_H: int = 48

## Where the base diamond starts inside its cell, leaving the headroom above it
## for the lifted wall block.
const DIAMOND_TOP: int = CELL_H - Iso.TILE_H

## Iso keeps its halves as floats, for the projection. Rasterising wants them as
## ints, and `debug/gdscript/warnings/integer_division` is an error here, so the
## intent is declared once rather than suppressed at five call sites.
@warning_ignore("integer_division")
const HALF_W: int = Iso.TILE_W / 2
@warning_ignore("integer_division")
const HALF_H: int = Iso.TILE_H / 2

## How far a wall tile is lifted on screen, in pixels, to read as height.
## Matches the constant the immediate-mode renderer used.
const WALL_LIFT: int = 14

## The cell is bottom-heavy -- the diamond occupies its lower 32 px -- but Godot
## centres an oversized atlas region on the cell it is placed in, then shifts it
## up by texture_origin. Without this the whole map would sit half the headroom
## too low.
@warning_ignore("integer_division")
const TEXTURE_ORIGIN := Vector2i(0, DIAMOND_TOP / 2)


const FLOOR_COLOR := Color(0.16, 0.17, 0.21)
const FLOOR_COLOR_ALT := Color(0.19, 0.20, 0.25)
const WALL_COLOR := Color(0.34, 0.31, 0.38)
const WALL_TOP_COLOR := Color(0.44, 0.41, 0.49)
## Solid rock between rooms. Darkened 2026-11-21: against painted stone walls
## and floors the old lilac read as empty space rather than as rock.
const ROCK_COLOR := Color(0.075, 0.068, 0.078)

## Outdoor obstacle colours: a dark, dense grove and a sun-baked outcrop. Dark
## enough that the figures on the open ground stay the brightest things there.
const FOREST_WALL_COLOR := Color(0.13, 0.20, 0.11)
const FOREST_WALL_TOP_COLOR := Color(0.19, 0.29, 0.15)
const FOREST_ROCK_COLOR := Color(0.08, 0.12, 0.07)
const DESERT_WALL_COLOR := Color(0.42, 0.31, 0.20)
const DESERT_WALL_TOP_COLOR := Color(0.55, 0.42, 0.28)
const DESERT_ROCK_COLOR := Color(0.27, 0.20, 0.13)
const MOUNTAIN_WALL_COLOR := Color(0.34, 0.35, 0.37)
const MOUNTAIN_WALL_TOP_COLOR := Color(0.62, 0.64, 0.66)
const MOUNTAIN_ROCK_COLOR := Color(0.18, 0.19, 0.20)

## A painted trail is a third source, the same shape as the ground's.
const TRAIL_SOURCE_ID: int = 2
## Painted stone walls (2026-11-21) are a fourth: the same 10 x 10 sheet of
## 64 x 48 cells, each a whole raised block baked by tools/wall_tiles.py.
const WALL_SOURCE_ID: int = 3

const VAULT_FLOOR := Color(0.30, 0.25, 0.14)
const SHRINE_FLOOR := Color(0.17, 0.24, 0.30)
const ARENA_FLOOR := Color(0.30, 0.15, 0.17)

## Set-piece floors on a painted ground (2026-11-15). The flat VAULT / SHRINE /
## ARENA diamonds looked pasted onto grass and sand, so outdoors the ground keeps
## running through the room and is washed with the set-piece's colour instead.
## Each wash is an *alternative tile* of every ground cell -- TileData.modulate is
## per alternative -- so it costs nothing per frame. Indexed by SetPiece.Kind.
## Multiplicative, so a channel above 1 lifts the colour the room is known by.
## The ring of tiles on the room's edge gets a softer wash, so the room fades
## into the clearing round it rather than ending on a ruled line.
const SET_PIECE_WASH: Array[Color] = [
	Color(1.25, 1.05, 0.62),  # TREASURE_VAULT: old gold
	Color(0.72, 0.92, 1.30),  # SHRINE: cold blue
	Color(1.30, 0.70, 0.66),  # BOSS_ARENA: blood red
]
## How much of the full wash the edge ring keeps.
const WASH_EDGE: float = 0.5


## The flat colour each floor-like tile is filled with. Index matches Tile, and
## the last entry is ROCK -- WALL is a block rather than a flat fill and is
## rasterised separately.
##
## The checkerboard is baked as two tiles rather than modulated per cell:
## TileData.modulate is per *alternative* tile anyway, so this costs the same
## and keeps the colours in one readable table. Set-piece floors deliberately
## repeat their colour in both slots -- the old renderer tinted a vault or
## shrine flat, without a checkerboard, and this keeps that look while letting
## `floor_tile()` stay a single add.
const FILLS: Array[Color] = [
	FLOOR_COLOR,
	FLOOR_COLOR_ALT,
	VAULT_FLOOR,
	VAULT_FLOOR,
	SHRINE_FLOOR,
	SHRINE_FLOOR,
	ARENA_FLOOR,
	ARENA_FLOOR,
	ROCK_COLOR,
]


## Builds the TileSet. Called once per WorldView; the texture is ~640x48, so
## rasterising it in GDScript costs well under a millisecond.
static func build(ground: Texture2D = null, trail: Texture2D = null, wall: Texture2D = null) -> TileSet:
	var source := TileSetAtlasSource.new()
	source.texture = _build_texture()
	source.texture_region_size = Vector2i(CELL_W, CELL_H)

	for column: int in range(TILE_COUNT):
		var coords := Vector2i(column, 0)
		source.create_tile(coords)
		var data: TileData = source.get_tile_data(coords, 0)
		data.texture_origin = TEXTURE_ORIGIN

	var tileset := TileSet.new()
	tileset.tile_shape = TileSet.TILE_SHAPE_ISOMETRIC
	tileset.tile_layout = TileSet.TILE_LAYOUT_DIAMOND_DOWN
	tileset.tile_offset_axis = TileSet.TILE_OFFSET_AXIS_HORIZONTAL
	# DIAMOND_DOWN steps the same way Iso does -- +x is (HALF_W, HALF_H), +y is
	# (-HALF_W, HALF_H) -- but anchors its origin differently. See align_to_iso.
	tileset.tile_size = Vector2i(Iso.TILE_W, Iso.TILE_H)
	var _added: int = tileset.add_source(source, SOURCE_ID)
	if ground != null:
		var _ground_added: int = tileset.add_source(_ground_source(ground), GROUND_SOURCE_ID)
	if trail != null:
		var _trail_added: int = tileset.add_source(_ground_source(trail), TRAIL_SOURCE_ID)
	if wall != null:
		var _wall_added: int = tileset.add_source(_ground_source(wall), WALL_SOURCE_ID)
	return tileset


## The obstacle columns for a level kind: (rock, wall). Outdoors gets its grove
## or outcrop colours; everywhere else the dungeon stone.
static func obstacle_tiles(kind: Level.Kind) -> Vector2i:
	match kind:
		Level.Kind.FOREST: return Vector2i(Tile.FOREST_ROCK, Tile.FOREST_WALL)
		Level.Kind.DESERT: return Vector2i(Tile.DESERT_ROCK, Tile.DESERT_WALL)
		Level.Kind.MOUNTAIN: return Vector2i(Tile.MOUNTAIN_ROCK, Tile.MOUNTAIN_WALL)
	return Vector2i(Tile.ROCK, Tile.WALL)


## The painted ground sheet for `name`, or null when there is none -- an unknown
## or unbaked ground falls back to the flat colours rather than to nothing.
static func load_ground(name: StringName) -> Texture2D:
	if name == &"":
		return null
	var path: String = GROUND_DIR + String(name) + ".png"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Where tile `tile` of a painted ground lives in its sheet. `posmod`, not `%`,
## so a negative coordinate still lands inside the sheet.
static func ground_cell(tile: Vector2i) -> Vector2i:
	return Vector2i(posmod(tile.x, GROUND_TILES), posmod(tile.y, GROUND_TILES))


static func _ground_source(texture: Texture2D) -> TileSetAtlasSource:
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(CELL_W, CELL_H)
	for y: int in range(GROUND_TILES):
		for x: int in range(GROUND_TILES):
			var coords := Vector2i(x, y)
			source.create_tile(coords)
			source.get_tile_data(coords, 0).texture_origin = TEXTURE_ORIGIN
			for kind: int in range(SET_PIECE_WASH.size()):
				for edge: bool in [false, true]:
					var alt: int = source.create_alternative_tile(coords, wash_alternative(kind, edge))
					var data: TileData = source.get_tile_data(coords, alt)
					data.texture_origin = TEXTURE_ORIGIN
					data.modulate = wash_colour(kind, edge)
	return source


## The alternative-tile id of a ground cell washed for set-piece `kind`
## (SetPiece.Kind as an int); `edge` picks the softer ring variant.
static func wash_alternative(kind: int, edge: bool) -> int:
	return 1 + kind * 2 + (1 if edge else 0)


## The modulate an alternative from `wash_alternative` carries.
static func wash_colour(kind: int, edge: bool) -> Color:
	var full: Color = SET_PIECE_WASH[kind]
	return Color.WHITE.lerp(full, WASH_EDGE) if edge else full


## Shifts `layer` so its cells land where Iso.tile_to_world puts them.
##
## Godot centres isometric cell (0,0) half a tile down-right of the map origin,
## while Iso centres tile (0,0) on it. The two projections are otherwise
## identical -- same basis vectors, at every coordinate including negatives --
## so a single constant translation reconciles them for the whole map.
##
## Derived from the tileset rather than written as -(HALF_W, HALF_H) so it stays
## correct if the engine's anchoring changes; tests/test_iso.gd pins the
## agreement itself, which is the part that must not drift silently.
static func align_to_iso(layer: TileMapLayer) -> void:
	layer.position = Iso.tile_to_world(Vector2i.ZERO) - layer.map_to_local(Vector2i.ZERO)


## The atlas column for a floor tile of the given set-piece kind.
##
## `tint` is the unchecked variant -- Tile.FLOOR, Tile.VAULT, Tile.SHRINE or
## Tile.ARENA -- and `checker` is (x + y) % 2 == 0, the same parity the old
## renderer used to pick FLOOR_COLOR_ALT. Columns are plain ints rather than
## Tile because that is what `set_cell` ultimately wants.
static func floor_tile(checker: bool, tint: int) -> int:
	return tint + 1 if checker else tint


static func _build_texture() -> ImageTexture:
	var image := Image.create_empty(
		CELL_W * TILE_COUNT, CELL_H, false, Image.FORMAT_RGBA8
	)
	# create_empty leaves the buffer undefined rather than zeroed, and the wall
	# column only writes the pixels it covers.
	image.fill(Color(0.0, 0.0, 0.0, 0.0))

	var spans: Array[Vector2i] = _diamond_rows()
	for column: int in range(FILLS.size()):
		_fill_diamond(image, column * CELL_W, DIAMOND_TOP, spans, FILLS[column])
	_draw_wall(image, Tile.WALL * CELL_W, spans, WALL_COLOR, WALL_TOP_COLOR)
	_fill_diamond(image, Tile.FOREST_ROCK * CELL_W, DIAMOND_TOP, spans, FOREST_ROCK_COLOR)
	_draw_wall(image, Tile.FOREST_WALL * CELL_W, spans, FOREST_WALL_COLOR, FOREST_WALL_TOP_COLOR)
	_fill_diamond(image, Tile.DESERT_ROCK * CELL_W, DIAMOND_TOP, spans, DESERT_ROCK_COLOR)
	_draw_wall(image, Tile.DESERT_WALL * CELL_W, spans, DESERT_WALL_COLOR, DESERT_WALL_TOP_COLOR)
	_fill_diamond(image, Tile.MOUNTAIN_ROCK * CELL_W, DIAMOND_TOP, spans, MOUNTAIN_ROCK_COLOR)
	_draw_wall(image, Tile.MOUNTAIN_WALL * CELL_W, spans, MOUNTAIN_WALL_COLOR, MOUNTAIN_WALL_TOP_COLOR)

	return ImageTexture.create_from_image(image)


## The half-open x span of each of the diamond's 32 rows, as (start, end).
##
## Row r is 4*(r+1) px wide for the top half and mirrored for the bottom, which
## is the classic 2:1 mask. It overlaps its neighbours by a total of 64 px
## rather than leaving gaps between them -- with opaque tiles an overlap is
## invisible and a gap is a visible seam across the whole floor.
static func _diamond_rows() -> Array[Vector2i]:
	var rows: Array[Vector2i] = []
	for r: int in range(Iso.TILE_H):
		var half: int = (r + 1) * 2 if r < HALF_H else (Iso.TILE_H - r) * 2
		rows.append(Vector2i(HALF_W - half, HALF_W + half))
	return rows


static func _fill_diamond(
	image: Image, ox: int, oy: int, spans: Array[Vector2i], colour: Color
) -> void:
	for r: int in range(spans.size()):
		var span: Vector2i = spans[r]
		for x: int in range(span.x, span.y):
			image.set_pixel(ox + x, oy + r, colour)


## A lifted block: two shaded side faces below a full diamond top.
##
## Drawn column by column rather than as polygons because this is a raster, and
## per column the block is simply "the top diamond, then everything between its
## lower edge and the base diamond's lower edge".
static func _draw_wall(image: Image, ox: int, spans: Array[Vector2i], face_colour: Color,
		top_colour: Color) -> void:
	var bottoms: PackedInt32Array = _column_bottoms(spans)
	for x: int in range(Iso.TILE_W):
		var bottom: int = bottoms[x]
		if bottom < 0:
			continue
		# The south-east face catches the light; the south-west one is shaded.
		# Same split the polygon renderer used (corners right->bottom vs
		# bottom->left).
		var face: Color = (
			face_colour if x >= HALF_W else face_colour.darkened(0.18)
		)
		var top_edge: int = DIAMOND_TOP - WALL_LIFT + bottom
		for y: int in range(top_edge, DIAMOND_TOP + bottom + 1):
			image.set_pixel(ox + x, y, face)

	_fill_diamond(image, ox, DIAMOND_TOP - WALL_LIFT, spans, top_colour)


## Lowest row each column of the diamond reaches, or -1 for columns the diamond
## never covers. Derived from the row spans so there is only one mask to trust.
static func _column_bottoms(spans: Array[Vector2i]) -> PackedInt32Array:
	var bottoms := PackedInt32Array()
	bottoms.resize(Iso.TILE_W)
	bottoms.fill(-1)
	for r: int in range(spans.size()):
		var span: Vector2i = spans[r]
		for x: int in range(span.x, span.y):
			bottoms[x] = r
	return bottoms
