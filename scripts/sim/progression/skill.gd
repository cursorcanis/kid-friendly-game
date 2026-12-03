class_name Skill
extends Resource
## One node in a class's skill tree. ARPG_SPEC.md section 4.4: twelve skills
## across three branches per class, one point per level, ranks scaling
## numerically.
##
## A Resource with @exported fields, per section 3, so the trees are data under
## resources/ rather than a table in code.
##
## Passives reuse StatKey and feed the same StatMods bag equipment does, so a
## skill point and an affix arrive at the character's stats through identical
## machinery. Actives carry their own cost and cooldown.

enum Kind {
	PASSIVE,
	ACTIVE,
}

@export var id: StringName = &""
@export var display_name: String = "Skill"
@export var description: String = ""

## Which class's tree this belongs to, as a ClassDef id.
@export var class_id: StringName = &""

## 0, 1 or 2. Section 4.4 wants three branches per class.
@export var branch: int = 0

## Position down the branch, 0 at the top. Also the gate: a skill at row N needs
## `row * POINTS_PER_ROW` points already spent in its own branch.
@export var row: int = 0

@export var max_rank: int = 5

@export var kind: Kind = Kind.PASSIVE

# --- passive ---

@export var stat: StatKey.Key = StatKey.Key.MAX_LIFE

## Added per rank. Rank 3 of a +4 life passive gives +12.
@export var value_per_rank: float = 1.0

# --- active ---

@export var mana_cost: int = 0

## Section 4.3: cooldowns are counted in ticks, never wall-clock seconds.
@export var cooldown_ticks: int = 60

@export var damage_type: Damage.Type = Damage.Type.PHYSICAL

## Percent of weapon damage dealt, per rank. 60 at rank 3 is 180% of a swing.
@export var damage_percent_per_rank: float = 60.0

## Tiles. An active with a radius above zero hits everything within it.
@export var radius_tiles: float = 0.0

@export var range_tiles: float = 1.6


func is_active() -> bool:
	return kind == Kind.ACTIVE


## Total value of the passive at `rank`. Zero for an unallocated skill.
func value_at(rank: int) -> float:
	return value_per_rank * float(clampi(rank, 0, max_rank))


func damage_percent_at(rank: int) -> float:
	return damage_percent_per_rank * float(clampi(rank, 0, max_rank))


## Line shown in the skill tree UI for a given rank.
##
## Reach is always shown and area only when there is one, because reach and area
## are what actually separate one active from another once a class has more than
## a single button. The Warden's three read as identical on damage, mana and
## cooldown alone, and a player choosing between them would be choosing blind.
func describe_rank(rank: int) -> String:
	if is_active():
		var line: String = "%.0f%% weapon damage   %d mana   %.1fs cooldown   %.1f tile reach" % [
			damage_percent_at(rank),
			mana_cost,
			float(cooldown_ticks) / float(World.TICK_RATE),
			range_tiles,
		]
		if radius_tiles > 0.0:
			line += "   %.1f tile area" % radius_tiles
		return line
	return "%s %s" % [
		StatKey.format_value(stat, value_at(rank)),
		StatKey.display_name(stat),
	]
