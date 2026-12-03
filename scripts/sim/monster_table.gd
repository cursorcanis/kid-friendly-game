class_name MonsterTable
extends Resource
## Every monster type, as one data file. Same reasoning as AffixTable: one
## ordered array, so the seed contract does not depend on filesystem order.

@export var monsters: Array[MonsterDef] = []


func find(monster_id: StringName) -> MonsterDef:
	for entry: MonsterDef in monsters:
		if entry != null and entry.id == monster_id:
			return entry
	return null


## Non-boss monsters that may appear at `area_level`, in table order.
func candidates(area_level: int) -> Array[MonsterDef]:
	var out: Array[MonsterDef] = []
	for entry: MonsterDef in monsters:
		if entry == null or entry.is_boss:
			continue
		if area_level >= entry.min_area_level:
			out.append(entry)
	return out


func bosses() -> Array[MonsterDef]:
	var out: Array[MonsterDef] = []
	for entry: MonsterDef in monsters:
		if entry != null and entry.is_boss:
			out.append(entry)
	return out


## Weighted pick from the candidates at `area_level`.
func pick(area_level: int, rng: Rng) -> MonsterDef:
	var pool: Array[MonsterDef] = candidates(area_level)
	if pool.is_empty():
		return null
	var total: int = 0
	for entry: MonsterDef in pool:
		total += maxi(entry.spawn_weight, 0)
	if total <= 0:
		return pool[0]
	var roll: int = rng.next_range_i(0, total - 1)
	for entry: MonsterDef in pool:
		roll -= maxi(entry.spawn_weight, 0)
		if roll < 0:
			return entry
	return pool[pool.size() - 1]


## The boss for a given floor, chosen by depth rather than rolled, so a seed
## always meets the same boss on the same floor and the rotation is legible.
func boss_for_depth(depth: int) -> MonsterDef:
	var pool: Array[MonsterDef] = bosses()
	if pool.is_empty():
		return null
	return pool[(BossRules.boss_index(depth) - 1) % pool.size()]
