class_name AttackSpec
extends RefCounted
## One attack's numbers. ARPG_SPEC.md section 4.3: cooldowns are counted in
## simulation ticks, never in wall-clock seconds, so combat timing is identical
## on any machine and reproducible from a seed.

var min_damage: int = 1
var max_damage: int = 2
var type: Damage.Type = Damage.Type.PHYSICAL

## Ticks between swings. At World.TICK_RATE = 60, 30 means two attacks a second.
var cooldown_ticks: int = 30

## Maximum distance, in tiles, between attacker and target.
var range_tiles: float = 1.5


func _init(
	minimum: int = 1,
	maximum: int = 2,
	damage_type: Damage.Type = Damage.Type.PHYSICAL,
	cooldown: int = 30,
	reach: float = 1.5
) -> void:
	min_damage = minimum
	max_damage = maxi(maximum, minimum)
	type = damage_type
	cooldown_ticks = maxi(cooldown, 1)
	range_tiles = reach


func duplicate_spec() -> AttackSpec:
	return AttackSpec.new(min_damage, max_damage, type, cooldown_ticks, range_tiles)
