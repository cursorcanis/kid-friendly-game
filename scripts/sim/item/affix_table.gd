class_name AffixTable
extends Resource
## The whole rollable affix pool, as one data file under resources/.
##
## One resource holding many affixes rather than one file per affix. Both
## satisfy ARPG_SPEC.md section 3's "affixes live in typed Resource subclasses
## saved as .tres", but a directory of ~45 files would have to be enumerated at
## load time, and directory order is not guaranteed to be stable across
## machines — which would quietly break section 3's promise that a seed rolls
## the same loot everywhere. A single ordered array has one order, always.

@export var affixes: Array[Affix] = []


func size() -> int:
	return affixes.size()


## Affixes that may appear on `category` at `item_level`, in table order.
##
## Order matters: LootGen picks from this list with a weighted roll, so two runs
## of one seed only agree if the filtered list is built identically. Table order
## is therefore the contract, not an implementation detail.
func candidates(category: ItemSlot.Category, item_level: int) -> Array[Affix]:
	var out: Array[Affix] = []
	for affix: Affix in affixes:
		if affix == null:
			continue
		if not affix.allows_category(category):
			continue
		if not affix.allows_item_level(item_level):
			continue
		out.append(affix)
	return out


func find(affix_id: StringName) -> Affix:
	for affix: Affix in affixes:
		if affix != null and affix.id == affix_id:
			return affix
	return null
