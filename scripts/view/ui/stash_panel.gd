class_name StashPanel
extends Control
## The town stash. ARPG_SPEC.md section 4.5: shared storage that persists across
## runs, reachable only in town.
##
## Two grids side by side and a single click to move an item between them. There
## is no drag: a drag needs a drop target, a ghost item and a cancel path, and
## all three exist only to let the player choose *which cell* the item lands in —
## a choice `Inventory.add` already makes correctly. Click-to-transfer has the
## same reach with none of the failure modes.
##
## The panel never opens away from the stash tile; main.gd gates that, since
## whether the hero is standing in the right place is a simulation question.

## A sound for main.gd to play. Panels do not own an AudioView; they say what
## happened and the scene that does decides how it sounds.
signal sound_requested(cue: StringName)

const PADDING: float = 14.0
const HEADER: float = 96.0
const COLUMN_GAP: float = 34.0

const BG_COLOR := Color(0.07, 0.07, 0.09, 0.94)
const BORDER_COLOR := Color(0.42, 0.40, 0.48)
const HEADING_COLOR := Color(0.92, 0.92, 0.96)
const SUBTLE_COLOR := Color(0.62, 0.62, 0.70)
const FULL_COLOR := Color(0.95, 0.55, 0.45)

const TOOLTIP_BG := Color(0.04, 0.04, 0.06, 0.97)
const TOOLTIP_EDGE := Color(0.50, 0.48, 0.56)
const TOOLTIP_WIDTH: float = 260.0

var _hero: Hero = null
var _stash: Inventory = null

var _hovered: Item = null
var _tooltip: String = ""
## Why the last click was refused, shown until the next successful transfer.
## A click that silently does nothing reads as a broken panel.
var _refusal: String = ""


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func bind(hero: Hero, stash: Inventory) -> void:
	_hero = hero
	_stash = stash
	queue_redraw()


func open() -> void:
	visible = true
	_refusal = ""
	queue_redraw()


func close() -> void:
	visible = false
	_hovered = null
	queue_redraw()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func _process(_delta: float) -> void:
	if not visible or _hero == null or _stash == null:
		return
	var point: Vector2 = get_local_mouse_position()
	var found: Item = ItemGridView.item_under(_hero.inventory, _bag_origin(), point)
	if found == null:
		found = ItemGridView.item_under(_stash, _stash_origin(), point)
	if found == _hovered:
		return
	_hovered = found
	_tooltip = "" if found == null else ItemTooltip.build(found, _hero.equipment)
	queue_redraw()


# --- geometry ----------------------------------------------------------------

func _bag_origin() -> Vector2:
	return Vector2(PADDING, PADDING + HEADER)


func _stash_origin() -> Vector2:
	var bag_width: float = ItemGridView.grid_size_px(_hero.inventory.width, 1).x
	return Vector2(PADDING + bag_width + COLUMN_GAP, PADDING + HEADER)


# --- input -------------------------------------------------------------------

## _gui_input, not _unhandled_input: a click that lands on the panel is consumed
## here and never reaches main.gd's click-to-move, so stashing an item does not
## also order the character to walk to whatever tile is behind the panel.
func _gui_input(event: InputEvent) -> void:
	if _hero == null or _stash == null or not visible:
		return
	if not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if not button.is_action_pressed("primary_action"):
		return

	# The event's own position, never `get_local_mouse_position()`. It is already
	# panel-local here, and it is the point the press actually landed on — the
	# live cursor is only the same point when a human is holding the mouse still.
	# The pause menu shipped that mistake in Phase 7; this panel and the vendor's
	# were the last two carrying it, because neither had ever been clicked by a
	# test and a human never sees the difference.
	var point: Vector2 = button.position
	var from_bag: Item = ItemGridView.item_under(_hero.inventory, _bag_origin(), point)
	if from_bag != null:
		_transfer(from_bag, _hero.inventory, _stash, "the stash is full")
		accept_event()
		return

	var from_stash: Item = ItemGridView.item_under(_stash, _stash_origin(), point)
	if from_stash != null:
		_transfer(from_stash, _stash, _hero.inventory, "no room in the bag")
		accept_event()


## Moves one item between two grids. Room in the destination is checked *before*
## anything is removed — taking the item out first and putting it back on failure
## would work, but only until some future `add` fails halfway and drops the item
## on the floor of both containers at once.
func _transfer(item: Item, from: Inventory, to: Inventory, full_message: String) -> void:
	if not to.can_add(item):
		_refusal = full_message
		sound_requested.emit(&"refuse")
		queue_redraw()
		return
	if not from.remove(item):
		return
	var _added: bool = to.add(item)
	sound_requested.emit(&"item_place")
	_refusal = ""
	_hovered = null
	queue_redraw()


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	if _hero == null or _stash == null or not visible:
		return
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER_COLOR, false, 2.0)

	if font != null:
		draw_string(font, Vector2(PADDING, PADDING + 20.0), "Stash",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, HEADING_COLOR)
		draw_string(font, Vector2(PADDING, PADDING + 46.0),
			"click an item to move it between the bag and the stash",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SUBTLE_COLOR)
		var status: String = _refusal if _refusal != "" else "[Esc] or [F] close"
		draw_string(font, Vector2(PADDING, PADDING + 68.0), status,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
			FULL_COLOR if _refusal != "" else SUBTLE_COLOR)

	_draw_column(font, _bag_origin(), _hero.inventory, "Bag")
	_draw_column(font, _stash_origin(), _stash, "Stash")
	_draw_tooltip(font)


func _draw_column(font: Font, origin: Vector2, bag: Inventory, title: String) -> void:
	if font != null:
		draw_string(font, origin + Vector2(0.0, -10.0),
			"%s      %d/%d cells free" % [title, bag.free_cells(), bag.cell_count()],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HEADING_COLOR)
	ItemGridView.draw_bag(self, font, bag, origin, _hovered)


func _draw_tooltip(font: Font) -> void:
	if _hovered == null or font == null or _tooltip == "":
		return
	var lines: int = _tooltip.split("\n").size()
	var box := Rect2(Vector2.ZERO, Vector2(TOOLTIP_WIDTH, float(lines) * 16.0 + 14.0))
	box.position = (get_local_mouse_position() + Vector2(18.0, 18.0)).min(
		size - box.size - Vector2(4.0, 4.0)).max(Vector2(4.0, 4.0))
	draw_rect(box, TOOLTIP_BG)
	draw_rect(box, TOOLTIP_EDGE, false, 1.0)
	draw_multiline_string(font, box.position + Vector2(8.0, 18.0), _tooltip,
		HORIZONTAL_ALIGNMENT_LEFT, TOOLTIP_WIDTH - 16.0, 13)
