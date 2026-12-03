class_name StatusEffect
extends RefCounted
## One status effect riding on a combatant. ARPG_SPEC.md section 4.3: every
## damage type has at least one — burn is damage over time, chill slows, shock
## raises damage taken, poison is a stacking damage over time.
##
## Physical is given bleed, since section 4.3 asks for one per type and names
## only the four elemental ones.
##
## Durations are in ticks, never seconds (section 4.3).

enum Kind {
	BURN,      ## fire      — damage over time
	CHILL,     ## cold      — movement slow
	SHOCK,     ## lightning — increased damage taken
	POISON,    ## poison    — stacking damage over time
	BLEED,     ## physical  — damage over time
}

const KIND_COUNT: int = 5

## Which effect a damage type inflicts. Kept as a function of Damage.Type so a
## new damage type cannot be added without deciding what it does to a target.
static func for_damage_type(type: Damage.Type) -> StatusEffect.Kind:
	match type:
		Damage.Type.FIRE: return Kind.BURN
		Damage.Type.COLD: return Kind.CHILL
		Damage.Type.LIGHTNING: return Kind.SHOCK
		Damage.Type.POISON: return Kind.POISON
	return Kind.BLEED


## The damage type an effect's damage-over-time is dealt as, so a burn is still
## fire damage and resistances keep applying to it.
static func damage_type_of(of_kind: StatusEffect.Kind) -> Damage.Type:
	match of_kind:
		Kind.BURN: return Damage.Type.FIRE
		Kind.CHILL: return Damage.Type.COLD
		Kind.SHOCK: return Damage.Type.LIGHTNING
		Kind.POISON: return Damage.Type.POISON
	return Damage.Type.PHYSICAL


static func kind_name(of_kind: StatusEffect.Kind) -> String:
	match of_kind:
		Kind.BURN: return "Burning"
		Kind.CHILL: return "Chilled"
		Kind.SHOCK: return "Shocked"
		Kind.POISON: return "Poisoned"
		Kind.BLEED: return "Bleeding"
	return "Unknown"


## True for effects that deal damage each tick rather than modifying the target.
static func is_damage_over_time(of_kind: StatusEffect.Kind) -> bool:
	return of_kind == Kind.BURN or of_kind == Kind.POISON or of_kind == Kind.BLEED


## Only poison stacks. Section 4.3 singles it out as "stacking damage over
## time"; everything else refreshes, so standing in fire twice does not silently
## produce two burns ticking at once.
static func stacks(of_kind: StatusEffect.Kind) -> bool:
	return of_kind == Kind.POISON


## Ceiling on poison stacks. Without one, a fight against a pack of poison
## casters grows unbounded and the damage stops being readable.
const MAX_STACKS: int = 8

var kind: Kind = Kind.BURN

## Ticks left before this expires.
var remaining_ticks: int = 0

## What the effect is worth per stack. For a damage-over-time this is damage per
## second; for chill and shock it is a percentage.
var magnitude: float = 0.0

var stack_count: int = 1

## Carried between ticks so sub-1 damage per tick is not truncated to nothing —
## the same trap mana regeneration hit in Phase 5.
var _remainder: float = 0.0


func _init(effect_kind: Kind, ticks: int, size: float) -> void:
	kind = effect_kind
	remaining_ticks = maxi(ticks, 0)
	magnitude = size


func is_expired() -> bool:
	return remaining_ticks <= 0


## Total magnitude across every stack.
func total_magnitude() -> float:
	return magnitude * float(stack_count)


## Merges a fresh application into this one. Stacking effects add a stack and
## take the longer duration; everything else refreshes to whichever is stronger
## and lasts longer.
func absorb(other: StatusEffect) -> void:
	remaining_ticks = maxi(remaining_ticks, other.remaining_ticks)
	if StatusEffect.stacks(kind):
		stack_count = mini(stack_count + other.stack_count, MAX_STACKS)
		# The stack carries the stronger per-stack value rather than averaging,
		# so a weak follow-up cannot dilute a strong poison already applied.
		magnitude = maxf(magnitude, other.magnitude)
	else:
		magnitude = maxf(magnitude, other.magnitude)


## Advances one tick and returns whole damage to apply, if any.
func advance() -> int:
	if remaining_ticks <= 0:
		return 0
	remaining_ticks -= 1
	if not StatusEffect.is_damage_over_time(kind):
		return 0
	_remainder += total_magnitude() / float(World.TICK_RATE)
	var whole: int = floori(_remainder)
	if whole > 0:
		_remainder -= float(whole)
	return whole


func describe() -> String:
	var seconds: float = float(remaining_ticks) / float(World.TICK_RATE)
	if StatusEffect.stacks(kind) and stack_count > 1:
		return "%s x%d (%.1fs)" % [StatusEffect.kind_name(kind), stack_count, seconds]
	return "%s (%.1fs)" % [StatusEffect.kind_name(kind), seconds]
