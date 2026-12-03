extends GutTest
## ARPG_SPEC.md Phase 2: player attack, melee monster, health, death, respawn.
## All headless — nothing here instantiates a Node.


func _world() -> World:
	return World.new(1337, TestMap.build(), TestMap.SPAWN)


## An empty room with the player and one monster placed deliberately, so tests
## are not at the mercy of the test map's geometry.
func _arena(player_tile: Vector2i, monster_tile: Vector2i) -> World:
	var grid := TileGrid.new(20, 20, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 20, 20), TileGrid.Cell.FLOOR)
	var world := World.new(99, grid, player_tile)
	world.add_monster(Monster.make_shambler(monster_tile))
	return world


# --- cooldowns are counted in ticks ------------------------------------------

func test_attack_cooldown_is_measured_in_ticks() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	assert_true(world.request_attack(monster), "attack order refused")
	world.step()
	assert_eq(world.player.cooldown_remaining(), world.player.attack.cooldown_ticks,
		"cooldown should be set to the full tick count after a swing")
	world.step_many(5)
	assert_eq(world.player.cooldown_remaining(), world.player.attack.cooldown_ticks - 5,
		"cooldown should tick down once per simulation tick")


func test_player_cannot_attack_faster_than_the_cooldown() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(100000)   # survive the whole test
	assert_true(world.request_attack(monster), "attack order refused")
	var hits: int = 0
	var ticks: int = 300
	for _i: int in range(ticks):
		world.step()
		for e: CombatEvent in world.events:
			if not e.target_was_player:
				hits += 1
	@warning_ignore("integer_division")
	var expected: int = ticks / world.player.attack.cooldown_ticks
	# Allow one either way for where the window lands relative to tick 0.
	assert_between(hits, expected - 1, expected + 1,
		"expected about %d swings in %d ticks, got %d" % [expected, ticks, hits])


# --- player attacking --------------------------------------------------------

func test_attacking_a_monster_damages_it() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	var before: int = monster.stats.life
	assert_true(world.request_attack(monster), "attack order refused")
	world.step()
	assert_lt(monster.stats.life, before, "monster took no damage")
	assert_eq(world.events.size(), 1, "one combat event expected on the swing tick")


func test_player_closes_distance_before_attacking() -> void:
	var world: World = _arena(Vector2i(2, 2), Vector2i(12, 2))
	var monster: Monster = world.monsters[0]
	monster.aggro_radius = 0.0   # keep it still so we test the player's approach
	assert_true(world.request_attack(monster), "attack order refused")
	world.step()
	assert_false(world.player.in_attack_range(monster), "should start out of range")
	world.step_many(World.TICK_RATE * 8)
	assert_lt(monster.stats.life, monster.stats.max_life, "player never reached the monster")


func test_killing_a_monster_clears_the_target() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(1)
	assert_true(world.request_attack(monster), "attack order refused")
	world.step()
	assert_false(monster.is_alive(), "monster should have died to one hit")
	world.step()
	assert_null(world.current_target(), "target should clear once dead")


func test_dead_monsters_are_not_attackable_or_counted() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	monster.stats.apply_damage(monster.stats.max_life)
	assert_false(world.request_attack(monster), "should not target a corpse")
	assert_eq(world.living_monsters().size(), 0, "corpse counted as living")
	assert_null(world.monster_at_tile(monster.tile()), "corpse returned by tile lookup")


func test_move_order_cancels_an_attack_order() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	assert_true(world.request_attack(world.monsters[0]), "attack order refused")
	assert_true(world.request_move(Vector2i(2, 2)), "move order refused")
	assert_null(world.current_target(), "move order should clear the attack target")


## The player is strictly order-driven: no auto-acquire, no auto-retaliate. A
## player that fights back on its own would make every "clicking a wall does
## nothing" guarantee meaningless, and it is how the view was seen to behave
## before this was pinned down.
func test_player_never_acts_without_an_order() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.add_monster(Monster.make_shambler(Vector2i(4, 5)))
	world.add_monster(Monster.make_shambler(Vector2i(5, 6)))
	var start: Vector2 = world.player.pos

	world.step_many(World.TICK_RATE * 5)

	assert_null(world.current_target(), "player acquired a target on its own")
	assert_eq(world.player.pos, start, "player moved without a move order")
	for m: Monster in world.monsters:
		assert_eq(m.stats.life, m.stats.max_life,
			"%s took damage the player was never ordered to deal" % m.display_name)


# --- monster AI --------------------------------------------------------------

func test_monster_stays_idle_out_of_aggro_range() -> void:
	var world: World = _arena(Vector2i(2, 2), Vector2i(18, 18))
	var monster: Monster = world.monsters[0]
	world.step_many(120)
	assert_eq(monster.state, Monster.State.IDLE, "monster woke up from too far away")
	assert_eq(monster.pos, Vector2(Vector2i(18, 18)), "idle monster moved")


func test_monster_aggros_and_closes_in() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(9, 5))
	var monster: Monster = world.monsters[0]
	world.step()
	assert_ne(monster.state, Monster.State.IDLE, "monster ignored a player in range")
	var start_distance: float = monster.distance_to(world.player)
	world.step_many(World.TICK_RATE * 3)
	assert_lt(monster.distance_to(world.player), start_distance, "monster did not close in")


func test_monster_attacks_the_player_and_draws_blood() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var before: int = world.player.stats.life
	world.step_many(World.TICK_RATE * 3)
	assert_lt(world.player.stats.life, before, "monster never landed a hit")


## The leash only means anything if the monster has to travel further than the
## leash to reach the player. Spawn it 6 tiles away — inside its aggro radius,
## but 4.6 tiles of travel from attack range — and leash it at 2.
func test_monster_leashes_and_walks_home() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(11, 5))
	var monster: Monster = world.monsters[0]
	monster.leash_radius = 2.0
	var leashed: bool = false
	var reset_at_home: bool = false
	for _i: int in range(World.TICK_RATE * 8):
		world.step()
		if monster.state == Monster.State.RETURN:
			leashed = true
		elif leashed and monster.state == Monster.State.IDLE:
			reset_at_home = true
			break
	assert_true(leashed, "monster never broke its leash")
	assert_true(reset_at_home, "monster never got home and reset to idle")
	assert_almost_eq(monster.pos, Vector2(monster.home), Vector2(0.05, 0.05),
		"went idle somewhere other than its spawn")


## Regression: leashing used to drop straight back to IDLE without moving the
## monster, so IDLE re-aggroed the still-nearby player on the very next tick and
## the state flipped every tick forever. A returning monster must ignore the
## player entirely until it is home.
func test_a_returning_monster_ignores_the_player() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(11, 5))
	var monster: Monster = world.monsters[0]
	monster.leash_radius = 2.0
	while monster.state != Monster.State.RETURN:
		world.step()
		assert_lt(world.tick, World.TICK_RATE * 8, "monster never leashed")
		if world.tick >= World.TICK_RATE * 8:
			return

	var previous: float = monster.distance_from_home()
	for _i: int in range(World.TICK_RATE * 8):
		world.step()
		if monster.state == Monster.State.IDLE:
			break
		assert_eq(monster.state, Monster.State.RETURN,
			"a returning monster re-aggroed instead of going home")
		var distance: float = monster.distance_from_home()
		assert_lte(distance, previous + 0.001, "returning monster moved away from home")
		previous = distance
	assert_eq(monster.state, Monster.State.IDLE, "monster never finished returning")


func test_monsters_go_home_when_the_player_dies() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	world.step()
	assert_ne(monster.state, Monster.State.IDLE, "monster should have engaged")
	world.player.stats.apply_damage(world.player.stats.max_life)
	world.step()
	assert_ne(monster.state, Monster.State.ATTACK, "kept swinging at a corpse")


func test_monster_never_walks_into_a_wall() -> void:
	var world: World = _world()
	for spawn: Vector2i in TestMap.MONSTER_SPAWNS:
		world.add_monster(Monster.make_shambler(spawn))
	for _i: int in range(World.TICK_RATE * 10):
		world.step()
		for m: Monster in world.monsters:
			assert_true(world.grid.is_walkable(m.tile()),
				"%s entered wall tile %s" % [m.display_name, str(m.tile())])


func test_repath_budget_is_respected() -> void:
	# ARPG_SPEC.md section 4.2: a pack must not all re-path on the same tick.
	var grid := TileGrid.new(30, 30, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 30, 30), TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(15, 15))
	for i: int in range(10):
		world.add_monster(Monster.make_shambler(Vector2i(10 + i, 12)))
	world.step()
	var moving: int = 0
	for m: Monster in world.monsters:
		if m.is_moving():
			moving += 1
	assert_lte(moving, World.REPATH_BUDGET_PER_TICK,
		"more monsters pathed on one tick than the budget allows")


# --- death and respawn -------------------------------------------------------

func test_player_death_triggers_respawn_countdown() -> void:
	# The monster is given a killing blow rather than being left to chip away.
	# This used to drop the player to 1 life and wait four seconds, which stopped
	# being a guaranteed death once the balance pass gave characters life
	# regeneration: a floor-1 shambler's damage per second and a Warden's regen
	# are close enough that the outcome became a race. The path under test is
	# "a hit takes the player to zero, the death registers, the countdown
	# starts", so the hit is made unambiguous.
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.monsters[0].attack = AttackSpec.new(
		9999, 9999, Damage.Type.PHYSICAL, 30, 1.5)
	world.player.stats.apply_damage(world.player.stats.max_life - 1)
	world.step_many(World.TICK_RATE * 4)
	assert_gte(world.player_deaths, 1, "player should have died")


func test_player_respawns_at_spawn_with_full_life() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.monsters[0].aggro_radius = 0.0    # stop it killing us again immediately
	world.player.stats.apply_damage(world.player.stats.max_life)
	world.player.pos = Vector2(12, 12)
	world._kill_player()
	assert_false(world.player.is_alive(), "player should be dead")

	world.step_many(World.RESPAWN_DELAY_TICKS + 2)
	assert_true(world.player.is_alive(), "player never respawned")
	assert_eq(world.player.tile(), world.spawn_tile, "respawned somewhere other than spawn")
	assert_eq(world.player.stats.life, world.player.stats.max_life, "respawned at partial life")


## Regression: the death used to be registered by the attack resolver, so life
## reaching zero any other way left respawn_countdown at 0 and the player blinked
## back alive on the next tick. Every damage-over-time effect in section 4.3 has
## exactly this shape, so World.step() registers the death instead.
func test_a_death_outside_combat_still_waits_the_full_respawn_delay() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(18, 18))
	world.player.stats.apply_damage(world.player.stats.max_life)
	world.step()
	assert_eq(world.player_deaths, 1, "death was never registered")
	assert_false(world.player.is_alive(), "player revived on the tick it died")

	world.step_many(World.RESPAWN_DELAY_TICKS - 4)
	assert_false(world.player.is_alive(), "respawned ahead of the delay")
	world.step_many(8)
	assert_true(world.player.is_alive(), "never respawned")
	assert_eq(world.player_deaths, 1, "one death counted more than once")


func test_dead_player_cannot_act() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.player.stats.apply_damage(world.player.stats.max_life)
	world._kill_player()
	assert_false(world.request_move(Vector2i(2, 2)), "dead player accepted a move order")
	assert_false(world.request_attack(world.monsters[0]), "dead player accepted an attack order")


func test_monsters_keep_running_while_the_player_is_dead() -> void:
	# The simulation must not stall on death — monsters should leash home rather
	# than freeze mid-swing.
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.player.stats.apply_damage(world.player.stats.max_life)
	world._kill_player()
	var before: int = world.tick
	world.step_many(30)
	assert_eq(world.tick, before + 30, "ticks stopped advancing after death")
	assert_eq(world.monsters[0].state, Monster.State.IDLE,
		"monster stayed in combat with a corpse")


# --- determinism -------------------------------------------------------------

func test_combat_is_reproducible_from_a_seed() -> void:
	var a: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var b: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	assert_true(a.request_attack(a.monsters[0]), "attack refused in world a")
	assert_true(b.request_attack(b.monsters[0]), "attack refused in world b")
	for i: int in range(World.TICK_RATE * 5):
		a.step()
		b.step()
		assert_eq(a.player.stats.life, b.player.stats.life, "player life diverged at tick %d" % i)
		assert_eq(a.monsters[0].stats.life, b.monsters[0].stats.life,
			"monster life diverged at tick %d" % i)
		assert_eq(a.events.size(), b.events.size(), "event count diverged at tick %d" % i)


func test_events_are_cleared_each_tick() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	assert_true(world.request_attack(world.monsters[0]), "attack order refused")
	world.step()
	assert_gt(world.events.size(), 0, "expected an event on the swing tick")
	world.step()
	assert_eq(world.events.size(), 0, "events should not carry over between ticks")


# --- an order redirects immediately ------------------------------------------
#
# `request_move` has always replaced the path on the spot. `request_attack` only
# set `_target`, and `_step_player_intent` re-paths solely while the player is
# idle — a deliberate guard against a path search every tick for a moving
# target. So a new attack order did nothing until the walk to the *previous*
# target finished, and switching targets repeatedly meant never arriving at any
# of them. The balance probe's bot did exactly that and spent two minutes a
# floor walking 300+ tiles while in attack range for as little as 1 tick in
# 7200.

## Two monsters, both outside the 7.0 aggro radius so they hold still and the
## only thing moving is the player.
func _two_target_arena() -> World:
	var grid := TileGrid.new(20, 20, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 20, 20), TileGrid.Cell.FLOOR)
	var world := World.new(99, grid, Vector2i(10, 10))
	world.add_monster(Monster.make_shambler(Vector2i(10, 2)))
	world.add_monster(Monster.make_shambler(Vector2i(10, 18)))
	return world


func test_a_new_attack_order_redirects_a_player_already_walking() -> void:
	var world: World = _two_target_arena()
	var north: Monster = world.monsters[0]
	var south: Monster = world.monsters[1]

	assert_true(world.request_attack(north), "the first order was refused")
	world.step_many(30)
	assert_lt(world.player.pos.y, 10.0,
		"the player never set off towards the first target")

	var was: float = world.player.pos.distance_to(south.pos)
	assert_true(world.request_attack(south), "the second order was refused")
	world.step_many(30)

	assert_lt(world.player.pos.distance_to(south.pos), was,
		"a new attack order did not redirect a player who was already walking")


## The other half of the contract: re-issuing the *same* order must not stop the
## player. Anything driving the sim re-orders periodically, and stopping on each
## one would cost a pathfind a tick and leave the player stuttering in place.
func test_repeating_an_attack_order_does_not_interrupt_the_walk() -> void:
	var world: World = _two_target_arena()
	var north: Monster = world.monsters[0]

	assert_true(world.request_attack(north), "the first order was refused")
	world.step_many(30)
	assert_true(world.player.is_moving(), "setup: the player should be walking")

	assert_true(world.request_attack(north), "re-issuing the order was refused")
	assert_true(world.player.is_moving(),
		"re-issuing the same order stopped the player")


# --- why stepping back between swings buys nothing ---------------------------

## The mechanic that makes repositioning between swings worth nothing, pinned so
## that it cannot change silently.
##
## `Combatant.start_cooldown` runs inside `strike`, and `World._act_in_attack`
## only swings when the monster is *already* in range — so a monster whose
## cooldown expires while the player is away does not lose the swing. It holds
## it, and lands it as soon as the player is back within reach. Walking out
## therefore delays a hit rather than avoiding one.
##
## That is not a guess. `tools/bench_balance.gd --kite` gives the balance bot a
## step-back between its own swings; across twelve seeds it backed off on 10.8%
## of the Kestrel's combat ticks — more than either other class — and the damage
## it took per point of damage it dealt went 0.31 to 0.30, which is nothing. The
## gain such a retreat *can* produce comes only from fewer attackers being in
## reach at once, never from a swing missing. See NOTES.md.
##
## This is a characterization test, not a requirement. Nothing says the game
## *should* work this way. If a wind-up is ever put on a normal attack — the way
## `BossRules` already puts one on a special, which is the one attack in the
## game that checks position at the moment it resolves — this is the test that
## should fail, and its failure is the signal that repositioning has become a
## real mechanic and the probe's numbers need re-taking.
func test_a_monster_out_of_reach_holds_its_swing_rather_than_losing_it() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	var monster: Monster = world.monsters[0]
	# Outlive the whole test: what is being measured is when the monster swings,
	# not whether the swing is survivable.
	world.player.stats = Stats.new(1000000)

	# Let it land one swing first, so its cooldown is running from a known point.
	var guard: int = 0
	while monster.cooldown_remaining() == 0 and guard < 600:
		world.step()
		guard += 1
	assert_gt(monster.cooldown_remaining(), 0, "setup: the monster never swung")
	var full_cooldown: int = monster.attack.cooldown_ticks

	# Hold the player just outside reach — pinned relative to the monster, so it
	# stays exactly out of range however far the monster chases, and never drags
	# it past its leash into RETURN.
	var waited: int = 0
	while monster.cooldown_remaining() > 0 and waited < 600:
		var out_of_reach: Vector2 = monster.pos + Vector2(3.0, 0.0)
		world.player.pos = out_of_reach
		world.player.previous_pos = out_of_reach
		world.player.stop()
		world.step()
		waited += 1

	assert_true(monster.is_ready_to_attack(), "setup: the monster never came off cooldown")
	assert_false(monster.in_attack_range(world.player),
		"setup: the monster was in reach the whole time, so nothing was avoided")

	# Ready, and ready for a while. Step back in: if waiting out of reach had
	# cost the monster anything, it would owe a fresh cooldown before it could
	# hit. Instead it lands one almost at once — one tick to notice (APPROACH
	# sees the range and hands over to ATTACK without acting) and one to swing.
	#
	# Measured as damage actually taken, not as the monster's cooldown
	# restarting: a wind-up added on arrival would restart the cooldown too, so
	# a cooldown-based assertion passes on exactly the change this test exists
	# to catch. It was written that way first and caught nothing.
	var back_in_reach: Vector2 = monster.pos + Vector2(1.0, 0.0)
	var life_before: int = world.player.stats.life
	var struck_after: int = -1
	for i: int in range(1, 9):
		world.player.pos = back_in_reach
		world.player.previous_pos = back_in_reach
		world.player.stop()
		world.step()
		if world.player.stats.life < life_before:
			struck_after = i
			break

	assert_gt(struck_after, -1,
		"the monster did not land a hit within 8 ticks of the player coming back"
		+ " into reach, though it had been off cooldown and waiting; if that is"
		+ " intended, stepping back is now a real defence and every number taken"
		+ " with --kite needs re-reading")
	assert_lt(struck_after, full_cooldown,
		"a monster that waited out of reach paid a full fresh cooldown (%d ticks)"
		% full_cooldown + " to swing, so the wait cost it the swing after all")


# --- an event says what produced it -------------------------------------------
#
# Three very different things reach `World.events` as "damage landed": a swing,
# an elemental rider riding along on that same swing, and one report standing
# for half a second of damage over time. The view only draws them, so it never
# had to care. Anything *counting* them does: `tools/bench_balance.gd --crowd`
# asks how often the character is hit and how hard, and folding riders and burn
# reports into that inflates the rate while deflating the size of a hit, which
# is backwards for the question. `CombatEvent.kind` is what keeps them apart,
# and these tests are the only thing that will notice if a new emission site
# forgets to set it.

## A swing with flat fire on the attacker, which is the one situation that emits
## a SWING and a RIDER on the same tick against the same target.
func _burning_arena() -> World:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	world.player.base_stats.set_flat_added(Damage.Type.FIRE, 12)
	world.player.recompute()
	return world


func test_a_plain_swing_is_tagged_as_a_swing() -> void:
	var world: World = _arena(Vector2i(5, 5), Vector2i(6, 5))
	assert_true(world.request_attack(world.monsters[0]), "attack order refused")
	world.step()
	assert_eq(world.events.size(), 1, "one event expected on the swing tick")
	assert_eq(world.events[0].kind, CombatEvent.Kind.SWING,
		"a weapon swing was not tagged SWING")


func test_an_elemental_rider_is_tagged_apart_from_the_swing_it_rode_in_on() -> void:
	var world: World = _burning_arena()
	assert_true(world.request_attack(world.monsters[0]), "attack order refused")
	world.step()

	var swings: int = 0
	var riders: int = 0
	for event: CombatEvent in world.events:
		if event.kind == CombatEvent.Kind.SWING:
			swings += 1
		elif event.kind == CombatEvent.Kind.RIDER:
			riders += 1

	assert_eq(swings, 1, "the swing itself was not reported exactly once")
	assert_eq(riders, 1,
		"flat fire on the attacker did not produce exactly one event tagged"
		+ " RIDER; if riders are no longer separate hits, --crowd's `other`"
		+ " column is measuring nothing")


func test_damage_over_time_is_reported_as_status_and_not_as_a_hit() -> void:
	var world: World = _burning_arena()
	assert_true(world.request_attack(world.monsters[0]), "attack order refused")
	world.step()
	assert_true(world.monsters[0].statuses.has(StatusEffect.Kind.BURN),
		"a fire rider did not set the monster alight, so there is no damage"
		+ " over time to report")

	# Called off, so nothing swings at the monster again and every remaining
	# event landing on it is the burn. The monster's own swings at the player are
	# genuine SWINGs and are not what this test is about.
	assert_true(world.request_move(Vector2i(5, 5)), "move order refused")

	# The burn ticks every tick and is *reported* every half second, so the
	# event does not arrive on the tick the burn is applied.
	var status_events: int = 0
	var mistagged: int = 0
	for _i: int in range(StatusRules.BURN_TICKS):
		world.step()
		for event: CombatEvent in world.events:
			if event.target_was_player:
				continue
			if event.kind == CombatEvent.Kind.STATUS:
				status_events += 1
			else:
				mistagged += 1

	assert_gt(status_events, 0,
		"the burn never produced an event tagged STATUS across its whole"
		+ " duration")
	assert_eq(mistagged, 0,
		"damage over time was reported as something other than STATUS, and"
		+ " --crowd counts a SWING as a monster connecting")
