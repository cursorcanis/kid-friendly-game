class_name Combatant
extends Actor
## An Actor that can fight. Still a plain object with no Node.
##
## Extends Actor rather than composing with it: ARPG_SPEC.md section 3 says a
## simple component-ish structure is fine and explicitly forbids building a
## general-purpose ECS. Everything that fights also moves, so inheritance is
## honest here.

enum Team {
	PLAYER,
	MONSTER,
}

var stats: Stats
var attack: AttackSpec

## Status effects currently riding on this combatant (ARPG_SPEC.md section 4.3).
var statuses: StatusSet = StatusSet.new()
var team: Team = Team.MONSTER

## Display name. Original content only (ARPG_SPEC.md section 1).
var display_name: String = "combatant"

var _cooldown: int = 0


func _init(start_tile: Vector2i = Vector2i.ZERO) -> void:
	super(start_tile)
	stats = Stats.new()
	attack = AttackSpec.new()


func is_alive() -> bool:
	return stats.is_alive()


## Ticks remaining before this combatant may swing again.
func cooldown_remaining() -> int:
	return _cooldown


func is_ready_to_attack() -> bool:
	return _cooldown <= 0 and is_alive()


## Called once per simulation tick, before any attack is attempted.
func tick_cooldown() -> void:
	if _cooldown > 0:
		_cooldown -= 1


func start_cooldown() -> void:
	_cooldown = attack.cooldown_ticks


func reset_cooldown() -> void:
	_cooldown = 0


## Distance to another combatant in tiles, measured on the fractional position
## so a target half a tile away is not treated as a whole tile away.
func distance_to(other: Combatant) -> float:
	return pos.distance_to(other.pos)


func in_attack_range(other: Combatant) -> bool:
	return distance_to(other) <= attack.range_tiles


## Swings at `target`. The caller is responsible for having checked
## is_ready_to_attack() and in_attack_range(); this applies the result
## unconditionally so the pipeline stays the single source of truth.
func strike(target: Combatant, rng: Rng) -> DamageResult:
	# The target's shock (section 4.3) is a multiplicative modifier on the damage
	# it takes, so it is read here and handed to the pipeline rather than being
	# applied to the result afterwards — after mitigation it would be amplifying
	# the wrong number.
	var result: DamageResult = Damage.resolve(
		attack, stats, target.stats, rng, target.statuses.damage_taken_multiplier())
	result.amount = target.stats.apply_damage(result.amount)
	start_cooldown()
	return result
