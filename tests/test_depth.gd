extends GutTest
## Phase 6. ARPG_SPEC.md section 4.3 (status effects), 4.6 (bosses, set-pieces),
## 4.5 (sockets and gems) and 4.7 (the remaining monster archetypes).


func _arena(player_tile: Vector2i, monster_tile: Vector2i) -> World:
	var grid := TileGrid.new(24, 24, TileGrid.Cell.FLOOR)
	var world := World.new(9182, grid, player_tile)
	world.add_monster(Monster.make_shambler(monster_tile))
	return world


func _monsters() -> MonsterTable:
	return LootTables.monsters()


func _bases() -> ItemBaseTable:
	return LootTables.bases()


# --- status effects (section 4.3) --------------------------------------------

## Section 4.3 asks for a resistance stat and at least one status effect per
## damage type. Every type must map to something.
func test_every_damage_type_has_a_status_effect() -> void:
	var seen := {}
	for type: int in range(Damage.TYPE_COUNT):
		var kind: StatusEffect.Kind = StatusEffect.for_damage_type(type as Damage.Type)
		seen[kind] = true
		# And it must map back, so a burn is still fire damage.
		assert_eq(StatusEffect.damage_type_of(kind), type as Damage.Type,
			"damage type %d does not round-trip through its effect" % type)
	assert_eq(seen.size(), StatusEffect.KIND_COUNT,
		"two damage types share one effect; each should have its own")


func test_burn_deals_damage_over_time() -> void:
	var target: Combatant = Combatant.new(Vector2i.ZERO)
	target.stats = Stats.new(500)
	var applied: StatusEffect = StatusRules.apply_from_hit(target, Damage.Type.FIRE, 40)
	assert_not_null(applied, "a fire hit should burn")
	assert_true(target.statuses.has(StatusEffect.Kind.BURN), "no burn applied")

	var total: int = 0
	for _i: int in range(StatusRules.BURN_TICKS):
		var by_type: PackedInt32Array = target.statuses.advance()
		total += by_type[Damage.Type.FIRE]
	assert_gt(total, 0, "the burn dealt nothing over its whole duration")
	assert_false(target.statuses.has(StatusEffect.Kind.BURN), "the burn never expired")


## Regeneration and damage over time share a trap: a per-tick fraction under 1.0
## truncates to zero and the effect silently does nothing at all.
func test_a_weak_damage_over_time_still_deals_damage() -> void:
	var effect := StatusEffect.new(StatusEffect.Kind.BURN, 300, 2.0)
	var per_tick: float = 2.0 / float(World.TICK_RATE)
	assert_lt(per_tick, 1.0, "fixture assumes a sub-1 per-tick value")
	var total: int = 0
	for _i: int in range(300):
		total += effect.advance()
	assert_gt(total, 0, "the fraction was truncated away and nothing was dealt")


func test_chill_slows_and_shock_amplifies() -> void:
	var target: Combatant = Combatant.new(Vector2i.ZERO)
	target.stats = Stats.new(200)

	assert_eq(target.statuses.slow_fraction(), 0.0, "unchilled should not be slowed")
	assert_eq(target.statuses.damage_taken_multiplier(), 1.0, "unshocked should be neutral")

	var _chill: StatusEffect = StatusRules.apply_from_hit(target, Damage.Type.COLD, 20)
	var _shock: StatusEffect = StatusRules.apply_from_hit(target, Damage.Type.LIGHTNING, 20)
	assert_gt(target.statuses.slow_fraction(), 0.0, "chill did not slow")
	assert_gt(target.statuses.damage_taken_multiplier(), 1.0, "shock did not amplify")


## Section 4.3 singles poison out as "stacking". Everything else must refresh,
## or standing in fire twice quietly runs two burns at once.
func test_only_poison_stacks() -> void:
	var target: Combatant = Combatant.new(Vector2i.ZERO)
	target.stats = Stats.new(500)

	for _i: int in range(3):
		var _p: StatusEffect = StatusRules.apply_from_hit(target, Damage.Type.POISON, 30)
	var poison: StatusEffect = target.statuses.find(StatusEffect.Kind.POISON)
	assert_eq(poison.stack_count, 3, "poison did not stack")

	for _i: int in range(3):
		var _b: StatusEffect = StatusRules.apply_from_hit(target, Damage.Type.FIRE, 30)
	var burn: StatusEffect = target.statuses.find(StatusEffect.Kind.BURN)
	assert_eq(burn.stack_count, 1, "burn stacked when it should refresh")


func test_poison_stacks_are_capped() -> void:
	var target: Combatant = Combatant.new(Vector2i.ZERO)
	target.stats = Stats.new(9999)
	for _i: int in range(StatusEffect.MAX_STACKS * 3):
		var _p: StatusEffect = StatusRules.apply_from_hit(target, Damage.Type.POISON, 30)
	assert_eq(target.statuses.find(StatusEffect.Kind.POISON).stack_count,
		StatusEffect.MAX_STACKS, "poison stacks ran away")


func test_shock_raises_damage_taken_through_the_pipeline() -> void:
	var attacker := Stats.new(100)
	var defender := Stats.new(1000)
	var spec := AttackSpec.new(50, 50, Damage.Type.PHYSICAL, 30, 1.5)

	var plain: DamageResult = Damage.resolve(spec, attacker, defender, Rng.new(3), 1.0)
	var shocked: DamageResult = Damage.resolve(spec, attacker, defender, Rng.new(3), 1.5)
	assert_gt(shocked.amount, plain.amount, "shock did not increase the damage taken")


func test_chill_actually_slows_movement_in_the_world() -> void:
	var world: World = _arena(Vector2i(3, 3), Vector2i(20, 20))
	world.monsters[0].aggro_radius = 0.0
	assert_true(world.request_move(Vector2i(3, 20)), "move refused")
	world.step_many(30)
	var travelled_free: float = world.player.pos.distance_to(Vector2(3, 3))

	var chilled: World = _arena(Vector2i(3, 3), Vector2i(20, 20))
	chilled.monsters[0].aggro_radius = 0.0
	var _c: StatusEffect = StatusRules.apply_from_hit(chilled.player, Damage.Type.COLD, 30)
	assert_true(chilled.request_move(Vector2i(3, 20)), "move refused")
	chilled.step_many(30)
	var travelled_chilled: float = chilled.player.pos.distance_to(Vector2(3, 3))

	assert_lt(travelled_chilled, travelled_free, "a chilled player moved just as far")


## An expired slow must leave no trace. Scaling `speed` in place and dividing it
## back out afterwards drifts, which is why the multiplier is separate.
func test_an_expired_chill_restores_full_speed() -> void:
	var world: World = _arena(Vector2i(3, 3), Vector2i(20, 20))
	world.monsters[0].aggro_radius = 0.0
	var before: float = world.player.speed
	var _c: StatusEffect = StatusRules.apply_from_hit(world.player, Damage.Type.COLD, 30)
	world.step_many(StatusRules.CHILL_TICKS + 5)
	assert_false(world.player.statuses.has(StatusEffect.Kind.CHILL), "chill never expired")
	assert_eq(world.player.speed, before, "base speed was mutated by the slow")
	assert_almost_eq(world.player.speed_multiplier, 1.0, 0.001,
		"the slow left a residue behind")


## Phase 4 rolled FLAT_FIRE and friends and nothing ever dealt them, because a
## weapon swing is physical. This is the test that says they land now.
func test_flat_elemental_damage_is_actually_dealt() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(100000)
	world.player.base_stats.set_flat_added(Damage.Type.FIRE, 25)
	world.player.recompute()

	assert_true(world.request_attack(monster), "attack refused")
	world.step()

	var fire_hits: int = 0
	for e: CombatEvent in world.events:
		if e.result.type == Damage.Type.FIRE:
			fire_hits += 1
	assert_gt(fire_hits, 0, "flat fire damage never produced a fire hit")
	assert_true(monster.statuses.has(StatusEffect.Kind.BURN),
		"a fire rider should have set the target burning")


# --- monster archetypes (section 4.7) ----------------------------------------

func test_all_five_archetypes_exist_in_the_data() -> void:
	var seen := {}
	for entry: MonsterDef in _monsters().monsters:
		seen[entry.archetype] = true
	for archetype: int in [
		MonsterDef.Archetype.MELEE_SWARM, MonsterDef.Archetype.RANGED,
		MonsterDef.Archetype.CASTER, MonsterDef.Archetype.CHARGER,
		MonsterDef.Archetype.SUPPORT,
	]:
		assert_true(seen.has(archetype), "no monster uses archetype %d" % archetype)


func test_monster_definitions_are_well_formed() -> void:
	var ids := {}
	for entry: MonsterDef in _monsters().monsters:
		assert_false(ids.has(entry.id), "duplicate monster id %s" % entry.id)
		ids[entry.id] = true
		assert_gt(entry.base_life, 0, "%s has no life" % entry.id)
		assert_gte(entry.damage_max, entry.damage_min, "%s has inverted damage" % entry.id)
		assert_gt(entry.attack_cooldown_ticks, 0, "%s attacks instantly" % entry.id)
		# The leash has to exceed the aggro radius or the monster pendulums.
		assert_gt(entry.leash_radius, entry.aggro_radius,
			"%s would pendulum: leash %.1f <= aggro %.1f" % [
				entry.id, entry.leash_radius, entry.aggro_radius])
		if entry.archetype == MonsterDef.Archetype.CASTER:
			assert_ne(entry.summon_id, &"", "caster %s summons nothing" % entry.id)
			assert_not_null(_monsters().find(entry.summon_id),
				"%s summons unknown %s" % [entry.id, entry.summon_id])


func test_ranged_monsters_keep_their_distance() -> void:
	for entry: MonsterDef in _monsters().monsters:
		if entry.archetype == MonsterDef.Archetype.RANGED \
				or entry.archetype == MonsterDef.Archetype.CASTER:
			assert_gt(entry.preferred_range, 0.0,
				"%s is ranged but wants to stand on the player" % entry.id)
			assert_gt(entry.attack_range, entry.preferred_range * 0.8,
				"%s backs off further than it can shoot" % entry.id)


func test_a_monster_built_from_data_scales_with_area_level() -> void:
	var definition: MonsterDef = _monsters().find(&"husk_shambler")
	var shallow: Monster = Monster.from_def(definition, Vector2i.ZERO, 1)
	var deep: Monster = Monster.from_def(definition, Vector2i.ZERO, 10)
	assert_gt(deep.stats.max_life, shallow.stats.max_life, "life did not scale")
	assert_gt(deep.attack.max_damage, shallow.attack.max_damage, "damage did not scale")
	assert_eq(deep.archetype(), definition.archetype, "archetype was lost")


## Section 4.7 wants line of sight as well as an aggro radius. Without it a pack
## wakes through solid rock.
func test_aggro_needs_line_of_sight() -> void:
	var grid := TileGrid.new(24, 24, TileGrid.Cell.FLOOR)
	# A solid wall between the player and the monster, both well inside radius.
	for y: int in range(0, 24):
		grid.set_cell(Vector2i(8, y), TileGrid.Cell.WALL)
	var world := World.new(7, grid, Vector2i(6, 12))
	world.add_monster(Monster.make_shambler(Vector2i(10, 12)))
	var monster: Monster = world.monsters[0]
	assert_lte(monster.distance_to(world.player), monster.aggro_radius,
		"fixture should be inside the aggro radius")

	world.step_many(60)
	assert_eq(monster.state, Monster.State.IDLE,
		"the monster woke up through a wall")


## Section 4.7's pack cohesion: a group that wakes one at a time dies one at a
## time.
func test_a_pack_wakes_together() -> void:
	var grid := TileGrid.new(24, 24, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(4, 4))
	var near: Monster = Monster.make_shambler(Vector2i(8, 4))
	var far: Monster = Monster.make_shambler(Vector2i(18, 18))
	near.pack_id = 1
	far.pack_id = 1
	world.add_monster(near)
	world.add_monster(far)

	assert_gt(far.distance_to(world.player), far.aggro_radius,
		"the far monster should be out of range on its own")
	world.step_many(5)
	assert_ne(far.state, Monster.State.IDLE,
		"a packmate stayed asleep while its pack was engaged")


func test_a_fleeing_monster_runs_away() -> void:
	var grid := TileGrid.new(24, 24, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(6, 6))
	var coward: Monster = Monster.make_shambler(Vector2i(8, 6))
	coward.flee_below_life = 0.9
	coward.state = Monster.State.APPROACH
	world.add_monster(coward)
	coward.stats.apply_damage(roundi(float(coward.stats.max_life) * 0.5))

	var distance_before: float = coward.distance_to(world.player)
	world.step_many(90)
	assert_eq(coward.state, Monster.State.FLEE, "a badly hurt monster stood its ground")
	assert_gt(coward.distance_to(world.player), distance_before, "it fled nowhere")


# --- bosses (section 4.6) -----------------------------------------------------

func test_a_boss_appears_every_fourth_floor() -> void:
	for depth: int in range(1, 17):
		assert_eq(BossRules.is_boss_floor(depth), depth % 4 == 0,
			"depth %d boss-floor classification is wrong" % depth)


func test_boss_floors_generate_an_arena_and_a_boss_tile() -> void:
	for depth: int in [4, 8, 12]:
		var level: Level = Dungeon.generate(31337, depth)
		var has_arena: bool = false
		for piece: SetPiece in level.set_pieces:
			if piece.kind == SetPiece.Kind.BOSS_ARENA:
				has_arena = true
		assert_true(has_arena, "depth %d has no boss arena" % depth)
		assert_gte(level.boss_tile.x, 0, "depth %d has nowhere to put the boss" % depth)
		assert_true(level.grid.is_walkable(level.boss_tile),
			"depth %d put the boss inside a wall" % depth)


func test_a_boss_is_spawned_and_is_much_tougher() -> void:
	var world: World = World.create_dungeon(31337, 4)
	var boss: Monster = null
	for m: Monster in world.monsters:
		if m.is_boss():
			boss = m
	assert_not_null(boss, "no boss on a boss floor")
	if boss == null:
		return
	var ordinary: Monster = Monster.from_def(
		_monsters().find(&"husk_shambler"), Vector2i.ZERO, world.level.area_level)
	assert_gt(boss.stats.max_life, ordinary.stats.max_life * 4,
		"the boss is not meaningfully tougher than a trash monster")
	assert_gt(boss.loot_bonus, 1.0, "the boss rolls no better loot")


## Section 4.6 asks for a *telegraphed* multi-phase pattern. Both halves matter:
## the phases have to change with life, and the special has to wind up first.
func test_boss_phases_advance_as_its_life_falls() -> void:
	assert_eq(BossRules.phase_for_life(1.0), 0, "a healthy boss should be in phase 0")
	assert_eq(BossRules.phase_for_life(0.5), 1, "half life should be phase 1")
	assert_eq(BossRules.phase_for_life(0.1), 2, "nearly dead should be the last phase")
	# Later phases wind up faster and hit harder.
	assert_lt(BossRules.telegraph_ticks(2), BossRules.telegraph_ticks(0),
		"the last phase should telegraph faster")
	assert_gt(BossRules.special_multiplier(2), BossRules.special_multiplier(0),
		"the last phase should hit harder")


func test_a_boss_telegraphs_before_its_special_lands() -> void:
	var grid := TileGrid.new(24, 24, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(10, 10))
	var boss: Monster = Monster.from_def(
		_monsters().find(&"hollow_sovereign"), Vector2i(11, 10), 3)
	world.add_monster(boss)
	boss.state = Monster.State.ATTACK
	boss.special_cooldown = 0

	world.step()
	assert_true(boss.is_telegraphing(), "the boss went straight to its special")
	var wind_up: int = boss.telegraph_ticks

	var life_before: int = world.player.stats.life
	world.step_many(wind_up - 1)
	assert_true(boss.is_telegraphing(), "the telegraph ended early")

	# Player stayed put, so the special should land.
	world.step_many(3)
	assert_false(boss.is_telegraphing(), "the special never landed")
	assert_lt(world.player.stats.life, life_before, "the special did no damage")


## The telegraph exists so it can be reacted to. Walking out of the radius has
## to actually work, or it is decoration.
func test_walking_out_of_a_telegraph_avoids_it() -> void:
	var grid := TileGrid.new(40, 40, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(10, 10))
	var boss: Monster = Monster.from_def(
		_monsters().find(&"hollow_sovereign"), Vector2i(11, 10), 3)
	boss.aggro_radius = 0.0    # keep it still so only the special can reach
	world.add_monster(boss)
	boss.state = Monster.State.ATTACK
	boss.special_cooldown = 0

	world.step()
	assert_true(boss.is_telegraphing(), "fixture should be winding up")
	# Run well outside the special's radius before it lands.
	world.player.pos = Vector2(30, 30)
	var life_before: int = world.player.stats.life
	world.step_many(boss.telegraph_ticks + 2)
	assert_eq(world.player.stats.life, life_before,
		"the special hit a player standing far outside its radius")
	# The test above is satisfied just as well by a special that never landed at
	# all, which is exactly what used to happen -- so it is not evidence on its
	# own. See the two tests below.
	assert_false(boss.is_telegraphing(),
		"the wind-up never resolved; the boss is still telegraphing")


## Dodging is meant to make the slam *miss*, not to cancel it. It used to cancel
## it permanently: the countdown lived in `_step_boss`, which only runs from the
## ATTACK state, and stepping out of the blast is precisely what leaves attack
## range -- so `telegraph_ticks` froze and `is_telegraphing()` stayed true for
## the rest of the fight.
##
## Nothing reported this. The boss simply never used a special again, the view
## painted its danger ring forever, and the balance probe's bot -- which holds
## its attacks while a boss telegraphs -- stood still until the floor timed out,
## which is where 11 of its 13 stalled floors came from.
func test_a_dodged_wind_up_still_resolves() -> void:
	var grid := TileGrid.new(40, 40, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(10, 10))
	var boss: Monster = Monster.from_def(
		_monsters().find(&"hollow_sovereign"), Vector2i(11, 10), 3)
	boss.aggro_radius = 0.0
	world.add_monster(boss)
	boss.state = Monster.State.ATTACK
	boss.special_cooldown = 0

	world.step()
	assert_true(boss.is_telegraphing(), "fixture should be winding up")
	var wind_up: int = boss.telegraph_ticks

	# Leave attack range mid-wind-up. This is the dodge.
	world.player.pos = Vector2(30, 30)
	world.step_many(wind_up + 2)

	assert_false(boss.is_telegraphing(),
		"the wind-up froze when the player left attack range")
	assert_gt(boss.special_cooldown, 0,
		"the special never went on cooldown, so it never actually resolved")


## The consequence a player would feel: dodge once and the boss was disarmed for
## the rest of the fight. A second wind-up has to come.
func test_a_boss_specials_again_after_one_is_dodged() -> void:
	var grid := TileGrid.new(40, 40, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(10, 10))
	var boss: Monster = Monster.from_def(
		_monsters().find(&"hollow_sovereign"), Vector2i(11, 10), 3)
	boss.aggro_radius = 0.0
	world.add_monster(boss)
	boss.state = Monster.State.ATTACK
	boss.special_cooldown = 0
	# The wait for the next wind-up is a whole cooldown spent inside a boss's
	# reach, and it swings the entire time. A level-1 player dies partway
	# through, the boss drops out of ATTACK on a corpse, and the test would fail
	# for that reason rather than the one it is asking about.
	world.player.stats.max_life = 100000000
	world.player.stats.life = world.player.stats.max_life

	world.step()
	var wind_up: int = boss.telegraph_ticks

	# A step just past SPECIAL_RADIUS, which is what dodging actually is. An
	# earlier draft of this test flung the player twenty tiles away instead, and
	# failed for a reason that had nothing to do with specials: the boss set a
	# path to that far tile, and the APPROACH branch only re-paths while the
	# monster is standing still, so it walked the whole way there before it
	# could notice the player had come back. Worth knowing, but it is not what
	# this test is about.
	world.player.pos = Vector2(11.0 + BossRules.SPECIAL_RADIUS + 2.0, 10.0)
	world.step_many(wind_up + 2)

	# Without this guard the test passes under the very bug it is here to catch:
	# the *frozen* first wind-up is still "telegraphing", so the loop below sees
	# it on its first pass and reports a second special that never happened.
	assert_false(boss.is_telegraphing(),
		"the first wind-up is still stuck; nothing below would mean anything")

	# Stand still and let the boss come. It has to close, then wait out its
	# cooldown, so the budget covers the walk as well as the cooldown itself.
	var wound_up_again: bool = false
	for _i: int in range(BossRules.special_cooldown(boss.phase) + wind_up + 300):
		world.step()
		if boss.is_telegraphing():
			wound_up_again = true
			break
	assert_true(wound_up_again,
		"the boss never telegraphed again after one special was dodged")


# --- set-piece rooms (section 4.6) -------------------------------------------

func test_set_pieces_appear_and_are_carved_open() -> void:
	var vaults: int = 0
	var shrines: int = 0
	for i: int in range(40):
		var level: Level = Dungeon.generate(1000 + i * 7919, 1 + (i % 6))
		for piece: SetPiece in level.set_pieces:
			if piece.kind == SetPiece.Kind.TREASURE_VAULT:
				vaults += 1
			elif piece.kind == SetPiece.Kind.SHRINE:
				shrines += 1
			# Every tile of a stamped room must be floor.
			for y: int in range(piece.room.position.y, piece.room.position.y + piece.room.size.y):
				for x: int in range(piece.room.position.x, piece.room.position.x + piece.room.size.x):
					assert_true(level.grid.is_walkable(Vector2i(x, y)),
						"%s left wall inside itself at %s" % [
							piece.kind_name(), str(Vector2i(x, y))])
	assert_gt(vaults, 0, "no treasure vault in 40 floors")
	assert_gt(shrines, 0, "no shrine in 40 floors")


## Set-pieces carve into an already-valid floor, so they must never strand it.
## The 500-level sweep covers this too; this pins the specific interaction.
func test_set_pieces_never_orphan_the_floor() -> void:
	for i: int in range(60):
		var depth: int = 1 + (i % 8)
		var level: Level = Dungeon.generate(50021 + i * 104729, depth)
		if level.set_pieces.is_empty():
			continue
		assert_true(LevelValidator.is_valid(level),
			"seed %d depth %d: %s" % [
				50021 + i * 104729, depth, LevelValidator.describe(level)])


# --- sockets and gems (section 4.5) ------------------------------------------

func test_gems_exist_and_grant_their_stat_when_set() -> void:
	var gem_base: ItemBase = _bases().find(&"ironheart_shard")
	assert_not_null(gem_base, "no gem base in the table")
	assert_true(gem_base.is_gem(), "the gem base is not categorised as a gem")

	var armour_base: ItemBase = _bases().find(&"quilted_jerkin")
	var armour := Item.new(armour_base, 5)
	armour.sockets = 1
	var before: float = armour.mods().get_value(StatKey.Key.ARMOR)

	assert_true(armour.socket(Item.new(gem_base, 5)), "socketing refused")
	assert_eq(armour.free_sockets(), 0, "the socket was not consumed")
	assert_eq(armour.mods().get_value(StatKey.Key.ARMOR), before + gem_base.gem_value,
		"the gem's bonus did not reach the item's stats")


func test_an_item_cannot_take_more_gems_than_it_has_sockets() -> void:
	var armour := Item.new(_bases().find(&"quilted_jerkin"), 5)
	armour.sockets = 1
	assert_true(armour.socket(Item.new(_bases().find(&"ironheart_shard"), 5)), "first refused")
	assert_false(armour.socket(Item.new(_bases().find(&"bloodstone_shard"), 5)),
		"a second gem went into a single socket")


func test_only_gems_can_be_socketed() -> void:
	var armour := Item.new(_bases().find(&"quilted_jerkin"), 5)
	armour.sockets = 2
	var ring := Item.new(_bases().find(&"copper_band"), 5)
	assert_false(armour.socket(ring), "a ring was socketed into a jerkin")


func test_socketing_from_the_bag_updates_the_character() -> void:
	var table: ClassTable = ClassTables.table()
	var hero := Hero.new(Vector2i.ZERO)
	hero.set_class(table.find_class(&"squire"), table)

	var armour := Item.new(_bases().find(&"quilted_jerkin"), 5)
	armour.sockets = 1
	assert_true(hero.equip_from_inventory(armour), "equip refused")
	var armour_before: int = hero.stats.armor

	var gem := Item.new(_bases().find(&"ironheart_shard"), 5)
	assert_true(hero.inventory.add(gem), "bag refused the gem")
	assert_true(hero.socket_gem(gem), "socketing refused")

	assert_false(hero.inventory.has(gem), "the gem stayed in the bag as well")
	assert_gt(hero.stats.armor, armour_before, "the socketed gem changed nothing")


func test_unsocketing_returns_the_gems_and_the_stats() -> void:
	var table: ClassTable = ClassTables.table()
	var hero := Hero.new(Vector2i.ZERO)
	hero.set_class(table.find_class(&"squire"), table)

	var armour := Item.new(_bases().find(&"quilted_jerkin"), 5)
	armour.sockets = 1
	assert_true(hero.equip_from_inventory(armour), "equip refused")
	var bare_armour: int = hero.stats.armor

	var gem := Item.new(_bases().find(&"ironheart_shard"), 5)
	assert_true(hero.inventory.add(gem), "bag refused the gem")
	assert_true(hero.socket_gem(gem), "socketing refused")
	assert_true(hero.unsocket_gems(armour), "unsocketing refused")

	assert_eq(hero.stats.armor, bare_armour, "the bonus survived the gem being removed")
	assert_true(hero.inventory.has(gem), "the gem was destroyed rather than returned")


func test_jewellery_never_rolls_sockets() -> void:
	var ring_base: ItemBase = _bases().find(&"copper_band")
	assert_eq(ring_base.max_sockets, 0, "rings should not be socketable")
	var rng := Rng.new(11)
	for _i: int in range(200):
		assert_eq(LootGen.roll_sockets(ring_base, 30, rng), 0, "a ring rolled a socket")


## Unequipping a socketed piece straight to the bag would carry its gems along
## with no way to get them back, since socketing only ever reads from the bag.
func test_gems_can_be_recovered_from_an_equipped_item() -> void:
	var table: ClassTable = ClassTables.table()
	var hero := Hero.new(Vector2i.ZERO)
	hero.set_class(table.find_class(&"squire"), table)

	var armour := Item.new(_bases().find(&"quilted_jerkin"), 5)
	armour.sockets = 2
	assert_true(hero.equip_from_inventory(armour), "equip refused")
	for gem_id: StringName in [&"ironheart_shard", &"bloodstone_shard"]:
		var gem := Item.new(_bases().find(gem_id), 5)
		assert_true(hero.inventory.add(gem), "bag refused a gem")
		assert_true(hero.socket_gem(gem), "socketing refused")
	assert_eq(armour.socketed.size(), 2, "both gems should be set")

	assert_true(hero.unsocket_gems(armour), "unsocketing refused")
	assert_eq(armour.socketed.size(), 0, "gems stayed in the item")
	assert_eq(hero.inventory.item_count(), 2, "the gems were not returned to the bag")


# --- shrines and vaults (section 4.6) ----------------------------------------

func _level_with_shrine() -> Level:
	for i: int in range(60):
		var level: Level = Dungeon.generate(4400 + i * 7919, 1 + (i % 5))
		for piece: SetPiece in level.set_pieces:
			if piece.kind == SetPiece.Kind.SHRINE:
				return level
	return null


func test_every_shrine_boon_does_something() -> void:
	var table: ClassTable = ClassTables.table()
	for boon: int in range(ShrineRules.BOON_COUNT):
		var hero := Hero.new(Vector2i.ZERO)
		hero.set_class(table.find_class(&"squire"), table)
		# Leave room for the restoring boons to restore something.
		hero.stats.apply_damage(roundi(float(hero.stats.max_life) * 0.7))
		hero.mana = 0

		var life_before: int = hero.stats.life
		var mana_before: int = hero.mana
		var damage_before: float = hero.stats.damage_multiplier
		var armour_before: int = hero.stats.armor

		var described: String = ShrineRules.apply(boon as ShrineRules.Boon, hero)
		assert_ne(described, "", "boon %d described nothing" % boon)

		var changed: bool = hero.stats.life > life_before \
			or hero.mana > mana_before \
			or hero.stats.damage_multiplier > damage_before \
			or hero.stats.armor > armour_before
		assert_true(changed, "boon %d (%s) changed nothing" % [
			boon, ShrineRules.boon_name(boon as ShrineRules.Boon)])


## A shrine's boon is derived from its tile rather than rolled, so the same seed
## always offers the same one and finding it does not shift the RNG stream.
func test_a_shrine_offers_the_same_boon_every_time() -> void:
	for i: int in range(20):
		var tile := Vector2i(i * 3, i * 7)
		assert_eq(ShrineRules.boon_for(tile), ShrineRules.boon_for(tile),
			"shrine boon is not stable for tile %s" % str(tile))


func test_stepping_on_a_shrine_takes_it_once() -> void:
	var level: Level = _level_with_shrine()
	assert_not_null(level, "no shrine generated in 60 floors")
	if level == null:
		return
	var shrine: SetPiece = null
	for piece: SetPiece in level.set_pieces:
		if piece.kind == SetPiece.Kind.SHRINE:
			shrine = piece
	var world := World.new(77, level.grid, level.entrance)
	world.load_level(level)

	# Stand the player on it and let a tick resolve.
	world.player.pos = Vector2(shrine.focus)
	world.step()
	assert_true(shrine.used, "the shrine was not consumed")
	assert_ne(world.shrine_taken, "", "nothing was announced")

	# A second tick on the same tile must not take it again.
	world.shrine_taken = ""
	world.step()
	assert_eq(world.shrine_taken, "", "the shrine was taken twice")


func test_a_timed_shrine_bonus_expires() -> void:
	var table: ClassTable = ClassTables.table()
	var hero := Hero.new(Vector2i.ZERO)
	hero.set_class(table.find_class(&"squire"), table)
	var before: float = hero.stats.damage_multiplier

	hero.add_timed_bonus(StatKey.Key.DAMAGE_PERCENT, 40.0, 120)
	assert_gt(hero.stats.damage_multiplier, before, "the bonus never applied")

	for _i: int in range(121):
		hero.tick_resources()
	assert_almost_eq(hero.stats.damage_multiplier, before, 0.001,
		"the bonus outlived its duration")


func test_the_same_shrine_bonus_refreshes_rather_than_stacking() -> void:
	var table: ClassTable = ClassTables.table()
	var hero := Hero.new(Vector2i.ZERO)
	hero.set_class(table.find_class(&"squire"), table)

	hero.add_timed_bonus(StatKey.Key.DAMAGE_PERCENT, 40.0, 120)
	var once: float = hero.stats.damage_multiplier
	hero.add_timed_bonus(StatKey.Key.DAMAGE_PERCENT, 40.0, 120)
	assert_almost_eq(hero.stats.damage_multiplier, once, 0.001,
		"two shrines of one kind stacked instead of refreshing")


func test_treasure_vaults_contain_loot() -> void:
	for i: int in range(60):
		var seed_value: int = 8800 + i * 7919
		var level: Level = Dungeon.generate(seed_value, 1 + (i % 5))
		var vault: SetPiece = null
		for piece: SetPiece in level.set_pieces:
			if piece.kind == SetPiece.Kind.TREASURE_VAULT:
				vault = piece
		if vault == null:
			continue

		var world := World.new(seed_value, level.grid, level.entrance)
		world.load_level(level)
		var inside: int = 0
		for drop: GroundItem in world.ground:
			if vault.contains(drop.tile):
				inside += 1
		assert_gt(inside, 0, "the vault on seed %d was empty" % seed_value)
		return
	fail_test("no treasure vault generated in 60 floors")


## Descending is a clean slate. A burn picked up on the last staircase should
## not still be ticking on arrival, and neither should a shrine boon.
func test_descending_clears_statuses_and_timed_bonuses() -> void:
	var world: World = World.create_dungeon(5150, 1)
	var _burn: StatusEffect = StatusRules.apply_from_hit(world.player, Damage.Type.FIRE, 40)
	world.player.add_timed_bonus(StatKey.Key.DAMAGE_PERCENT, 40.0, 3000)
	assert_false(world.player.statuses.is_empty(), "fixture should be burning")
	assert_true(world.player.has_timed_bonus(StatKey.Key.DAMAGE_PERCENT), "fixture needs a boon")

	assert_true(world.descend(), "descend refused")
	assert_true(world.player.statuses.is_empty(), "a status survived the descent")
	assert_false(world.player.has_timed_bonus(StatKey.Key.DAMAGE_PERCENT),
		"a shrine boon survived the descent")
	assert_almost_eq(world.player.speed_multiplier, 1.0, 0.001,
		"a slow survived the descent")


func test_generated_items_sometimes_roll_sockets() -> void:
	var rng := Rng.new(2024)
	var socketed: int = 0
	var gems: int = 0
	for _i: int in range(400):
		var item: Item = LootGen.roll_item(_bases(), LootTables.affixes(), 14, rng)
		if item == null:
			continue
		if item.is_gem():
			gems += 1
			assert_eq(item.rolls.size(), 0, "a gem rolled affixes")
			assert_eq(item.rarity, Item.Rarity.COMMON, "a gem rolled a rarity")
			continue
		if item.sockets > 0:
			socketed += 1
			assert_lte(item.sockets, item.base.max_sockets, "more sockets than the base allows")
	assert_gt(socketed, 0, "no generated item rolled a socket in 400 drops")
	assert_gt(gems, 0, "no gems dropped in 400 drops")


# --- the boss's swing wind-up (2026-11-18) -------------------------------------

func _swinging_boss(world: World) -> Monster:
	var boss: Monster = Monster.from_def(
		_monsters().find(&"hollow_sovereign"), Vector2i(11, 10), 3)
	boss.aggro_radius = 0.0
	world.add_monster(boss)
	boss.state = Monster.State.ATTACK
	boss.special_cooldown = 100000   # only the ordinary swing in these tests
	return boss


func test_a_boss_raises_its_swing_before_it_lands() -> void:
	var world := World.new(7, TileGrid.new(40, 40, TileGrid.Cell.FLOOR), Vector2i(10, 10))
	var boss: Monster = _swinging_boss(world)
	var life_before: int = world.player.stats.life
	world.step()
	assert_true(boss.is_winding_up(), "the boss swung without raising its weapon")
	assert_eq(world.player.stats.life, life_before, "the blow landed on the tick it was declared")
	world.step_many(BossRules.SWING_WINDUP_TICKS + 1)
	assert_false(boss.is_winding_up())
	assert_lt(world.player.stats.life, life_before, "a player who stood still was not hit")


func test_stepping_out_of_reach_makes_the_boss_swing_miss() -> void:
	var world := World.new(7, TileGrid.new(40, 40, TileGrid.Cell.FLOOR), Vector2i(10, 10))
	var boss: Monster = _swinging_boss(world)
	world.step()
	assert_true(boss.is_winding_up())
	world.player.pos = Vector2(10, 10) + Vector2(-2.5, 0.0)
	world.player.previous_pos = world.player.pos
	var life_before: int = world.player.stats.life
	var dodged: int = 0
	for _i: int in range(BossRules.SWING_WINDUP_TICKS + 1):
		world.step()
		dodged += world.swings_dodged
	assert_eq(world.player.stats.life, life_before, "the swing hit a player out of reach")
	assert_eq(dodged, 1, "the miss was not reported")
	assert_false(boss.is_ready_to_attack(), "a missed swing must be spent, not banked")
