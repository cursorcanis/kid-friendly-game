class_name StatKey
extends RefCounted
## The vocabulary of things an affix can modify. ARPG_SPEC.md section 4.5.
##
## A closed enum rather than free-text stat names: an affix resource authored
## with a typo would otherwise load fine and then silently do nothing, and a
## silent no-op affix is very hard to notice in a loot game. An unknown enum
## value cannot be written in the first place.
##
## The four attributes are here even though nothing reads them until Phase 5
## adds levelling, because affixes that roll them have to exist in the pool from
## the moment items do — a "+Might" suffix that appears two phases later would
## invalidate every item already rolled.

enum Key {
	# Section 4.4's four attributes.
	MIGHT,
	AGILITY,
	FOCUS,
	VIGOR,

	# Defence.
	MAX_LIFE,
	ARMOR,
	RESIST_PHYSICAL,
	RESIST_FIRE,
	RESIST_COLD,
	RESIST_LIGHTNING,
	RESIST_POISON,

	# Offence.
	FLAT_PHYSICAL,
	FLAT_FIRE,
	FLAT_COLD,
	FLAT_LIGHTNING,
	FLAT_POISON,
	DAMAGE_PERCENT,
	CRIT_CHANCE,
	CRIT_MULTIPLIER,

	# Utility.
	MOVE_SPEED,
	ATTACK_SPEED,
}

const COUNT: int = 21


## Human-readable, for tooltips.
static func display_name(key: StatKey.Key) -> String:
	match key:
		Key.MIGHT: return "Might"
		Key.AGILITY: return "Agility"
		Key.FOCUS: return "Focus"
		Key.VIGOR: return "Vigor"
		Key.MAX_LIFE: return "Life"
		Key.ARMOR: return "Armour"
		Key.RESIST_PHYSICAL: return "Physical Resistance"
		Key.RESIST_FIRE: return "Fire Resistance"
		Key.RESIST_COLD: return "Cold Resistance"
		Key.RESIST_LIGHTNING: return "Lightning Resistance"
		Key.RESIST_POISON: return "Poison Resistance"
		Key.FLAT_PHYSICAL: return "Physical Damage"
		Key.FLAT_FIRE: return "Fire Damage"
		Key.FLAT_COLD: return "Cold Damage"
		Key.FLAT_LIGHTNING: return "Lightning Damage"
		Key.FLAT_POISON: return "Poison Damage"
		Key.DAMAGE_PERCENT: return "Increased Damage"
		Key.CRIT_CHANCE: return "Critical Strike Chance"
		Key.CRIT_MULTIPLIER: return "Critical Strike Damage"
		Key.MOVE_SPEED: return "Movement Speed"
		Key.ATTACK_SPEED: return "Attack Speed"
	return "Unknown"


## True for stats written as percentages in a tooltip. Kept next to the enum so
## a new stat cannot be added without deciding how it reads.
static func is_percentage(key: StatKey.Key) -> bool:
	match key:
		Key.RESIST_PHYSICAL, Key.RESIST_FIRE, Key.RESIST_COLD, \
		Key.RESIST_LIGHTNING, Key.RESIST_POISON, \
		Key.DAMAGE_PERCENT, Key.CRIT_CHANCE, Key.CRIT_MULTIPLIER, \
		Key.MOVE_SPEED, Key.ATTACK_SPEED:
			return true
	return false


## The resistance key for a damage type, so an affix pool can be built from
## Damage.Type without a second mapping table drifting out of step.
## Qualified as StatKey.Key, not bare Key: inside the declaring class Godot
## treats the two as different types and refuses the return.
static func resistance_for(type: Damage.Type) -> StatKey.Key:
	match type:
		Damage.Type.PHYSICAL: return Key.RESIST_PHYSICAL
		Damage.Type.FIRE: return Key.RESIST_FIRE
		Damage.Type.COLD: return Key.RESIST_COLD
		Damage.Type.LIGHTNING: return Key.RESIST_LIGHTNING
		Damage.Type.POISON: return Key.RESIST_POISON
	return Key.RESIST_PHYSICAL


static func flat_damage_for(type: Damage.Type) -> StatKey.Key:
	match type:
		Damage.Type.PHYSICAL: return Key.FLAT_PHYSICAL
		Damage.Type.FIRE: return Key.FLAT_FIRE
		Damage.Type.COLD: return Key.FLAT_COLD
		Damage.Type.LIGHTNING: return Key.FLAT_LIGHTNING
		Damage.Type.POISON: return Key.FLAT_POISON
	return Key.FLAT_PHYSICAL


## Formats a rolled value the way a tooltip should show it.
static func format_value(key: StatKey.Key, value: float) -> String:
	if is_percentage(key):
		return "%+.0f%%" % value
	return "%+d" % roundi(value)
