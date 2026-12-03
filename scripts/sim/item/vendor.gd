class_name Vendor
extends RefCounted
## The town vendor. ARPG_SPEC.md section 4.5: "a town vendor that buys, sells,
## and offers a rotating random stock".
##
## Stock rotates on a schedule rather than on every visit. Restocking each time
## the player walks up makes the shop a slot machine — you re-roll until the
## item you want appears, and nothing on the shelf ever mattered.

## How many items the vendor keeps on the shelf.
const STOCK_SIZE: int = 8

## Stock rotates every this many descents. Tied to descents rather than to
## wall-clock time so it cannot be farmed by standing still, and so a save that
## is reloaded does not get a free reroll.
const DESCENTS_PER_ROTATION: int = 3

## The vendor pays this fraction of an item's value, and charges this multiple.
## The spread is what makes selling junk worthwhile without making the shop a
## place to launder gold.
const BUY_FRACTION: float = 0.35
const SELL_MULTIPLIER: float = 1.6

## Item level of the stock, relative to the deepest floor reached. Slightly
## behind, so the shop is a floor for a character who has fallen behind rather
## than a way to skip ahead of the dungeon.
const STOCK_LEVEL_OFFSET: int = -1

var stock: Array[Item] = []

## The rotation the current stock was rolled for, so restocking is idempotent.
var stocked_rotation: int = -1


## Price of one healing draught (2026-11-16): a few kills' gold on the first
## floors, so the belt is refilled between descents rather than hoarded.
const POTION_PRICE: int = 25


## Sells one draught to `hero`. Returns "" on success, or why not.
func sell_potion(hero: Hero) -> String:
	if hero.potions >= Hero.POTIONS_MAX:
		return "the belt is full"
	if hero.gold < POTION_PRICE:
		return "needs %d gold" % POTION_PRICE
	hero.add_gold(-POTION_PRICE)
	var _taken: int = hero.add_potions(1)
	return ""


## What the vendor pays for `item`.
static func buy_price(item: Item) -> int:
	return maxi(1, roundi(float(item.value()) * BUY_FRACTION))


## What the vendor charges for `item`.
static func sell_price(item: Item) -> int:
	return maxi(1, roundi(float(item.value()) * SELL_MULTIPLIER))


static func rotation_for(descents: int) -> int:
	@warning_ignore("integer_division")
	var rotation: int = descents / DESCENTS_PER_ROTATION
	return rotation


## Rolls a fresh shelf if the rotation has moved on. Returns true if it changed.
##
## The RNG is derived from the world seed and the rotation number, not drawn
## from the world's stream, so what is on the shelf does not depend on how much
## fighting happened on the way back to town.
func restock(world_seed: int, descents: int, deepest_depth: int,
		bases: ItemBaseTable, affixes: AffixTable) -> bool:
	var rotation: int = rotation_for(descents)
	if rotation == stocked_rotation:
		return false
	stocked_rotation = rotation

	var rng := Rng.new((world_seed ^ (rotation * 0x27D4EB2F)) & 0xFFFFFFFF)
	var item_level: int = maxi(1, deepest_depth + STOCK_LEVEL_OFFSET)
	stock = []
	for _i: int in range(STOCK_SIZE):
		var item: Item = LootGen.roll_item(bases, affixes, item_level, rng, 2.0)
		if item != null:
			stock.append(item)
	return true


## Sells `index` from the shelf to `hero`. Returns "" on success, or why not.
func sell_to(hero: Hero, index: int) -> String:
	if index < 0 or index >= stock.size():
		return "nothing there"
	var item: Item = stock[index]
	var price: int = sell_price(item)
	if hero.gold < price:
		return "needs %d gold" % price
	if not hero.inventory.can_add(item):
		return "no room in the bag"
	hero.add_gold(-price)
	var _added: bool = hero.inventory.add(item)
	stock.remove_at(index)
	return ""


## Buys `item` from the hero's bag. Returns "" on success, or why not.
##
## The item is not added to the shelf. A vendor that resells what you sold it
## turns a full bag into a storage box, which is what the stash is for.
func buy_from(hero: Hero, item: Item) -> String:
	if item == null or not hero.inventory.has(item):
		return "not in the bag"
	var price: int = buy_price(item)
	var _removed: bool = hero.inventory.remove(item)
	hero.add_gold(price)
	return ""
