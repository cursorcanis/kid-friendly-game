class_name Damage
extends RefCounted
## The damage pipeline. ARPG_SPEC.md section 4.3.
##
## Six ordered steps, each testable in isolation:
##   1. base damage roll (weapon min-max)
##   2. additive flat modifiers
##   3. multiplicative percentage modifiers
##   4. critical strike roll
##   5. resistance / armour mitigation
##   6. floor at 1 damage
##
## Order is not negotiable — moving the crit roll across mitigation, or the flat
## adder across the multiplier, changes every number in the game.

enum Type {
	PHYSICAL,
	FIRE,
	COLD,
	LIGHTNING,
	POISON,
}

const TYPE_COUNT: int = 5

## Resistance cannot mitigate more than this fraction, however high it stacks.
const RESIST_CAP: float = 0.75

## Armour uses diminishing returns rather than a flat percentage:
##   reduction = armour / (armour + ARMOUR_CONSTANT)
## so each point is worth less than the last and 100% is unreachable.
const ARMOUR_CONSTANT: float = 100.0
const ARMOUR_CAP: float = 0.75

## Step 6. A hit always registers, however heavily mitigated.
const MIN_DAMAGE: int = 1


static func type_name(type: Type) -> String:
	match type:
		Type.PHYSICAL: return "physical"
		Type.FIRE: return "fire"
		Type.COLD: return "cold"
		Type.LIGHTNING: return "lightning"
		Type.POISON: return "poison"
	return "unknown"


## Fraction of physical damage removed by `armour`.
static func physical_reduction(armour: int) -> float:
	if armour <= 0:
		return 0.0
	var value: float = float(armour) / (float(armour) + ARMOUR_CONSTANT)
	return minf(value, ARMOUR_CAP)


## Fraction of elemental damage removed by `percent` resistance. Negative
## resistance returns a negative fraction, which amplifies the hit.
static func resistance_reduction(percent: int) -> float:
	return minf(float(percent) / 100.0, RESIST_CAP)


## Runs the full pipeline. `rng` is consumed for the base roll and the crit
## roll, in that order.
## `taken_multiplier` is the defender's own multiplicative modifier — shock, from
## section 4.3's status effects. It joins step 3 rather than getting a step of
## its own: it *is* a multiplicative percentage modifier, and the six-step order
## the spec fixes is about which operations happen when, not about whose they
## are. Defaults to 1.0 so every existing call site is unaffected.
static func resolve(
	spec: AttackSpec,
	attacker: Stats,
	defender: Stats,
	rng: Rng,
	taken_multiplier: float = 1.0
) -> DamageResult:
	var result := DamageResult.new()
	result.type = spec.type

	# 1. base roll
	var value: float = float(rng.next_range_i(spec.min_damage, spec.max_damage))
	result.base_roll = int(value)

	# 2. additive flat
	value += float(attacker.get_flat_added(spec.type))
	result.after_flat = int(value)

	# 3. multiplicative percentage — the attacker's own, and the defender's
	#    increased-damage-taken from being shocked.
	value *= attacker.damage_multiplier * maxf(taken_multiplier, 0.0)
	result.after_multiplier = value

	# 4. critical strike
	#
	# The crit roll is ALWAYS drawn, even at 0% chance. Drawing conditionally
	# would make the RNG stream depend on the attacker's stats, so two runs of
	# the same seed would diverge the moment a character's crit chance changed.
	var crit_roll: float = rng.next_float()
	result.was_critical = crit_roll < attacker.crit_chance
	if result.was_critical:
		value *= attacker.crit_multiplier

	# 5. mitigation
	var reduction: float = physical_reduction(defender.armor) if spec.type == Type.PHYSICAL \
		else resistance_reduction(defender.get_resistance(spec.type))
	result.reduction = reduction
	var pre_mitigation: float = value
	value *= (1.0 - reduction)
	result.mitigated = int(maxf(pre_mitigation - value, 0.0))

	# 6. floor
	result.amount = maxi(MIN_DAMAGE, floori(value))
	return result
