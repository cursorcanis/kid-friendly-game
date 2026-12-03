class_name MonsterSpawner
extends RefCounted
## Places monster packs on a generated level and rolls their stats against the
## area level. ARPG_SPEC.md section 4.6.
##
## Split in two on purpose. `choose_spawns` runs during generation and only
## decides *tiles*, so LevelValidator can check "no monsters spawned inside
## walls" on the level as data. `populate` turns those tiles into live Monsters
## and is what World calls on arrival.

## Packs per level, before the area-level bonus.
const BASE_PACKS: int = 4

## One extra pack every this many area levels.
##
## Was 2. Monster count drives the cost of a floor twice over — more monsters to
## kill, and a longer floor spent being hit by them — so it compounds roughly
## quadratically into damage taken. Halving its growth was the single change
## that moved floors 3-10 from unclearable to survivable.
const LEVELS_PER_EXTRA_PACK: int = 4
const MAX_PACKS: int = 14

const MIN_PACK_SIZE: int = 2
const MAX_PACK_SIZE: int = 5

## Tiles around a pack's anchor that its members may occupy.
const PACK_SPREAD: int = 2

## No pack may anchor closer than this to the entrance. Arriving on a new floor
## already inside a pack's aggro radius reads as an ambush the player had no way
## to avoid, and on a descent chain it can chain-kill.
const ENTRANCE_SAFE_RADIUS: float = 9.0

## Chance any given monster is rare (section 4.6's "occasional").
const RARE_CHANCE: float = 0.07

## Rare monsters roll this many modifiers, get a life multiplier, and a boosted
## loot roll. Names are invented for this project (section 1).
const RARE_MODIFIER_COUNT: int = 2
const RARE_LIFE_MULTIPLIER: float = 2.4
const RARE_LOOT_BONUS: float = 3.0

const MODIFIERS: Array[String] = [
	"Ironhide",
	"Brutal",
	"Fleetfooted",
	"Bloated",
	"Keen",
]


## Decides where packs stand and writes the tiles onto `level.monster_spawns`.
## Only ever picks cells that are floor and reachable from the entrance, so the
## validator's spawn checks pass by construction.
static func choose_spawns(level: Level, rng: Rng) -> void:
	level.monster_spawns = []
	level.spawn_packs = []
	var grid: TileGrid = level.grid
	var reachable: PackedByteArray = GridRegions.reachable_mask(grid, level.entrance)

	# Candidates are the reachable floor cells far enough from the entrance.
	var candidates := PackedInt32Array()
	for index: int in range(grid.cell_count()):
		if reachable[index] != 1:
			continue
		var tile: Vector2i = grid.index_to_tile(index)
		if Vector2(tile).distance_to(Vector2(level.entrance)) < ENTRANCE_SAFE_RADIUS:
			continue
		candidates.append(index)
	if candidates.is_empty():
		return

	var packs: int = pack_count(level.area_level)
	var taken := {}
	for pack_index: int in range(packs):
		var anchor_index: int = candidates[rng.next_range_i(0, candidates.size() - 1)]
		var anchor: Vector2i = grid.index_to_tile(anchor_index)
		var size: int = rng.next_range_i(MIN_PACK_SIZE, max_pack_size(level.area_level))

		for _member: int in range(size):
			var tile: Vector2i = _scatter(grid, rng, anchor, reachable, level.entrance)
			if tile.x < 0:
				continue
			var key: int = grid.tile_to_index(tile)
			# One monster per tile: World.monster_at_tile resolves a click to a
			# single target, so stacked spawns would make one unclickable.
			if taken.has(key):
				continue
			taken[key] = true
			level.monster_spawns.append(tile)
			level.spawn_packs.append(pack_index)


## The first floor is the one a new character meets at level 1 with nothing
## equipped, so its packs are smaller and none of its monsters is rare
## (2026-11-15). `--autopsy`
## (NOTES.md, "What kills the Kestrel on floor 1") found every depth-1 death to
## be the same one: three to six shamblers in reach at once, often with a rare
## of 81-121 life among them. One pack fewer did nothing about that, because it
## is the size of the pack you meet that kills, not how many there are -- and
## taking the pack away cost the Warden loot it needed at the first boss, so the
## count was put back (NOTES.md, "Floor 1, settled").
const FIRST_FLOOR_MAX_PACK_SIZE: int = 3


static func pack_count(area_level: int) -> int:
	var extra: int = int(float(maxi(area_level, 1) - 1) / float(LEVELS_PER_EXTRA_PACK))
	return mini(BASE_PACKS + extra, MAX_PACKS)


static func max_pack_size(area_level: int) -> int:
	return FIRST_FLOOR_MAX_PACK_SIZE if area_level <= 1 else MAX_PACK_SIZE


## A walkable, reachable tile within PACK_SPREAD of `anchor`, or (-1,-1) if the
## anchor is too hemmed in to find one.
static func _scatter(
	grid: TileGrid,
	rng: Rng,
	anchor: Vector2i,
	reachable: PackedByteArray,
	entrance: Vector2i
) -> Vector2i:
	for _attempt: int in range(8):
		var tile: Vector2i = anchor + Vector2i(
			rng.next_range_i(-PACK_SPREAD, PACK_SPREAD),
			rng.next_range_i(-PACK_SPREAD, PACK_SPREAD))
		if not grid.is_walkable(tile):
			continue
		if reachable[grid.tile_to_index(tile)] != 1:
			continue
		# The anchor cleared the entrance by ENTRANCE_SAFE_RADIUS, but a member
		# scattered up to PACK_SPREAD tiles off it can still land inside — so
		# the check has to be repeated per member, not just per pack.
		if Vector2(tile).distance_to(Vector2(entrance)) < ENTRANCE_SAFE_RADIUS:
			continue
		return tile
	# Falling back to the anchor is safe: it came from the candidate list, so it
	# is already known walkable and reachable.
	return anchor


## Builds live monsters for every tile `choose_spawns` picked.
##
## `table` is optional so the Phase 3 tests that predate monster data still get
## shamblers; when supplied, the archetype is rolled from it.
static func populate(level: Level, rng: Rng, table: MonsterTable = null) -> Array[Monster]:
	var out: Array[Monster] = []
	for i: int in range(level.monster_spawns.size()):
		var monster: Monster = make_monster(
			level.monster_spawns[i], level.area_level, rng, table)
		# Pack membership drives section 4.7's cohesion. Spawns were laid down
		# pack by pack, so contiguous runs of the list share an anchor — the
		# pack index is recorded here rather than recomputed from distance,
		# which would merge two packs that happened to be placed near each other.
		monster.pack_id = level.spawn_packs[i] if i < level.spawn_packs.size() else -1
		out.append(monster)

	# Section 4.6: a boss every fourth floor.
	if table != null and BossRules.is_boss_floor(level.depth) and level.boss_tile.x >= 0:
		var boss_def: MonsterDef = table.boss_for_depth(level.depth)
		if boss_def != null:
			var boss: Monster = Monster.from_def(boss_def, level.boss_tile, level.area_level)
			boss.pack_id = -1
			out.append(boss)
	return out


static func make_monster(
	tile: Vector2i,
	area_level: int,
	rng: Rng,
	table: MonsterTable = null
) -> Monster:
	var monster: Monster = null
	if table != null:
		var definition: MonsterDef = table.pick(area_level, rng)
		if definition != null:
			monster = Monster.from_def(definition, tile, area_level)
	if monster == null:
		monster = Monster.make_shambler(tile, area_level)
	# The rarity roll is always drawn, for the same reason the crit roll in
	# Damage.resolve() is: a conditional draw would make the RNG stream depend
	# on level contents, and two runs of one seed would diverge.
	var roll: float = rng.next_float()
	# No rares on the first floor. The roll is still drawn, so the stream does
	# not depend on the depth.
	if roll < RARE_CHANCE and area_level > 1:
		_make_rare(monster, rng)
	return monster


static func _make_rare(monster: Monster, rng: Rng) -> void:
	monster.rarity = Monster.Rarity.RARE
	monster.loot_bonus = RARE_LOOT_BONUS
	monster.stats.max_life = int(float(monster.stats.max_life) * RARE_LIFE_MULTIPLIER)
	monster.stats.heal_full()

	var pool: Array[String] = MODIFIERS.duplicate()
	for _i: int in range(mini(RARE_MODIFIER_COUNT, pool.size())):
		var pick: int = rng.next_range_i(0, pool.size() - 1)
		var name: String = pool[pick]
		pool.remove_at(pick)
		monster.modifiers.append(name)
		_apply_modifier(monster, name)


static func _apply_modifier(monster: Monster, name: String) -> void:
	match name:
		"Ironhide":
			monster.stats.armor += 25
		"Brutal":
			monster.attack = AttackSpec.new(
				int(float(monster.attack.min_damage) * 1.4),
				int(float(monster.attack.max_damage) * 1.4),
				monster.attack.type,
				monster.attack.cooldown_ticks,
				monster.attack.range_tiles)
		"Fleetfooted":
			monster.speed *= 1.35
		"Bloated":
			monster.stats.max_life = int(float(monster.stats.max_life) * 1.5)
			monster.stats.heal_full()
		"Keen":
			monster.stats.crit_chance += 0.15
