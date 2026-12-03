class_name ShrineRules
extends RefCounted
## What a shrine does when the player steps on it. ARPG_SPEC.md section 4.6
## lists shrine rooms as a set-piece but does not say what they grant, so this
## is invented — kept in one file so the balance is readable and a future phase
## can add kinds without touching World.
##
## Shrines are one-use and their effects are timed rather than permanent. A
## permanent buff from a room you happen to walk through is just a stat the
## player never chose.

enum Boon {
	MENDING,     ## restores life
	FOCUSING,    ## restores mana
	FURY,        ## timed damage bonus
	WARDING,     ## timed armour bonus
}

const BOON_COUNT: int = 4

## Fraction of maximum restored by the two restoring boons.
const MENDING_FRACTION: float = 0.45
const FOCUSING_FRACTION: float = 0.60

## Timed boons, in ticks and percent.
const BUFF_TICKS: int = 1800          ## 30s
const FURY_DAMAGE_PERCENT: float = 35.0
const WARDING_ARMOUR_PERCENT: float = 60.0


static func boon_name(boon: Boon) -> String:
	match boon:
		Boon.MENDING: return "Shrine of Mending"
		Boon.FOCUSING: return "Shrine of Focusing"
		Boon.FURY: return "Shrine of Fury"
		Boon.WARDING: return "Shrine of Warding"
	return "Shrine"


## Which boon a shrine offers. Derived from its tile rather than rolled, so a
## floor's shrine is the same one every time that seed is played and the RNG
## stream is untouched by whether the player found it.
static func boon_for(focus: Vector2i) -> Boon:
	var hash_value: int = absi(focus.x * 73856093 ^ focus.y * 19349663)
	return (hash_value % BOON_COUNT) as Boon


## Applies the boon and returns a line describing what happened, for the view to
## announce. Returns "" when nothing applied.
static func apply(boon: Boon, hero: Hero) -> String:
	match boon:
		Boon.MENDING:
			var healed: int = roundi(float(hero.stats.max_life) * MENDING_FRACTION)
			var before: int = hero.stats.life
			hero.stats.heal(healed)
			return "Mending  +%d life" % (hero.stats.life - before)
		Boon.FOCUSING:
			var restored: int = roundi(float(hero.max_mana) * FOCUSING_FRACTION)
			var before_mana: int = hero.mana
			hero.mana = mini(hero.mana + restored, hero.max_mana)
			return "Focusing  +%d mana" % (hero.mana - before_mana)
		Boon.FURY:
			hero.add_timed_bonus(StatKey.Key.DAMAGE_PERCENT, FURY_DAMAGE_PERCENT, BUFF_TICKS)
			return "Fury  +%d%% damage" % roundi(FURY_DAMAGE_PERCENT)
		Boon.WARDING:
			hero.add_timed_bonus(StatKey.Key.ARMOR,
				float(hero.base_stats.armor) * WARDING_ARMOUR_PERCENT / 100.0, BUFF_TICKS)
			return "Warding  +%d%% armour" % roundi(WARDING_ARMOUR_PERCENT)
	return ""
