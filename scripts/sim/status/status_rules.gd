class_name StatusRules
extends RefCounted
## How a landing hit turns into a status effect. ARPG_SPEC.md section 4.3.
##
## Separate from StatusEffect (what an effect *is*) and StatusSet (what a
## combatant is carrying) so the balance numbers live in one readable place
## rather than being scattered through the combat code.
##
## Every rule here is deterministic given the hit — no rolls. A chance-to-apply
## would need the RNG, and threading the RNG through every hit site to decide
## whether a burn happens buys nothing that scaling the magnitude does not.

## Duration in ticks, per effect kind.
const BURN_TICKS: int = 180      ## 3s
const CHILL_TICKS: int = 120     ## 2s
const SHOCK_TICKS: int = 150     ## 2.5s
const POISON_TICKS: int = 240    ## 4s
const BLEED_TICKS: int = 180     ## 3s

## Damage-over-time magnitude, as a fraction of the hit that caused it, dealt
## per second. Burn at 0.35 over 3s returns roughly the hit again.
const BURN_FRACTION: float = 0.35
const POISON_FRACTION: float = 0.22
const BLEED_FRACTION: float = 0.20

## Chill slows by this percentage; shock raises damage taken by this percentage.
## Both are flat rather than scaled by the hit — a slow that depends on how hard
## you were hit is impossible for a player to read.
const CHILL_SLOW_PERCENT: float = 25.0
const SHOCK_TAKEN_PERCENT: float = 20.0

## Physical hits only bleed above this fraction of the target's maximum life.
## Without a floor, every ordinary swing applies a trivial bleed and the effect
## becomes noise on every monster on screen.
const BLEED_THRESHOLD: float = 0.08


## The effect a hit of `type` dealing `amount` inflicts, or null when it
## inflicts nothing.
static func effect_for(type: Damage.Type, amount: int, target_max_life: int) -> StatusEffect:
	if amount <= 0:
		return null
	var kind: StatusEffect.Kind = StatusEffect.for_damage_type(type)
	var magnitude: float = float(amount)

	match kind:
		StatusEffect.Kind.BURN:
			return StatusEffect.new(kind, BURN_TICKS, magnitude * BURN_FRACTION)
		StatusEffect.Kind.POISON:
			return StatusEffect.new(kind, POISON_TICKS, magnitude * POISON_FRACTION)
		StatusEffect.Kind.CHILL:
			return StatusEffect.new(kind, CHILL_TICKS, CHILL_SLOW_PERCENT)
		StatusEffect.Kind.SHOCK:
			return StatusEffect.new(kind, SHOCK_TICKS, SHOCK_TAKEN_PERCENT)
		StatusEffect.Kind.BLEED:
			if target_max_life > 0 \
					and float(amount) / float(target_max_life) < BLEED_THRESHOLD:
				return null
			return StatusEffect.new(kind, BLEED_TICKS, magnitude * BLEED_FRACTION)
	return null


## Applies the status a hit would inflict. Returns the effect applied, or null.
static func apply_from_hit(target: Combatant, type: Damage.Type, amount: int) -> StatusEffect:
	if target == null or not target.is_alive():
		return null
	var effect: StatusEffect = effect_for(type, amount, target.stats.max_life)
	if effect == null:
		return null
	target.statuses.apply(effect)
	return effect
