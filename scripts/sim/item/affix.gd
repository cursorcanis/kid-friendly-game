class_name Affix
extends Resource
## One rollable modifier. ARPG_SPEC.md section 4.5 specifies exactly this shape:
## an id, the stat it modifies, a tier, an allowed item-type list, a level
## requirement, and a roll range.
##
## A Resource with @exported fields, per section 3, so the affix pool is data
## under resources/ rather than a table buried in generation code.
##
## Affixes are immutable templates. What an item stores is an AffixRoll — this
## plus the value that came out of the range — so two items rolling the same
## affix do not share a value.

enum Kind {
	PREFIX,
	SUFFIX,
}

@export var id: StringName = &""

## Which group of same-purpose affixes this belongs to, e.g. every tier of
## "flat armour" shares the family &"armour".
##
## Two jobs. Generation refuses to roll two affixes from one family onto the
## same item, so nothing comes out carrying "Sturdy +8 Armour" and "Adamant +44
## Armour" as separate lines. And because every member of a family must declare
## the same stat, a mistyped stat index in a hand-written .tres shows up as a
## family disagreeing with itself — which test_loot.gd checks, since the stat is
## a raw integer in the data file and a wrong one is otherwise invisible.
@export var family: StringName = &""

## Fragment used to build the item's name: prefixes go in front of the base
## name, suffixes after it. "Jagged" + "War Axe" + "of the Bear".
@export var name_fragment: String = ""

@export var kind: Kind = Kind.PREFIX
@export var stat: StatKey.Key = StatKey.Key.MAX_LIFE

## Higher tiers roll bigger numbers and require a higher item level. Tier 1 is
## the weakest, so a tier's number reads the same way as its level requirement.
@export var tier: int = 1

## Minimum item level that may roll this. Section 4.5: affix tiers gate on item
## level, which is what makes deep floors worth farming.
@export var item_level_requirement: int = 1

## Slots this affix may appear on, as ItemSlot.Category values. Empty means any.
## Stored as ints because Godot cannot export a typed array of a foreign enum.
@export var allowed_categories: Array[int] = []

@export var roll_min: float = 1.0
@export var roll_max: float = 1.0

## Selection weight within the filtered pool. Higher is more common.
@export var weight: int = 100

## Legendary "fixed special modifier" (section 4.5). These are excluded from the
## ordinary pool entirely and only ever reached by a legendary roll, which takes
## exactly one of them and then rolls normal affixes on top.
##
## Modelling the special modifier as an affix rather than as its own type means
## it goes through the same filtering, rolling, tooltip and stat-summing code as
## everything else — there is no second path that could disagree with the first.
@export var legendary_only: bool = false

## The item's whole name when this is a legendary power, replacing the usual
## prefix/base/suffix construction. Ignored on ordinary affixes.
@export var unique_name: String = ""


func allows_category(category: ItemSlot.Category) -> bool:
	if allowed_categories.is_empty():
		return true
	return allowed_categories.has(int(category))


## True when an item of `item_level` is deep enough to roll this affix.
func allows_item_level(item_level: int) -> bool:
	return item_level >= item_level_requirement


func is_prefix() -> bool:
	return kind == Kind.PREFIX


## Rolls a value from the range. Integer-valued stats are rounded here rather
## than at display time, so the number in the tooltip is exactly the number the
## damage pipeline uses.
func roll(rng: Rng) -> float:
	var value: float = rng.next_range_f(roll_min, roll_max)
	if not StatKey.is_percentage(stat):
		return float(roundi(value))
	return snappedf(value, 0.1)


func describe() -> String:
	return "%s (T%d, ilvl %d+, %s %.0f-%.0f)" % [
		id, tier, item_level_requirement,
		StatKey.display_name(stat), roll_min, roll_max,
	]
