class_name ClassDef
extends Resource
## One playable class. ARPG_SPEC.md section 4.4 wants three, with genuinely
## different playstyles and starting skills, and section 1 requires the names to
## be invented rather than borrowed.
##
## The playstyle difference is carried by three things together: the starting
## attributes, the base statline, and which branch of the tree is worth walking.
## A class whose only difference is its numbers is not a different playstyle, so
## each also opens with a different active skill.

@export var id: StringName = &""
@export var display_name: String = "Class"

## One line for the class-select screen.
@export var tagline: String = ""

@export var start_might: int = 5
@export var start_agility: int = 5
@export var start_focus: int = 5
@export var start_vigor: int = 5

@export var base_life: int = 100
@export var base_mana: int = 40
@export var base_armor: int = 10

## Tiles per second before any modifier.
@export var base_speed: float = 4.5

@export var base_crit_chance: float = 0.05
@export var base_crit_multiplier: float = 1.5

## Unarmed swing, used when the main hand is empty.
@export var unarmed_min: int = 3
@export var unarmed_max: int = 6
@export var unarmed_cooldown_ticks: int = 30

## The item base this class opens with, equipped at character creation.
@export var starting_weapon_id: StringName = &""
## An off-hand item to open with, or none (2026-12-03: the Squire's bin lid).
@export var starting_offhand_id: StringName = &""

## How strong the monsters are while this class is played, as shares of their
## normal life and damage. 1.0 for the three ordinary classes; the Squire plays
## an easier game (owner, 2026-12-03: "tougher health and easier characters,
## so that a kid can play it without much difficulty"). Applied by World as
## each floor is populated and each minion summoned.
@export var monster_life_scale: float = 1.0
@export var monster_damage_scale: float = 1.0

## Section 4.4: "three classes with genuinely different playstyles and starting
## skills". This skill starts at rank 1 without costing a point.
@export var starting_skill_id: StringName = &""

## Mana restored per second, as a fraction of maximum. Casters recover faster;
## a melee class that never spends mana does not need to.
@export var mana_regen_percent: float = 3.0

## Life restored per second, as a fraction of maximum.
##
## Without this the game had no life recovery at all outside levelling up,
## dying, and a Mending shrine — so damage taken accumulated across a whole
## floor against a fixed pool, and `tools/bench_balance.gd` could not get any
## class past floor 2. It is a percentage of maximum rather than a flat rate so
## it keeps pace with a life pool that grows with Vigor and gear, instead of
## silently becoming irrelevant by depth 20.
##
## Deliberately slow enough to be useless mid-fight: this is what lets a
## character walk into the next pack whole, not what saves them from the one
## they are in. **Measured, that intent does not hold for the Warden** --
## `bench_balance.gd --burst` puts its realised recovery at 5.92 life a second
## against 4.62 taken per second of combat, so it gains ground while fighting and
## cannot be worn down at all. For the other two the intent holds.
##
## **This number is not comparable between classes.** It multiplies `max_life`,
## so absolute recovery is `base_life x pct` and a class with a smaller pool
## recovers more slowly at the same percentage. The original 2.5 / 2.0 / 1.6
## against pools of 130 / 96 / 88 expressed an intended 1 : 0.80 : 0.64 and
## delivered 1 : 0.59 : 0.43 -- the percentage amplified the pool spread instead
## of being independent of it. Convert to life-per-second before comparing two
## classes or changing one.
@export var life_regen_percent: float = 1.2


func starting_attributes() -> Attributes:
	return Attributes.new(start_might, start_agility, start_focus, start_vigor)


func describe() -> String:
	return "%s — %s" % [display_name, tagline]
