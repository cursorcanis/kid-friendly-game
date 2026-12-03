class_name StatusSet
extends RefCounted
## Every status effect currently on one combatant.
##
## At most one entry per kind: stacking is expressed as a stack count inside the
## effect rather than as several entries, so "how chilled am I" has exactly one
## answer and the aggregate modifiers below cannot double-count.
##
## Damage over time is returned from advance() rather than applied here, because
## a status kill has to go through the same death handling as any other — World
## owns that, and a second death path is how corpses end up still fighting.

## Ceilings on what statuses can do, so a long fight against many casters cannot
## reduce the player to standing still or taking quadruple damage.
const MAX_SLOW: float = 0.60
const MAX_DAMAGE_TAKEN_BONUS: float = 1.00

var _effects: Array[StatusEffect] = []

## Damage dealt since the last time it was reported, per damage type.
##
## Damage over time is applied every tick, but a tick only ever deals a point or
## two, so reporting each one produces a floating number several times a second
## per burning target — a vertical column of "1"s that buries the numbers that
## matter and costs real frame time. The damage is accumulated here and taken
## in one lump on an interval instead.
var _pending_display: PackedInt32Array


func _init() -> void:
	_pending_display = PackedInt32Array()
	_pending_display.resize(Damage.TYPE_COUNT)


func is_empty() -> bool:
	return _effects.is_empty()


func all() -> Array[StatusEffect]:
	return _effects


func has(kind: StatusEffect.Kind) -> bool:
	return find(kind) != null


func find(kind: StatusEffect.Kind) -> StatusEffect:
	for effect: StatusEffect in _effects:
		if effect.kind == kind:
			return effect
	return null


## Adds an effect, merging into an existing one of the same kind.
func apply(effect: StatusEffect) -> void:
	if effect == null or effect.remaining_ticks <= 0:
		return
	var existing: StatusEffect = find(effect.kind)
	if existing == null:
		_effects.append(effect)
		return
	existing.absorb(effect)


func clear() -> void:
	_effects.clear()
	_pending_display.fill(0)


## Records damage that has already been applied, for later reporting.
func note_display_damage(type: Damage.Type, amount: int) -> void:
	if amount > 0:
		_pending_display[type] += amount


func has_pending_display() -> bool:
	for i: int in range(_pending_display.size()):
		if _pending_display[i] > 0:
			return true
	return false


## Returns everything accumulated since the last call and resets the tally.
func take_display_damage() -> PackedInt32Array:
	var out: PackedInt32Array = _pending_display.duplicate()
	_pending_display.fill(0)
	return out


## Advances every effect one tick and returns the damage they dealt, grouped by
## damage type so the caller can put each through the right resistance.
func advance() -> PackedInt32Array:
	var damage := PackedInt32Array()
	damage.resize(Damage.TYPE_COUNT)

	var survivors: Array[StatusEffect] = []
	for effect: StatusEffect in _effects:
		var dealt: int = effect.advance()
		if dealt > 0:
			var type: Damage.Type = StatusEffect.damage_type_of(effect.kind)
			damage[type] += dealt
		if not effect.is_expired():
			survivors.append(effect)
	_effects = survivors
	return damage


# --- aggregate modifiers -----------------------------------------------------

## Fraction of movement speed removed by chill, 0.0 to MAX_SLOW.
func slow_fraction() -> float:
	var chill: StatusEffect = find(StatusEffect.Kind.CHILL)
	if chill == null:
		return 0.0
	return minf(chill.total_magnitude() / 100.0, MAX_SLOW)


## Multiplier on damage taken, from shock. 1.0 when unshocked.
func damage_taken_multiplier() -> float:
	var shock: StatusEffect = find(StatusEffect.Kind.SHOCK)
	if shock == null:
		return 1.0
	return 1.0 + minf(shock.total_magnitude() / 100.0, MAX_DAMAGE_TAKEN_BONUS)


func describe() -> String:
	if _effects.is_empty():
		return ""
	var parts := PackedStringArray()
	for effect: StatusEffect in _effects:
		parts.append(effect.describe())
	return ", ".join(parts)
