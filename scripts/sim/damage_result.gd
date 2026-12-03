class_name DamageResult
extends RefCounted
## Outcome of one run through the damage pipeline.
##
## Carries the intermediate values as well as the final number. Combat bugs are
## almost always "which step went wrong", and a result that only reports the
## total cannot answer that — for tests or for a future combat log.

var amount: int = 0
var type: Damage.Type = Damage.Type.PHYSICAL
var was_critical: bool = false

## Step 1 output: the raw weapon roll.
var base_roll: int = 0

## Step 2 output: after flat additions.
var after_flat: int = 0

## Step 3 output: after multiplicative modifiers. Kept as float — rounding here
## rather than at step 6 would lose precision the crit step still needs.
var after_multiplier: float = 0.0

## Fraction removed at step 5, 0.0 to Damage.RESIST_CAP (or negative when
## resistance is negative).
var reduction: float = 0.0

## Absolute damage absorbed at step 5.
var mitigated: int = 0


func describe() -> String:
	var crit: String = " CRIT" if was_critical else ""
	return "%d %s%s" % [amount, Damage.type_name(type), crit]
