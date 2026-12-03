class_name GroundItem
extends RefCounted
## A drop lying on the floor: an item, a pile of gold, or a healing draught.
##
## One type for both rather than two parallel lists, because everything the
## world does with a drop — draw it, test whether the player is standing on it,
## pick it up, clear it on descent — is the same either way, and two lists
## means two chances to forget one.

var tile: Vector2i

## Null for a gold pile.
var item: Item = null

## Zero for an item drop.
var gold: int = 0

## Draughts in this drop; zero unless it is one. (2026-11-16)
var potions: int = 0

## Tick it landed. The view fades a label in from this, and Phase 7's loot
## filter will want it.
var dropped_tick: int = 0


static func of_item(dropped: Item, at: Vector2i, tick: int) -> GroundItem:
	var drop := GroundItem.new()
	drop.item = dropped
	drop.tile = at
	drop.dropped_tick = tick
	return drop


static func of_gold(amount: int, at: Vector2i, tick: int) -> GroundItem:
	var drop := GroundItem.new()
	drop.gold = maxi(amount, 1)
	drop.tile = at
	drop.dropped_tick = tick
	return drop


static func of_potion(at: Vector2i, tick: int) -> GroundItem:
	var drop := GroundItem.new()
	drop.potions = 1
	drop.tile = at
	drop.dropped_tick = tick
	return drop


func is_gold() -> bool:
	return item == null and potions == 0


func is_potion() -> bool:
	return potions > 0


func label() -> String:
	if is_potion():
		return "Healing draught"
	if is_gold():
		return "%d gold" % gold
	return item.display_name()


## Rarity of the item, or COMMON for gold. The view colours the drop label by
## this, which is most of what makes loot readable on the floor.
func rarity() -> Item.Rarity:
	if item == null:
		return Item.Rarity.COMMON
	return item.rarity
