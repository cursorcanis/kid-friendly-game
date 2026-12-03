class_name ItemBase
extends Resource
## The unrolled template an item is generated from: "War Axe", "Riveted Cap".
## ARPG_SPEC.md section 3 wants this as data under resources/, not a table in
## generation code.

@export var id: StringName = &""
@export var display_name: String = "Item"

@export var slot: ItemSlot.Slot = ItemSlot.Slot.CHEST
@export var category: ItemSlot.Category = ItemSlot.Category.ARMOUR

## Footprint in the grid inventory, in cells. Section 4.5 requires items to
## occupy multiple cells — a two-handed weapon should cost real bag space.
@export var grid_size: Vector2i = Vector2i(1, 1)

## Minimum item level this base appears at. Higher-tier bases stop the deepest
## floors dropping the same starting gear with better affixes on it.
@export var min_item_level: int = 1

## Weapons roll damage between these; armour leaves them at zero.
@export var damage_min: int = 0
@export var damage_max: int = 0

## Ticks between swings for a weapon. Section 4.3: never wall-clock seconds.
@export var attack_cooldown_ticks: int = 26

## Reach in tiles for a weapon.
@export var attack_range: float = 1.5

## Flat armour granted by an armour piece.
@export var armor: int = 0

## Base gold value before rarity and affixes are taken into account.
@export var base_value: int = 10

## Most sockets this base can roll (ARPG_SPEC.md section 4.5). Zero for bases
## that never take a gem — rings and amulets here, so socketing stays a choice
## about weapons and armour rather than something every item does.
@export var max_sockets: int = 0

## For a gem: the stat it grants and how much of it, once set into a socket.
@export var gem_stat: StatKey.Key = StatKey.Key.MAX_LIFE
@export var gem_value: float = 0.0


func is_gem() -> bool:
	return category == ItemSlot.Category.GEM


func is_weapon() -> bool:
	return category == ItemSlot.Category.WEAPON


func grid_cells() -> int:
	return maxi(grid_size.x, 1) * maxi(grid_size.y, 1)


func describe() -> String:
	return "%s (%s, %dx%d, ilvl %d+)" % [
		display_name, ItemSlot.slot_name(slot),
		grid_size.x, grid_size.y, min_item_level,
	]
