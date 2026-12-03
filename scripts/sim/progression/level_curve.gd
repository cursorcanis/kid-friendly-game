class_name LevelCurve
extends RefCounted
## Experience thresholds for levels 1 to 60. ARPG_SPEC.md section 4.4.
##
## The table is computed once and cached rather than written out by hand: 60
## hand-typed numbers is 60 chances to fat-finger one, and a non-monotonic
## threshold would make a level unreachable in a way no test would obviously
## catch. The formula is the authored artefact; the table is derived from it.

const MAX_LEVEL: int = 60

## Section 4.4: five attribute points per level.
const ATTRIBUTE_POINTS_PER_LEVEL: int = 5

## Section 4.4: one skill point per level. Level 1 grants none — the first point
## arrives on reaching level 2, so a fresh character starts with an empty tree.
const SKILL_POINTS_PER_LEVEL: int = 1

## XP to get from level 1 to level 2. Everything else scales off this.
const BASE_XP: float = 60.0

## Superlinear so later levels take longer, but gently enough that level 60 is
## reachable rather than ceremonial.
const CURVE_EXPONENT: float = 1.55

static var _totals: PackedInt64Array = PackedInt64Array()


## Cumulative XP required to *have reached* `level`. Level 1 is 0.
static func total_xp_for(level: int) -> int:
	_ensure_table()
	var clamped: int = clampi(level, 1, MAX_LEVEL)
	return _totals[clamped - 1]


## XP needed to step from `level` to `level + 1`, or 0 at the cap.
static func xp_to_next(level: int) -> int:
	if level >= MAX_LEVEL:
		return 0
	return total_xp_for(level + 1) - total_xp_for(level)


## The level a total XP amount corresponds to.
static func level_for_xp(total_xp: int) -> int:
	_ensure_table()
	# Linear scan rather than a binary search: the table is 60 entries and this
	# is called once per XP gain, not per tick.
	var level: int = MAX_LEVEL
	while level > 1 and total_xp < _totals[level - 1]:
		level -= 1
	return level


## Progress through the current level, 0.0 just after levelling and approaching
## 1.0 just before the next. Always 1.0 at the cap.
static func progress_within_level(total_xp: int) -> float:
	var level: int = level_for_xp(total_xp)
	if level >= MAX_LEVEL:
		return 1.0
	var floor_xp: int = total_xp_for(level)
	var span: int = xp_to_next(level)
	if span <= 0:
		return 1.0
	return clampf(float(total_xp - floor_xp) / float(span), 0.0, 1.0)


static func attribute_points_for_level(level: int) -> int:
	return maxi(level - 1, 0) * ATTRIBUTE_POINTS_PER_LEVEL


static func skill_points_for_level(level: int) -> int:
	return maxi(level - 1, 0) * SKILL_POINTS_PER_LEVEL


static func _ensure_table() -> void:
	if not _totals.is_empty():
		return
	_totals.resize(MAX_LEVEL)
	_totals[0] = 0
	var running: float = 0.0
	for level: int in range(2, MAX_LEVEL + 1):
		running += BASE_XP * pow(float(level - 1), CURVE_EXPONENT)
		# Rounded per step rather than at the end, so the stored totals are
		# exactly what xp_to_next() differences produce and the two can never
		# disagree by a rounding unit.
		_totals[level - 1] = roundi(running)


## Experience a monster of `monster_level` is worth to a character of
## `player_level`.
##
## Reward decays as the player outlevels the monster, so grinding floor 1 at
## level 40 stops being viable — but it never reaches zero, because a kill that
## grants literally nothing reads as a bug rather than as a diminishing return.
static func xp_reward(monster_level: int, player_level: int) -> int:
	# Was 8 + 5 per level. The balance pass found characters arriving at depth 4
	# still around level 4, so they were meeting tier-3 monsters with a level-4
	# statline and never got ahead of the curve. An ARPG wants the opposite
	# shape: the early floors are out-levelled quickly and the pressure arrives
	# later, from depth rather than from the first hour.
	var base: float = 14.0 + 8.0 * float(maxi(monster_level, 1) - 1)
	var gap: int = player_level - monster_level
	var decay: float = 1.0
	if gap > 0:
		decay = maxf(0.1, 1.0 - 0.12 * float(gap))
	return maxi(1, roundi(base * decay))
