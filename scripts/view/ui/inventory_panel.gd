class_name InventoryPanel
extends Control
## The bag, the worn gear, and a tooltip. ARPG_SPEC.md sections 4.5 and 4.8.
##
## Built from Control nodes on a CanvasLayer and laid out with containers rather
## than hardcoded pixel positions (section 4.8) — except the grid itself, which
## is drawn in _draw(). A grid bag is a picture of a rectangle packing, not a
## stack of boxes, and a GridContainer cannot express an item spanning 2x3 cells
## without one Control per cell fighting the container for ownership of it.
##
## Toggled by the `toggle_inventory` action. Section 4.8: everything goes
## through named actions, never hardcoded keycodes.
##
## Items are dragged as well as clicked. What a press means is decided by
## `ItemDrag`, which owns the whole press/move/release story and no `Node`; this
## file supplies the two grid origins and paints the result.

## A sound for main.gd to play. Panels do not own an AudioView; they say what
## happened and the scene that does decides how it sounds.
signal sound_requested(cue: StringName)

const PADDING: float = 14.0

const BG_COLOR := Color(0.07, 0.07, 0.09, 0.94)
const BORDER_COLOR := Color(0.42, 0.40, 0.48)
const SLOT_LABEL_COLOR := Color(0.62, 0.62, 0.70)
const HEADING_COLOR := Color(0.92, 0.92, 0.96)
const REFUSAL_COLOR := Color(0.95, 0.55, 0.45)

const TOOLTIP_WIDTH: float = 260.0

## The footprint a drop would land in, green when it fits and red when it does
## not. Drawn under the ghost so the answer is visible before the mouse button
## comes up rather than after.
const TARGET_OK := Color(0.45, 0.85, 0.50, 0.28)
const TARGET_BLOCKED := Color(0.95, 0.35, 0.30, 0.28)

var _hero: Hero = null
var _hovered: Item = null
var _tooltip_text: String = ""
var _drag := ItemDrag.new()

var _tooltip_label: Label = null
var _tooltip_panel: PanelContainer = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_tooltip()
	visibility_changed.connect(_on_visibility_changed)


## The tooltip is built here rather than authored into main.tscn, which is what
## makes the panel constructible on its own — `InventoryPanel.new()` in a
## headless test would otherwise fail on a missing `$Tooltip/Margin/Text`. Same
## reasoning as the hotbar's slots: a scene file that also describes this is a
## second source of truth for it.
##
## Style values match what main.tscn carried, including the reason for the panel
## style being set at all: `PanelContainer` in the fallback theme is transparent,
## so without it the dungeon shows straight through the tooltip.
func _build_tooltip() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.04, 0.06, 0.97)
	style.border_color = Color(0.50, 0.48, 0.56)
	style.set_border_width_all(1)

	_tooltip_panel = PanelContainer.new()
	_tooltip_panel.name = "Tooltip"
	_tooltip_panel.add_theme_stylebox_override("panel", style)
	_tooltip_panel.custom_minimum_size = Vector2(TOOLTIP_WIDTH, 0.0)
	# Purely a label on top of the grid: it must never eat a press meant for the
	# item underneath it.
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip_panel.visible = false
	add_child(_tooltip_panel)

	var margin := MarginContainer.new()
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_%s" % side, 8)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 6)
	_tooltip_panel.add_child(margin)

	_tooltip_label = Label.new()
	_tooltip_label.name = "Text"
	_tooltip_label.add_theme_font_size_override("font_size", 13)
	margin.add_child(_tooltip_label)


func bind(hero: Hero) -> void:
	_hero = hero
	queue_redraw()


func toggle() -> void:
	visible = not visible
	queue_redraw()


## Every way the panel can close funnels through here, including `visible` being
## set from outside: main.gd's Escape handler closes panels by assignment rather
## than by calling `toggle()`, so a reset hung off `toggle()` alone would be
## skipped by the most obvious way a player backs out of a drag.
func _on_visibility_changed() -> void:
	if visible:
		return
	_hovered = null
	if _tooltip_panel != null:
		_tooltip_panel.visible = false
	# Closing the bag mid-drag must put the item down, or reopening it finds a
	# drag still in progress with a button that came up long ago.
	_drag.cancel()
	_drag.clear_message()


## The other half of the drag's reset path. Alt-tabbing away sends the button-up
## to whatever took focus, so waiting for one is waiting forever.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _drag.is_dragging():
		_drag.cancel()
		queue_redraw()


func _process(_delta: float) -> void:
	if not visible or _hero == null:
		return
	if _drag.is_dragging():
		# The drag is fed by motion events, not from here — see _gui_input. All
		# this does is keep the tooltip out of the way of the ghost.
		if _hovered != null:
			_hovered = null
			_tooltip_panel.visible = false
		return
	_update_hover()


# --- geometry ----------------------------------------------------------------
#
# The cell arithmetic itself lives in ItemGridView, shared with the stash and
# the shop. One place computes where things are and both drawing and hit-testing
# read it — two copies is how a tooltip ends up describing the item next to the
# one under the cursor.

func _bag_origin() -> Vector2:
	return Vector2(PADDING, PADDING + 96.0)


func _equipment_origin() -> Vector2:
	var bag_width: float = ItemGridView.grid_size_px(_hero.inventory.width, 1).x
	return Vector2(PADDING + bag_width + 28.0, PADDING + 96.0)


# --- input -------------------------------------------------------------------

## Click an item in the bag to wear it, click a worn item to take it off, or
## drag either one to choose where it lands.
##
## _gui_input rather than _unhandled_input, so a click that lands on the panel
## is consumed here and never reaches main.gd's click-to-move — otherwise
## equipping something would also order the character to walk to whatever tile
## happens to be under the panel.
##
## The decision of what a press *means* is not made here. It cannot be: a press
## is either a click or the start of a drag, and which one is not known until
## the mouse next moves or comes back up.
func _gui_input(event: InputEvent) -> void:
	if _hero == null or not visible:
		return

	# Motion arrives here too, and this is the only place it should be read
	# from. Godot delivers every move to the control that took the press, in
	# that control's own coordinates. Polling `get_local_mouse_position()` from
	# `_process` instead — which is what this did first — mixes a second source
	# of position into a gesture whose whole meaning is *where* it started and
	# *where* it ended.
	var moved := event as InputEventMouseMotion
	if moved != null:
		var before: bool = _drag.is_dragging()
		_drag.motion(moved.position)
		if _drag.is_dragging():
			# The ghost follows the cursor, so the panel repaints while a drag
			# is live — but only while one is.
			accept_event()
			queue_redraw()
			if not before:
				_tooltip_panel.visible = false
		return

	var button := event as InputEventMouseButton
	if button == null:
		return
	# The event's own position, never `get_local_mouse_position()`. The pause
	# menu shipped that mistake in Phase 7 and it cost a panel whose rows all
	# silently declined the clicks that landed on them.
	var point: Vector2 = button.position

	if button.is_action_pressed("primary_action"):
		_drag.bind(_hero, _bag_origin(), _equipment_origin())
		if _drag.press(point):
			accept_event()
		return

	if button.is_action_released("primary_action"):
		var result: ItemDrag.Result = _drag.release(point)
		var cue: StringName = cue_for(result)
		if cue != &"":
			sound_requested.emit(cue)
		if result != ItemDrag.Result.NOTHING:
			accept_event()
			_refresh_after_change()
		else:
			queue_redraw()


## What a finished press-and-release sounds like. Static so the mapping is
## tested without a panel.
static func cue_for(result: ItemDrag.Result) -> StringName:
	match result:
		ItemDrag.Result.EQUIPPED, ItemDrag.Result.UNEQUIPPED, ItemDrag.Result.SOCKETED:
			return &"equip"
		ItemDrag.Result.MOVED, ItemDrag.Result.CLICKED:
			return &"item_place"
		ItemDrag.Result.REFUSED:
			return &"refuse"
	return &""


func _refresh_after_change() -> void:
	# The item under the cursor has almost certainly changed, so drop the cached
	# hover and let _process rebuild it against the new layout.
	_hovered = null
	_tooltip_panel.visible = false
	queue_redraw()


func _bag_item_under(point: Vector2) -> Item:
	return ItemGridView.item_under(_hero.inventory, _bag_origin(), point)


## Index of the worn position under `point`, or -1.
func _equipment_position_under(point: Vector2) -> int:
	return ItemGridView.equipment_position_under(_equipment_origin(), point)


func _update_hover() -> void:
	var mouse: Vector2 = get_local_mouse_position()
	var found: Item = _item_under(mouse)
	if found == _hovered:
		return
	_hovered = found
	if _hovered == null:
		_tooltip_panel.visible = false
	else:
		_tooltip_text = ItemTooltip.build(_hovered, _hero.equipment)
		_tooltip_label.text = _tooltip_text
		_tooltip_panel.visible = true
		_position_tooltip(mouse)
	queue_redraw()


func _position_tooltip(mouse: Vector2) -> void:
	# Nudged off the cursor, then kept inside the panel so it never runs off the
	# edge of the screen when hovering something on the right-hand column.
	var wanted: Vector2 = mouse + Vector2(18.0, 18.0)
	var panel_size: Vector2 = _tooltip_panel.size
	wanted.x = minf(wanted.x, size.x - panel_size.x - 4.0)
	wanted.y = minf(wanted.y, size.y - panel_size.y - 4.0)
	_tooltip_panel.position = wanted.max(Vector2(4.0, 4.0))


func _item_under(point: Vector2) -> Item:
	var in_bag: Item = _bag_item_under(point)
	if in_bag != null:
		return in_bag
	var position: int = _equipment_position_under(point)
	if position < 0:
		return null
	return _hero.equipment.get_item(position as Equipment.Position)


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	if _hero == null or not visible:
		return
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER_COLOR, false, 2.0)

	if font != null:
		draw_string(font, Vector2(PADDING, PADDING + 20.0), "Inventory",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, HEADING_COLOR)
		draw_string(font, Vector2(PADDING, PADDING + 48.0),
			"%d gold      %d/%d cells free" % [
				_hero.gold, _hero.inventory.free_cells(), _hero.inventory.cell_count()],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, SLOT_LABEL_COLOR)
		draw_string(font, Vector2(PADDING, PADDING + 74.0),
			"[I] close     click to wear or remove     drag to rearrange",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SLOT_LABEL_COLOR)
		if _drag.message() != "":
			draw_string(font, Vector2(PADDING, size.y - PADDING),
				_drag.message(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, REFUSAL_COLOR)

	_draw_bag(font)
	_draw_equipment(font)
	_draw_drag(font)


func _draw_bag(font: Font) -> void:
	ItemGridView.draw_bag(self, font, _hero.inventory, _bag_origin(), _hovered, _drag.held_item())


func _draw_equipment(font: Font) -> void:
	var origin: Vector2 = _equipment_origin()
	if font != null:
		draw_string(font, origin + Vector2(0.0, -10.0), "Equipped",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HEADING_COLOR)

	for slot: int in range(Equipment.POSITION_COUNT):
		var position: Equipment.Position = slot as Equipment.Position
		var rect: Rect2 = ItemGridView.cell_rect(
			origin, ItemGridView.equipment_cell(position), Vector2i(1, 1))
		draw_rect(rect, ItemGridView.CELL_COLOR)
		draw_rect(rect, ItemGridView.CELL_EDGE, false, 1.0)

		var item: Item = _hero.equipment.get_item(position)
		if item == null or item == _drag.held_item():
			if font != null:
				# Three letters of the slot name, so an empty loadout still says
				# what goes where.
				draw_string(font, rect.position + Vector2(4.0, rect.size.y - 11.0),
					Equipment.position_name(position).substr(0, 3),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, SLOT_LABEL_COLOR)
			continue
		ItemGridView.draw_item(self, font, rect, item, _hovered == item)


## The footprint the drop would take, then the item itself under the cursor.
##
## The footprint is drawn even when it does not fit — in red — because the
## refusal is the thing worth showing. A highlight that simply vanishes over a
## bad cell tells the player nothing about *where* the item was going.
func _draw_drag(font: Font) -> void:
	var held: Item = _drag.held_item()
	if held == null:
		return
	var footprint: Vector2i = held.grid_size()

	if _drag.over_bag():
		var target: Rect2 = ItemGridView.cell_rect(
			_bag_origin(), _drag.target_origin(), footprint)
		draw_rect(target, TARGET_OK if _drag.target_fits() else TARGET_BLOCKED)

	# Offset by the grabbed cell, so the item keeps the grip it was picked up
	# with instead of snapping its corner to the cursor.
	var stride: float = ItemGridView.CELL + ItemGridView.CELL_GAP
	var ghost := Rect2(
		_drag.cursor() - Vector2(_drag.grab_offset()) * stride
			- Vector2(ItemGridView.CELL, ItemGridView.CELL) * 0.5,
		ItemGridView.grid_size_px(footprint.x, footprint.y))
	ItemGridView.draw_item(self, font, ghost, held, true)
