class_name Equipment
extends RefCounted
## What the character is wearing. ARPG_SPEC.md section 4.5's ten positions.
##
## Ten *positions* for nine *slot kinds*: section 4.5 gives the character two
## ring slots, and both take the same kind of ring. ItemSlot.Slot says what an
## item is; Position says where it is worn.

enum Position {
	HEAD,
	CHEST,
	HANDS,
	FEET,
	BELT,
	RING_LEFT,
	RING_RIGHT,
	AMULET,
	MAIN_HAND,
	OFF_HAND,
}

const POSITION_COUNT: int = 10

var _worn: Array[Item] = []


func _init() -> void:
	_worn.resize(POSITION_COUNT)


static func position_name(position: Position) -> String:
	match position:
		Position.HEAD: return "Head"
		Position.CHEST: return "Chest"
		Position.HANDS: return "Hands"
		Position.FEET: return "Feet"
		Position.BELT: return "Belt"
		Position.RING_LEFT: return "Left Ring"
		Position.RING_RIGHT: return "Right Ring"
		Position.AMULET: return "Amulet"
		Position.MAIN_HAND: return "Main Hand"
		Position.OFF_HAND: return "Off Hand"
	return "Unknown"


## The item slot a position accepts.
static func slot_for(position: Position) -> ItemSlot.Slot:
	match position:
		Position.HEAD: return ItemSlot.Slot.HEAD
		Position.CHEST: return ItemSlot.Slot.CHEST
		Position.HANDS: return ItemSlot.Slot.HANDS
		Position.FEET: return ItemSlot.Slot.FEET
		Position.BELT: return ItemSlot.Slot.BELT
		Position.RING_LEFT, Position.RING_RIGHT: return ItemSlot.Slot.RING
		Position.AMULET: return ItemSlot.Slot.AMULET
		Position.MAIN_HAND: return ItemSlot.Slot.MAIN_HAND
		Position.OFF_HAND: return ItemSlot.Slot.OFF_HAND
	return ItemSlot.Slot.CHEST


## Positions that accept `item`, in preference order. Rings return both, left
## first, which is what lets equip() fill an empty finger before displacing a
## ring the player is already wearing.
static func positions_for(item: Item) -> Array[Position]:
	var out: Array[Position] = []
	for i: int in range(POSITION_COUNT):
		var position: Position = i as Position
		if slot_for(position) == item.slot():
			out.append(position)
	return out


func get_item(position: Position) -> Item:
	return _worn[position]


func is_occupied(position: Position) -> bool:
	return _worn[position] != null


func worn_items() -> Array[Item]:
	var out: Array[Item] = []
	for item: Item in _worn:
		if item != null:
			out.append(item)
	return out


## Puts `item` on, returning whatever came off. Refuses an item whose slot does
## not match and returns it straight back, so a caller that puts the return
## value in the bag never loses anything.
func equip_at(item: Item, position: Position) -> Item:
	if item == null:
		return null
	if item.slot() != slot_for(position):
		return item
	var displaced: Item = _worn[position]
	_worn[position] = item
	return displaced


## Puts `item` in the first position that accepts it, preferring an empty one.
## Returns the displaced item, or null.
func equip(item: Item) -> Item:
	if item == null:
		return null
	var candidates: Array[Position] = positions_for(item)
	if candidates.is_empty():
		return item
	for position: Position in candidates:
		if not is_occupied(position):
			return equip_at(item, position)
	return equip_at(item, candidates[0])


func unequip(position: Position) -> Item:
	var removed: Item = _worn[position]
	_worn[position] = null
	return removed


## Everything worn, summed. This is what the character's stats are built from.
func total_mods() -> StatMods:
	var out := StatMods.new()
	for item: Item in _worn:
		if item != null:
			out.merge(item.mods())
	return out


## The equipped weapon, or null when fighting bare-handed.
func main_hand_weapon() -> Item:
	var item: Item = _worn[Position.MAIN_HAND]
	if item != null and item.is_weapon():
		return item
	return null


func total_value() -> int:
	var total: int = 0
	for item: Item in _worn:
		if item != null:
			total += item.value()
	return total
