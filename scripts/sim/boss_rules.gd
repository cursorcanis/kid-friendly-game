class_name BossRules
extends RefCounted
## Boss cadence, phases and telegraphs. ARPG_SPEC.md section 4.6: "a boss every
## 4 levels, with a telegraphed multi-phase attack pattern".
##
## The numbers live here rather than on MonsterDef because they are rules about
## how bosses work, not about which boss this is — every boss shares them, and a
## per-boss copy is a per-boss chance to get the telegraph wrong.

## Section 4.6: every fourth floor.
const FLOORS_PER_BOSS: int = 4

## Life fractions at which the boss moves to its next phase. Three phases.
const PHASE_THRESHOLDS: Array[float] = [0.66, 0.33]
const PHASE_COUNT: int = 3

## Ticks the boss spends winding up before its special lands. This is the
## telegraph: the whole point is that the player can see it coming and move, so
## it has to be long enough to react to. Shorter phases wind up faster.
const TELEGRAPH_TICKS: Array[int] = [72, 60, 48]

## Ticks between specials, per phase. A boss deeper into the fight uses its
## special more often.
const SPECIAL_COOLDOWN_TICKS: Array[int] = [300, 240, 180]

## The special's damage as a multiple of a normal swing, and its radius.
const SPECIAL_DAMAGE_MULTIPLIER: Array[float] = [1.8, 2.2, 2.8]
const SPECIAL_RADIUS: float = 3.2

## The boss's ordinary swing has a wind-up too (2026-11-18). Every other attack
## in the game lands on the tick it is declared, so a boss's sword could only be
## out-lasted, never avoided, and `--autopsy` found the Kestrel losing every
## first-boss fight as a pure damage race (NOTES.md). Now the boss roots and
## raises its weapon for this many ticks -- a third of a second, about a human
## reaction and a step -- and the blow lands only if the player is still within
## reach (plus SWING_GRACE) when it falls. A swing that misses is spent.
const SWING_WINDUP_TICKS: int = 21
const SWING_GRACE: float = 0.2

## Statline multipliers applied on top of the area-level scaling, so a boss is a
## genuine wall rather than a slightly larger monster.
const BOSS_LIFE_MULTIPLIER: float = 9.0
const BOSS_DAMAGE_MULTIPLIER: float = 1.6
const BOSS_LOOT_BONUS: float = 8.0

## Bosses are worth several ordinary kills.
const BOSS_XP_MULTIPLIER: int = 12


static func is_boss_floor(depth: int) -> bool:
	return depth > 0 and depth % FLOORS_PER_BOSS == 0


## How many boss floors have been passed at `depth`, 1-based. Used to pick which
## boss appears, so the same seed meets the same boss on the same floor.
static func boss_index(depth: int) -> int:
	@warning_ignore("integer_division")
	var index: int = depth / FLOORS_PER_BOSS
	return maxi(index, 1)


## Phase from remaining life fraction: 0 while healthy, rising as it drops.
static func phase_for_life(fraction: float) -> int:
	var phase: int = 0
	for threshold: float in PHASE_THRESHOLDS:
		if fraction < threshold:
			phase += 1
	return mini(phase, PHASE_COUNT - 1)


static func telegraph_ticks(phase: int) -> int:
	return TELEGRAPH_TICKS[clampi(phase, 0, PHASE_COUNT - 1)]


static func special_cooldown(phase: int) -> int:
	return SPECIAL_COOLDOWN_TICKS[clampi(phase, 0, PHASE_COUNT - 1)]


static func special_multiplier(phase: int) -> float:
	return SPECIAL_DAMAGE_MULTIPLIER[clampi(phase, 0, PHASE_COUNT - 1)]
