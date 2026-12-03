class_name VendorPanel
extends Control
## The town vendor's shop. ARPG_SPEC.md section 4.5: buys, sells, and offers a
## rotating random stock.
##
## The shelf is a list of rows rather than a grid, because the price is the
## thing being compared and a price does not fit inside a 34-pixel cell. The
## bag stays a grid, so what the player is selling looks the same here as it
## does in the bag.
##
## Every rule lives in `Vendor`; this panel only calls `sell_to` / `buy_from`
## and prints the string they hand back. A UI that re-checked affordability
## itself would eventually disagree with the simulation about what is legal.

## A sound for main.gd to play. Panels do not own an AudioView; they say what
## happened and the scene that does decides how it sounds.
signal sound_requested(cue: StringName)

const PADDING: float = 14.0
const HEADER: float = 96.0
const COLUMN_GAP: float = 30.0
const ROW_HEIGHT: float = 30.0
const SHELF_WIDTH: float = 320.0

const BG_COLOR := Color(0.07, 0.07, 0.09, 0.94)
const BORDER_COLOR := Color(0.42, 0.40, 0.48)
const HEADING_COLOR := Color(0.92, 0.92, 0.96)
const SUBTLE_COLOR := Color(0.62, 0.62, 0.70)
const GOLD_COLOR := Color(0.98, 0.82, 0.35)
const REFUSED_COLOR := Color(0.95, 0.55, 0.45)
const ROW_COLOR := Color(0.14, 0.14, 0.18)
const ROW_HOVER := Color(0.21, 0.21, 0.27)
const UNAFFORDABLE := Color(0.45, 0.45, 0.50)

const TOOLTIP_BG := Color(0.04, 0.04, 0.06, 0.97)
const TOOLTIP_EDGE := Color(0.50, 0.48, 0.56)
const TOOLTIP_WIDTH: float = 260.0

var _hero: Hero = null
var _vendor: Vendor = null

var _hovered: Item = null
var _hovered_row: int = -1
var _tooltip: String = ""
## Last refusal from the vendor, verbatim. Cleared by the next trade that works.
var _message: String = ""


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP


func bind(hero: Hero, vendor: Vendor) -> void:
	_hero = hero
	_vendor = vendor
	queue_redraw()


func open() -> void:
	visible = true
	_message = ""
	queue_redraw()


func close() -> void:
	visible = false
	_hovered = null
	_hovered_row = -1
	queue_redraw()


func toggle() -> void:
	if visible:
		close()
	else:
		open()


func _process(_delta: float) -> void:
	if not visible or _hero == null or _vendor == null:
		return
	var point: Vector2 = get_local_mouse_position()
	var row: int = _row_under(point)
	var found: Item = ItemGridView.item_under(_hero.inventory, _bag_origin(), point)
	if found == null and row >= 0:
		found = _vendor.stock[row]
	if found == _hovered and row == _hovered_row:
		return
	_hovered = found
	_hovered_row = row
	_tooltip = "" if found == null else ItemTooltip.build(found, _hero.equipment)
	queue_redraw()


# --- geometry ----------------------------------------------------------------

func _shelf_origin() -> Vector2:
	return Vector2(PADDING, PADDING + HEADER)


func _bag_origin() -> Vector2:
	return Vector2(PADDING + SHELF_WIDTH + COLUMN_GAP, PADDING + HEADER)


func _row_rect(index: int) -> Rect2:
	return Rect2(_shelf_origin() + Vector2(0.0, float(index) * (ROW_HEIGHT + 2.0)),
		Vector2(SHELF_WIDTH, ROW_HEIGHT))


## The healing-draught row: below the last shelf slot, so the shelf rows keep
## the places tests and players already know.
func _potion_rect() -> Rect2:
	var rect: Rect2 = _row_rect(Vendor.STOCK_SIZE)
	rect.position.y += 10.0
	return rect


## Index of the shelf row under `point`, or -1.
func _row_under(point: Vector2) -> int:
	for i: int in range(_vendor.stock.size()):
		if _row_rect(i).has_point(point):
			return i
	return -1


# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if _hero == null or _vendor == null or not visible:
		return
	if not (event is InputEventMouseButton):
		return
	var button := event as InputEventMouseButton
	if not button.is_action_pressed("primary_action"):
		return

	# The event's own position, never `get_local_mouse_position()` — see the note
	# in `StashPanel._gui_input`. Hovering (`_process`) polls the live cursor and
	# is right to; a click has a position of its own and must use it.
	var point: Vector2 = button.position
	if _potion_rect().has_point(point):
		_message = _vendor.sell_potion(_hero)
		sound_requested.emit(&"coins" if _message == "" else &"refuse")
		if _message == "":
			_message = "a draught for the belt (%d of %d)" % [_hero.potions, Hero.POTIONS_MAX]
		_after_trade()
		accept_event()
		return

	var row: int = _row_under(point)
	if row >= 0:
		_message = _vendor.sell_to(_hero, row)
		sound_requested.emit(&"coins" if _message == "" else &"refuse")
		_after_trade()
		accept_event()
		return

	var mine: Item = ItemGridView.item_under(_hero.inventory, _bag_origin(), point)
	if mine != null:
		# Worn gear is not in the bag, so there is no way to accidentally sell
		# the weapon being held — it has to be taken off first, in the bag panel.
		var paid: int = Vendor.buy_price(mine)
		_message = _vendor.buy_from(_hero, mine)
		sound_requested.emit(&"coins" if _message == "" else &"refuse")
		if _message == "":
			_message = "sold for %d gold" % paid
		_after_trade()
		accept_event()


func _after_trade() -> void:
	# Whatever was under the cursor has almost certainly moved, so drop the
	# cached hover and let _process rebuild it against the new layout.
	_hovered = null
	_hovered_row = -1
	queue_redraw()


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	if _hero == null or _vendor == null or not visible:
		return
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), BG_COLOR)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER_COLOR, false, 2.0)

	if font != null:
		draw_string(font, Vector2(PADDING, PADDING + 20.0), "Trader",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 20, HEADING_COLOR)
		draw_string(font, Vector2(PADDING, PADDING + 46.0),
			"click the shelf to buy, click your bag to sell",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SUBTLE_COLOR)
		draw_string(font, Vector2(PADDING, PADDING + 68.0),
			"%d gold" % _hero.gold, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, GOLD_COLOR)
		if _message != "":
			draw_string(font, Vector2(PADDING + 110.0, PADDING + 68.0), _message,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
				SUBTLE_COLOR if _message.begins_with("sold") or _message.begins_with("a draught")
					else REFUSED_COLOR)

	_draw_shelf(font)
	_draw_potion_row(font)
	_draw_bag(font)
	_draw_tooltip(font)


func _draw_shelf(font: Font) -> void:
	if font != null:
		draw_string(font, _shelf_origin() + Vector2(0.0, -10.0), "For sale",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HEADING_COLOR)
	if _vendor.stock.is_empty() and font != null:
		draw_string(font, _shelf_origin() + Vector2(0.0, 20.0),
			"sold out — the shelf restocks every %d descents" % Vendor.DESCENTS_PER_ROTATION,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SUBTLE_COLOR)
		return

	for i: int in range(_vendor.stock.size()):
		var item: Item = _vendor.stock[i]
		var rect: Rect2 = _row_rect(i)
		draw_rect(rect, ROW_HOVER if i == _hovered_row else ROW_COLOR)
		if font == null:
			continue
		var price: int = Vendor.sell_price(item)
		var affordable: bool = _hero.gold >= price
		var name_colour: Color = ItemGridView.RARITY_COLORS[item.rarity]
		draw_string(font, rect.position + Vector2(8.0, 20.0), item.display_name(),
			HORIZONTAL_ALIGNMENT_LEFT, SHELF_WIDTH - 76.0, 13,
			name_colour if affordable else UNAFFORDABLE)
		draw_string(font, rect.position + Vector2(SHELF_WIDTH - 68.0, 20.0),
			"%d g" % price, HORIZONTAL_ALIGNMENT_RIGHT, 60.0, 13,
			GOLD_COLOR if affordable else UNAFFORDABLE)


func _draw_potion_row(font: Font) -> void:
	var rect: Rect2 = _potion_rect()
	var hovered: bool = rect.has_point(get_local_mouse_position())
	draw_rect(rect, ROW_HOVER if hovered else ROW_COLOR)
	var full: bool = _hero.potions >= Hero.POTIONS_MAX
	var affordable: bool = _hero.gold >= Vendor.POTION_PRICE and not full
	PotionView.draw_flask(self, rect.position + Vector2(16.0, ROW_HEIGHT * 0.5 + 1.0), 9.0, 1.0)
	if font == null:
		return
	draw_string(font, rect.position + Vector2(32.0, 20.0),
		"Healing draught   belt %d / %d" % [_hero.potions, Hero.POTIONS_MAX],
		HORIZONTAL_ALIGNMENT_LEFT, SHELF_WIDTH - 100.0, 13,
		PotionView.RED_BRIGHT if affordable else UNAFFORDABLE)
	draw_string(font, rect.position + Vector2(SHELF_WIDTH - 68.0, 20.0),
		"full" if full else "%d g" % Vendor.POTION_PRICE, HORIZONTAL_ALIGNMENT_RIGHT, 60.0, 13,
		GOLD_COLOR if affordable else UNAFFORDABLE)


func _draw_bag(font: Font) -> void:
	var origin: Vector2 = _bag_origin()
	if font != null:
		draw_string(font, origin + Vector2(0.0, -10.0),
			"Your bag      pays %d%% of value" % roundi(Vendor.BUY_FRACTION * 100.0),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HEADING_COLOR)
	ItemGridView.draw_bag(self, font, _hero.inventory, origin, _hovered)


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
