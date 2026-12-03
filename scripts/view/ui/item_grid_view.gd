class_name ItemGridView
extends RefCounted
## Drawing and hit-testing for a grid of items, shared by every panel that shows
## one. ARPG_SPEC.md section 4.5 puts the same grid in three places — the bag,
## the stash, and the vendor's shelf — and the shell adds a fourth view of the
## bag inside each of those.
##
## This exists because the geometry and the hit-test have to agree. When each
## panel carried its own copy of the arithmetic, a tooltip describing the item
## next to the one under the cursor was one typo away, and the typo would only
## show up on the panel nobody had clicked in yet.
##
## Static only, and never a Node: the caller passes the `CanvasItem` it is
## drawing into. Nothing here reads the scene tree.

const CELL: float = 34.0
const CELL_GAP: float = 2.0

const CELL_COLOR := Color(0.14, 0.14, 0.18)
const CELL_EDGE := Color(0.22, 0.22, 0.28)
const HOVER_COLOR := Color(1.0, 1.0, 1.0, 0.16)
const LABEL_COLOR := Color(0.62, 0.62, 0.70)

## Matches EntityView.RARITY_COLORS so an item on the floor, in the bag, in the
## stash and on the shelf are all recognisably the same item.
const RARITY_COLORS: Array[Color] = [
	Color(0.82, 0.82, 0.86),
	Color(0.45, 0.75, 1.00),
	Color(1.00, 0.85, 0.30),
	Color(1.00, 0.50, 0.15),
]


## Where a cell of `size` sits, given the grid's top-left corner.
static func cell_rect(origin: Vector2, cell: Vector2i, size: Vector2i) -> Rect2:
	return Rect2(
		origin + Vector2(float(cell.x) * (CELL + CELL_GAP), float(cell.y) * (CELL + CELL_GAP)),
		Vector2(float(size.x) * CELL + float(size.x - 1) * CELL_GAP,
			float(size.y) * CELL + float(size.y - 1) * CELL_GAP))


## How much room a grid of this many cells needs on screen.
static func grid_size_px(width: int, height: int) -> Vector2:
	return Vector2(
		float(width) * CELL + float(width - 1) * CELL_GAP,
		float(height) * CELL + float(height - 1) * CELL_GAP)


## The item under `point`, or null. `point` is in the same space as `origin`.
static func item_under(bag: Inventory, origin: Vector2, point: Vector2) -> Item:
	for i: int in range(bag.items.size()):
		if cell_rect(origin, bag.positions[i], bag.items[i].grid_size()).has_point(point):
			return bag.items[i]
	return null


## Which cell of a grid `point` falls in, whether or not the grid has one there.
## Out-of-range coordinates come back negative or past the edge rather than
## clamped, so a caller can tell "off the grid" from "the first cell".
##
## Unlike `item_under`, a point in the 2px seam between two cells belongs to the
## cell above and left of it rather than to nothing. Seams are for looking at,
## not for aiming at, and a drop refused because the cursor was two pixels into
## one reads as the panel ignoring the player.
static func cell_under(origin: Vector2, point: Vector2) -> Vector2i:
	var local: Vector2 = point - origin
	return Vector2i(floori(local.x / (CELL + CELL_GAP)), floori(local.y / (CELL + CELL_GAP)))


## Where each worn position sits, as a cell coordinate in a 3-wide column of
## slots. Laid out to read like a body: head at the top, hands either side,
## weapons at the bottom.
##
## Here rather than on the panel because the drag hit-tests these cells and the
## panel draws them, and this file exists precisely so those two never keep
## separate copies of the same arithmetic.
static func equipment_cell(position: Equipment.Position) -> Vector2i:
	match position:
		Equipment.Position.HEAD: return Vector2i(1, 0)
		Equipment.Position.AMULET: return Vector2i(2, 0)
		Equipment.Position.HANDS: return Vector2i(0, 1)
		Equipment.Position.CHEST: return Vector2i(1, 1)
		Equipment.Position.OFF_HAND: return Vector2i(2, 1)
		Equipment.Position.RING_LEFT: return Vector2i(0, 2)
		Equipment.Position.BELT: return Vector2i(1, 2)
		Equipment.Position.RING_RIGHT: return Vector2i(2, 2)
		Equipment.Position.MAIN_HAND: return Vector2i(0, 3)
		Equipment.Position.FEET: return Vector2i(1, 3)
	return Vector2i.ZERO


## Index of the worn position under `point`, or -1.
static func equipment_position_under(origin: Vector2, point: Vector2) -> int:
	for slot: int in range(Equipment.POSITION_COUNT):
		var position: Equipment.Position = slot as Equipment.Position
		if cell_rect(origin, equipment_cell(position), Vector2i(1, 1)).has_point(point):
			return slot
	return -1


## Paints the empty cells and then every item sitting in them.
##
## `skip` is left out of the draw, for the item currently being dragged: it is
## following the cursor, and leaving a copy behind in its old cells makes the
## drop look as though it duplicated the item.
static func draw_bag(canvas: CanvasItem, font: Font, bag: Inventory,
		origin: Vector2, hovered: Item, skip: Item = null) -> void:
	for y: int in range(bag.height):
		for x: int in range(bag.width):
			var rect: Rect2 = cell_rect(origin, Vector2i(x, y), Vector2i(1, 1))
			canvas.draw_rect(rect, CELL_COLOR)
			canvas.draw_rect(rect, CELL_EDGE, false, 1.0)

	for i: int in range(bag.items.size()):
		if bag.items[i] == skip:
			continue
		draw_item(canvas, font, cell_rect(origin, bag.positions[i], bag.items[i].grid_size()),
			bag.items[i], hovered == bag.items[i])


## Painted item icons (owner, 2026-11-29: "it should have images of the items in
## the appropriate shape"): `resources/icons/items/<base id>.png`, made by
## `tools/make_icon.py` from the project's own renders, sized to the item's
## footprint. A base without one keeps its letter.
const ICON_DIR: String = "res://resources/icons/items/"
static var _icons: Dictionary[StringName, Texture2D] = {}


## The painted icon for an item base, or null when it has none.
static func icon_for(base: ItemBase) -> Texture2D:
	if base == null:
		return null
	if not _icons.has(base.id):
		var path: String = ICON_DIR + String(base.id) + ".png"
		_icons[base.id] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _icons[base.id]


## Where an icon sits inside `rect`: as large as fits, proportions kept, centred.
static func icon_rect(rect: Rect2, icon_size: Vector2) -> Rect2:
	var room: Rect2 = rect.grow(-4.0)
	var scale: float = minf(room.size.x / icon_size.x, room.size.y / icon_size.y)
	var drawn: Vector2 = icon_size * scale
	return Rect2(room.position + (room.size - drawn) * 0.5, drawn)


## One item in one cell rectangle: its painted icon over a rarity-tinted
## backing, or the base name's first letter where there is no icon.
static func draw_item(canvas: CanvasItem, font: Font, rect: Rect2,
		item: Item, highlighted: bool) -> void:
	var colour: Color = RARITY_COLORS[item.rarity]
	canvas.draw_rect(rect.grow(-2.0), Color(colour, 0.22))
	var icon: Texture2D = icon_for(item.base)
	if icon != null:
		canvas.draw_texture_rect(icon, icon_rect(rect, icon.get_size()), false)
	canvas.draw_rect(rect.grow(-2.0), colour, false, 1.5)
	if highlighted:
		canvas.draw_rect(rect.grow(-2.0), HOVER_COLOR)
	if font == null or icon != null:
		return
	var glyph: String = item.base.display_name.substr(0, 1)
	canvas.draw_string(font, rect.position + Vector2(rect.size.x * 0.5 - 5.0, rect.size.y * 0.5 + 6.0),
		glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, colour)
