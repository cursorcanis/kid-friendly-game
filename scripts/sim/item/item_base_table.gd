class_name ItemBaseTable
extends Resource
## Every item base that can drop, as one data file under resources/.
## Same reasoning as AffixTable: one ordered array, so the seed contract does
## not depend on filesystem enumeration order.

@export var bases: Array[ItemBase] = []


func size() -> int:
	return bases.size()


## Bases that may drop at `item_level`, in table order.
func candidates(item_level: int) -> Array[ItemBase]:
	var out: Array[ItemBase] = []
	for base: ItemBase in bases:
		if base != null and item_level >= base.min_item_level:
			out.append(base)
	return out


## Bases for one slot at `item_level`. Used by the tests, and by Phase 7's
## vendor when it needs stock for a particular slot.
func candidates_for_slot(slot: ItemSlot.Slot, item_level: int) -> Array[ItemBase]:
	var out: Array[ItemBase] = []
	for base: ItemBase in candidates(item_level):
		if base.slot == slot:
			out.append(base)
	return out


func find(base_id: StringName) -> ItemBase:
	for base: ItemBase in bases:
		if base != null and base.id == base_id:
			return base
	return null
