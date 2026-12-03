class_name Stats
extends RefCounted
## Combat stats for one participant. Plain object, no Node.
##
## Per-type values are held in PackedInt32Array indexed by Damage.Type rather
## than in a Dictionary: a Dictionary lookup returns Variant, which the
## project's unsafe_* = error settings reject at every call site.

var max_life: int = 100
var life: int = 100

## Physical mitigation. Diminishing returns, see Damage.physical_reduction().
var armor: int = 0

## Percent resistance per damage type, before the cap in Damage.RESIST_CAP.
## Negative values are legal and increase damage taken.
var resistances: PackedInt32Array

## Flat damage added per type, applied at pipeline step 2.
var flat_added: PackedInt32Array

## Product of every multiplicative percentage modifier, pipeline step 3.
## 1.0 is neutral. Use add_multiplier() rather than assigning directly.
var damage_multiplier: float = 1.0

var crit_chance: float = 0.05
var crit_multiplier: float = 1.5


func _init(life_total: int = 100) -> void:
	max_life = life_total
	life = life_total
	resistances = PackedInt32Array()
	resistances.resize(Damage.TYPE_COUNT)
	flat_added = PackedInt32Array()
	flat_added.resize(Damage.TYPE_COUNT)


func is_alive() -> bool:
	return life > 0


## Applies damage and returns the amount actually removed, which is less than
## `amount` when it would have taken life below zero. Callers that display
## numbers should use the return value, not the input.
func apply_damage(amount: int) -> int:
	var taken: int = mini(amount, life)
	life -= taken
	return taken


func heal(amount: int) -> void:
	life = mini(life + amount, max_life)


func heal_full() -> void:
	life = max_life


func life_fraction() -> float:
	if max_life <= 0:
		return 0.0
	return float(life) / float(max_life)


## Multiplies into the step-3 bucket. Two +50% sources give 2.25x, not 2.0x —
## ARPG_SPEC.md section 4.3 step 3 is explicitly multiplicative.
func add_multiplier(factor: float) -> void:
	damage_multiplier *= factor


func set_resistance(type: Damage.Type, percent: int) -> void:
	resistances[type] = percent


func get_resistance(type: Damage.Type) -> int:
	return resistances[type]


func set_flat_added(type: Damage.Type, amount: int) -> void:
	flat_added[type] = amount


func get_flat_added(type: Damage.Type) -> int:
	return flat_added[type]
