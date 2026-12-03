class_name ItemSlot
extends RefCounted
## Where an item can be worn, and the broad category it belongs to.
## ARPG_SPEC.md section 4.5.
##
## `Slot` is the kind of thing an item IS. Equipment separately has ten
## *positions*, because section 4.5 gives the character two ring slots and both
## take the same kind of ring.

enum Slot {
	HEAD,
	CHEST,
	HANDS,
	FEET,
	BELT,
	RING,
	AMULET,
	MAIN_HAND,
	OFF_HAND,
	## Not worn. A gem lives in the bag until it is set into a socket
	## (ARPG_SPEC.md section 4.5), so it has a slot only so that it has a
	## category and a footprint like everything else.
	GEM,
}

const SLOT_COUNT: int = 10

## Coarse grouping used to filter the affix pool. An affix that rolls weapon
## damage has no business on a belt, and listing every slot on every affix
## would be unmaintainable.
enum Category {
	ARMOUR,
	JEWELLERY,
	WEAPON,
	SHIELD,
	GEM,
}


static func slot_name(slot: ItemSlot.Slot) -> String:
	match slot:
		Slot.HEAD: return "Head"
		Slot.CHEST: return "Chest"
		Slot.HANDS: return "Hands"
		Slot.FEET: return "Feet"
		Slot.BELT: return "Belt"
		Slot.RING: return "Ring"
		Slot.AMULET: return "Amulet"
		Slot.MAIN_HAND: return "Main Hand"
		Slot.OFF_HAND: return "Off Hand"
		Slot.GEM: return "Gem"
	return "Unknown"


static func category_name(category: ItemSlot.Category) -> String:
	match category:
		Category.ARMOUR: return "Armour"
		Category.JEWELLERY: return "Jewellery"
		Category.WEAPON: return "Weapon"
		Category.SHIELD: return "Shield"
		Category.GEM: return "Gem"
	return "Unknown"


## The category a slot belongs to by default. Item bases may still declare their
## own — an off-hand can be a shield or a second weapon.
static func default_category(slot: ItemSlot.Slot) -> ItemSlot.Category:
	match slot:
		Slot.RING, Slot.AMULET:
			return Category.JEWELLERY
		Slot.MAIN_HAND:
			return Category.WEAPON
		Slot.OFF_HAND:
			return Category.SHIELD
		Slot.GEM:
			return Category.GEM
	return Category.ARMOUR
