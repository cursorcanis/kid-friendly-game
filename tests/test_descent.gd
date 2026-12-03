extends GutTest
## Level transitions via stairs, and monster spawning scaled by area level.
## ARPG_SPEC.md section 5 Phase 3, sections 4.6.
##
## Headless throughout: World.create_dungeon() builds a generated floor with no
## scene tree, which is the whole point of generators returning plain grids.

const SEED: int = 20260805


func _world() -> World:
	return World.create_dungeon(SEED, 1)


## Walks the player onto the stairs by ordering a move and stepping until it
## arrives. Returns false if it never got there.
func _walk_to_exit(world: World, max_ticks: int = 3000) -> bool:
	var target: Vector2i = world.level.exit
	var start_depth: int = world.depth
	assert_true(world.request_move(target), "move order to the stairs was refused")
	for _i: int in range(max_ticks):
		world.step()
		if world.depth != start_depth:
			return true
		# Monsters interrupt by killing us, which is a different test's problem.
		if not world.player.is_alive():
			return false
		if not world.player.is_moving() and world.player.tile() != target:
			# Re-issue: a monster may have been standing in the way.
			var _again: bool = world.request_move(target)
	return false


# --- a generated world is set up correctly -----------------------------------

func test_a_generated_world_starts_on_its_entrance() -> void:
	var world: World = _world()
	assert_not_null(world.level, "generated world should carry its level")
	assert_eq(world.depth, 1, "should start on floor 1")
	assert_eq(world.player.tile(), world.level.entrance, "player not on the entrance")
	assert_true(world.grid.is_walkable(world.player.tile()), "player spawned in a wall")


func test_a_generated_world_is_populated() -> void:
	var world: World = _world()
	assert_gt(world.monsters.size(), 0, "no monsters spawned")
	assert_eq(world.monsters.size(), world.level.monster_spawns.size(),
		"monster count should match the level's spawn list")
	for m: Monster in world.monsters:
		assert_true(world.grid.is_walkable(m.tile()),
			"%s spawned inside a wall at %s" % [m.display_name, str(m.tile())])


## Arriving already inside a pack is an ambush the player could not avoid, and
## on a descent chain it can kill repeatedly with no counterplay.
func test_nothing_spawns_on_top_of_the_entrance() -> void:
	for depth: int in range(1, 7):
		var level: Level = Dungeon.generate(SEED, depth)
		for spawn: Vector2i in level.monster_spawns:
			var distance: float = Vector2(spawn).distance_to(Vector2(level.entrance))
			assert_gte(distance, MonsterSpawner.ENTRANCE_SAFE_RADIUS,
				"depth %d: spawn %s only %.1f tiles from the entrance" % [
					depth, str(spawn), distance])


# --- descending --------------------------------------------------------------

func test_walking_onto_the_stairs_descends() -> void:
	var world: World = _world()
	var first_entrance: Vector2i = world.level.entrance
	assert_true(_walk_to_exit(world), "player never reached the stairs")

	assert_eq(world.depth, 2, "depth did not advance")
	assert_eq(world.descents, 1, "descent was not counted")
	assert_eq(world.player.tile(), world.level.entrance,
		"player should arrive on the new floor's entrance")
	assert_ne(world.level.entrance, first_entrance,
		"new floor reused the old entrance, so it probably was not regenerated")


## The descent runs through bands of four floors, each ending on its boss:
## forest, dungeon, desert, dungeon (the owner's choice, 2026-11-14), and inside
## a dungeon band the two dungeon generators alternate.
func test_descending_passes_through_the_bands() -> void:
	var world: World = _world()
	var seen: Array[Level.Kind] = [world.level.kind]
	for _i: int in range(27):
		assert_true(world.descend(), "descend refused")
		seen.append(world.level.kind)
	var F := Level.Kind.FOREST
	var R := Level.Kind.ROOMS
	var C := Level.Kind.CAVERN
	var D := Level.Kind.DESERT
	var K := Level.Kind.CASTLE
	var M := Level.Kind.MOUNTAIN
	assert_eq(seen, [F, F, F, F, R, C, R, C, D, D, D, D, K, K, K, K, M, M, M, M, R, C, R, C,
		F, F, F, F] as Array[Level.Kind])


func test_descending_replaces_the_monsters() -> void:
	var world: World = _world()
	var before: Array[Monster] = world.monsters.duplicate()
	assert_true(world.descend(), "descend refused")
	for m: Monster in world.monsters:
		assert_false(before.has(m), "a monster survived the descent")


func test_descending_keeps_the_player_alive_and_damaged() -> void:
	# Descending is not a heal. Taking the stairs at low life has to stay a
	# decision, so Phase 7's town hub is the thing that restores you, not a
	# staircase.
	var world: World = _world()
	world.player.stats.apply_damage(40)
	var life_before: int = world.player.stats.life
	assert_true(world.descend(), "descend refused")
	assert_eq(world.player.stats.life, life_before, "descending healed the player")


func test_arriving_does_not_immediately_descend_again() -> void:
	var world: World = _world()
	assert_true(world.descend(), "descend refused")
	var depth_after: int = world.depth
	world.step_many(30)
	assert_eq(world.depth, depth_after,
		"the player fell straight through the next floor as well")


func test_a_hand_authored_world_cannot_descend() -> void:
	var world := World.new(1, TestMap.build(), TestMap.SPAWN)
	assert_false(world.descend(), "a world with no level should refuse to descend")
	assert_eq(world.depth, 1, "depth changed without a level")


func test_descent_is_reproducible_for_a_seed() -> void:
	var a: World = World.create_dungeon(SEED, 1)
	var b: World = World.create_dungeon(SEED, 1)
	for _i: int in range(3):
		assert_true(a.descend(), "descend refused")
		assert_true(b.descend(), "descend refused")
	assert_eq(a.depth, b.depth, "depths diverged")
	assert_eq(a.level.entrance, b.level.entrance, "entrances diverged")
	assert_eq(a.level.exit, b.level.exit, "exits diverged")
	assert_eq(a.monsters.size(), b.monsters.size(), "monster counts diverged")


## Combat rolls draw from World.rng. If monster generation drew from the same
## stream, a fight on floor 1 would change what floor 2 contains.
func test_fighting_does_not_change_the_next_floor() -> void:
	var quiet: World = World.create_dungeon(SEED, 1)
	assert_true(quiet.descend(), "descend refused")
	var expected_entrance: Vector2i = quiet.level.entrance
	var expected_monsters: int = quiet.monsters.size()

	var busy: World = World.create_dungeon(SEED, 1)
	for _i: int in range(200):
		busy.rng.next_u32()
	assert_true(busy.descend(), "descend refused")

	assert_eq(busy.level.entrance, expected_entrance, "floor 2 layout shifted")
	assert_eq(busy.monsters.size(), expected_monsters, "floor 2 population shifted")


# --- area level scaling ------------------------------------------------------

func test_deeper_monsters_are_tougher() -> void:
	var shallow: Monster = Monster.make_shambler(Vector2i.ZERO, 1)
	var deep: Monster = Monster.make_shambler(Vector2i.ZERO, 8)
	assert_gt(deep.stats.max_life, shallow.stats.max_life, "life did not scale")
	assert_gt(deep.stats.armor, shallow.stats.armor, "armour did not scale")
	assert_gt(deep.attack.max_damage, shallow.attack.max_damage, "damage did not scale")
	assert_eq(deep.area_level, 8, "area level not recorded on the monster")


func test_monster_scaling_is_monotonic() -> void:
	var previous: int = 0
	for area_level: int in range(1, 13):
		var m: Monster = Monster.make_shambler(Vector2i.ZERO, area_level)
		assert_gte(m.stats.max_life, previous,
			"life fell going from area level %d" % (area_level - 1))
		previous = m.stats.max_life


func test_pack_count_grows_with_depth_then_caps() -> void:
	assert_eq(MonsterSpawner.pack_count(1), MonsterSpawner.BASE_PACKS,
		"area level 1 should get the base pack count")
	assert_gt(MonsterSpawner.pack_count(9), MonsterSpawner.pack_count(1),
		"pack count did not grow with depth")
	assert_eq(MonsterSpawner.pack_count(500), MonsterSpawner.MAX_PACKS,
		"pack count should cap")


func test_rare_monsters_appear_and_carry_modifiers() -> void:
	var rng := Rng.new(4)
	var rares: int = 0
	var total: int = 600
	for _i: int in range(total):
		var m: Monster = MonsterSpawner.make_monster(Vector2i.ZERO, 3, rng)
		if not m.is_rare():
			assert_eq(m.modifiers.size(), 0, "a common monster carried modifiers")
			assert_eq(m.loot_bonus, 1.0, "a common monster had a loot bonus")
			continue
		rares += 1
		assert_eq(m.modifiers.size(), MonsterSpawner.RARE_MODIFIER_COUNT,
			"rare should roll exactly %d modifiers" % MonsterSpawner.RARE_MODIFIER_COUNT)
		assert_gt(m.loot_bonus, 1.0, "rare should roll better loot")
		assert_ne(m.full_name(), m.display_name, "rare name should include its modifiers")
		# Modifiers are drawn without replacement.
		assert_ne(m.modifiers[0], m.modifiers[1], "the same modifier rolled twice")

	assert_gt(rares, 0, "no rare monsters in %d rolls" % total)
	assert_lt(float(rares) / float(total), 0.5, "rare monsters are not rare")


func test_a_rare_is_tougher_than_its_common_counterpart() -> void:
	var common: Monster = Monster.make_shambler(Vector2i.ZERO, 5)
	# Seed chosen so the first roll is a rare; asserted rather than assumed.
	var rng := Rng.new(4)
	var rare: Monster = null
	for _i: int in range(400):
		var m: Monster = MonsterSpawner.make_monster(Vector2i.ZERO, 5, rng)
		if m.is_rare():
			rare = m
			break
	assert_not_null(rare, "never rolled a rare to compare")
	if rare != null:
		assert_gt(rare.stats.max_life, common.stats.max_life,
			"a rare should out-stat its common counterpart")
		assert_eq(rare.stats.life, rare.stats.max_life,
			"rare life multiplier left it starting damaged")
