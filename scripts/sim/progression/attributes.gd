class_name Attributes
extends RefCounted
## The four attributes and what they actually do. ARPG_SPEC.md section 4.4:
## Might (melee damage, carry), Agility (attack speed, dodge), Focus (spell
## damage, mana), Vigor (life, resistances).
##
## The conversion rates live here rather than in Hero, so there is exactly one
## place that answers "what does a point of Vigor buy" — the character sheet and
## the stat rebuild read the same numbers, and a tooltip cannot drift from the
## simulation.
##
## Until this phase, attribute affixes rolled by Phase 4 accumulated and did
## nothing. This is what makes them real.

## Per point of Might: percent added to melee damage.
##
## Was 0.8, which is 4% a level at five points a level. Monster life was scaling
## far faster than that, so time-to-kill grew every floor and the character
## spent longer and longer being hit for the same result — the shape the balance
## pass found (see NOTES.md). Damage now roughly keeps pace with the monster
## curve from levels alone, and gear is the part that gets you ahead of it.
const MIGHT_DAMAGE_PERCENT: float = 1.4

## Per point of Agility: percent attack speed, and percent dodge chance.
const AGILITY_ATTACK_SPEED_PERCENT: float = 0.5

## Was 0.22, which gave the Kestrel — the class whose whole description is
## "dodges what it cannot [avoid]", and which starts with the most Agility of
## the three — a 2.4% chance to avoid anything at level 1. A defensive identity
## that does nothing is worse than not having one, because the statline still
## charges for it: the Kestrel pays for that Agility in life and armour it does
## not have. DODGE_CAP below is what keeps this from running away.
##
## 0.5 -> 0.8 closed the balance pass (NOTES.md, "The Kestrel gets its dodge").
## The other classes leave Agility at 4-5, so this lands almost entirely on the
## Kestrel: +0.92 floors of its descent at 48 paired seeds (Wilcoxon p = 0.025)
## while the other two do not move. Do not raise it further without reading that
## section. At 0.8 a Kestrel putting every point into Agility hits DODGE_CAP
## around level 14, which is about the deepest any run reaches; at 1.0 it caps
## near level 11, and dodge then stops scaling for the rest of the game.
const AGILITY_DODGE_PERCENT: float = 0.8

## Dodge is capped well below certainty. An uncapped avoidance stat eventually
## makes a character unkillable, which removes the game rather than winning it.
const DODGE_CAP: float = 0.60

## Per point of Focus: percent spell damage, and flat maximum mana.
## Raised alongside MIGHT_DAMAGE_PERCENT, and by a smaller factor: Focus already
## bought more per point than Might did, and buying mana as well.
const FOCUS_SPELL_DAMAGE_PERCENT: float = 1.5
const FOCUS_MANA: float = 2.0

## Per point of Vigor: flat maximum life, and percent to every resistance.
## Raised from 3.0. Life is the only thing standing between a character and the
## cumulative damage of a whole floor, and with regeneration now proportional to
## maximum life it also sets how fast they recover between packs.
const VIGOR_LIFE: float = 4.0
const VIGOR_RESIST_PERCENT: float = 0.2

var might: int = 0
var agility: int = 0
var focus: int = 0
var vigor: int = 0


func _init(start_might: int = 0, start_agility: int = 0,
		start_focus: int = 0, start_vigor: int = 0) -> void:
	might = start_might
	agility = start_agility
	focus = start_focus
	vigor = start_vigor


func duplicate_attributes() -> Attributes:
	return Attributes.new(might, agility, focus, vigor)


func total() -> int:
	return might + agility + focus + vigor


func get_value(key: StatKey.Key) -> int:
	match key:
		StatKey.Key.MIGHT: return might
		StatKey.Key.AGILITY: return agility
		StatKey.Key.FOCUS: return focus
		StatKey.Key.VIGOR: return vigor
	return 0


func add(key: StatKey.Key, amount: int) -> void:
	match key:
		StatKey.Key.MIGHT: might += amount
		StatKey.Key.AGILITY: agility += amount
		StatKey.Key.FOCUS: focus += amount
		StatKey.Key.VIGOR: vigor += amount


## The four keys, so a UI can iterate them without hardcoding the list.
static func keys() -> Array[StatKey.Key]:
	return [
		StatKey.Key.MIGHT,
		StatKey.Key.AGILITY,
		StatKey.Key.FOCUS,
		StatKey.Key.VIGOR,
	]


# --- derived effects ---------------------------------------------------------

func melee_damage_percent() -> float:
	return float(might) * MIGHT_DAMAGE_PERCENT


func attack_speed_percent() -> float:
	return float(agility) * AGILITY_ATTACK_SPEED_PERCENT


## Chance to avoid a hit outright, 0.0 to DODGE_CAP.
func dodge_chance() -> float:
	return minf(float(agility) * AGILITY_DODGE_PERCENT / 100.0, DODGE_CAP)


func spell_damage_percent() -> float:
	return float(focus) * FOCUS_SPELL_DAMAGE_PERCENT


func bonus_mana() -> int:
	return roundi(float(focus) * FOCUS_MANA)


func bonus_life() -> int:
	return roundi(float(vigor) * VIGOR_LIFE)


func resist_percent() -> float:
	return float(vigor) * VIGOR_RESIST_PERCENT


## One line per attribute for the character sheet, describing what it is buying
## at its current value.
func describe(key: StatKey.Key) -> String:
	match key:
		StatKey.Key.MIGHT:
			return "%+.0f%% melee damage" % melee_damage_percent()
		StatKey.Key.AGILITY:
			return "%+.0f%% attack speed, %.0f%% dodge" % [
				attack_speed_percent(), dodge_chance() * 100.0]
		StatKey.Key.FOCUS:
			return "%+.0f%% spell damage, %+d mana" % [spell_damage_percent(), bonus_mana()]
		StatKey.Key.VIGOR:
			return "%+d life, %+.0f%% resistances" % [bonus_life(), resist_percent()]
	return ""
