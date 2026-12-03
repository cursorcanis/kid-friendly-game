class_name ItemDrag
extends RefCounted
## Picking an item up with the mouse and putting it down somewhere else, for the
## inventory panel. ARPG_SPEC.md section 4.5's grid bag.
##
## **Why the bag gets a drag when the stash deliberately does not.** StashPanel
## argues against dragging, and that argument still stands: moving an item
## *between* two containers only ever needs a destination container, and
## `Inventory.add` already picks a cell better than a human aiming at one. Every
## piece of drag machinery there exists to let the player answer a question
## nobody asked.
##
## Rearranging *within* one bag is the opposite case. The destination cell is
## the entire point — it is the only thing that changes — and there is no click
## that can express it. `Inventory.move()` has existed since Phase 4 with no
## caller for exactly this reason: nothing in the UI could say where.
##
## No `Node` here, and no reference to the panel. This holds the whole behaviour
## — what a press grabbed, what a release does with it — so `test_inventory.gd`
## drives it against a real `Hero` with no scene tree, and the panel is left
## with geometry and drawing. The two hit-tests it needs come from
## `ItemGridView`, which is where the panel's drawing gets them too.

## How far the cursor must travel before a press counts as a drag.
##
## Without a threshold there is no click any more: a press-release with one
## pixel of hand tremor between them lands as a drop onto the cell the item is
## already in, and clicking a helmet to wear it silently stops working.
const THRESHOLD: float = 6.0

## Where the item being dragged came from.
enum Source { NONE, BAG, EQUIPMENT }

## What a release did. The panel redraws on anything but NOTHING, and shows
## `message()` on REFUSED.
enum Result { NOTHING, CLICKED, MOVED, EQUIPPED, SOCKETED, UNEQUIPPED, REFUSED }

var _hero: Hero = null
var _bag_origin: Vector2 = Vector2.ZERO
var _equipment_origin: Vector2 = Vector2.ZERO

var _source: Source = Source.NONE
var _item: Item = null
## Which position the item was worn in, for a drag out of the equipment column.
var _from_slot: int = -1
## Which cell *of the item* the press landed on. A 2x3 axe grabbed by its bottom
## corner must land with that corner under the cursor, not its top-left one —
## without this the item jumps up and left by its own size on every drop, which
## is both wrong and the reason it keeps refusing near the top edge.
var _grab_offset: Vector2i = Vector2i.ZERO
var _press_point: Vector2 = Vector2.ZERO
var _point: Vector2 = Vector2.ZERO
var _dragging: bool = false
var _message: String = ""


func bind(hero: Hero, bag_origin: Vector2, equipment_origin: Vector2) -> void:
	_hero = hero
	_bag_origin = bag_origin
	_equipment_origin = equipment_origin


# --- what the mouse is doing --------------------------------------------------

## Remembers what a press landed on. Returns true when it landed on an item, so
## the panel knows to consume the event rather than letting it fall through as a
## move order.
##
## Nothing is picked up or changed here. Which of the two things a press means —
## a click that equips, or the start of a drag — is not knowable until the mouse
## either moves or comes back up.
func press(point: Vector2) -> bool:
	cancel()
	if _hero == null:
		return false
	_press_point = point
	_point = point

	var in_bag: Item = ItemGridView.item_under(_hero.inventory, _bag_origin, point)
	if in_bag != null:
		_source = Source.BAG
		_item = in_bag
		_grab_offset = ItemGridView.cell_under(_bag_origin, point) \
			- _hero.inventory.position_of(in_bag)
		return true

	var slot: int = ItemGridView.equipment_position_under(_equipment_origin, point)
	if slot >= 0 and _hero.equipment.get_item(slot as Equipment.Position) != null:
		_source = Source.EQUIPMENT
		_item = _hero.equipment.get_item(slot as Equipment.Position)
		_from_slot = slot
		# Worn items sit in a single cell whatever their bag footprint, so the
		# grab is always on their top-left corner.
		_grab_offset = Vector2i.ZERO
		return true
	return false


func motion(point: Vector2) -> void:
	if _source == Source.NONE:
		return
	_point = point
	if not _dragging and _press_point.distance_to(point) >= THRESHOLD:
		_dragging = true
		_message = ""


## Resolves the press: a click action if the mouse never moved, otherwise a drop
## at `point`. Either way the drag ends — there is no path out of this that
## leaves an item held.
func release(point: Vector2) -> Result:
	if _source == Source.NONE or _hero == null:
		return Result.NOTHING
	var source: Source = _source
	var item: Item = _item
	var slot: int = _from_slot
	var offset: Vector2i = _grab_offset
	var was_dragging: bool = _dragging
	cancel()

	if not was_dragging:
		return _click(source, item, slot)
	return _drop(source, item, slot, offset, point)


## Puts the drag down without resolving it. The panel calls this when it closes
## and when the window loses focus.
##
## Phase 1 lost an afternoon to a mouse latch whose only exit was a matching
## button-up, which a focus change hands to whatever took focus instead — so
## every piece of state derived from input in this project gets an explicit
## reset path, and this is that path.
func cancel() -> void:
	_source = Source.NONE
	_item = null
	_from_slot = -1
	_grab_offset = Vector2i.ZERO
	_dragging = false


# --- resolution ---------------------------------------------------------------

## A press and release in the same place: the behaviour the panel has had since
## Phase 4. Wear what was clicked in the bag, take off what was clicked in the
## equipment column.
func _click(source: Source, item: Item, slot: int) -> Result:
	if source == Source.BAG:
		# A gem cannot be worn, so clicking one sets it into the first equipped
		# item with a free socket instead (ARPG_SPEC.md section 4.5).
		if item.is_gem():
			return _report(_hero.socket_gem(item), Result.SOCKETED,
				"nothing worn has a socket free")
		return _report(_hero.equip_from_inventory(item), Result.EQUIPPED,
			"no room in the bag for what that would take off")

	# Gems come out before the item does. Unequipping a socketed piece straight
	# to the bag would take its gems with it and leave no way to get them back,
	# since socketing only ever reads from the bag.
	if not item.socketed.is_empty():
		return _report(_hero.unsocket_gems(item), Result.CLICKED,
			"no room in the bag for its gems")
	return _report(_hero.unequip_to_inventory(slot as Equipment.Position),
		Result.UNEQUIPPED, "no room in the bag")


func _drop(source: Source, item: Item, slot: int, offset: Vector2i, point: Vector2) -> Result:
	var onto_slot: int = ItemGridView.equipment_position_under(_equipment_origin, point)
	if onto_slot >= 0:
		return _drop_on_equipment(source, item, slot, onto_slot)

	var cell: Vector2i = ItemGridView.cell_under(_bag_origin, point)
	if not _over_bag(cell):
		# Dropped on the panel's chrome or off it entirely. Treated as "put it
		# back", not as an error: a cancelled drag is a thing players do on
		# purpose, and a refusal message for it would be noise.
		return Result.NOTHING

	var origin: Vector2i = cell - offset
	if source == Source.BAG:
		return _report(_hero.inventory.move(item, origin), Result.MOVED,
			"it does not fit there")
	return _report(_hero.unequip_to_cell(slot as Equipment.Position, origin),
		Result.UNEQUIPPED, "it does not fit there")


func _drop_on_equipment(source: Source, item: Item, slot: int, onto_slot: int) -> Result:
	if source == Source.EQUIPMENT:
		# Worn to worn. Nothing to do even between the two ring fingers: which
		# hand a ring is on has no effect on anything, so shuffling them is a
		# rearrangement the simulation cannot represent and the player cannot
		# see. Silently put it back rather than refuse something that looks
		# like it ought to work.
		return Result.NOTHING
	if item.is_gem():
		return _report(_hero.socket_gem(item), Result.SOCKETED,
			"nothing worn has a socket free")
	# The dropped-on position, not the first one free: this is the only way to
	# replace the *right* ring while both fingers are full.
	return _report(_hero.equip_from_inventory_at(item, onto_slot as Equipment.Position),
		Result.EQUIPPED, "that does not go there")


## Turns a sim call's true/false into a Result, keeping the reason for a refusal
## so the panel can say it. A click that silently does nothing reads as a broken
## panel — the stash panel learned this in Phase 7 and this one had the same
## hole, since every equip and unequip here discarded its return value.
func _report(succeeded: bool, on_success: Result, refusal: String) -> Result:
	if succeeded:
		_message = ""
		return on_success
	_message = refusal
	return Result.REFUSED


func _over_bag(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 \
		and cell.x < _hero.inventory.width and cell.y < _hero.inventory.height


# --- what the panel draws -----------------------------------------------------

func is_dragging() -> bool:
	return _dragging


## The item being dragged, or null. Non-null only while `is_dragging()`.
func held_item() -> Item:
	return _item if _dragging else null


func cursor() -> Vector2:
	return _point


func grab_offset() -> Vector2i:
	return _grab_offset


func message() -> String:
	return _message


func clear_message() -> void:
	_message = ""


## Where the dragged item would land if released now, in bag cells. Meaningless
## unless `over_bag()`.
func target_origin() -> Vector2i:
	return ItemGridView.cell_under(_bag_origin, _point) - _grab_offset


func over_bag() -> bool:
	if not _dragging or _hero == null:
		return false
	return _over_bag(ItemGridView.cell_under(_bag_origin, _point))


## True when releasing now would actually place the item, so the panel can paint
## the target footprint green rather than red. The bag is asked directly, using
## the same `fits` the drop will use — a second opinion computed here is how a
## highlight ends up promising a placement that is then refused.
func target_fits() -> bool:
	if not over_bag():
		return false
	var origin: Vector2i = target_origin()
	if _source == Source.EQUIPMENT:
		return _hero.inventory.fits(_item, origin)
	return _hero.inventory.fits(_item, origin, _hero.inventory.items.find(_item))
