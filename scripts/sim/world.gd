class_name World
extends RefCounted
## The whole simulation. Constructible and steppable with no scene tree.
##
## ARPG_SPEC.md section 3 and section 7: a test must be able to build one of
## these, call step() N times, and assert on the result headlessly. Nothing here
## may reference a Node, call get_tree(), read input, or draw.

## Fixed simulation rate. Mirrors physics_ticks_per_second in project.godot;
## the two must stay in step (asserted in test_world.gd).
const TICK_RATE: int = 60
const TICK_DELTA: float = 1.0 / float(TICK_RATE)

## Ticks between death and respawn. ARPG_SPEC.md section 4.3 sends the player to
## a town hub on death; there is no town until Phase 7, so for now they respawn
## at the level's spawn tile with full life.
const RESPAWN_DELAY_TICKS: int = 90

## Minimum ticks between one monster's path requests.
const MONSTER_REPATH_INTERVAL: int = 18

## How many monsters may re-path on a single tick. This is the budgeted shared
## queue from section 4.2 — without it a large pack all re-paths on the same
## tick and stalls the frame.
const REPATH_BUDGET_PER_TICK: int = 2

## How far a repositioning or fleeing monster tries to get from the player in
## one move. Short enough that it keeps re-deciding rather than sprinting to the
## far wall the moment it is grazed.
const RETREAT_DISTANCE: float = 4.0

## How close, in tiles, a returning monster must get to its spawn before it
## counts as home. Movement lands exactly on the tile centre, so this only has
## to absorb float error.
const ARRIVED_HOME_EPSILON: float = 0.01

var grid: TileGrid
var player: Hero
var monsters: Array[Monster] = []
var rng: Rng

## Drops lying on the current floor. Cleared on descent — there is no way back
## up, so anything left behind is gone, which is what makes the decision to
## stop and pick something up matter.
var ground: Array[GroundItem] = []

## Drops picked up on the most recent tick, for the view to announce. Cleared
## at the start of every step(), like `events`.
var picked_up: Array[GroundItem] = []

## Loot tables. Injected so a test can supply a two-affix table; defaults to
## the real data under resources/.
var bases: ItemBaseTable
var affixes: AffixTable

## Monster definitions (ARPG_SPEC.md sections 3 and 4.7).
var monsters_table: MonsterTable

## The town stash (section 4.5). Larger than the bag and persists across floors
## and deaths, because that is the whole point of it.
var stash: Inventory = Inventory.new(STASH_WIDTH, STASH_HEIGHT)

## The town vendor (section 4.5).
var vendor: Vendor = Vendor.new()

## Deepest floor reached, which the vendor stocks against. Kept separately from
## `depth` because returning to town drops depth to 0 and the shop should not
## forget how far the player has been.
var deepest_depth: int = 1

## The floor the stairs out of town lead back to, or 0 to start from the top.
##
## Section 4.3 asks for death to cost "a percentage of experience". What it
## actually cost was that *plus the entire descent*: `descend()` from town always
## went to depth 1 and there are no waypoints, so dying on floor 20 meant walking
## back down twenty floors. That is far larger than the spec asks for, and unlike
## the experience penalty it compounded — every death multiplied the cost of the
## next one, which is why it was the largest remaining balance problem.
##
## Deliberately *not* `deepest_depth`. Those differ the moment a player reaches
## floor 7, comes back up, descends to 4 and dies there: the floor they were on
## is 4, and dropping them at 7 would hand out progress dying is not supposed to
## grant. This is where they were, not how far they have ever been.
var return_depth: int = 0

## One byte per tile: 1 where the player has been close enough to see it.
## ARPG_SPEC.md section 4.8's minimap is drawn from this, so the map fills in as
## the floor is walked rather than being handed over complete.
##
## Simulation state rather than view state, because it is per floor and has to
## be reset on descent — and because a headless test can then assert that
## walking reveals ground.
var explored: PackedByteArray = PackedByteArray()

## How far the player reveals around themselves, in tiles.
const EXPLORE_RADIUS: int = 7

## Class and skill data, and which class this character is.
##
## `class_id` is read once, by `_make_player()` during `_init`, and is only
## meaningful as a record of the choice after that. Assigning it on a world that
## already exists does *not* re-class the hero — it leaves a Warden carrying a
## Kestrel's id, which then saves as a Kestrel and loads as a Warden again. Pass
## the class to the constructor instead; that is why it is a parameter.
var classes: ClassTable
var class_id: StringName = ClassTables.DEFAULT_CLASS

## Level-ups that happened on the most recent tick, for the view to announce.
## Cleared at the start of every step(), like `events`.
var levels_gained: int = 0

## Section 4.3: dying costs a percentage of experience.
const DEATH_XP_PENALTY: float = 0.10

## What a treasure vault holds (section 4.6).
const VAULT_ITEM_COUNT: int = 3
const VAULT_LUCK: float = 4.0
const VAULT_GOLD_MIN: int = 40
const VAULT_GOLD_MAX: int = 90
const VAULT_GOLD_PER_LEVEL: int = 12

## Shrine taken on the most recent tick, for the view to announce. Cleared at
## the start of every step(), like `events`.
var shrine_taken: String = ""

## How often damage over time reports what it has dealt, in ticks. Once every
## half second: often enough to read as continuous, rare enough that a burning
## target is not a column of rising "1"s.
const DOT_REPORT_INTERVAL: int = 30

## The stash (section 4.5). Bigger than the bag, since its job is to hold what
## the bag cannot.
const STASH_WIDTH: int = 12
const STASH_HEIGHT: int = 10

var tick: int = 0
var player_deaths: int = 0
var respawn_countdown: int = 0

## Combat that happened on the most recent tick. The view drains this; tests
## assert on it. Cleared at the start of every step().
var events: Array[CombatEvent] = []

var spawn_tile: Vector2i

## The generated floor, when there is one. Null for a world built straight from
## a hand-authored grid (TestMap, and the arenas the combat tests use), which
## has no stairs and cannot be descended from.
var level: Level = null

## 1-based floor number, and how many times the player has taken the stairs.
var depth: int = 1
var descents: int = 0

var _seed: int
var _target: Monster = null


func _init(world_seed: int, world_grid: TileGrid, spawn: Vector2i,
		chosen_class: StringName = ClassTables.DEFAULT_CLASS) -> void:
	_seed = world_seed
	class_id = chosen_class
	rng = Rng.new(world_seed)
	grid = world_grid
	spawn_tile = spawn
	bases = LootTables.bases()
	affixes = LootTables.affixes()
	monsters_table = LootTables.monsters()
	classes = ClassTables.table()
	player = _make_player(spawn)
	# Stock the shelf up front so a player who walks to the vendor before ever
	# descending finds a shop rather than an empty stall.
	var _stocked: bool = vendor.restock(world_seed, 0, 1, bases, affixes)


## A world sitting on a generated floor. The plain constructor stays as it is
## for hand-authored grids, so Phase 1 and 2's tests keep building worlds the
## way they always have.
static func create_dungeon(world_seed: int, start_depth: int = 1,
		chosen_class: StringName = ClassTables.DEFAULT_CLASS) -> World:
	var first: Level = Dungeon.generate(world_seed, start_depth)
	var world := World.new(world_seed, first.grid, first.entrance, chosen_class)
	world.load_level(first)
	return world


## A world that opens in town, which is how a new game starts (section 4.3).
##
## The class defaults so that every caller written before there was a character
## select — the tests, the benchmarks, a bare launch — keeps producing the
## Warden it always did.
static func create_game(world_seed: int,
		chosen_class: StringName = ClassTables.DEFAULT_CLASS) -> World:
	var town: Level = TownGen.build()
	var world := World.new(world_seed, town.grid, town.entrance, chosen_class)
	world.load_level(town)
	return world


func in_town() -> bool:
	return level != null and level.is_town()


## Sends the player back to town, keeping their items (section 4.3).
func return_to_town() -> bool:
	# A world built straight from a hand-authored grid has no levels at all, so
	# it has no town either — it respawns in place, the way it did before there
	# was a town. Phase 1 and 2's tests are all built that way.
	if level == null or in_town():
		return false
	# Remembered before the floor is discarded, because `load_level` overwrites
	# `depth` and there is nothing left to ask afterwards.
	#
	# Recorded here rather than in `_kill_player` because this is the function
	# that actually costs the player the floor. Death is its only caller today;
	# putting it here means a voluntary trip to town — to sell, to stash — comes
	# back to the same place for free rather than needing this solved twice.
	return_depth = depth
	load_level(TownGen.build())
	return true


## Moves the world onto `next`: repositions the player at its entrance, rolls a
## fresh set of monsters, and drops every reference to the old floor.
func load_level(next: Level) -> void:
	level = next
	grid = next.grid
	depth = next.depth
	spawn_tile = next.entrance

	player.pos = Vector2(next.entrance)
	player.previous_pos = player.pos
	player.stop()
	player.reset_cooldown()
	# Arriving on a new floor is a clean slate: a burn picked up on the last
	# staircase should not still be ticking here, and neither should a shrine
	# boon taken to carry the player down.
	player.statuses.clear()
	player.speed_multiplier = 1.0
	player.clear_timed_bonuses()

	monsters = MonsterSpawner.populate(
		next, Rng.new(Dungeon.monster_seed(_seed, next.depth)), monsters_table)
	for monster: Monster in monsters:
		_ease_for_class(monster)
	_target = null
	events = []
	# Anything not picked up is left behind for good. Descending is one-way, so
	# "walk past it or stop for it" is a real decision rather than a deferral.
	ground = []
	picked_up = []
	respawn_countdown = 0

	# Stocked after the floor is cleared, not before: the wipe above would
	# otherwise take the vault's contents with the old floor's leftovers.
	_stock_vaults(next)

	# A new floor is unexplored. Reveal what the player can already see from
	# the entrance so the minimap is never blank on arrival.
	explored = PackedByteArray()
	explored.resize(grid.cell_count())
	explored.fill(0)
	reveal_around(player.tile())


## Takes the stairs down. Returns false when there is nothing to descend to,
## which is the case for a hand-authored grid.
func descend() -> bool:
	if level == null:
		return false
	descents += 1
	# Leaving a floor goes one deeper. Town is depth 0, so `depth + 1` would
	# happen to give floor 1 as well — but saying the town case out loud means a
	# future town at a different depth cannot quietly break it.
	var next_depth: int = depth + 1
	if in_town():
		# Back to where the player was, not back to the beginning. Consumed on
		# use: the trip is owed once, and taking the stairs onward from there has
		# to go deeper rather than keep returning to the same floor.
		next_depth = maxi(return_depth, 1)
		return_depth = 0
	load_level(Dungeon.generate(_seed, next_depth))
	deepest_depth = maxi(deepest_depth, next_depth)
	# The shelf rotates on descents, so this is where it is checked.
	var _restocked: bool = vendor.restock(
		_seed, descents, deepest_depth, bases, affixes)
	return true


## True when the player is standing on the stairs down.
func player_on_exit() -> bool:
	return level != null and player.is_alive() and player.tile() == level.exit


func _make_player(spawn: Vector2i) -> Hero:
	var c := Hero.new(spawn)
	c.team = Combatant.Team.PLAYER

	var definition: ClassDef = classes.find_class(class_id)
	if definition == null and classes.classes.size() > 0:
		definition = classes.classes[0]
	if definition != null:
		# A save naming a class that no longer exists — or that never did, in a
		# hand-edited file — falls back to the first one. Recording the class
		# actually built keeps `class_id` honest, so the next save does not hand
		# the same unknown id back and the character sheet cannot claim to be
		# something the statline is not.
		class_id = definition.id
		c.display_name = definition.display_name
		c.set_class(definition, classes)

	_give_starting_gear(c, definition)
	return c


## A weapon to open with. Without one the player punches for a pittance and the
## first floor takes a very long time — and section 4.5's whole loop only starts
## once there is something to compare a drop against.
func _give_starting_gear(hero: Hero, definition: ClassDef) -> void:
	var weapon_id: StringName = &"notched_hatchet"
	if definition != null and definition.starting_weapon_id != &"":
		weapon_id = definition.starting_weapon_id
	var base: ItemBase = bases.find(weapon_id)
	if base == null:
		return
	var weapon := Item.new(base, 1)
	weapon.rarity = Item.Rarity.COMMON
	var _equipped: bool = hero.equip_from_inventory(weapon)
	if definition != null and definition.starting_offhand_id != &"":
		var offhand_base: ItemBase = bases.find(definition.starting_offhand_id)
		if offhand_base != null:
			var offhand := Item.new(offhand_base, 1)
			offhand.rarity = Item.Rarity.COMMON
			var _worn: bool = hero.equip_from_inventory(offhand)
	hero.stats.heal_full()
	hero.mana = hero.max_mana


func get_seed() -> int:
	return _seed


## Softens a monster for a class that plays an easier game (the Squire). The
## other classes' scales are 1.0, so this leaves them exactly as they were.
func _ease_for_class(monster: Monster) -> void:
	var definition: ClassDef = player.class_def if player != null else null
	if definition == null:
		return
	if not is_equal_approx(definition.monster_life_scale, 1.0):
		monster.stats.max_life = maxi(1, roundi(float(monster.stats.max_life) * definition.monster_life_scale))
		monster.stats.life = monster.stats.max_life
	if not is_equal_approx(definition.monster_damage_scale, 1.0):
		monster.attack.min_damage = maxi(1, roundi(float(monster.attack.min_damage) * definition.monster_damage_scale))
		monster.attack.max_damage = maxi(monster.attack.min_damage,
			roundi(float(monster.attack.max_damage) * definition.monster_damage_scale))


func add_monster(monster: Monster) -> void:
	monsters.append(monster)


## Living monsters only. Dead ones stay in the array as corpses for the view.
func living_monsters() -> Array[Monster]:
	var out: Array[Monster] = []
	for m: Monster in monsters:
		if m.is_alive():
			out.append(m)
	return out


func monster_at_tile(tile: Vector2i) -> Monster:
	for m: Monster in monsters:
		if m.is_alive() and m.tile() == tile:
			return m
	return null


func current_target() -> Monster:
	return _target


# --- driving -----------------------------------------------------------------

## Advances the simulation exactly one tick.
func step() -> void:
	tick += 1
	events = []
	picked_up = []
	levels_gained = 0
	shrine_taken = ""
	swings_dodged = 0

	if not player.is_alive():
		# The death is registered here rather than where the damage was dealt,
		# so that every route to zero life gets the same respawn cycle — not
		# just the melee hit that happens to be the only one in Phase 2. The
		# burn and poison effects in section 4.3 kill outside any attack
		# resolution, and skipping this would leave respawn_countdown at 0 and
		# revive the player on the very next tick.
		if respawn_countdown <= 0:
			_kill_player()
		_step_dead_player()
		_step_monsters()
		return

	_step_statuses()
	if not player.is_alive():
		# A status effect killed the player this tick. Bail out rather than
		# letting a corpse take its turn; the next step() registers the death.
		return

	player.tick_cooldown()
	player.tick_resources()
	_step_player_intent()
	player.step(TICK_DELTA)
	reveal_around(player.tile())
	_collect_drops()
	_step_shrines()

	# Walking onto the stairs descends. Checked after the player moves and
	# before the monsters act, so arriving on a new floor never happens
	# half-way through resolving the old one's combat.
	if player_on_exit():
		var _descended: bool = descend()
		return

	_step_monsters()


func step_many(count: int) -> void:
	for _i: int in range(count):
		step()


func _step_dead_player() -> void:
	respawn_countdown -= 1
	if respawn_countdown <= 0:
		respawn_player()


## Puts the player back on the spawn tile at full life. Phase 7 turns this into
## a return to the town hub; section 4.3's experience penalty waits for Phase 5,
## since there is no experience yet.
func respawn_player() -> void:
	# Section 4.3: death drops the player to the town hub, keeping their items.
	# load_level() puts them on the town's entrance, so the position is only set
	# here for the case where there is no town to go to — a hand-authored world
	# in a test, which respawns in place as it always did.
	var went_to_town: bool = return_to_town()
	if not went_to_town:
		player.pos = Vector2(spawn_tile)
		player.previous_pos = player.pos
		player.stop()
	player.stats.heal_full()
	player.mana = player.max_mana
	player.reset_cooldown()
	# Back to what a new character carries, never fewer: a retry with an empty
	# belt would be the same fight minus the thing that might win it.
	player.potions = maxi(player.potions, Hero.POTIONS_START)
	respawn_countdown = 0
	_target = null


func _kill_player() -> void:
	player_deaths += 1
	player.stop()
	_target = null
	respawn_countdown = RESPAWN_DELAY_TICKS
	# Section 4.3: keep items, lose a percentage of experience. Never a level —
	# clawing back a spent skill point would take away something the player has
	# been using, which is a worse punishment than the death itself.
	var _lost: int = player.lose_experience_fraction(DEATH_XP_PENALTY)


# --- player intent -----------------------------------------------------------

## Routes the player to `target`. Returns false and leaves the actor untouched
## when the target is a wall, out of bounds, or unreachable — ARPG_SPEC.md
## section 7 requires that clicking a wall does nothing.
func request_move(target: Vector2i) -> bool:
	if not player.is_alive():
		return false
	if not grid.is_walkable(target):
		return false
	# The *start* goes through `walkable_tile_at` for the same reason the goal
	# does elsewhere, and it matters more here: `_step_player_intent` calls
	# `player.stop()` the instant the player is in attack range, which parks it
	# mid-step at a fractional position. Fighting alongside a wall, that
	# position can round onto the wall — and then A* is being asked to start
	# inside solid rock, so it fails, `request_move` refuses, and every click
	# anywhere on the map does nothing at all. The character is simply stuck,
	# with nothing on screen to say why.
	var path: Array[Vector2i] = PathFinder.find_path(
		grid, PathFinder.walkable_tile_at(grid, player.pos), target)
	if path.is_empty():
		return false
	_target = null
	player.set_path(path)
	return true


## Marks a monster as the attack target. The player closes the distance itself
## on subsequent ticks and swings once in range.
func request_attack(target: Monster) -> bool:
	if not player.is_alive() or target == null or not target.is_alive():
		return false
	# A new order redirects *now*. `_step_player_intent` re-paths only while the
	# player is idle — a deliberate guard against a path search every tick for a
	# moving target — so leaving the old path in place meant a new target was only
	# walked to once the walk to the *previous* one had finished. Ordering an
	# attack on something else therefore did nothing until you arrived somewhere
	# you no longer wanted to be, and switching targets repeatedly meant never
	# arriving anywhere. `request_move` has always redirected immediately; this is
	# the same contract for the other order.
	if _target != target:
		player.stop()
	_target = target
	return true


func _step_player_intent() -> void:
	if _target == null:
		return
	if not _target.is_alive():
		_target = null
		player.stop()
		return

	if player.in_attack_range(_target):
		player.stop()
		if player.is_ready_to_attack():
			_resolve_attack(player, _target)
		return

	# Out of range: close in, re-pathing only when idle so a moving target does
	# not trigger a path search every tick.
	#
	# Routed to `walkable_tile_at` rather than `_target.tile()`: a monster that
	# stops half a tile over a boundary rounds onto the wall beside it, and A*
	# cannot enter a wall. That dropped the order silently — the character stood
	# still, the monster stayed untargetable, and the floor could never be
	# finished. See PathFinder.walkable_tile_at.
	if not player.is_moving():
		var goal: Vector2i = PathFinder.walkable_tile_at(grid, _target.pos)
		var path: Array[Vector2i] = PathFinder.find_path(
			grid, PathFinder.walkable_tile_at(grid, player.pos), goal)
		if path.is_empty():
			_target = null
		else:
			player.set_path(path)


# --- monsters ----------------------------------------------------------------

func _step_monsters() -> void:
	var repaths_left: int = REPATH_BUDGET_PER_TICK
	for m: Monster in monsters:
		if not m.is_alive():
			m.state = Monster.State.DEAD
			continue
		m.tick_cooldown()
		m.tick_repath_cooldown()
		m.tick_ai_timers()
		repaths_left = _step_monster_ai(m, repaths_left)
		m.step(TICK_DELTA)


## Runs one monster's state machine. Returns the remaining re-path budget.
func _step_monster_ai(m: Monster, repaths_left: int) -> int:
	var player_alive: bool = player.is_alive()
	var distance: float = m.distance_to(player) if player_alive else INF

	# A wind-up is committed the moment it starts, wherever the boss is and
	# whatever state it is in. This countdown used to live in `_step_boss`,
	# which only runs from the ATTACK branch below — and stepping out of the
	# blast is precisely what leaves attack range, so dodging a special froze
	# `telegraph_ticks` at whatever it held and `is_telegraphing()` stayed true
	# for the rest of the fight. Three things followed, none of them reported as
	# an error: the boss never released another special, so dodging once
	# disabled it permanently; `EntityView._draw_telegraph` painted the danger
	# ring under it forever; and the section 5 balance probe's bot, which
	# refuses to attack while a boss is telegraphing, stood still until the
	# floor timed out — 11 of its 13 stalled floors.
	#
	# Here is also where the mechanic already said it belonged:
	# `_release_boss_special` misses when the player is outside SPECIAL_RADIUS,
	# so walking out is meant to be how the slam is *beaten*, not how it is
	# cancelled. The boss is rooted for the wind-up (`m.stop()` when it starts)
	# rather than chasing, which previously dragged the drawn ring around after
	# a player it could no longer hit.
	# A raised swing falls wherever the boss is in its state machine, for the
	# same reason as the special below: walking out of reach is how it is
	# beaten, and must not freeze it.
	if m.is_boss() and m.is_winding_up():
		m.windup_ticks -= 1
		if m.windup_ticks > 0:
			return repaths_left
		_land_boss_swing(m)
		return repaths_left

	if m.is_boss() and m.is_telegraphing():
		m.telegraph_ticks -= 1
		if m.telegraph_ticks > 0:
			return repaths_left
		m.phase = BossRules.phase_for_life(m.stats.life_fraction())
		_release_boss_special(m)
		m.special_cooldown = BossRules.special_cooldown(m.phase)
		return repaths_left

	match m.state:
		Monster.State.IDLE:
			# Section 4.7: aggro radius AND line of sight. Without the sight
			# check a pack two rooms away wakes up through solid rock, which
			# reads as the level cheating rather than as the monsters being
			# alert.
			if player_alive and distance <= m.aggro_radius \
					and PathFinder.has_line_of_sight(grid, m.tile(), player.tile()):
				_alert_pack(m)

		Monster.State.ALERTED:
			# A beat spent noticing, so a waking pack is visible rather than
			# arriving already moving.
			if not player_alive:
				m.state = Monster.State.RETURN
				return repaths_left
			if m.alert_ticks <= 0:
				m.state = Monster.State.APPROACH

		Monster.State.APPROACH:
			if not player_alive:
				m.state = Monster.State.RETURN
				m.stop()
				return repaths_left
			if m.distance_from_home() > m.leash_radius:
				return _begin_return(m, repaths_left)
			if m.should_flee():
				m.state = Monster.State.FLEE
				m.stop()
				return repaths_left
			# Archetypes that keep their distance stop short and back off if
			# the player closes; melee types simply close.
			if m.preferred_range > 0.0 and distance < m.preferred_range * 0.6:
				m.state = Monster.State.REPOSITION
				m.stop()
				return repaths_left
			if m.in_attack_range(player):
				m.state = Monster.State.ATTACK
				m.stop()
				return repaths_left
			# A charger closes in bursts rather than at a walk.
			if m.archetype() == MonsterDef.Archetype.CHARGER \
					and m.charge_cooldown <= 0 and not m.is_charging() \
					and distance <= m.aggro_radius:
				m.charge_ticks = m.def.charge_ticks
				m.charge_cooldown = m.def.charge_cooldown_ticks
			m.speed_multiplier *= m.def.charge_speed_multiplier if m.is_charging() else 1.0
			# Budgeted re-path. Both ends go through `walkable_tile_at` for the
			# same reason the player's does: either actor can be standing half a
			# tile over a wall boundary, and a monster that cannot path to the
			# player drops to IDLE and abandons the fight.
			if repaths_left > 0 and m.repath_cooldown <= 0 and not m.is_moving():
				var path: Array[Vector2i] = PathFinder.find_path(
					grid, PathFinder.walkable_tile_at(grid, m.pos),
					PathFinder.walkable_tile_at(grid, player.pos))
				m.repath_cooldown = MONSTER_REPATH_INTERVAL
				if path.is_empty():
					m.state = Monster.State.IDLE
				else:
					m.set_path(path)
				return repaths_left - 1

		Monster.State.ATTACK:
			if not player_alive:
				m.state = Monster.State.RETURN
				return repaths_left
			if m.should_flee():
				m.state = Monster.State.FLEE
				return repaths_left
			if not m.in_attack_range(player):
				m.state = Monster.State.APPROACH
				return repaths_left
			if m.preferred_range > 0.0 and distance < m.preferred_range * 0.6:
				m.state = Monster.State.REPOSITION
				return repaths_left
			_act_in_attack(m)

		Monster.State.REPOSITION:
			# Back away to preferred range. Ranged and caster types do this
			# rather than standing still while being hit.
			if not player_alive or m.should_flee():
				m.state = Monster.State.RETURN if not player_alive else Monster.State.FLEE
				m.stop()
				return repaths_left
			if distance >= m.preferred_range:
				m.state = Monster.State.ATTACK
				m.stop()
				return repaths_left
			if repaths_left > 0 and not m.is_moving():
				return _step_away(m, repaths_left)

		Monster.State.FLEE:
			if not m.should_flee():
				m.state = Monster.State.APPROACH
				return repaths_left
			if not player_alive:
				m.state = Monster.State.RETURN
				return repaths_left
			if repaths_left > 0 and not m.is_moving():
				return _step_away(m, repaths_left)

		Monster.State.RETURN:
			# Deliberately does not look at the player at all. A monster that
			# re-aggroed while walking home would break its leash again on the
			# next tick and flip between states forever without ever arriving.
			if m.is_moving():
				return repaths_left
			if m.distance_from_home() <= ARRIVED_HOME_EPSILON:
				m.state = Monster.State.IDLE
				return repaths_left
			# Stalled short of home — either it was pushed off its route or the
			# path failed. Try again while budget allows, and give up into IDLE
			# rather than spinning if home is genuinely unreachable.
			return _begin_return(m, repaths_left)

		Monster.State.DEAD:
			pass

	return repaths_left


## Wakes `m` and everything in its pack. Section 4.7's pack cohesion: a group
## that wakes one at a time gets killed one at a time, which is neither
## threatening nor what a pack is.
func _alert_pack(m: Monster) -> void:
	m.state = Monster.State.ALERTED
	m.alert_ticks = Monster.ALERT_TICKS
	if m.pack_id < 0:
		return
	for other: Monster in monsters:
		if other.pack_id != m.pack_id or not other.is_alive():
			continue
		if other.state != Monster.State.IDLE:
			continue
		other.state = Monster.State.ALERTED
		other.alert_ticks = Monster.ALERT_TICKS


## Paths `m` directly away from the player. Used by REPOSITION and FLEE.
##
## The destination is a tile, not a direction, so the retreat routes around
## walls instead of backing into one and standing there.
func _step_away(m: Monster, repaths_left: int) -> int:
	var direction: Vector2 = (m.pos - player.pos).normalized()
	if direction.length_squared() < 0.01:
		direction = Vector2(1.0, 0.0)
	var wanted: Vector2i = m.tile() + Vector2i(
		roundi(direction.x * RETREAT_DISTANCE), roundi(direction.y * RETREAT_DISTANCE))

	# Try progressively shorter retreats rather than giving up on the first
	# blocked tile — a monster cornered against a wall should still shuffle.
	for scale: float in [1.0, 0.6, 0.3]:
		var target := Vector2i(
			m.tile().x + roundi(float(wanted.x - m.tile().x) * scale),
			m.tile().y + roundi(float(wanted.y - m.tile().y) * scale))
		if not grid.is_walkable(target):
			continue
		var path: Array[Vector2i] = PathFinder.find_path(
			grid, PathFinder.walkable_tile_at(grid, m.pos), target)
		if path.is_empty():
			continue
		m.repath_cooldown = MONSTER_REPATH_INTERVAL
		m.set_path(path)
		return repaths_left - 1
	return repaths_left


## What a monster does once it is in range and ready: swing, summon, buff, or —
## for a boss — wind up and release a telegraphed special.
func _act_in_attack(m: Monster) -> void:
	if m.is_boss():
		_step_boss(m)
		return

	match m.archetype():
		MonsterDef.Archetype.CASTER:
			if m.summon_cooldown <= 0 and m.def != null and m.def.summon_id != &"":
				_summon_minions(m)
				return
		MonsterDef.Archetype.SUPPORT:
			if m.buff_cooldown <= 0 and m.def != null:
				_buff_allies(m)
				return
		_:
			pass

	if m.is_ready_to_attack():
		_resolve_attack(m, player)


## Section 4.6: a boss telegraphs its special, then lands it. The wind-up is the
## whole point — the player has to be able to see it coming and move.
func _step_boss(m: Monster) -> void:
	m.phase = BossRules.phase_for_life(m.stats.life_fraction())

	# Counting the wind-up down and releasing it belong to `_step_monster_ai`,
	# which runs whatever state the boss is in; see the note there. *Starting*
	# one stays here, because a boss should only begin a special while it is
	# actually in a fight rather than while walking home.
	if m.is_telegraphing():
		return

	if m.special_cooldown <= 0:
		m.telegraph_ticks = BossRules.telegraph_ticks(m.phase)
		m.stop()
		return

	if m.is_ready_to_attack():
		# Raised, not struck: see BossRules.SWING_WINDUP_TICKS.
		m.windup_ticks = BossRules.SWING_WINDUP_TICKS
		m.stop()


## The end of a boss's swing wind-up: it hits if the player is still within
## reach, and is spent either way.
func _land_boss_swing(m: Monster) -> void:
	if player.is_alive() and m.distance_to(player) <= m.attack.range_tiles + BossRules.SWING_GRACE:
		_resolve_attack(m, player)
	else:
		m.start_cooldown()
		swings_dodged += 1


## The special lands in a radius around where the boss is standing. Anything
## caught in it takes a multiple of a normal swing — including nothing at all,
## if the player used the telegraph to walk out.
## Boss swings that fell on empty air because the player stepped out. The view
## and the sound read it each tick; reset in step().
var swings_dodged: int = 0


func _release_boss_special(m: Monster) -> void:
	m.start_cooldown()
	if not player.is_alive():
		return
	if player.pos.distance_to(m.pos) > BossRules.SPECIAL_RADIUS:
		# Dodged. The event is still recorded so the view can show the slam
		# happening even when it hits nobody.
		return

	var multiplier: float = BossRules.special_multiplier(m.phase)
	var spec := AttackSpec.new(
		maxi(1, roundi(float(m.attack.min_damage) * multiplier)),
		maxi(1, roundi(float(m.attack.max_damage) * multiplier)),
		m.attack.type, m.attack.cooldown_ticks, BossRules.SPECIAL_RADIUS)
	var result: DamageResult = Damage.resolve(spec, m.stats, player.stats, rng,
		player.statuses.damage_taken_multiplier())
	result.amount = player.stats.apply_damage(result.amount)
	events.append(CombatEvent.new(player.pos, result, not player.is_alive(), true, tick))
	if player.is_alive():
		var _inflicted: StatusEffect = StatusRules.apply_from_hit(
			player, result.type, result.amount)


## A caster's minions. They spawn already awake and sharing its pack, so they
## join the fight instead of standing where they appeared.
func _summon_minions(m: Monster) -> void:
	m.summon_cooldown = m.def.summon_cooldown_ticks
	if monsters_table == null:
		return
	var minion_def: MonsterDef = monsters_table.find(m.def.summon_id)
	if minion_def == null:
		return
	for i: int in range(m.def.summon_count):
		var offset := Vector2i(
			rng.next_range_i(-2, 2), rng.next_range_i(-2, 2))
		var tile: Vector2i = m.tile() + offset
		if not grid.is_walkable(tile):
			tile = m.tile()
		var minion: Monster = Monster.from_def(minion_def, tile, m.area_level)
		minion.pack_id = m.pack_id
		minion.state = Monster.State.APPROACH
		# Summons drop nothing. Otherwise a caster left alive is an infinite
		# loot fountain, which is a farm rather than a fight.
		minion.loot_bonus = 0.0
		_ease_for_class(minion)
		monsters.append(minion)


## A support type's buff. Applied as a timed damage bonus on nearby allies
## rather than a permanent stat change, so killing the support actually matters.
func _buff_allies(m: Monster) -> void:
	m.buff_cooldown = m.def.buff_refresh_ticks
	for other: Monster in monsters:
		if other == m or not other.is_alive():
			continue
		if other.pos.distance_to(m.pos) > m.def.buff_radius:
			continue
		other.stats.damage_multiplier = 1.0 + m.def.buff_damage_percent / 100.0
		other.buff_cooldown = m.def.buff_refresh_ticks


## Sends `m` home, ignoring the player until it arrives. Returns the remaining
## re-path budget.
func _begin_return(m: Monster, repaths_left: int) -> int:
	m.state = Monster.State.RETURN
	if m.tile() == m.home:
		m.pos = Vector2(m.home)
		m.stop()
		m.state = Monster.State.IDLE
		return repaths_left
	if repaths_left <= 0 or m.repath_cooldown > 0:
		m.stop()
		return repaths_left
	var path: Array[Vector2i] = PathFinder.find_path(
		grid, PathFinder.walkable_tile_at(grid, m.pos), m.home)
	m.repath_cooldown = MONSTER_REPATH_INTERVAL
	if path.is_empty():
		m.stop()
		m.state = Monster.State.IDLE
		return repaths_left
	m.set_path(path)
	return repaths_left - 1


# --- resolution --------------------------------------------------------------

## Uses the player's selected active skill on `target`. ARPG_SPEC.md section
## 4.4's resource costs and cooldowns.
##
## Returns false when there is no skill, it is on cooldown, mana is short, or
## the target is out of range. The cost is only spent once all of that passes,
## so a refused cast never quietly drains mana.
## Drinks a healing draught. Called from input, between ticks, like
## `use_skill`. Returns the life restored, 0 if nothing was drunk.
func drink_potion() -> int:
	return player.drink_potion()


func use_skill(target: Monster) -> bool:
	var skill: Skill = player.selected_active()
	if skill == null or not player.is_alive():
		return false
	if target == null or not target.is_alive():
		return false
	if not player.skill_reaches(skill, player.pos.distance_to(target.pos)):
		return false
	if not player.commit_skill(skill):
		return false

	var rank: int = player.skills.rank_of(skill.id)
	var multiplier: float = skill.damage_percent_at(rank) / 100.0
	var spec := AttackSpec.new(
		maxi(1, roundi(float(player.attack.min_damage) * multiplier)),
		maxi(1, roundi(float(player.attack.max_damage) * multiplier)),
		skill.damage_type, skill.cooldown_ticks, skill.range_tiles)

	var struck: Array[Monster] = [target]
	if skill.radius_tiles > 0.0:
		# An area skill catches everything around the primary target, which is
		# what makes the Warden's cleave and the Emberwright's blasts feel
		# different from a swing.
		struck = []
		for m: Monster in monsters:
			if m.is_alive() and m.pos.distance_to(target.pos) <= skill.radius_tiles:
				struck.append(m)

	for victim: Monster in struck:
		_apply_skill_hit(spec, victim)
	return true


func _apply_skill_hit(spec: AttackSpec, victim: Monster) -> void:
	var result: DamageResult = Damage.resolve(spec, player.stats, victim.stats, rng,
		victim.statuses.damage_taken_multiplier())
	result.amount = victim.stats.apply_damage(result.amount)
	var died: bool = not victim.is_alive()
	events.append(CombatEvent.new(victim.pos, result, died, false, tick))
	if died:
		_register_monster_death(victim)
		return
	# A skill's damage type is the skill's own, so an Emberwright's bolt burns
	# and a Kestrel's coated blade poisons.
	var _inflicted: StatusEffect = StatusRules.apply_from_hit(
		victim, spec.type, result.amount)


func _resolve_attack(attacker: Combatant, defender: Combatant) -> void:
	# Section 4.4: Agility grants a chance to avoid a hit outright. Deliberately
	# outside section 4.3's six-step pipeline — that order is fixed, and this is
	# a different question asked before any damage is rolled. The roll is always
	# drawn so the RNG stream does not depend on who is being hit.
	var dodge_roll: float = rng.next_float()
	if defender is Hero and dodge_roll < (defender as Hero).dodge_chance():
		attacker.start_cooldown()
		return

	var result: DamageResult = attacker.strike(defender, rng)
	var died: bool = not defender.is_alive()
	var on_player: bool = defender.team == Combatant.Team.PLAYER
	events.append(CombatEvent.new(defender.pos, result, died, on_player, tick))

	if not died:
		var _inflicted: StatusEffect = StatusRules.apply_from_hit(
			defender, result.type, result.amount)
		_apply_elemental_riders(attacker, defender)

	if died and not on_player and defender is Monster:
		_register_monster_death(defender as Monster)


## Advances every combatant's status effects one tick, applying their damage
## over time and refreshing the movement slow chill imposes.
##
## Damage over time still goes through resistances: a burn is fire damage, and
## fire resistance ought to answer for it whether it arrived as a hit or as a
## lingering effect.
func _step_statuses() -> void:
	_advance_statuses_on(player)
	for m: Monster in monsters:
		if m.is_alive():
			_advance_statuses_on(m)


func _advance_statuses_on(target: Combatant) -> void:
	# Chill is rebuilt from scratch each tick rather than adjusted, so an expired
	# slow cannot leave the actor permanently slower.
	target.speed_multiplier = 1.0 - target.statuses.slow_fraction()
	if target.statuses.is_empty():
		return

	var by_type: PackedInt32Array = target.statuses.advance()
	var died: bool = false
	for type: int in range(Damage.TYPE_COUNT):
		var raw: int = by_type[type]
		if raw <= 0:
			continue
		var damage_type: Damage.Type = type as Damage.Type
		var reduction: float = Damage.physical_reduction(target.stats.armor) \
			if damage_type == Damage.Type.PHYSICAL \
			else Damage.resistance_reduction(target.stats.get_resistance(damage_type))
		var final: int = maxi(1, floori(float(raw) * (1.0 - reduction)))
		# Applied at once — the delay is only in how it is *reported*.
		target.statuses.note_display_damage(damage_type, target.stats.apply_damage(final))
		if not target.is_alive():
			died = true
			break

	# Report the tally on an interval, or immediately if this killed them —
	# a death has to produce its number on the tick it happens.
	if died or (tick % DOT_REPORT_INTERVAL == 0 and target.statuses.has_pending_display()):
		_report_status_damage(target, died)

	if died and target is Monster:
		_register_monster_death(target as Monster)


## Turns accumulated damage-over-time into one combat event per damage type.
func _report_status_damage(target: Combatant, died: bool) -> void:
	var tally: PackedInt32Array = target.statuses.take_display_damage()
	for type: int in range(Damage.TYPE_COUNT):
		if tally[type] <= 0:
			continue
		var result := DamageResult.new()
		result.type = type as Damage.Type
		result.base_roll = tally[type]
		result.after_flat = tally[type]
		result.after_multiplier = float(tally[type])
		result.amount = tally[type]
		events.append(CombatEvent.new(target.pos, result, died,
			target.team == Combatant.Team.PLAYER, tick, CombatEvent.Kind.STATUS))


## Extra hits for every elemental type the attacker adds flat damage to.
##
## This is what makes Phase 4's FLAT_FIRE and friends real: a weapon's swing is
## physical, so before this the only flat affix that ever reached a hit was
## FLAT_PHYSICAL and every elemental one was a dead roll.
##
## Each rider is a full pass through the pipeline as its own damage type, so the
## target's resistance to that element applies and the matching status is
## inflicted. The rider's spec rolls 0-0 on purpose: step 2 of the pipeline adds
## the attacker's flat damage for the type, so the flat value arrives exactly
## once rather than being counted as both a base roll and an addition.
func _apply_elemental_riders(attacker: Combatant, defender: Combatant) -> void:
	for type: int in range(Damage.TYPE_COUNT):
		var damage_type: Damage.Type = type as Damage.Type
		if damage_type == Damage.Type.PHYSICAL:
			continue
		if attacker.stats.get_flat_added(damage_type) <= 0:
			continue
		if not defender.is_alive():
			return

		var rider := AttackSpec.new(0, 0, damage_type,
			attacker.attack.cooldown_ticks, attacker.attack.range_tiles)
		var hit: DamageResult = Damage.resolve(rider, attacker.stats, defender.stats,
			rng, defender.statuses.damage_taken_multiplier())
		hit.amount = defender.stats.apply_damage(hit.amount)
		var killed: bool = not defender.is_alive()
		events.append(CombatEvent.new(defender.pos, hit, killed,
			defender.team == Combatant.Team.PLAYER, tick, CombatEvent.Kind.RIDER))
		if killed:
			if defender is Monster:
				_register_monster_death(defender as Monster)
			return
		var _inflicted: StatusEffect = StatusRules.apply_from_hit(
			defender, damage_type, hit.amount)


## Drops and experience for a slain monster. Shared by every route a monster can
## die by — a swing, a skill, or a status effect ticking — because a second
## death path is how a corpse ends up still dropping loot twice.
func _register_monster_death(slain: Monster) -> void:
	_roll_drops(slain)
	levels_gained += player.gain_experience(
		LevelCurve.xp_reward(slain.area_level, player.level))


## Fills a floor's treasure vaults. ARPG_SPEC.md section 4.6 calls them treasure
## vaults, so they contain guaranteed loot rather than being a shaped room.
##
## The drops are placed as ordinary ground items, so picking them up, the bag
## being full, and the rarity colouring all work exactly as they do anywhere
## else — a vault is a good place to find loot, not a separate loot system.
func _stock_vaults(floor_level: Level) -> void:
	var vault_rng := Rng.new(Dungeon.monster_seed(_seed, floor_level.depth) ^ 0x1b873593)
	for piece: SetPiece in floor_level.set_pieces:
		if piece.kind != SetPiece.Kind.TREASURE_VAULT or piece.used:
			continue
		piece.used = true
		for i: int in range(VAULT_ITEM_COUNT):
			var tile: Vector2i = _vault_tile(piece, i)
			if not grid.is_walkable(tile):
				tile = piece.focus
			# Vault loot rolls with luck, so a vault is worth crossing a floor
			# for rather than being three more commons.
			var item: Item = LootGen.roll_item(
				bases, affixes, floor_level.area_level, vault_rng, VAULT_LUCK)
			if item != null:
				ground.append(GroundItem.of_item(item, tile, tick))
		ground.append(GroundItem.of_gold(
			vault_rng.next_range_i(VAULT_GOLD_MIN, VAULT_GOLD_MAX)
				+ VAULT_GOLD_PER_LEVEL * floor_level.area_level,
			piece.focus, tick))


## Spreads a vault's contents around its focus so the drops do not stack on one
## tile and hide each other's labels.
static func _vault_tile(piece: SetPiece, index: int) -> Vector2i:
	var offsets: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, 1), Vector2i(0, -1),
	]
	return piece.focus + offsets[index % offsets.size()]


## Reacts to the player standing on a shrine. One use each (section 4.6).
func _step_shrines() -> void:
	if level == null or not player.is_alive():
		return
	var tile: Vector2i = player.tile()
	for piece: SetPiece in level.set_pieces:
		if piece.kind != SetPiece.Kind.SHRINE or piece.used:
			continue
		if piece.focus != tile:
			continue
		piece.used = true
		var boon: ShrineRules.Boon = ShrineRules.boon_for(piece.focus)
		var described: String = ShrineRules.apply(boon, player)
		if described != "":
			shrine_taken = "%s — %s" % [ShrineRules.boon_name(boon), described]


## Marks everything within EXPLORE_RADIUS of `centre` as seen.
##
## A plain radius rather than a line-of-sight sweep: the minimap is a map the
## character is drawing as they walk, not a rendering of what is currently in
## view, and revealing a room only once every corner of it has been stared at
## makes the map lag behind where the player knows they have been.
func reveal_around(centre: Vector2i) -> void:
	if explored.is_empty():
		return
	var radius_squared: int = EXPLORE_RADIUS * EXPLORE_RADIUS
	for dy: int in range(-EXPLORE_RADIUS, EXPLORE_RADIUS + 1):
		for dx: int in range(-EXPLORE_RADIUS, EXPLORE_RADIUS + 1):
			if dx * dx + dy * dy > radius_squared:
				continue
			var tile: Vector2i = centre + Vector2i(dx, dy)
			if not grid.in_bounds(tile):
				continue
			explored[grid.tile_to_index(tile)] = 1


func is_explored(tile: Vector2i) -> bool:
	if explored.is_empty() or not grid.in_bounds(tile):
		return false
	return explored[grid.tile_to_index(tile)] == 1


func explored_count() -> int:
	var total: int = 0
	for i: int in range(explored.size()):
		if explored[i] == 1:
			total += 1
	return total


## Picks up whatever the player is standing on. Gold always goes in; an item
## only does if the bag has room, and is otherwise left lying there rather than
## being destroyed or silently skipped forever — walking off and back on tries
## again once space has been made.
func _collect_drops() -> void:
	if ground.is_empty():
		return
	var here: Vector2i = player.tile()
	var remaining: Array[GroundItem] = []
	for drop: GroundItem in ground:
		if drop.tile != here:
			remaining.append(drop)
			continue
		if drop.is_potion():
			# A full belt leaves the draught lying there for later, like an
			# item with no room in the bag.
			if player.add_potions(drop.potions) > 0:
				picked_up.append(drop)
			else:
				remaining.append(drop)
			continue
		if drop.is_gold():
			player.add_gold(drop.gold)
			picked_up.append(drop)
			continue
		if player.inventory.add(drop.item):
			picked_up.append(drop)
		else:
			remaining.append(drop)
	ground = remaining


## True when there is a drop on `tile` the player has not taken.
func drops_at(tile: Vector2i) -> Array[GroundItem]:
	var out: Array[GroundItem] = []
	for drop: GroundItem in ground:
		if drop.tile == tile:
			out.append(drop)
	return out


## Loot from a kill lands on the monster's tile. Drawn from `rng`, the same
## stream combat uses, because a drop is a consequence of the fight rather than
## a property of the floor — unlike level layout, which has its own stream so it
## cannot be shifted by how a fight went.
func _roll_drops(monster: Monster) -> void:
	var drops: Array[GroundItem] = DropRoller.roll_drops(monster, bases, affixes, rng, tick)
	# Not `monster.tile()`: a monster that dies half a tile over a boundary
	# rounds onto the wall beside it, and loot left there can never be picked
	# up, because pickup needs the player standing on the tile. The same
	# rounding made monsters untargetable; see `_step_player_intent`.
	var landing: Vector2i = PathFinder.walkable_tile_at(grid, monster.pos)
	for drop: GroundItem in drops:
		drop.tile = landing
		ground.append(drop)
