class_name Monster
extends Combatant
## A monster. ARPG_SPEC.md section 4.7.
##
## Holds AI state but does not drive itself — World.step() runs the transitions,
## because the AI needs world state (the grid, the player, its allies) and
## section 4.7 forbids it querying a scene tree to find them.
##
## The statline comes from a MonsterDef; this holds only what changes during a
## fight. Phase 2's hardcoded factory is kept as make_shambler() so the earlier
## phases' tests still build a monster without a data table.

## Section 4.7: "idle → alerted → approach → attack → reposition → flee".
## RETURN is ours — a leashed monster has to walk home, and going straight to
## IDLE makes it re-aggro on the next tick and oscillate forever.
enum State {
	IDLE,
	ALERTED,
	APPROACH,
	ATTACK,
	REPOSITION,
	FLEE,
	RETURN,
	DEAD,
}

## ARPG_SPEC.md section 4.6: occasional rare monsters carry random modifiers and
## roll better loot.
enum Rarity {
	COMMON,
	RARE,
	BOSS,
}

## Ticks spent noticing the player before moving. Section 4.7 asks for an
## alerted state; it also gives the player a beat to see the pack wake up
## instead of having it arrive already moving.
const ALERT_TICKS: int = 24

var def: MonsterDef = null

var state: State = State.IDLE

var rarity: Rarity = Rarity.COMMON
var modifiers: Array[String] = []
var loot_bonus: float = 1.0
var area_level: int = 1

## Distance at which an idle monster notices the player.
var aggro_radius: float = 7.0

## Distance from its spawn beyond which it gives up. Without a leash a single
## pull drags the whole level across the map.
##
## Must stay comfortably larger than `aggro_radius`. If it were smaller, a
## player could stand outside the leash but inside aggro range and the monster
## would pendulum out and back forever.
var leash_radius: float = 14.0

## Distance this archetype wants to keep. Zero for melee types.
var preferred_range: float = 0.0

## Runs below this fraction of life. Zero means it never flees.
var flee_below_life: float = 0.0

var home: Vector2i = Vector2i.ZERO

## Ticks until this monster is allowed to re-path. Re-pathing every tick for
## every monster is what makes packs stall the frame (section 4.2).
var repath_cooldown: int = 0

## Counts down in ALERTED.
var alert_ticks: int = 0

# --- archetype state ---

## CHARGER: ticks left of the current charge, and until the next one.
var charge_ticks: int = 0
var charge_cooldown: int = 0

## CASTER: ticks until it may summon again.
var summon_cooldown: int = 0

## SUPPORT: ticks until it refreshes its buff.
var buff_cooldown: int = 0

# --- boss state ---

## Which phase a boss is in, and how long its telegraph has left. A telegraph
## above zero means the special lands when it reaches zero.
var phase: int = 0
var telegraph_ticks: int = 0
## Ticks left in a boss's ordinary swing wind-up; 0 when not swinging.
var windup_ticks: int = 0
var special_cooldown: int = 0

## Pack this monster belongs to, so section 4.7's cohesion can wake a group
## together. -1 for a monster with no pack.
var pack_id: int = -1


# --- how a monster scales with depth -----------------------------------------
#
# `tier` is area_level - 1, so tier 0 is the statline as authored in
# monster_table.tres and every floor adds one tier.
#
# These were 0.35 / 0.22 / 4 and are the single biggest reason the balance pass
# found no class getting past floor 2. Monster life grew 35% a floor while the
# player's damage grew about 4% a level, so time-to-kill grew without bound: by
# depth 10 a normal monster took roughly twenty seconds to kill, and the player
# spent all twenty of them being hit. The curve now sits much closer to what a
# character actually gains per floor from levels and gear.
#
# Tuned against tools/bench_balance.gd. Change one, re-run it, and write the
# numbers down -- these are not independent of each other.

## Extra maximum life per tier, as a fraction of the authored statline.
const LIFE_PER_TIER: float = 0.15

## Extra damage per tier, as a fraction of the authored statline.
const DAMAGE_PER_TIER: float = 0.09

## Flat armour per tier. Armour has diminishing returns (Damage.ARMOUR_CONSTANT
## is 100), so this compounds with LIFE_PER_TIER into effective life faster than
## it looks.
const ARMOR_PER_TIER: int = 2


## Builds a monster from data, scaled to `for_area_level`.
static func from_def(definition: MonsterDef, spawn: Vector2i, for_area_level: int) -> Monster:
	var tier: int = maxi(for_area_level, 1) - 1
	var m := Monster.new(spawn)
	m.def = definition
	m.display_name = definition.display_name
	m.team = Team.MONSTER
	m.home = spawn
	m.area_level = maxi(for_area_level, 1)

	m.speed = definition.speed
	m.aggro_radius = definition.aggro_radius
	m.leash_radius = definition.leash_radius
	m.preferred_range = definition.preferred_range
	m.flee_below_life = definition.flee_below_life

	m.stats = Stats.new(definition.base_life
		+ roundi(float(definition.base_life) * LIFE_PER_TIER * float(tier)))
	m.stats.armor = definition.base_armor + ARMOR_PER_TIER * tier
	m.stats.crit_chance = definition.crit_chance

	var damage_scale: float = 1.0 + DAMAGE_PER_TIER * float(tier)
	m.attack = AttackSpec.new(
		maxi(1, int(float(definition.damage_min) * damage_scale)),
		maxi(2, int(float(definition.damage_max) * damage_scale)),
		definition.damage_type,
		definition.attack_cooldown_ticks,
		definition.attack_range)

	m.charge_cooldown = definition.charge_cooldown_ticks
	m.summon_cooldown = definition.summon_cooldown_ticks
	m.special_cooldown = BossRules.special_cooldown(0)

	if definition.is_boss:
		m.rarity = Rarity.BOSS
		m.stats = Stats.new(roundi(float(m.stats.max_life) * BossRules.BOSS_LIFE_MULTIPLIER))
		m.stats.armor = definition.base_armor + (ARMOR_PER_TIER + 1) * tier
		m.stats.crit_chance = definition.crit_chance
		m.attack = AttackSpec.new(
			roundi(float(m.attack.min_damage) * BossRules.BOSS_DAMAGE_MULTIPLIER),
			roundi(float(m.attack.max_damage) * BossRules.BOSS_DAMAGE_MULTIPLIER),
			definition.damage_type,
			definition.attack_cooldown_ticks,
			definition.attack_range)
		m.loot_bonus = BossRules.BOSS_LOOT_BONUS
	return m


## Phase 2's hardcoded shambler, kept so tests written before monsters became
## data still build one without loading a table.
static func make_shambler(spawn: Vector2i, for_area_level: int = 1) -> Monster:
	var tier: int = maxi(for_area_level, 1) - 1
	var m := Monster.new(spawn)
	m.display_name = "Husk Shambler"
	m.team = Team.MONSTER
	m.home = spawn
	m.speed = 2.6
	m.area_level = maxi(for_area_level, 1)
	m.stats = Stats.new(34 + roundi(34.0 * LIFE_PER_TIER * float(tier)))
	m.stats.armor = 12 + ARMOR_PER_TIER * tier
	m.stats.crit_chance = 0.03
	var damage_scale: float = 1.0 + DAMAGE_PER_TIER * float(tier)
	m.attack = AttackSpec.new(
		maxi(1, int(3.0 * damage_scale)),
		maxi(2, int(7.0 * damage_scale)),
		Damage.Type.PHYSICAL, 48, 1.4)
	return m


func archetype() -> MonsterDef.Archetype:
	if def == null:
		return MonsterDef.Archetype.MELEE_SWARM
	return def.archetype


func is_rare() -> bool:
	return rarity == Rarity.RARE


func is_boss() -> bool:
	return rarity == Rarity.BOSS


## Name with its modifiers, e.g. "Ironhide Brutal Husk Shambler".
func full_name() -> String:
	if modifiers.is_empty():
		return display_name
	return "%s %s" % [" ".join(modifiers), display_name]


func state_name() -> String:
	match state:
		State.IDLE: return "idle"
		State.ALERTED: return "alerted"
		State.APPROACH: return "approach"
		State.ATTACK: return "attack"
		State.REPOSITION: return "reposition"
		State.FLEE: return "flee"
		State.RETURN: return "return"
		State.DEAD: return "dead"
	return "unknown"


func distance_from_home() -> float:
	return pos.distance_to(Vector2(home))


## True while a boss is winding up its special. The view draws this, and it is
## the whole point of section 4.6's "telegraphed" — the player has to be able to
## see it coming.
func is_telegraphing() -> bool:
	return telegraph_ticks > 0


## True while a boss's ordinary swing is raised and has not yet fallen.
func is_winding_up() -> bool:
	return windup_ticks > 0


func should_flee() -> bool:
	return flee_below_life > 0.0 and stats.life_fraction() < flee_below_life


func tick_repath_cooldown() -> void:
	if repath_cooldown > 0:
		repath_cooldown -= 1


## Counts down every archetype and boss timer. Called once per tick by World.
func tick_ai_timers() -> void:
	if charge_ticks > 0:
		charge_ticks -= 1
	if charge_cooldown > 0:
		charge_cooldown -= 1
	if summon_cooldown > 0:
		summon_cooldown -= 1
	if buff_cooldown > 0:
		buff_cooldown -= 1
	if special_cooldown > 0:
		special_cooldown -= 1
	if alert_ticks > 0:
		alert_ticks -= 1


func is_charging() -> bool:
	return charge_ticks > 0
