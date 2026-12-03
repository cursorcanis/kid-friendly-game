class_name Minimap
extends Control
## The corner map. ARPG_SPEC.md section 4.8.
##
## Draws what the simulation says has been explored and nothing more. The fog is
## `World.explored`, maintained on the tick by `reveal_around` — the view has no
## opinion about what the player has seen, which is what keeps the minimap and
## the save file agreeing after a reload.
##
## Projected with the same 2:1 isometric skew as the world, so north on the
## minimap is the direction the player walks when they head up the screen. A
## top-down square map is easier to draw and consistently misreads: every route
## on it appears to be at 45 degrees to the route actually walked.

## Redrawn at this interval rather than per frame. A fully explored 56x56 floor
## is ~3000 rectangles, and nothing on it moves fast enough to need 60 Hz.
const REFRESH_INTERVAL: float = 0.2

const BG_COLOR := Color(0.04, 0.04, 0.06, 0.80)
const BORDER_COLOR := Color(0.42, 0.40, 0.48, 0.9)
const FLOOR_COLOR := Color(0.42, 0.44, 0.52, 0.85)
const WALL_COLOR := Color(0.20, 0.19, 0.24, 0.85)

const PLAYER_COLOR := Color(1.0, 1.0, 1.0)
const MONSTER_COLOR := Color(0.95, 0.35, 0.32)
const EXIT_COLOR := Color(0.98, 0.82, 0.35)
const PORTAL_COLOR := Color(0.72, 0.50, 1.0)
const STASH_COLOR := Color(0.88, 0.74, 0.48)
const VENDOR_COLOR := Color(0.55, 0.90, 0.72)

const LABEL_COLOR := Color(0.72, 0.72, 0.80)
const PADDING: float = 8.0
const LABEL_HEIGHT: float = 16.0

var _world: World = null

var _timer: float = 0.0
## Scale and offset of the current floor's projection, recomputed when the floor
## changes. Both drawing and marker placement read these, so a marker cannot
## drift away from the tiles under it.
var _scale: float = 1.0
var _offset := Vector2.ZERO
var _projected_depth: int = -1


func _ready() -> void:
	# Purely a readout: it must never eat a click meant for the world behind it.
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func bind(world: World) -> void:
	_world = world
	_projected_depth = -1
	queue_redraw()


func toggle() -> void:
	visible = not visible
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or _world == null:
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = REFRESH_INTERVAL
		queue_redraw()


# --- projection --------------------------------------------------------------

## Fits the whole floor inside the panel. Recomputed only when the floor
## changes: the grid does not resize during play, and this involves two
## divisions that would otherwise happen ~3000 times per redraw.
func _reproject() -> void:
	var grid: TileGrid = _world.grid
	# Extent of the isometric projection of a w x h grid: (x - y) spans
	# -(h - 1) .. (w - 1), and (x + y) spans 0 .. (w + h - 2).
	var span_x: float = float(grid.width + grid.height - 1)
	var span_y: float = float(grid.width + grid.height - 1) * 0.5
	var usable: Vector2 = size - Vector2(PADDING, PADDING + LABEL_HEIGHT) * 2.0
	_scale = minf(usable.x / span_x, usable.y / span_y)
	# Centre it: the projection's own centre is at (x - y) = (w - h) / 2.
	var centre_u: float = float(grid.width - grid.height) * 0.5
	var centre_v: float = float(grid.width + grid.height - 2) * 0.5
	_offset = Vector2(size.x * 0.5, PADDING + LABEL_HEIGHT + usable.y * 0.5) \
		- Vector2(centre_u * _scale, centre_v * _scale * 0.5)
	_projected_depth = _world.depth


func _project(tile: Vector2) -> Vector2:
	return _offset + Vector2(
		(tile.x - tile.y) * _scale,
		(tile.x + tile.y) * _scale * 0.5)


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	if _world == null or not visible or _world.grid == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER_COLOR, false, 1.0)

	if _projected_depth != _world.depth:
		_reproject()

	# Tiles first, then the label over them. The mapped percentage is counted by
	# the same loop that paints the tiles rather than by a second pass over the
	# fog: `World.explored_count` includes revealed *walls*, so measuring
	# progress with it reports well over 100% on a floor with thick rock.
	var walkable_seen: int = _draw_tiles()

	var font: Font = ThemeDB.fallback_font
	if font != null:
		var where: String = "Town" if _world.in_town() else "Depth %d" % _world.depth
		var total: int = maxi(1, _world.grid.floor_count())
		draw_string(font, Vector2(PADDING, PADDING + 10.0),
			"%s      %d%% mapped" % [
				where, roundi(100.0 * float(walkable_seen) / float(total))],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, LABEL_COLOR)

	_draw_markers()


## Paints the explored floor and returns how many walkable tiles it painted.
func _draw_tiles() -> int:
	var grid: TileGrid = _world.grid
	# A tile is drawn as an axis-aligned square rather than a diamond. At this
	# scale a tile is two or three pixels across, where the difference is not
	# visible, and draw_rect is markedly cheaper than a four-point polygon
	# ~3000 times per redraw.
	var dot: float = maxf(1.5, _scale * 1.1)
	var half: Vector2 = Vector2(dot, dot) * 0.5
	var seen: int = 0
	# The fog and the walkability mask are read as flat arrays rather than
	# through `is_explored` / `is_walkable`. CLAUDE.md's performance note applies
	# squarely here: this is ~3000 cells every redraw, and a method call per cell
	# is most of the cost of the whole panel.
	var fog: PackedByteArray = _world.explored
	var walkable: PackedByteArray = grid.walkable_mask()
	if fog.size() < walkable.size():
		return 0
	for index: int in range(walkable.size()):
		if fog[index] == 0:
			continue
		var tile: Vector2i = grid.index_to_tile(index)
		var is_floor: bool = walkable[index] == 1
		if is_floor:
			seen += 1
		draw_rect(Rect2(_project(Vector2(tile)) - half, Vector2(dot, dot)),
			FLOOR_COLOR if is_floor else WALL_COLOR)
	return seen


## Everything worth walking to, plus the player. Markers are drawn only where
## the floor beneath them has been explored — a minimap that reveals where the
## stairs are before the player has been near them removes the exploring.
func _draw_markers() -> void:
	var level: Level = _world.level
	if level != null:
		var in_town: bool = _world.in_town()
		_mark(level.exit, PORTAL_COLOR if in_town else EXIT_COLOR, 3.0)
		_mark(level.stash_tile, STASH_COLOR, 3.0)
		_mark(level.vendor_tile, VENDOR_COLOR, 3.0)

	for monster: Monster in _world.living_monsters():
		_mark(monster.tile(), MONSTER_COLOR, 2.0)

	# The player last and unconditionally: their own tile is explored by
	# definition, and their marker must never be hidden under a monster's.
	draw_circle(_project(_world.player.pos), 3.0, PLAYER_COLOR)


func _mark(tile: Vector2i, colour: Color, radius: float) -> void:
	if tile.x < 0 or not _world.is_explored(tile):
		return
	draw_circle(_project(Vector2(tile)), radius, colour)
