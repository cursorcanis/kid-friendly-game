class_name MonsterDef
extends Resource
## One monster type. ARPG_SPEC.md sections 3 and 4.7.
##
## Phase 2 hardcoded a single shambler in a static factory. Section 3 wants
## monsters as data, and section 4.7 wants five behaviour archetypes — which is
## five statlines and five sets of tuning numbers, far past what belongs in a
## factory function.
##
## Statlines here are the values at area level 1. Monster.from_def() scales
## them, so a definition stays readable rather than carrying a curve.

## Section 4.7's archetypes.
enum Archetype {
	MELEE_SWARM,      ## closes and swings; the Phase 2 behaviour
	RANGED,           ## keeps its distance and repositions when crowded
	CASTER,           ## fights at range and summons minions
	CHARGER,          ## closes in bursts, then swings hard
	SUPPORT,          ## hangs back and buffs nearby allies
}

@export var id: StringName = &""
@export var display_name: String = "Monster"
@export var archetype: Archetype = Archetype.MELEE_SWARM

# --- statline at area level 1 ---

@export var base_life: int = 34
@export var base_armor: int = 12
@export var crit_chance: float = 0.03
@export var speed: float = 2.6

@export var damage_min: int = 3
@export var damage_max: int = 7
@export var damage_type: Damage.Type = Damage.Type.PHYSICAL
@export var attack_cooldown_ticks: int = 48
@export var attack_range: float = 1.4

# --- senses ---

@export var aggro_radius: float = 7.0
@export var leash_radius: float = 14.0

## How close this wants to be. A ranged monster backs off below this; melee
## types leave it at zero and simply close.
@export var preferred_range: float = 0.0

## Flees below this fraction of life. Zero means it never runs.
@export var flee_below_life: float = 0.0

# --- archetype tuning ---

## CHARGER: speed multiplier while charging, and how long a charge lasts.
@export var charge_speed_multiplier: float = 2.6
@export var charge_ticks: int = 42
@export var charge_cooldown_ticks: int = 200

## CASTER: what it summons, how many, and how often.
@export var summon_id: StringName = &""
@export var summon_count: int = 2
@export var summon_cooldown_ticks: int = 300

## SUPPORT: radius it buffs within, and the percentage damage it grants.
@export var buff_radius: float = 5.0
@export var buff_damage_percent: float = 30.0
@export var buff_refresh_ticks: int = 90

# --- spawning ---

## Earliest area level this appears at, and its selection weight.
@export var min_area_level: int = 1
@export var spawn_weight: int = 100

## Bosses are placed deliberately by the generator, never rolled into a pack.
@export var is_boss: bool = false


func archetype_name() -> String:
	match archetype:
		Archetype.MELEE_SWARM: return "melee"
		Archetype.RANGED: return "ranged"
		Archetype.CASTER: return "caster"
		Archetype.CHARGER: return "charger"
		Archetype.SUPPORT: return "support"
	return "unknown"


## True for archetypes that want to stay away from the player.
func keeps_distance() -> bool:
	return preferred_range > 0.0
