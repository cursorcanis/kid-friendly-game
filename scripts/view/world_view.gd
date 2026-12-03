class_name WorldView
extends Node2D
## Draws the static tile grid, and the handful of marks that sit on top of it.
##
## The tiles themselves live in a `TileMapLayer` (ARPG_SPEC.md section 4.1),
## repainted only when a level is bound. Everything else here -- stairs, the
## town portal, set-piece marks, the stash and the vendor -- stays in `_draw()`,
## because there are at most a few dozen of them and they change state during
## play.
##
## The split is the whole point. Phase 7 profiling found ~3136
## `draw_colored_polygon` calls being replayed 60 times a second with no
## culling, at ~12 ms of a 16.67 ms frame; see TileAtlas for the diagnosis. A
## TileMapLayer batches those into a mesh and culls by viewport. The overlays
## that remain are bounded by the level's set-piece count, not its area.
##
## Placeholder art is generated rather than authored: ARPG_SPEC.md section 1
## forbids third-party assets.

## Set-piece marks. The floor tint that goes with each lives in TileAtlas.
const SHRINE_MARK := Color(0.55, 0.85, 1.0)
const SHRINE_MARK_SPENT := Color(0.35, 0.37, 0.42)
const VAULT_MARK := Color(0.98, 0.82, 0.35)

## Stairs. Down is the one that matters, so it gets the warmer, brighter mark.
const STAIRS_DOWN_COLOR := Color(0.98, 0.82, 0.35)
const STAIRS_DOWN_EDGE := Color(1.0, 0.95, 0.75)
const STAIRS_UP_COLOR := Color(0.45, 0.55, 0.70, 0.85)

## Town fixtures (ARPG_SPEC.md section 4.5). The town has no monsters and no
## loot on the floor, so these three shapes are the only things in it worth
## walking to — they are drawn distinctly enough to be told apart at a glance.
const PORTAL_COLOR := Color(0.62, 0.38, 0.95)
const PORTAL_EDGE := Color(0.85, 0.72, 1.0)
const STASH_COLOR := Color(0.55, 0.42, 0.26)
const STASH_EDGE := Color(0.88, 0.74, 0.48)
const VENDOR_COLOR := Color(0.24, 0.55, 0.42)
const VENDOR_EDGE := Color(0.55, 0.90, 0.72)

var _grid: TileGrid

## Stair tiles, or (-1,-1) when the bound grid has none — a hand-authored map
## has no stairs to paint.
var _stairs_down := Vector2i(-1, -1)
var _stairs_up := Vector2i(-1, -1)

## The bound floor, when there is one. Null for a hand-authored grid, which has
## no set-pieces to paint.
var _level: Level = null

var _layer: TileMapLayer = null
## The painted ground the layer's tileset was built with; the tileset is rebuilt
## when a level names a different one.
var _ground_name: StringName = &""
var _ground: Texture2D = null
var _trail_name: StringName = &""
var _trail: Texture2D = null
## The level's painted wall sheet, or null for flat blocks.
var _wall: Texture2D = null


func bind(grid: TileGrid) -> void:
	_grid = grid
	_stairs_down = Vector2i(-1, -1)
	_stairs_up = Vector2i(-1, -1)
	_level = null
	_repaint_tiles()
	queue_redraw()


## Binds a generated floor, so the stairs and set-pieces get painted along with
## the tiles.
func bind_level(level: Level) -> void:
	_grid = level.grid
	_stairs_down = level.exit
	_stairs_up = level.entrance
	_level = level
	_repaint_tiles()
	queue_redraw()


## Repaints the overlays. The set-piece marks change when a shrine is used, and
## this view only redraws when told to.
##
## Deliberately does not touch the tile layer: a spent shrine changes its mark,
## never its floor, and repainting 3136 cells to grey one pillar would undo the
## reason the layer exists.
func refresh() -> void:
	queue_redraw()


## Creates the tile layer on first use.
##
## Lazy rather than `_ready()` so the view survives being bound before it enters
## the tree, which is the order a test or a tool script would use.
func _ensure_layer() -> TileMapLayer:
	if _layer != null:
		return _layer
	_layer = TileMapLayer.new()
	_layer.name = "Tiles"
	_layer.tile_set = TileAtlas.build(_ground, _trail, _wall)
	# Godot anchors an isometric cell half a tile off from where Iso does, and
	# everything else in the scene projects through Iso.
	TileAtlas.align_to_iso(_layer)
	# Sorts cells back to front by their world y, which for a diamond layout is
	# ascending (x + y) — the same painter's order the immediate-mode renderer
	# walked by hand, and what makes a lifted wall overlap the tiles behind it.
	_layer.y_sort_enabled = true
	# The atlas is rasterised at exactly one texel per pixel. Filtering it would
	# bleed neighbouring columns into each other along every tile edge.
	_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	# A CanvasItem draws its children after itself, so without this the tiles
	# would cover the stairs and fixtures painted in _draw().
	_layer.show_behind_parent = true
	add_child(_layer)
	return _layer


## Stamps the whole grid into the tile layer. Runs once per bound level, not per
## frame.
func _repaint_tiles() -> void:
	var wanted: StringName = _level.ground if _level != null else &""
	var wanted_trail: StringName = _level.trail_ground if _level != null else &""
	if wanted != _ground_name or wanted_trail != _trail_name:
		_ground_name = wanted
		_trail_name = wanted_trail
		_ground = TileAtlas.load_ground(wanted)
		_trail = TileAtlas.load_ground(wanted_trail)
		_wall = TileAtlas.load_ground(Level.wall_for(_level.kind) if _level != null else &"")
		if _layer != null:
			_layer.tile_set = TileAtlas.build(_ground, _trail, _wall)
	var obstacles: Vector2i = TileAtlas.obstacle_tiles(_level.kind if _level != null else Level.Kind.ROOMS)
	# Where a prop stands (a tree, a rock) the ground runs underneath it; the
	# prop itself is drawn by EntityView. Without art the obstacles stay blocks.
	var props: bool = _level != null and _ground != null and PropField.has_art(_level.kind)
	var layer: TileMapLayer = _ensure_layer()
	layer.clear()
	if _grid == null:
		return

	for y: int in range(_grid.height):
		for x: int in range(_grid.width):
			var tile := Vector2i(x, y)
			var column: int
			if _grid.get_cell(tile) == TileGrid.Cell.WALL:
				# Only walls that border open floor are visible. Painting the
				# whole surrounding rock mass as blocks makes the rooms read as
				# pits carved into a plateau rather than as rooms with walls
				# around them.
				if props and _borders_floor(tile):
					layer.set_cell(tile, TileAtlas.GROUND_SOURCE_ID, TileAtlas.ground_cell(tile))
					continue
				if _wall != null and _borders_floor(tile):
					layer.set_cell(tile, TileAtlas.WALL_SOURCE_ID, TileAtlas.ground_cell(tile))
					continue
				column = obstacles.y if _borders_floor(tile) else obstacles.x
			elif _trail != null and _level.on_trail(tile):
				layer.set_cell(tile, TileAtlas.TRAIL_SOURCE_ID, TileAtlas.ground_cell(tile))
				continue
			elif _ground != null:
				layer.set_cell(tile, TileAtlas.GROUND_SOURCE_ID, TileAtlas.ground_cell(tile))
				continue
			else:
				column = TileAtlas.floor_tile((x + y) % 2 == 0, TileAtlas.Tile.FLOOR)
			layer.set_cell(tile, TileAtlas.SOURCE_ID, Vector2i(column, 0))

	_paint_set_piece_floors(layer)


## Re-stamps each set-piece's floor in its own tint. ARPG_SPEC.md section 4.6.
##
## The tint is what makes a vault or shrine room recognisable from the doorway;
## without it a set-piece is just a suspiciously square room.
func _paint_set_piece_floors(layer: TileMapLayer) -> void:
	if _level == null:
		return
	for piece: SetPiece in _level.set_pieces:
		var tint: int = _set_piece_tile(piece.kind)
		var room: Rect2i = piece.room
		for y: int in range(room.position.y, room.end.y):
			for x: int in range(room.position.x, room.end.x):
				var tile := Vector2i(x, y)
				if not _grid.is_walkable(tile):
					continue
				if _ground != null:
					# A painted ground runs on through the room, washed.
					var edge: bool = x == room.position.x or y == room.position.y \
						or x == room.end.x - 1 or y == room.end.y - 1
					var source: int = TileAtlas.GROUND_SOURCE_ID
					if _trail != null and _level.on_trail(tile):
						source = TileAtlas.TRAIL_SOURCE_ID
					layer.set_cell(tile, source, TileAtlas.ground_cell(tile),
						TileAtlas.wash_alternative(int(piece.kind), edge))
					continue
				var column: int = TileAtlas.floor_tile((x + y) % 2 == 0, tint)
				layer.set_cell(tile, TileAtlas.SOURCE_ID, Vector2i(column, 0))


static func _set_piece_tile(kind: SetPiece.Kind) -> int:
	match kind:
		SetPiece.Kind.TREASURE_VAULT: return TileAtlas.Tile.VAULT
		SetPiece.Kind.SHRINE: return TileAtlas.Tile.SHRINE
		SetPiece.Kind.BOSS_ARENA: return TileAtlas.Tile.ARENA
	return TileAtlas.Tile.VAULT


func _draw() -> void:
	if _grid == null:
		return

	# Set-piece marks go under the stairs, so an arena stamped around the exit
	# does not bury the staircase the player is looking for.
	if _level != null:
		for piece: SetPiece in _level.set_pieces:
			_draw_set_piece_focus(piece)

	# Stairs paint last so nothing overlaps them. They are the only thing on the
	# map the player has to be able to find.
	#
	# In town the "stairs down" are the portal, and they are drawn as one: the
	# level's exit is the portal tile precisely so that walking onto it descends
	# through the same code path a staircase uses (TownGen). Painting it as a
	# staircase anyway would make the town's one exit look like a hole in the
	# ground the player is standing next to in a paved plaza.
	var in_town: bool = _level != null and _level.is_town()
	if _stairs_up.x >= 0 and not in_town:
		_draw_stairs(_stairs_up, STAIRS_UP_COLOR, false)
	if _stairs_down.x >= 0:
		if in_town:
			_draw_portal(_stairs_down, PropField.town_has_art())
		else:
			_draw_stairs(_stairs_down, STAIRS_DOWN_COLOR, true)

	_draw_town_fixtures()


## The interesting tile. A shrine that has been used is greyed rather than
## removed, so the player can see they already took it.
func _draw_set_piece_focus(piece: SetPiece) -> void:
	if piece.focus.x < 0 or piece.kind == SetPiece.Kind.BOSS_ARENA:
		return
	var centre: Vector2 = Iso.tile_to_world(piece.focus)
	if piece.kind == SetPiece.Kind.SHRINE:
		var colour: Color = SHRINE_MARK_SPENT if piece.used else SHRINE_MARK
		# An upright pillar reads as something to walk to rather than something
		# lying on the floor.
		draw_line(centre, centre + Vector2(0.0, -22.0), colour, 3.0)
		draw_circle(centre + Vector2(0.0, -24.0), 5.0, colour)
	else:
		draw_circle(centre + Vector2(0.0, -4.0), 6.0, VAULT_MARK)
		draw_arc(centre + Vector2(0.0, -4.0), 9.0, 0.0, TAU, 18, VAULT_MARK, 1.5)


## The way down out of town: a standing ring rather than a hole, drawn upright so
## it reads as something to walk into.
func _draw_portal(tile: Vector2i, painted: bool = false) -> void:
	var centre: Vector2 = Iso.tile_to_world(tile)
	var corners: PackedVector2Array = Iso.tile_corners(tile)
	var pool := PackedVector2Array()
	for point: Vector2 in corners:
		pool.append(centre + (point - centre) * 0.80)
	draw_colored_polygon(pool, Color(PORTAL_COLOR, 0.55))
	# With a painted arch (PropField.town_fixtures) the pool of light stays on
	# the floor under it and the drawn ring gives way to the arch.
	if painted:
		return

	# The ring is an ellipse, squashed on x because everything else on this map
	# is drawn in the same 2:1 isometric projection and a true circle would sit
	# on the floor at the wrong angle.
	var eye: Vector2 = centre + Vector2(0.0, -26.0)
	var ring := PackedVector2Array()
	for i: int in range(25):
		var angle: float = TAU * float(i) / 24.0
		ring.append(eye + Vector2(cos(angle) * 15.0, sin(angle) * 24.0))
	draw_polyline(ring, PORTAL_EDGE, 2.5)
	draw_circle(eye, 6.0, Color(PORTAL_EDGE, 0.75))


## The stash and the vendor. Only a town has them; every other level leaves
## both tiles at (-1,-1).
func _draw_town_fixtures() -> void:
	if _level == null:
		return
	# Painted fixtures are drawn by EntityView, sorted with the player.
	if PropField.town_has_art():
		return
	if _level.stash_tile.x >= 0:
		_draw_fixture(_level.stash_tile, STASH_COLOR, STASH_EDGE, true)
	if _level.vendor_tile.x >= 0:
		_draw_fixture(_level.vendor_tile, VENDOR_COLOR, VENDOR_EDGE, false)


## A box on the ground with a lid, or a stall with a canopy. Both are lifted the
## same height as a wall so they sit in the scene rather than on top of it.
func _draw_fixture(tile: Vector2i, body: Color, edge: Color, boxy: bool) -> void:
	var base: PackedVector2Array = Iso.tile_corners(tile)
	var lift: float = (
		float(TileAtlas.WALL_LIFT) if boxy else float(TileAtlas.WALL_LIFT) * 1.9
	)
	var top := PackedVector2Array()
	for point: Vector2 in base:
		top.append(point + Vector2(0.0, -lift))

	if boxy:
		draw_colored_polygon(
			PackedVector2Array([base[1], base[2], top[2], top[1]]), body)
		draw_colored_polygon(
			PackedVector2Array([base[2], base[3], top[3], top[2]]), body.darkened(0.2))
		draw_colored_polygon(top, edge.darkened(0.25))
		draw_polyline(_closed(top), edge, 1.5)
		return

	# The stall: four thin posts implied by two verticals, and a canopy on top.
	draw_line(base[1], top[1], edge.darkened(0.3), 2.0)
	draw_line(base[3], top[3], edge.darkened(0.3), 2.0)
	draw_colored_polygon(top, body)
	draw_polyline(_closed(top), edge, 1.5)


## A diamond inset into the tile. The down staircase also gets a bright outline
## and a centre pip, so it stays findable against a busy floor.
func _draw_stairs(tile: Vector2i, colour: Color, emphasised: bool) -> void:
	var centre: Vector2 = Iso.tile_to_world(tile)
	var corners: PackedVector2Array = Iso.tile_corners(tile)
	var inset := PackedVector2Array()
	for point: Vector2 in corners:
		inset.append(centre + (point - centre) * 0.72)
	draw_colored_polygon(inset, colour)
	if emphasised:
		draw_polyline(_closed(inset), STAIRS_DOWN_EDGE, 2.0)
		draw_circle(centre, 3.5, STAIRS_DOWN_EDGE)


## True when any of the eight neighbours is walkable. Diagonals count: a wall
## touching floor only at its corner is still visible from inside the room.
func _borders_floor(tile: Vector2i) -> bool:
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if _grid.is_walkable(tile + Vector2i(dx, dy)):
				return true
	return false


static func _closed(points: PackedVector2Array) -> PackedVector2Array:
	var loop := PackedVector2Array(points)
	loop.append(points[0])
	return loop
