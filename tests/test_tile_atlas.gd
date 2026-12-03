extends GutTest
## The generated isometric TileSet (ARPG_SPEC.md section 4.1).
##
## The atlas is placeholder art, so these pin its structure rather than its
## appearance -- how it *looks* is a screenshot's job. What matters here is that
## the TileSet is shaped the way WorldView and Iso both assume, because a wrong
## tile_shape or a missing column fails as a silently misdrawn map rather than
## as an error.


func test_tileset_is_a_two_to_one_isometric_diamond() -> void:
	var tileset: TileSet = TileAtlas.build()
	assert_eq(tileset.tile_shape, TileSet.TILE_SHAPE_ISOMETRIC, "tiles are diamonds")
	assert_eq(tileset.tile_layout, TileSet.TILE_LAYOUT_DIAMOND_DOWN,
		"DIAMOND_DOWN is the layout that matches Iso.tile_to_world")
	assert_eq(tileset.tile_size, Vector2i(Iso.TILE_W, Iso.TILE_H),
		"tile size must be Iso's, or the map and the actors disagree")


func test_every_tile_the_enum_names_exists_in_the_atlas() -> void:
	# WorldView indexes columns straight out of TileAtlas.Tile. A column the
	# enum names but the source never created draws nothing at all, leaving
	# holes the window background shows through.
	var tileset: TileSet = TileAtlas.build()
	var source: TileSetAtlasSource = tileset.get_source(TileAtlas.SOURCE_ID) as TileSetAtlasSource
	assert_not_null(source, "the atlas source should be registered under SOURCE_ID")
	assert_eq(source.get_tiles_count(), TileAtlas.TILE_COUNT,
		"every enum member needs its own atlas column")
	for column: int in range(TileAtlas.TILE_COUNT):
		assert_true(source.has_tile(Vector2i(column, 0)), "column %d missing" % column)


func test_atlas_texture_covers_every_column() -> void:
	var tileset: TileSet = TileAtlas.build()
	var source: TileSetAtlasSource = tileset.get_source(TileAtlas.SOURCE_ID) as TileSetAtlasSource
	assert_eq(source.texture.get_size(),
		Vector2(TileAtlas.CELL_W * TileAtlas.TILE_COUNT, TileAtlas.CELL_H),
		"texture should be exactly wide enough for the columns and no wider")


## GUT's assert_almost_eq cannot take Colors -- it compares with `>=`, which
## Color does not define, and the failure surfaces as an "Unexpected Error"
## rather than as the assertion failing. Channels also have to be compared with
## a tolerance wider than one 8-bit step, because the atlas is FORMAT_RGBA8 and
## 0.44 stores as 112/255 = 0.4392.
func assert_colour(actual: Color, expected: Color, context: String) -> void:
	assert_almost_eq(actual.r, expected.r, 0.01, "%s: red" % context)
	assert_almost_eq(actual.g, expected.g, 0.01, "%s: green" % context)
	assert_almost_eq(actual.b, expected.b, 0.01, "%s: blue" % context)
	assert_almost_eq(actual.a, expected.a, 0.01, "%s: alpha" % context)


func test_each_column_carries_the_colour_its_enum_name_promises() -> void:
	# The failure this catches is the atlas equivalent of the .tres enum trap in
	# CLAUDE.md: an off-by-one between the enum and the rasteriser puts vault
	# gold where shrine blue belongs. Every tile still draws, nothing errors,
	# and the only symptom is a set-piece that reads as the wrong kind.
	var tileset: TileSet = TileAtlas.build()
	var source: TileSetAtlasSource = tileset.get_source(TileAtlas.SOURCE_ID) as TileSetAtlasSource
	var image: Image = source.texture.get_image()
	for column: int in range(TileAtlas.FILLS.size()):
		var centre := Vector2i(
			column * TileAtlas.CELL_W + TileAtlas.HALF_W,
			TileAtlas.DIAMOND_TOP + TileAtlas.HALF_H
		)
		assert_colour(image.get_pixelv(centre), TileAtlas.FILLS[column],
			"column %d fill" % column)


func test_the_wall_column_is_a_lifted_block_not_a_flat_diamond() -> void:
	# A wall drawn at floor level instead of lifted still tiles the map, and on
	# a screenshot it reads as a floor of a slightly different colour rather
	# than as a wall. These three samples are what tells them apart: a lit top
	# above, a shaded side face below it, and transparency above the lift.
	var tileset: TileSet = TileAtlas.build()
	var source: TileSetAtlasSource = tileset.get_source(TileAtlas.SOURCE_ID) as TileSetAtlasSource
	var image: Image = source.texture.get_image()
	var ox: int = int(TileAtlas.Tile.WALL) * TileAtlas.CELL_W

	var top := Vector2i(ox + TileAtlas.HALF_W,
		TileAtlas.DIAMOND_TOP - TileAtlas.WALL_LIFT + TileAtlas.HALF_H)
	assert_colour(image.get_pixelv(top), TileAtlas.WALL_TOP_COLOR,
		"the lifted top should be lit")

	# The bottom row of the cell, at the centre column. The lifted top diamond
	# reaches down to DIAMOND_TOP - WALL_LIFT + 31 here, so this row is below it
	# and can only be side face -- sampling any higher lands back on the top.
	var face := Vector2i(ox + TileAtlas.HALF_W, TileAtlas.CELL_H - 1)
	assert_colour(image.get_pixelv(face), TileAtlas.WALL_COLOR,
		"the bottom of the block should be the lit side face")

	# The very top row of the cell is headroom no wall reaches.
	assert_eq(image.get_pixelv(Vector2i(ox + TileAtlas.HALF_W, 0)).a, 0.0,
		"the cell should be transparent above the lifted block")


func test_the_cell_leaves_room_for_a_lifted_wall() -> void:
	# A wall is drawn lifted out of its own diamond. If the cell is not tall
	# enough to hold the lift the block is clipped at the top, which reads as a
	# flat-topped wall rather than an error.
	assert_gte(TileAtlas.DIAMOND_TOP, TileAtlas.WALL_LIFT,
		"headroom above the diamond must cover the wall lift")


func test_floor_tile_picks_the_checker_partner() -> void:
	# The checkerboard is the parity the old immediate-mode renderer used, and
	# each floor kind's partner is the very next column -- floor_tile() is a
	# single add, so an enum reorder breaks it.
	assert_eq(TileAtlas.floor_tile(false, TileAtlas.Tile.FLOOR), int(TileAtlas.Tile.FLOOR))
	assert_eq(TileAtlas.floor_tile(true, TileAtlas.Tile.FLOOR), int(TileAtlas.Tile.FLOOR_ALT))
	assert_eq(TileAtlas.floor_tile(true, TileAtlas.Tile.VAULT), int(TileAtlas.Tile.VAULT_ALT))
	assert_eq(TileAtlas.floor_tile(true, TileAtlas.Tile.SHRINE), int(TileAtlas.Tile.SHRINE_ALT))
	assert_eq(TileAtlas.floor_tile(true, TileAtlas.Tile.ARENA), int(TileAtlas.Tile.ARENA_ALT))


func test_floor_kinds_are_followed_by_their_partner() -> void:
	# The property floor_tile() relies on, stated directly: every tinted floor
	# sits immediately before its ALT twin, and none of them collide with ROCK
	# or WALL, which are not floors and have no partner.
	for tint: int in [
		int(TileAtlas.Tile.FLOOR), int(TileAtlas.Tile.VAULT),
		int(TileAtlas.Tile.SHRINE), int(TileAtlas.Tile.ARENA),
	]:
		var partner: int = TileAtlas.floor_tile(true, tint)
		assert_eq(partner, tint + 1, "partner of column %d" % tint)
		assert_lt(partner, int(TileAtlas.Tile.ROCK),
			"floor columns must all sit before ROCK")


# --- painted grounds (Level.ground, resources/tiles/) ----------------------------

func test_the_town_names_a_ground_that_has_been_baked() -> void:
	var town: Level = TownGen.build()
	assert_ne(town.ground, &"", "the town is outdoors and has a painted ground")
	assert_not_null(TileAtlas.load_ground(town.ground),
		"%s.png missing: bake it with tools/ground_tiles.py --atlas" % town.ground)


func test_a_dungeon_floor_keeps_the_flat_colours() -> void:
	var grid := TileGrid.new(10, 10, TileGrid.Cell.FLOOR)
	assert_eq(Level.new(grid, 3).ground, &"")
	assert_null(TileAtlas.load_ground(&""))
	assert_null(TileAtlas.load_ground(&"no_such_ground"), "an unbaked ground falls back, not breaks")


func test_a_ground_sheet_becomes_a_second_source_of_every_cell() -> void:
	var tileset: TileSet = TileAtlas.build(TileAtlas.load_ground(TownGen.GROUND))
	assert_true(tileset.has_source(TileAtlas.GROUND_SOURCE_ID))
	var source: TileSetAtlasSource = tileset.get_source(TileAtlas.GROUND_SOURCE_ID) as TileSetAtlasSource
	assert_eq(source.get_tiles_count(), TileAtlas.GROUND_TILES * TileAtlas.GROUND_TILES)
	assert_eq(source.texture.get_size(), Vector2(
		TileAtlas.CELL_W * TileAtlas.GROUND_TILES, TileAtlas.CELL_H * TileAtlas.GROUND_TILES),
		"the sheet is baked for this cell size and repeat")
	assert_false(TileAtlas.build().has_source(TileAtlas.GROUND_SOURCE_ID), "no ground, no second source")


func test_ground_cells_repeat_every_sheet_and_survive_negative_tiles() -> void:
	assert_eq(TileAtlas.ground_cell(Vector2i(3, 4)), Vector2i(3, 4))
	assert_eq(TileAtlas.ground_cell(Vector2i(13, 24)), Vector2i(3, 4))
	assert_eq(TileAtlas.ground_cell(Vector2i(-1, -11)), Vector2i(9, 9))


func test_the_world_view_floors_the_town_with_its_ground() -> void:
	var view := WorldView.new()
	add_child_autofree(view)
	var town: Level = TownGen.build()
	view.bind_level(town)
	var layer: TileMapLayer = view.get_node("Tiles") as TileMapLayer
	var floor_tile := town.entrance
	assert_eq(layer.get_cell_source_id(floor_tile), TileAtlas.GROUND_SOURCE_ID)
	assert_eq(layer.get_cell_atlas_coords(floor_tile), TileAtlas.ground_cell(floor_tile))
	# Walls are still blocks from the main source.
	assert_eq(layer.get_cell_source_id(Vector2i(0, 0)), TileAtlas.SOURCE_ID)


## The owner's ground picks (2026-11-12). Baked ahead of the levels that will
## use them; a sheet of the wrong size would tile with gaps or overlaps.
const PICKED_GROUNDS: Array[StringName] = [&"town_cobblestone", &"forest_grass", &"forest_path",
	&"desert_sand", &"desert_hardpan"]


func test_every_picked_ground_is_baked_at_the_sheet_size() -> void:
	for ground: StringName in PICKED_GROUNDS:
		var sheet: Texture2D = TileAtlas.load_ground(ground)
		assert_not_null(sheet, "%s.png is missing or not imported" % ground)
		if sheet != null:
			assert_eq(sheet.get_size(), Vector2(TileAtlas.CELL_W * TileAtlas.GROUND_TILES,
				TileAtlas.CELL_H * TileAtlas.GROUND_TILES), "%s is baked for this grid" % ground)



## Set-pieces outdoors (2026-11-15): the ground runs on through the room, washed
## with the set-piece's colour, instead of a flat dungeon diamond pasted in.
func test_an_outdoor_arena_is_washed_ground_not_a_flat_diamond() -> void:
	var level: Level = Dungeon.generate(1337, 4)
	assert_true(level.is_outdoors(), "depth 4 is the forest boss floor")
	var arena: SetPiece = null
	for piece: SetPiece in level.set_pieces:
		if piece.kind == SetPiece.Kind.BOSS_ARENA:
			arena = piece
	assert_not_null(arena, "a boss floor carries an arena")
	if arena == null:
		return
	var view := WorldView.new()
	add_child_autofree(view)
	view.bind_level(level)
	var layer: TileMapLayer = view.get_node("Tiles") as TileMapLayer
	var centre: Vector2i = arena.room.get_center()
	assert_ne(layer.get_cell_source_id(centre), TileAtlas.SOURCE_ID, "no flat diamond outdoors")
	assert_eq(layer.get_cell_alternative_tile(centre),
		TileAtlas.wash_alternative(SetPiece.Kind.BOSS_ARENA, false))
	assert_eq(layer.get_cell_alternative_tile(arena.room.position),
		TileAtlas.wash_alternative(SetPiece.Kind.BOSS_ARENA, true), "the edge ring is softer")


func test_every_wash_exists_on_a_ground_sheet() -> void:
	var tileset: TileSet = TileAtlas.build(TileAtlas.load_ground(&"forest_grass"))
	var source: TileSetAtlasSource = tileset.get_source(TileAtlas.GROUND_SOURCE_ID) as TileSetAtlasSource
	for kind: int in range(TileAtlas.SET_PIECE_WASH.size()):
		for edge: bool in [false, true]:
			var alt: int = TileAtlas.wash_alternative(kind, edge)
			assert_true(source.has_alternative_tile(Vector2i(3, 7), alt))
			var tint: Color = source.get_tile_data(Vector2i(3, 7), alt).modulate
			var want: Color = TileAtlas.wash_colour(kind, edge)
			assert_almost_eq(tint.r, want.r, 0.001)
			assert_almost_eq(tint.b, want.b, 0.001)


## The dungeon floors have painted ground too since 2026-11-21, so a dungeon
## set-piece is washed ground exactly as an outdoor one is.
func test_a_dungeon_set_piece_washes_its_painted_ground() -> void:
	var level: Level = Dungeon.generate(1337, 8)
	assert_false(level.is_outdoors())
	assert_ne(level.ground, &"")
	var view := WorldView.new()
	add_child_autofree(view)
	view.bind_level(level)
	var layer: TileMapLayer = view.get_node("Tiles") as TileMapLayer
	for piece: SetPiece in level.set_pieces:
		assert_eq(layer.get_cell_source_id(piece.room.get_center()), TileAtlas.GROUND_SOURCE_ID)
		assert_eq(layer.get_cell_alternative_tile(piece.room.get_center()),
			TileAtlas.wash_alternative(int(piece.kind), false))


func test_every_floor_kind_names_a_baked_ground() -> void:
	for kind: Level.Kind in [Level.Kind.ROOMS, Level.Kind.CAVERN, Level.Kind.FOREST, Level.Kind.DESERT]:
		assert_not_null(TileAtlas.load_ground(Level.ground_for(kind)), "%d has no ground sheet" % kind)



## Painted stone walls (2026-11-21): a dungeon's edge walls come from the wall
## sheet; an outdoor floor has props, not walls, and names no wall sheet.
func test_dungeon_walls_are_painted_stone() -> void:
	for kind: Level.Kind in [Level.Kind.ROOMS, Level.Kind.CAVERN]:
		assert_not_null(TileAtlas.load_ground(Level.wall_for(kind)), "%d has no wall sheet" % kind)
	for kind: Level.Kind in [Level.Kind.FOREST, Level.Kind.DESERT]:
		assert_eq(Level.wall_for(kind), &"")
	var level: Level = Dungeon.generate(1337, 5)
	var view := WorldView.new()
	add_child_autofree(view)
	view.bind_level(level)
	var layer: TileMapLayer = view.get_node("Tiles") as TileMapLayer
	# A cell can name a source the tile set does not have and nothing complains:
	# it just draws nothing. The first version did exactly that.
	assert_true(layer.tile_set.has_source(TileAtlas.WALL_SOURCE_ID), "the wall sheet is not in the tile set")
	var painted: int = 0
	for y: int in range(level.grid.height):
		for x: int in range(level.grid.width):
			if layer.get_cell_source_id(Vector2i(x, y)) == TileAtlas.WALL_SOURCE_ID:
				painted += 1
				assert_false(level.grid.is_walkable(Vector2i(x, y)), "a wall block on open floor")
	assert_gt(painted, 50, "the dungeon's walls are not painted")
