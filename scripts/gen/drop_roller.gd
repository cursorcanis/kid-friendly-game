class_name DropRoller
extends RefCounted
## What a monster leaves behind. ARPG_SPEC.md sections 4.5 and 4.6.
##
## Kept separate from LootGen: LootGen answers "what does an item look like",
## this answers "does anything drop at all, and how much gold". A rare monster's
## boosted loot roll (section 4.6) is applied here, as `loot_bonus`, so the item
## roller does not need to know monsters exist.

## Chance an ordinary monster drops an item at all. Low on purpose — a drop
## every kill turns the bag into a chore and makes every drop worthless.
const ITEM_CHANCE: float = 0.18

## Chance of a gold pile, rolled independently of the item.
const GOLD_CHANCE: float = 0.45

const GOLD_BASE_MIN: int = 3
const GOLD_BASE_MAX: int = 11

## Extra gold per area level.
const GOLD_PER_LEVEL: float = 2.4

## Chance of a healing draught (2026-11-16), scaled by the monster's luck. It
## reads the gold roll's *miss* -- the slice just past GOLD_CHANCE -- instead of
## drawing a third number, so adding draughts left every seed's stream, and so
## every floor and every drop after it, exactly as it was.
const POTION_CHANCE: float = 0.07


## Everything `monster` drops, as ground items on its tile.
##
## Both rolls are always drawn, even when the first one already decided nothing
## drops. Same reasoning as the crit roll in Damage.resolve(): a conditional
## draw makes the RNG stream depend on outcomes, and two runs of one seed would
## diverge the moment a monster's luck changed.
static func roll_drops(
	monster: Monster,
	bases: ItemBaseTable,
	affixes: AffixTable,
	rng: Rng,
	tick: int
) -> Array[GroundItem]:
	var out: Array[GroundItem] = []
	var luck: float = maxf(monster.loot_bonus, 0.0)

	var item_roll: float = rng.next_float()
	var gold_roll: float = rng.next_float()
	var gold_amount: int = rng.next_range_i(GOLD_BASE_MIN, GOLD_BASE_MAX)

	if item_roll < ITEM_CHANCE * luck:
		var item: Item = LootGen.roll_item(bases, affixes, monster.area_level, rng, luck)
		if item != null:
			out.append(GroundItem.of_item(item, monster.tile(), tick))

	var potion_window: float = minf(POTION_CHANCE * luck, 1.0 - GOLD_CHANCE)
	if gold_roll >= GOLD_CHANCE and gold_roll < GOLD_CHANCE + potion_window:
		out.append(GroundItem.of_potion(monster.tile(), tick))

	if gold_roll < GOLD_CHANCE:
		var scaled: int = gold_amount + roundi(GOLD_PER_LEVEL * float(monster.area_level - 1))
		out.append(GroundItem.of_gold(maxi(1, roundi(float(scaled) * luck)), monster.tile(), tick))

	return out
