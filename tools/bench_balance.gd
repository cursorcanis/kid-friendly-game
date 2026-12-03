extends SceneTree
## Balance probe: plays the descent headlessly and reports what it costs.
## ARPG_SPEC.md section 5, Phase 7's "balance pass".
##
##   godot --headless --path . --script res://tools/bench_balance.gd
##   godot --headless --path . --script res://tools/bench_balance.gd -- 40
##
## The optional argument is the deepest floor to attempt.
##
## Same reasoning as tools/bench_sim.gd: this is **not** a GUT test. It reports
## and a human reads it. The difference is that bench_sim measures wall-clock
## cost, which a slower machine would fail for reasons unrelated to the code,
## while this measures the *simulation*, which is deterministic — so the numbers
## here are reproducible and an assertion would be legitimate. It is still not a
## test, for a different reason: there is no correct answer to assert. "Floor 20
## takes 90 seconds" is neither pass nor fail until someone decides what the
## game is supposed to feel like, and that decision belongs in NOTES.md, not in
## an assertion nobody can argue with.
##
## What the bot is, precisely, because every number below is a number *about the
## bot* as much as about the game:
##
##   - It fights whatever is nearest, at melee range, using its skill the moment
##     the skill is off cooldown and affordable. It never saves a cooldown for a
##     rare. A human plays better than this. Given --kite it also steps out of a
##     pack between its own swings, which is the one thing a player of a
##     movement class does that changes the answer; see
##     `_back_off_from_the_pack`, and read every table without that flag as
##     being about a bot that cannot reposition at all.
##   - It spends every attribute point on the class's primary attribute and
##     every skill point on the shallowest available skill, immediately.
##   - It equips an item only if doing so raises a power score built from the
##     hero's own recomputed stats (see `_score`). It picks up nothing it does
##     not walk over.
##   - It gives up on a floor after CLEAR_TIMEOUT_TICKS and descends anyway,
##     which is what a player who has had enough does.
##
## So read a bad number as "this floor is hard for a player who does not think",
## and a good one as an upper bound on difficulty rather than a promise.

const DEFAULT_MAX_DEPTH: int = 30

## Runs per class. The simulation is deterministic, so variance across these
## comes only from the seed — which is exactly the variance worth reporting,
## because a player gets one seed and lives in it.
const SEEDS: Array[int] = [20260813, 411, 90210]

## Extra seeds, appended after `SEEDS` when `--seeds N` asks for more than three.
## Fixed rather than generated, so "the 9-seed run" means the same nine floors
## to everyone who repeats it. A probe whose sample moves between runs cannot
## settle an argument about whether a class is weak.
## **Append only, never reorder or remove.** `--seeds 12` has to keep meaning the
## same twelve seeds or every table in NOTES.md stops being comparable to the next
## run. The list grew from 15 to 45 when twelve seeds turned out to be too few to
## tell two values of `life_regen_percent` apart: a per-seed outcome is chaotic in
## the constant, because changing recovery changes *when* the character dies and
## that changes every floor, respawn and fight after it. Seed 20261224 gave up on
## depth 1 at 2.0, depth 8 at 2.7 and depth 1 again at 3.4.
const EXTRA_SEEDS: Array[int] = [
	7, 1337, 20260827, 55501, 8675309, 42424, 999983, 31337, 20261224,
	123457, 606060, 77007, 250000, 4815162, 90210421,
	3, 11, 29, 83, 197, 541, 1213, 2729, 6101, 13297,
	28657, 63001, 140009, 311111, 700001, 1500007, 3300017, 7100003,
	15000017, 32000011, 68000003, 145000001, 310000007, 660000001,
	1400000011, 2100000013, 5, 13, 89, 233,
]

## A floor the bot cannot finish in this many ticks is abandoned. Two minutes of
## simulated time is already well past the point where a floor has outstayed its
## welcome -- for an ordinary floor, which finishes in 45 to 60 seconds. **A boss
## floor does not.** `BossRules.BOSS_LIFE_MULTIPLIER` is 9, so depth 4 runs 107 to
## 118 seconds for every class, right against this cap, and a floor abandoned here
## is scored exactly like a floor the character could not survive. That is the
## shape of the travel-budget bug in CLAUDE.md's gotchas: a fixed budget in the
## bot reading as a difficulty cliff in the game.
##
## Overridable with `--floor-timeout <seconds>` so the question can be asked
## without changing what every recorded table means. The default is unchanged.
const CLEAR_TIMEOUT_TICKS: int = 60 * 120

## The timeout actually in force, after `--floor-timeout`.
var _clear_timeout_ticks: int = CLEAR_TIMEOUT_TICKS

## Ticks between re-issuing an order. Every tick is wasteful and drowns the
## pathfinder; the AI repaths on a similar interval anyway.
const ORDER_INTERVAL: int = 6

## Travel budgets are measured from the route the pathfinder actually returned,
## never fixed — see `_travel_budget`. `_place_stairs` puts the entrance and exit
## in the two rooms *furthest apart*, so the walk to the stairs is the longest
## one on the floor by construction and grows with the floor.
##
## Multiplier on that measured route, covering the walk being interrupted: chill,
## being body-blocked by a pack, and stopping to trade hits on the way through.
const TRAVEL_SAFETY: float = 2.5

## Added to every travel budget, so that a two-tile step still tolerates one
## interruption rather than expiring on it.
const TRAVEL_GRACE_TICKS: int = 60 * 3

## Floor under the speed a budget is sized from, so an actor slowed to a crawl
## cannot ask for an effectively unbounded one.
const MIN_BUDGET_SPEED: float = 1.0

## Wall-clock ceiling for the whole probe. Not a simulation limit — a guard, so
## that a bot which finds a way to walk in circles forever reports a truncated
## table instead of hanging a session. It has been hit, more than once.
const WALL_CLOCK_BUDGET_MS: int = 1000 * 300

## Deaths on one floor before the run is called off. A character that dies three
## times on the same floor has hit the wall this probe exists to find;
## descending further only measures how fast the corpse falls.
const DEATHS_BEFORE_GIVING_UP: int = 3

## Exponent on effective life in the power score. Below 1.0 so that a piece of
## armour cannot beat a weapon outright — the bot has to kill things too.
const SCORE_LIFE_WEIGHT: float = 0.35

## Life fraction below which the bot goes looking for a Mending shrine.
const SHRINE_LIFE_THRESHOLD: float = 0.5

## How far the bot will step out of a fight to pick something up.
const LOOT_DETOUR_TILES: float = 6.0

## Ceiling on one loot detour. LOOT_DETOUR_TILES at the slowest class's speed is
## under two seconds; five is generous.
const LOOT_DETOUR_TICKS: int = 60 * 5

## Tiles by which a new candidate must beat the current target before the bot
## switches to it. "Fights whatever is nearest" has to mean nearest *when it
## chose*, not nearest this tick: re-picking every order made the bot walk
## 311-463 tiles in two minutes while spending as little as 1 tick in 7200 in
## attack range, because the order changed and the path did not.
const TARGET_SWITCH_MARGIN: float = 3.0

## Clearance past the special's radius the bot aims for when stepping out of a
## telegraph. `World._resolve_special` measures at the moment it lands, so
## arriving exactly on the boundary is a coin flip.
const DODGE_MARGIN: float = 1.4

## Ticks of nothing happening before a floor is called a stalemate.
const STALEMATE_TICKS: int = 60 * 20

## Depth at which `--gear` dumps what the bot is wearing against what it is
## carrying and refusing to wear. Deep enough that the character has had time to
## find something, shallow enough that every class reaches it.
const GEAR_DUMP_DEPTH: int = 7

## Ceiling on the equip hill-climb. See _wear_upgrades.
const MAX_EQUIP_PASSES: int = 60

## Ticks between checking whether it is worth leaving the fight for a shrine or
## a drop. Every tick is pure waste — nothing drops that fast — and each check
## costs a pathfind.
const DETOUR_SCAN_INTERVAL: int = 30

## Slack in ticks on the walk back in.
##
## The return follows an A* path around whatever the retreat put between the bot
## and its target, so the straight-line estimate it is added to is optimistic;
## without slack the bot arrives a beat late every cycle and hands back exactly
## the damage the retreat was meant to save.
const KITE_RETURN_SLACK: int = 8

## Melee attackers that must be able to reach the bot before it backs off.
##
## Two, not one, and this is the whole reason kiting is worth anything here. A
## monster whose cooldown comes up while the player is away does not lose the
## swing: `Combatant.start_cooldown` runs inside `strike`, so an attacker that
## is ready but out of reach simply holds the swing and lands it the instant the
## player steps back in. Against one monster the bot would therefore be hit
## exactly as often and have paid the travel time for nothing. What kiting
## actually buys is not fighting a pack all at once — strung out behind a
## retreating player only the leading one or two are ever in reach, and the rest
## swing at air.
const KITE_CROWD: int = 2

## How far the bot backs off. Past the reach of everything melee in the game
## (1.3-1.8 tiles) with room to spare, and short enough that stepping back in to
## swing costs a fraction of a cooldown rather than the whole of it.
const KITE_STEP: float = 3.0

## Slack on the reach test when counting the crowd. Without it the count
## flickers between one and two as a pack shuffles, and the bot orders and
## abandons a retreat every few ticks instead of committing to one.
const KITE_CROWD_MARGIN: float = 0.75

## Attackers in reach at once that `--crowd` counts as being swarmed.
const SWARMED_AT: int = 3

## The two windows `--burst` rolls damage over, in ticks. One second and two.
## A death is not an average, it is the moment the incoming rate happened to
## exceed what was left, so the figure that ought to predict deaths is the worst
## short window rather than the mean.
const BURST_SHORT_TICKS: int = 60
const BURST_LONG_TICKS: int = 120

## Life fractions `--burst` counts time below. The first is "in trouble", the
## second is "one unlucky window from dead".
const LOW_LIFE: float = 0.25
const CRITICAL_LIFE: float = 0.10


## Drop tiles the bot tried and could not reach, cleared on every new floor.
var _refused_loot: Dictionary = {}

## Whether a step out of a telegraph is already under way, so the bot orders it
## once rather than re-pathing every tick of the wind-up.
var _dodging: bool = false

## Who the bot is committed to fighting. See _choose_target.
var _current_target: Monster = null

## Closest the bot has got to `_current_target`, so that closing on it counts as
## progress. Reset whenever the target changes.
var _closest_approach: float = INF

## Set by `--gear`. Prints, per depth, how full the bag is and how much loot
## was walked over and left where it lay. The `worn` column says the bot stops
## equipping upgrades around depth 5 and never starts again; this is what tells
## the three candidate reasons apart — a full bag, a drop table with nothing
## better in it, or a scoring function that refuses everything.
var _gear: bool = false

## One `--gear` dump per class, on the first seed, so the diagnostic does not
## bury the table it is attached to.
var _gear_dumped: bool = false

## How the damage a character faces on the floor it is standing on is split
## across the five types, summing to 1.0. Read from the monster table rather
## than assumed, so that adding a monster moves the weighting on its own. Used
## by `_score` to value a resistance roll against an armour roll.
##
## Rebuilt per floor, and it has to be. A depth-independent mix was tried first
## on the reasoning that a score changing meaning with depth would be worse than
## a rough one that does not — which was simply wrong: `_score` only ever
## compares two items at the same instant, never across depths, so there is no
## consistency to protect. What it cost was concrete. Nothing in the game deals
## fire at all, and cold and lightning do not appear until `min_area_level` 7
## and 9, so a flat mix had the bot paying for resistance against monsters that
## do not exist yet on every floor above those.
var _damage_mix: PackedFloat32Array = PackedFloat32Array()

## `_score` on depth 1, so every deeper row can be shown as a multiple of where
## the character started rather than as a raw number nothing can be read from.
var _first_depth_power: float = 0.0

## The seed of the descent under way. `FloorRow.run_seed` is not filled in until
## the floor is over, so anything running mid-floor has to read it from here.
var _current_seed: int = 0

## Set by `--kite`. Off by default, deliberately: every depth figure written
## down in NOTES.md was measured by a bot that stands still and trades, and a
## bot that quietly started fighting differently would make those numbers
## incomparable rather than better. Run it both ways and report both.
var _kite: bool = false

## Set by `--spread`. Off by default for the same reason as `--kite`. The default
## build breaks ties within a row by table order, which is not equally dumb for
## every class: it maxes the Warden's Ironskin (armour), the Kestrel's Fleet (move
## speed) and the Emberwright's Emberbolt (its damage skill) before anything else,
## so only one class spends its first five points on offence. `--spread` breaks
## ties by lowest current rank instead, so points spread across all three
## branches whatever order the table lists them in.
var _spread: bool = false

## True while a step back is under way, so the retreat is ordered once rather
## than re-pathed on every tick of it.
var _kiting: bool = false

## Ticks spent retreating, and ticks spent fighting at all, per class.
##
## Reported rather than assumed, because a bot that never actually backs off
## would produce a table indistinguishable from one where backing off does not
## help — and those two conclusions could not be further apart. The Kestrel is
## exactly the case that needs the check: it swings quickly, so it has the least
## cooldown to spend walking, and it might reasonably never qualify at all.
var _kite_ticks: int = 0
var _fight_ticks: int = 0

## Set by `--crowd`. Prints, per depth, how many monsters could land a hit on
## the character on an average combat tick, how many were awake and coming, and
## how big a hit was. `took/s` says *that* one class bleeds faster than another;
## this is what tells "more of them reach it at once" apart from "each hit is
## bigger" and from "it spends longer in the fight".
var _crowd: bool = false

## Set by `--pull`. `--crowd` found the Kestrel fighting 1.32x as many awake
## monsters at once and could not say why. `awake` is a stock, so it is either
## filled faster or drained slower: this counts the filling (how many monsters
## are woken, per second and per tile walked) and derives the draining (how long
## the average monster stays awake, which is the stock over the inflow).
## Sampled on *every* tick rather than only combat ticks, because most of the
## waking happens while walking.
var _pull: bool = false

## Set by `--burst`. Three sections of NOTES.md establish that the Kestrel's
## average floor costs 1.16x the Warden's with 0.74x the margin, which multiplies
## out to 0.64x the survivable contact -- and it still dies 2.4x as often. A
## factor of 1.56 is unaccounted for, and averages cannot account for it: dying
## is a tail event. This measures the tail. Worst damage in any one- and
## two-second window as a share of the life pool, and how much of a floor is
## spent low enough that an ordinary window would finish it.
var _burst: bool = false

## Damage taken per tick over the last `BURST_LONG_TICKS`, as a ring, with both
## window sums maintained incrementally. Reset per attempt.
var _dmg_ring: PackedInt32Array = PackedInt32Array()
var _ring_at: int = 0
var _sum_short: int = 0
var _sum_long: int = 0

## Awake-or-not for every monster on the floor, keyed by instance id, so a tick
## can tell a monster that has just woken from one that was already coming.
## Cleared on every new floor.
var _was_awake: Dictionary = {}

## The floor being played, so `_step` can record a tick without every walking,
## looting and respawning helper having to be handed a row it does not otherwise
## use.
var _current_row: FloorRow = null

## Which attempt at the current floor is running, from 1. `--crowd` and `--pull`
## record the **first attempt only**, and this is what enforces it.
##
## The reason is worth the field. A row accumulates across attempts, and a retry
## only happens because the previous attempt failed -- so pooling them makes every
## per-tick figure partly a readout of the death rate, and a class that dies more
## measures as more pressed for reasons downstream of dying. That error produced
## two sessions of confident wrong conclusions (see NOTES.md). Filtering to
## cleared or death-free floors afterwards trades it for the opposite bias:
## keeping only the floors a class handled understates pressure exactly where the
## class is weak. One attempt per floor, counted whatever its outcome, has
## neither bias, and the retry is not information the diagnostics need -- a
## regenerated floor is `Dungeon.generate(seed, depth)` again, so attempt two is
## the same floor over, not a new sample.
var _attempt_index: int = 0


## Set by `--why`. Dumps the world the moment a floor is called a stalemate.
## Off by default because it prints a paragraph per stalled floor, which is
## noise in the table this probe exists to produce -- but the table says only
## *that* a floor stalled, and the whole question is *why*.
var _explain: bool = false

## Target switches since the last scrap of progress. `request_attack` calls
## `player.stop()` whenever the order names a different monster, so a bot that
## keeps changing its mind stops moving every time it does -- and two monsters
## at equal range are enough to make it change its mind forever.
var _switches_since_progress: int = 0

var _last_progress_tick: int = 0

## When the probe must stop, whatever it has. Set in _initialize().
## The seeds this run actually used; `SEEDS` unless `--seeds N` widened it.
var _autopsy: bool = false
var _only_class: StringName = &""
var _autopsy_population: int = 0
var _autopsy_taken: Dictionary[String, int] = {}
var _autopsy_hits: int = 0
var _seeds: Array[int] = SEEDS.duplicate()

var _deadline_ms: int = 0
var _ran_out_of_time: bool = false


## The share of damage a character faces of each type at `area_level`, taken
## from what can actually spawn there and how often. Weighted by `spawn_weight`
## and gated on `min_area_level`, which is exactly how `MonsterTable.pick`
## chooses — so this asks the same question the spawner answers.
##
## Falls back to all-physical when nothing qualifies, which is the behaviour the
## score had before it knew about resistances at all and is never worse.
func _build_damage_mix(area_level: int) -> PackedFloat32Array:
	var mix := PackedFloat32Array()
	mix.resize(Damage.TYPE_COUNT)
	mix.fill(0.0)
	var table: MonsterTable = LootTables.monsters()
	var total: float = 0.0
	if table != null:
		for definition: MonsterDef in table.monsters:
			if definition == null or definition.is_boss:
				continue
			if definition.spawn_weight <= 0 or definition.min_area_level > area_level:
				continue
			mix[definition.damage_type] += float(definition.spawn_weight)
			total += float(definition.spawn_weight)
	if total <= 0.0:
		mix[Damage.Type.PHYSICAL] = 1.0
		return mix
	for i: int in range(Damage.TYPE_COUNT):
		mix[i] /= total
	return mix


func _out_of_time() -> bool:
	if _ran_out_of_time:
		return true
	if Time.get_ticks_msec() >= _deadline_ms:
		_ran_out_of_time = true
	return _ran_out_of_time


## One floor, played.
class FloorRow extends RefCounted:
	var depth: int = 0
	var run_seed: int = 0
	var ticks: int = 0
	var cleared: bool = false
	var deaths: int = 0
	var level: int = 1
	var lowest_life: float = 1.0
	var damage_dealt: int = 0
	var damage_taken: int = 0
	var xp: int = 0
	var gold: int = 0
	var monsters: int = 0
	var equipped: int = 0
	var max_life: int = 0
	## Bag state at the end of the floor, and drops the bot stood on and could
	## not take. See `--gear`.
	var bag_items: int = 0
	var bag_cells: int = 0
	var left_behind: int = 0
	## What happened to each equippable thing in the bag on the last gear-up:
	## how many were considered, how many `equip_from_inventory` refused
	## outright, and how many went on and scored worse. See `--gear`.
	var gear_tried: int = 0
	var gear_refused: int = 0
	var gear_worse: int = 0
	## *Highest* item level worn, against the highest sitting unused in the bag.
	## The mean was tried first and is worthless here: the bag accumulates
	## everything picked up since floor 1, so its mean ilvl is dragged down by
	## old junk and reads as "no good loot is dropping" on a bag that may well
	## contain a depth-appropriate item. What matters is whether the best thing
	## available is better than the best thing worn.
	var worn_ilvl: float = 0.0
	var bag_ilvl: float = 0.0
	## `_score` of the character at the end of the floor. The question the whole
	## gear diagnostic exists to answer is not how many items got swapped, it is
	## whether the character is still getting stronger as the floors get harder.
	var power: float = 0.0
	## `--crowd` sums, over every combat tick on the floor. Kept as raw sums so
	## a depth row can be weighted by ticks rather than averaged per floor, which
	## would let a 10-second clear count as much as a 2-minute death.
	var crowd_ticks: int = 0
	var in_reach_sum: int = 0
	var engaged_sum: int = 0
	var swarmed_ticks: int = 0
	## Swings only -- `CombatEvent.Kind.SWING`. A rider and a status report are
	## damage but they are not a monster connecting, and folding them in here
	## would answer "how often is it hit" with a number that mostly tracks how
	## long it has been on fire.
	var hits_taken: int = 0
	var hit_damage: int = 0
	## Riders and damage over time. Kept apart so the table can say what share
	## of the bleeding is not swings at all.
	var other_damage: int = 0
	var dodge_chance: float = 0.0
	## `--pull` sums, over every tick on the floor -- not just combat ticks.
	var pull_ticks: int = 0
	## Distance the character actually moved, in tiles. Measured from the
	## position each tick rather than from the path, so a walk that was
	## interrupted, blocked or re-ordered counts what it covered and not what it
	## intended.
	var tiles_walked: float = 0.0
	## Monsters going from asleep to awake. Counted as transitions, so a monster
	## that leashes home and is pulled a second time counts twice -- which is
	## what inflow means.
	var pulls: int = 0
	## Awake monsters summed over every tick: the stock, to the inflow's rate.
	var awake_sum: int = 0
	var kills: int = 0
	## `--burst` over every tick of the first attempt. The worst windows are kept
	## as fractions of the life pool *at the time* rather than as raw damage,
	## because the whole question is what a burst costs relative to what there is
	## to lose, and the pool grows with every level.
	var burst_ticks: int = 0
	var worst_short: float = 0.0
	var worst_long: float = 0.0
	var low_ticks: int = 0
	var critical_ticks: int = 0
	## Damage and healing over the same ticks, so a net drain can be quoted
	## against one denominator. `--crowd` measures damage per *combat* tick and
	## these are per tick of the whole floor; mixing the two is how a rate becomes
	## wrong by the share of a floor that is walking.
	var damage_total: int = 0
	var healed_total: int = 0
	## Ticks at full life, where regeneration does nothing. The nominal rate
	## overstates recovery by exactly this much.
	var full_ticks: int = 0
	## Set by the most recent attempt, so the retry loop can tell a death from
	## a timeout without re-reading the world.
	var died_this_attempt: bool = false
	## Why the last attempt stopped. Printed for anything that is not "cleared",
	## because "the bot gave up" and "the floor is too hard" are different
	## findings and an asterisk cannot tell them apart.
	var ended: String = "?"

	func seconds() -> float:
		return float(ticks) / float(World.TICK_RATE)

	## Floor-wide throughput, not combat DPS: the denominator is the whole floor,
	## including walking, looting and shrine detours. Useful for comparing floors
	## and classes; not the number to quote as "the Warden hits for X".
	func dps() -> float:
		return float(damage_dealt) / maxf(seconds(), 0.001)

	func taken_per_second() -> float:
		return float(damage_taken) / maxf(seconds(), 0.001)


## One class, across every seed.
class ClassSummary extends RefCounted:
	var display_name: String = ""
	var floors: int = 0
	var deaths: int = 0
	var abandoned: int = 0
	var deepest: int = 0
	var minutes: float = 0.0
	var final_level: int = 1
	## The depth each seed's descent stopped at. `deepest` is the max of these,
	## which makes it a max over twelve samples and therefore mostly a report of
	## the luckiest run: the Warden's 16 and the Emberwright's 11 came from one
	## seed each while both had a median of 8. Read `median` and ignore `deepest`
	## when comparing classes.
	var stopped_at: Array[int] = []

	func median_stop() -> float:
		if stopped_at.is_empty():
			return 0.0
		var sorted_stops: Array[int] = stopped_at.duplicate()
		sorted_stops.sort()
		var mid: int = floori(float(sorted_stops.size()) / 2.0)
		if sorted_stops.size() % 2 == 1:
			return float(sorted_stops[mid])
		return 0.5 * float(sorted_stops[mid - 1] + sorted_stops[mid])

	## Share of descents that ended on a boss floor. It separates two completely
	## different ceilings: a class stopped by bosses has run out of the game's
	## hardest set piece, and a class stopped on ordinary floors never reached it.
	func boss_stop_share() -> float:
		if stopped_at.is_empty():
			return 0.0
		var on_boss: int = 0
		for depth: int in stopped_at:
			if depth % BossRules.FLOORS_PER_BOSS == 0:
				on_boss += 1
		return float(on_boss) / float(stopped_at.size())


func _initialize() -> void:
	var max_depth: int = DEFAULT_MAX_DEPTH
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0 and args[0].is_valid_int():
		max_depth = maxi(1, args[0].to_int())
	_explain = args.has("--why")
	_kite = args.has("--kite")
	_spread = args.has("--spread")
	_gear = args.has("--gear")
	_crowd = args.has("--crowd")
	_pull = args.has("--pull")
	_burst = args.has("--burst")
	_autopsy = args.has("--autopsy")
	var class_at: int = args.find("--class")
	if class_at >= 0 and class_at + 1 < args.size():
		_only_class = StringName(args[class_at + 1])

	_clear_timeout_ticks = CLEAR_TIMEOUT_TICKS
	var timeout_at: int = args.find("--floor-timeout")
	if timeout_at >= 0 and timeout_at + 1 < args.size() and args[timeout_at + 1].is_valid_int():
		_clear_timeout_ticks = World.TICK_RATE * maxi(1, args[timeout_at + 1].to_int())

	var seeds: Array[int] = SEEDS.duplicate()
	var seeds_at: int = args.find("--seeds")
	if seeds_at >= 0 and seeds_at + 1 < args.size() and args[seeds_at + 1].is_valid_int():
		var wanted: int = clampi(args[seeds_at + 1].to_int(), 1, SEEDS.size() + EXTRA_SEEDS.size())
		seeds = SEEDS.slice(0, wanted)
		for extra: int in EXTRA_SEEDS:
			if seeds.size() >= wanted:
				break
			seeds.append(extra)
	# `--seed-list 3,6101` plays exactly those seeds, for looking at one descent.
	var list_at: int = args.find("--seed-list")
	if list_at >= 0 and list_at + 1 < args.size():
		seeds = []
		for part: String in args[list_at + 1].split(","):
			if part.is_valid_int():
				seeds.append(part.to_int())
	_seeds = seeds

	# Seeded here as well as per floor: `_score` indexes into it, and an empty
	# array would be a crash rather than a wrong answer.
	_damage_mix = _build_damage_mix(1)

	print("")
	print("ARPG balance probe — a bot descending to depth %d" % max_depth)
	print("tick rate %d, so 60 ticks = 1 second of play" % World.TICK_RATE)
	print("seeds: %s" % str(_seeds))
	# Printed rather than assumed: these tables get pasted into NOTES.md, and a
	# table that does not say which bot produced it is not evidence about the
	# game.
	print("bot: %s" % ("steps out of packs between swings (--kite)" if _kite
		else "stands and trades, never repositions"))
	print("build: %s" % ("spreads points across branches (--spread)" if _spread
		else "shallowest row, ties by table order"))
	print("")
	# The guard scales with the sample: it exists to stop a bot walking in
	# circles forever, not to cap how much evidence can be gathered. A fixed
	# five minutes silently truncated every run past three seeds.
	_deadline_ms = Time.get_ticks_msec() 		+ WALL_CLOCK_BUDGET_MS * maxi(1, ceili(float(_seeds.size()) / float(SEEDS.size())))

	var summaries: Array[ClassSummary] = []
	for definition: ClassDef in ClassTables.table().classes:
		if _only_class != &"" and definition.id != _only_class:
			continue
		summaries.append(_run_class(definition, max_depth))

	_print_comparison(summaries)
	print("")
	quit(0)


# --- one class ----------------------------------------------------------------

func _run_class(definition: ClassDef, max_depth: int) -> ClassSummary:
	print("=========================================================================")
	print("%s — %s" % [definition.display_name.to_upper(), definition.tagline])
	print("=========================================================================")
	print("")
	print("depth  lvl  clear      deaths  life low  dps     took/s  mobs   worn  ended")
	print("-----  ---  ---------  ------  --------  ------  ------  -----  ----  -----")

	_kite_ticks = 0
	_fight_ticks = 0
	_gear_dumped = false
	var rows: Array[FloorRow] = []
	for run_seed: int in _seeds:
		if _out_of_time():
			break
		rows.append_array(_run_descent(definition.id, run_seed, max_depth))

	for depth: int in range(1, max_depth + 1):
		var bucket: Array[FloorRow] = []
		for row: FloorRow in rows:
			if row.depth == depth:
				bucket.append(row)
		if not bucket.is_empty():
			_print_depth_row(depth, bucket)

	if _gear:
		_print_gear_table(rows, max_depth)
	if _crowd:
		_print_crowd_table(rows, max_depth)
	if _pull:
		_print_pull_table(rows, max_depth)
	if _burst:
		_print_burst_table(rows, max_depth)

	print("")
	var summary: ClassSummary = _summarise(definition, rows)
	print("  %d floors across %d seeds: %d deaths, %d abandoned, %.1f minutes of play"
		% [summary.floors, _seeds.size(), summary.deaths, summary.abandoned, summary.minutes])
	print("  reached depth %d at level %d" % [summary.deepest, summary.final_level])
	if _kite and _fight_ticks > 0:
		print("  backed off on %.1f%% of combat ticks (%d of %d)"
			% [100.0 * float(_kite_ticks) / float(_fight_ticks), _kite_ticks, _fight_ticks])
	print("")
	return summary


## Plays one character from depth 1 down, returning one row per floor.
func _run_descent(class_id: StringName, run_seed: int, max_depth: int) -> Array[FloorRow]:
	var world: World = World.create_dungeon(run_seed, 1, class_id)
	_current_seed = run_seed
	var rows: Array[FloorRow] = []

	for depth: int in range(1, max_depth + 1):
		if _out_of_time():
			break
		var row: FloorRow = _play_floor(world, depth)
		row.depth = depth
		row.run_seed = run_seed
		rows.append(row)

		if row.deaths >= DEATHS_BEFORE_GIVING_UP:
			print("       ^ gave up on depth %d after %d deaths (seed %d)"
				% [depth, row.deaths, run_seed])
			break
		if depth >= max_depth:
			break
		# "walked out" means the fight ended because the player crossed the
		# stairs, so the world is already a floor deeper and asking it to
		# descend again would skip one and mislabel every row after it.
		if world.depth > depth:
			continue
		if not _descend(world):
			print("       ^ could not reach the stairs on depth %d (seed %d)"
				% [depth, run_seed])
			break

	# Machine-readable, so two arms can be paired seed by seed. A balance change is
	# read from a paired test over these and never off the table (see CLAUDE.md).
	var stop: int = 0
	for row: FloorRow in rows:
		stop = maxi(stop, row.depth)
	print("STOP %s %d %d" % [class_id, run_seed, stop])
	return rows


# --- playing one floor --------------------------------------------------------

## Plays a floor to a conclusion, retrying after each death.
##
## Dying calls `World.return_to_town()`, which discards the floor and sends the
## player back to town. Taking the portal out of town then returns them to the
## floor they fell on, so regenerating that floor and trying again — which is
## what this does — is now what the game itself does.
##
## It was not always. `descend()` from town used to always go to floor 1 with no
## waypoints anywhere, so a death on floor 20 cost twenty floors of walking, and
## this probe deliberately diverged from the game rather than fold that walk into
## a per-floor difficulty number. That divergence is gone: `World.return_depth`
## closed it, and the loop below is an accurate simulation rather than a
## deliberate approximation. Nothing here had to change for that — which is the
## good outcome, since it means the numbers this probe has always reported were
## measuring the floor rather than the missing waypoint.
func _play_floor(world: World, depth: int) -> FloorRow:
	_damage_mix = _build_damage_mix(depth)
	var row := FloorRow.new()
	var attempts: int = 0
	_attempt_index = 0
	while attempts <= DEATHS_BEFORE_GIVING_UP:
		if _out_of_time():
			break
		attempts += 1
		_attempt_index = attempts
		_attempt_floor(world, row)
		if row.cleared or row.deaths >= DEATHS_BEFORE_GIVING_UP:
			break
		if not row.died_this_attempt:
			break
		# Back onto the floor that killed them, freshly populated -- which is
		# what walking back down would have produced anyway.
		world.load_level(Dungeon.generate(world.get_seed(), depth))
		row.died_this_attempt = false

	row.level = world.player.level
	row.max_life = world.player.stats.max_life
	row.dodge_chance = world.player.dodge_chance()
	return row


func _attempt_floor(world: World, row: FloorRow) -> void:
	var started_tick: int = world.tick
	var deaths_before: int = world.player_deaths
	var xp_before: int = world.player.experience
	var gold_before: int = world.player.gold
	var depth_at_start: int = world.depth
	_refused_loot = {}
	_was_awake = {}
	_dmg_ring.resize(BURST_LONG_TICKS)
	_dmg_ring.fill(0)
	_ring_at = 0
	_sum_short = 0
	_sum_long = 0
	_current_row = row
	_current_target = null
	_dodging = false
	_kiting = false
	_closest_approach = INF
	_switches_since_progress = 0
	_last_progress_tick = world.tick
	row.monsters = maxi(row.monsters, world.living_monsters().size())
	_stock_up(world)
	_autopsy_population = world.living_monsters().size()
	_autopsy_taken = {}
	_autopsy_hits = 0

	row.ended = "timeout"
	while world.tick - started_tick < _clear_timeout_ticks:
		if _out_of_time():
			row.ended = "out of time"
			break
		if world.living_monsters().is_empty():
			row.ended = "cleared"
			break
		if not world.player.is_alive():
			row.ended = "died"
			if _autopsy:
				_print_autopsy(world, row, started_tick)
			# `World.step()` registers the death at the top of the *following*
			# tick — deliberately, so that damage over time and a sword swing
			# take the same route to the respawn. Breaking out here without
			# stepping again therefore counted zero deaths on a floor the
			# character had visibly died on, which read as the floor being
			# survived at 1% life rather than lost.
			_run_out_the_respawn(world)
			break
		if world.depth != depth_at_start:
			# Walked onto the stairs while chasing something or crossing to a
			# shrine. The floor is over either way; counting it as abandoned
			# would blame the floor for the bot's route.
			row.ended = "walked out"
			break
		_spend_points(world.player)
		# Both of these run a pathfind, and a *failed* pathfind is the expensive
		# one — A* only gives up after exhausting the reachable grid. Running
		# them every tick meant tens of thousands of full-grid searches per
		# floor, which took the probe from seconds to minutes without changing a
		# single number it reported.
		if world.tick % DETOUR_SCAN_INTERVAL == 0:
			_take_a_shrine_if_hurt(world)
			_grab_nearby_loot(world)

		# The one thing a boss fight is about. Everything else the bot does is a
		# fair approximation of a player who does not think; standing in a
		# telegraphed special is not, because the special is *designed* to be
		# walked out of and the floor is drawn to say so.
		# Target first: whether it is worth holding off depends on where the bot
		# would have to walk to reach it.
		var target: Monster = _choose_target(world)
		# Null only when nothing is left alive, which the top of the loop already
		# checks -- but the shrine and loot detours above step the world, so the
		# last kill, a death or the stairs can all land in between. Breaking here
		# left the floor labelled "timeout" and scored it as not cleared, with no
		# loot pass. Going round again lets the checks above name what happened.
		if target == null:
			continue
		var holding_off: bool = _avoid_telegraph(world, target)
		if not holding_off:
			if target != _current_target:
				_closest_approach = INF
				_switches_since_progress += 1
			_current_target = target
			# A step back *replaces* the attack order rather than competing with
			# it: `request_move` clears the world's attack target, so ordering
			# both on the same tick would have the bot walk away and be pointed
			# back at the pack six ticks later, every cycle, forever.
			if _back_off_from_the_pack(world, target):
				_kiting = true
				_kite_ticks += 1
			else:
				# Coming off a retreat re-orders immediately instead of waiting
				# for the next slot, which would leave the bot finishing a walk
				# away from a target it has already decided to close on again.
				if _kiting or (world.tick - started_tick) % ORDER_INTERVAL == 0:
					var _ordered: bool = world.request_attack(target)
				_kiting = false
		# Skills still fire while clear: they do not move the player, and a ranged
		# class has no reason to hold its damage during the wind-up.
		_use_skill_if_ready(world, target)
		_drink_if_hurt(world)

		_fight_ticks += 1
		var recording: bool = _crowd and _attempt_index == 1
		if recording:
			_sample_crowd(world, row)
		var life_before: int = world.player.stats.life
		var monster_life_before: int = _total_monster_life(world)
		_step(world)

		# Counted from the actual life change rather than from combat events, so
		# damage over time and elemental riders are included without this
		# needing to know they exist.
		var life_after: int = world.player.stats.life
		if life_after < life_before:
			row.damage_taken += life_before - life_after
		if recording:
			# From the world's own events, not the life delta: a tick can carry
			# two hits, and a dodged swing produces no event at all.
			for event: CombatEvent in world.events:
				if not event.target_was_player or event.result.amount <= 0:
					continue
				if event.kind == CombatEvent.Kind.SWING:
					row.hits_taken += 1
					row.hit_damage += event.result.amount
				else:
					row.other_damage += event.result.amount
		# Summed over every monster, not just the one being swung at. Counting
		# only the target under-reported every class with an area skill, and the
		# Emberwright most of all -- which is exactly the kind of error that
		# makes a class look weak and invites "fixing" it.
		var monster_life_after: int = _total_monster_life(world)
		if monster_life_after < monster_life_before:
			row.damage_dealt += monster_life_before - monster_life_after

		if world.player.is_alive():
			row.lowest_life = minf(row.lowest_life, world.player.stats.life_fraction())

		# Nothing happening in either direction for a long stretch means the bot
		# cannot get at what is left — a pack behind geometry it will not path
		# through. Sitting out the full timeout at 0.3 damage a second reports a
		# "floor" that was never fought, so it is called what it is.
		# Damage only, in either direction. Written as `!=` this counted *healing*
		# as progress, and life regen ticks a whole point roughly every 30 ticks
		# while below max — so the timer reset forever and the stalemate branch
		# below could never be reached. Every stalled floor reported "timeout"
		# after the full two minutes with the player parked at 84-89% life.
		if monster_life_after < monster_life_before or life_after < life_before:
			_last_progress_tick = world.tick
			_switches_since_progress = 0
		# Closing on the target is progress too. The bot legitimately spends whole
		# seconds crossing to the last pack on a floor, and looting between kills,
		# with no damage flowing either way — so damage alone called a stalemate on
		# a bot that was walking straight at something.
		var approach: float = world.player.pos.distance_to(target.pos)
		if approach < _closest_approach - 0.5:
			_closest_approach = approach
			_last_progress_tick = world.tick
			_switches_since_progress = 0
		elif world.tick - _last_progress_tick > STALEMATE_TICKS:
			row.ended = "stalemate"
			if _explain:
				_explain_stalemate(world, target, holding_off)
			break

	row.ticks += maxi(1, world.tick - started_tick)
	var died: int = world.player_deaths - deaths_before
	row.deaths += died
	row.died_this_attempt = died > 0
	# `in_town()` rather than the death counter: the respawn is what moved the
	# world off the floor, and it is the world's location that decides whether
	# this attempt got to loot anything.
	row.cleared = row.ended == "cleared" or row.ended == "walked out"

	if row.cleared:
		# Loot is only worth collecting after the fighting stops. Walking onto
		# drops mid-fight is a thing a player does, but it is not what makes a
		# floor hard -- and a corpse loots nothing, which is the point.
		row.equipped += _loot_and_gear_up(world, row)

	row.xp += world.player.experience - xp_before
	row.gold += world.player.gold - gold_before
	row.bag_items = world.player.inventory.item_count()
	row.bag_cells = _cells_used(world.player.inventory)
	row.power = _score(world.player)
	row.worn_ilvl = _best_worn_ilvl(world.player)
	row.bag_ilvl = _best_bag_ilvl(world.player.inventory)


## Picks up anything that dropped close by, mid-fight, and wears it if it is an
## upgrade.
##
## Not a refinement: without this the bot only looted floors it *cleared*, and
## since it was dying on floor 1 it never equipped anything at all — so the
## probe was measuring a character in starting gear at every depth, which is a
## difficulty no player would ever experience. A drop two tiles away that the
## character walks over anyway is the most basic thing a player does.
func _grab_nearby_loot(world: World) -> void:
	if world.ground.is_empty():
		return
	var here: Vector2 = world.player.pos
	for drop: GroundItem in world.ground.duplicate():
		# A tile that could not be reached once will not be reachable the next
		# time either, and retrying it burned the whole floor timeout walking at
		# the same unreachable square. Refused tiles are remembered for the
		# floor rather than re-attempted.
		if _refused_loot.has(drop.tile):
			continue
		if here.distance_to(Vector2(drop.tile)) > LOOT_DETOUR_TILES:
			continue
		# A short leash: the drop is within LOOT_DETOUR_TILES, so a walk that
		# has not arrived in a few seconds is blocked rather than slow, and
		# spending the full travel budget on it is what made a depth-6 run take
		# longer than the whole rest of the probe.
		if _walk_to(world, drop.tile, LOOT_DETOUR_TICKS):
			# One more tick so `World._collect_drops` gets to run for the tile the
			# player has just stepped onto.
			_step(world)
			_wear_upgrades(world.player)
			# Arriving is not collecting. `_collect_drops` leaves a drop where it
			# lies when `inventory.add` fails, so a full bag turns every item the
			# bot cannot carry into a permanent magnet: it walks over, fails, heads
			# back towards the fight, and is dragged in again on the next scan --
			# closing on nothing and dealing no damage, which is a stalemate. The
			# refusal list already existed for tiles it could not *reach*; a tile it
			# reached and came away from empty-handed belongs on it just as much.
			if not world.drops_at(drop.tile).is_empty():
				_refused_loot[drop.tile] = true
		else:
			_refused_loot[drop.tile] = true
		return


## Steps until the character is back on their feet, so the death is counted and
## the experience penalty has been taken. Bounded rather than a bare `while`:
## a respawn that never comes would otherwise hang the whole probe.
func _run_out_the_respawn(world: World) -> void:
	for _i: int in range(World.RESPAWN_DELAY_TICKS * 4):
		if world.player.is_alive():
			return
		_step(world)


## Life remaining across every living monster on the floor. Monsters that die
## are simply absent next tick, so the drop includes the killing blow.
func _total_monster_life(world: World) -> int:
	var total: int = 0
	for m: Monster in world.living_monsters():
		total += m.stats.life
	return total


## The boss currently winding up a special, or null.
func _telegraphing_boss(world: World) -> Monster:
	for m: Monster in world.living_monsters():
		if m.is_boss() and m.is_telegraphing():
			return m
	return null


## Steps out of a boss's telegraphed special, and holds off attacking until it
## has landed. Returns true while the bot should not be closing on anything.
##
## `World._resolve_special` misses entirely if the player is further than
## `BossRules.SPECIAL_RADIUS` when it lands — that is the whole mechanic, and
## `EntityView._draw_telegraph` paints the danger area on the floor to say so. A
## bot that cannot do it eats 1.8x-2.8x damage on top of the boss's 1.6x, three
## times a fight, and reports the first boss floor as a difficulty cliff.
##
## Holding off matters as much as stepping out: melee range is 1.5 tiles and the
## special reaches 3.2, so resuming the attack mid-wind-up walks straight back
## into the circle before it lands.
func _avoid_telegraph(world: World, target: Monster) -> bool:
	var boss: Monster = _telegraphing_boss(world)
	if boss == null:
		return _avoid_raised_swing(world)
	var safe: float = BossRules.SPECIAL_RADIUS + DODGE_MARGIN

	if world.player.pos.distance_to(boss.pos) < safe:
		# Inside the blast. Get out, and do nothing else until it lands.
		# Ordered once, not every tick: a failed pathfind is the expensive one.
		if not _dodging or not world.player.is_moving():
			_dodging = _order_step_out(world, boss, safe)
		return true

	# Already clear of it. This used to `return true` regardless, which meant a
	# bot standing well outside the danger area refused to fight *anything*
	# while a boss anywhere on the floor was winding up -- including the pack
	# chewing on it thirty tiles from the boss. Combined with the frozen
	# telegraph that used to be possible (see World._step_monster_ai), that hold
	# never ended and the floor timed out.
	_dodging = false
	# The one thing still worth refusing is a target that would walk it back in.
	return target != null and target.pos.distance_to(boss.pos) < safe


## A boss's ordinary swing has a wind-up since 2026-11-18. The bot sees it after
## REACTION_TICKS -- a human's reaction, not the instant it starts -- and steps
## back out of reach if it can before the blow falls. Returns true while it is
## stepping back. An upper bound on player skill, like the special dodge.
const REACTION_TICKS: int = 9
const SWING_MARGIN: float = 0.7


func _avoid_raised_swing(world: World) -> bool:
	for m: Monster in world.living_monsters():
		if not m.is_boss() or not m.is_winding_up():
			continue
		if BossRules.SWING_WINDUP_TICKS - m.windup_ticks < REACTION_TICKS:
			continue
		var safe: float = m.attack.range_tiles + BossRules.SWING_GRACE + SWING_MARGIN
		if world.player.pos.distance_to(m.pos) < safe:
			if not _dodging or not world.player.is_moving():
				_dodging = _order_step_out(world, m, safe)
			return true
	_dodging = false
	return false


## Walks to the nearest reachable tile outside the danger area. Straight away
## from the boss first, then fanned to either side, because the direct line out
## is often into a wall and a boss arena has corners.
func _order_step_out(world: World, boss: Monster, safe: float) -> bool:
	var away: Vector2 = world.player.pos - boss.pos
	if away.length_squared() < 0.0001:
		away = Vector2(1.0, 0.0)
	away = away.normalized()
	for turn: float in [0.0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9, 2.6, -2.6]:
		var direction: Vector2 = away.rotated(turn)
		for extra: float in [0.0, 1.0, 2.0]:
			var goal: Vector2 = boss.pos + direction * (safe + extra)
			if world.request_move(Vector2i(roundi(goal.x), roundi(goal.y))):
				return true
	return false


## Backs the bot out of a pack while its own swing is on cooldown. Returns true
## while it should not be closing on anything.
##
## The bot has always fought by walking into the middle of whatever is nearest
## and standing there. That is a fair model of a player who does not think, and
## it is what every table in NOTES.md measures — but it is not a model of any
## player of a class built around movement, which is why the Kestrel reaching
## depth 8 against the Warden's 16 could not be read as a fact about the
## Kestrel. The Emberwright is the control: less life (88 against 96) and slower
## (4.5 against 5.1), yet six floors deeper — because `_use_skill_if_ready`
## fires the moment the target is within the *skill's* range, so it is already
## doing damage during the seconds the other two spend walking into reach.
##
## Deliberately not clever. It does not weave in and out to bait a swing, does
## not count a monster's cooldown, and does not pick which one to pull. It just
## refuses to stand surrounded while it has nothing to swing with, which is the
## floor of competent play rather than the ceiling.
func _back_off_from_the_pack(world: World, target: Monster) -> bool:
	if not _kite:
		return false
	var hero: Hero = world.player
	if not hero.is_alive() or target == null:
		return false
	# The whole decision, and the reason it is a computed time rather than a
	# fixed threshold: step back only while more cooldown remains than it would
	# take to walk back into reach. That is what a player is actually judging,
	# and it tunes itself to the class and the weapon — the Warden, slow on its
	# feet and slow with its swing, gets a step; a quick class covers more
	# ground but has less of a cooldown to spend covering it.
	#
	# A fixed threshold let the bot walk out further than it could return from
	# and then paid for it in the currency the probe reports: with one, seed
	# 20260813 took the Warden 305 seconds to clear depth 4 against 69 without
	# kiting at all, for two deaths it did not otherwise have.
	if hero.cooldown_remaining() <= _ticks_to_reach(hero, target) + KITE_RETURN_SLACK:
		return false

	var crowd: Array[Monster] = _reaching_melee(world)
	if crowd.size() < KITE_CROWD:
		return false
	# Already retreating and still walking. Re-ordering costs a full A* per
	# tick and, since the goal barely moves, changes nothing.
	if _kiting and hero.is_moving():
		return true
	return _order_back_off(world, crowd)


## Ticks for the bot to walk back into its own attack range of `target`, from a
## standstill and in a straight line. Optimistic on both counts, which is what
## KITE_RETURN_SLACK exists to cover.
func _ticks_to_reach(hero: Hero, target: Monster) -> int:
	var gap: float = hero.pos.distance_to(target.pos) - hero.attack.range_tiles
	if gap <= 0.0:
		return 0
	# The chill in section 4.3 is exactly the case where a bot that assumed its
	# base speed would commit to a retreat it cannot come back from.
	var speed: float = maxf(hero.speed * hero.speed_multiplier, 0.1)
	return ceili(gap / speed * float(World.TICK_RATE))


## The melee monsters close enough to swing at the bot, or nearly.
##
## Archetypes with a preferred range are left out on purpose. They hold that
## distance themselves and back away when closed on (World.State.REPOSITION), so
## retreating from an archer walks the bot into precisely what the archer wants
## and away from the only thing that stops it — being stood next to.
func _reaching_melee(world: World) -> Array[Monster]:
	var crowd: Array[Monster] = []
	var here: Vector2 = world.player.pos
	for m: Monster in world.living_monsters():
		if m.preferred_range > 0.0:
			continue
		if here.distance_to(m.pos) <= m.attack.range_tiles + KITE_CROWD_MARGIN:
			crowd.append(m)
	return crowd


## Every tick the probe runs goes through here, so `--pull` sees the walking as
## well as the fighting. Without the walking it would be measuring the inflow of
## monsters while standing still, which is close to zero by construction.
##
## Cheap when the flag is off -- one branch -- because this is on the hottest
## path in the probe.
func _step(world: World) -> void:
	if _autopsy:
		# Before the step, because the step that kills the player is the one
		# whose events matter most and the next one clears them.
		_step_plain_or_sampled(world)
		for event: CombatEvent in world.events:
			if not event.target_was_player:
				continue
			var key: String = "%s %s" % [CombatEvent.Kind.keys()[event.kind], Damage.Type.keys()[event.result.type]]
			var so_far: int = _autopsy_taken.get(key, 0)
			_autopsy_taken[key] = so_far + event.result.amount
			if event.kind == CombatEvent.Kind.SWING:
				_autopsy_hits += 1
		return
	_step_plain_or_sampled(world)


## `--autopsy`: what was happening when the character died. Who was in reach and
## what each could do, what the floor held, and what the damage of the whole
## attempt was made of.
func _print_autopsy(world: World, row: FloorRow, started_tick: int) -> void:
	var hero: Hero = world.player
	var seconds: float = float(world.tick - started_tick) / float(World.TICK_RATE)
	var alive: Array[Monster] = world.living_monsters()
	print("  AUTOPSY seed %d depth %d attempt %d: died after %.1fs at level %d, pool %d, killed %d of %d"
		% [_current_seed, world.depth, row.deaths + 1, seconds, hero.level, hero.stats.max_life,
			_autopsy_population - alive.size(), _autopsy_population])
	var awake: int = 0
	var incoming: float = 0.0
	for m: Monster in alive:
		if m.state != Monster.State.IDLE and m.state != Monster.State.RETURN:
			awake += 1
		if not m.in_attack_range(hero):
			continue
		var per_second: float = float(m.attack.min_damage + m.attack.max_damage) * 0.5 \
			* float(World.TICK_RATE) / float(maxi(1, m.attack.cooldown_ticks))
		incoming += per_second
		print("    in reach: %-34s hits %d-%d every %.2fs = %.1f/s  life %d/%d%s"
			% [m.full_name(), m.attack.min_damage, m.attack.max_damage,
				float(m.attack.cooldown_ticks) / float(World.TICK_RATE), per_second,
				m.stats.life, m.stats.max_life, "  RARE" if m.is_rare() else ""])
	for m: Monster in alive:
		if m.is_boss():
			print("    boss: %s  life %d/%d (%.0f%%)  phase %d  %.1f tiles away%s"
				% [m.full_name(), m.stats.life, m.stats.max_life, 100.0 * m.stats.life_fraction(), m.phase,
					m.pos.distance_to(hero.pos), "  TELEGRAPHING" if m.is_telegraphing() else ""])
	print("    hero: dps vs boss on paper %.1f, %d skill points unspent, weapon %d-%d every %.2fs"
		% [float(hero.attack.min_damage + hero.attack.max_damage) * 0.5 * float(World.TICK_RATE)
			/ float(maxi(1, hero.attack.cooldown_ticks)), hero.skill_points,
			hero.attack.min_damage, hero.attack.max_damage,
			float(hero.attack.cooldown_ticks) / float(World.TICK_RATE)])
	print("    %d awake, %.1f damage/s on paper from those in reach; %d swings landed this attempt"
		% [awake, incoming, _autopsy_hits])
	var parts: Array[String] = []
	for key: String in _autopsy_taken:
		var amount: int = _autopsy_taken[key]
		parts.append("%s %d" % [key, amount])
	parts.sort()
	print("    damage taken this attempt: %s" % ", ".join(parts))


func _step_plain_or_sampled(world: World) -> void:
	# `_attempt_index != 1` is not an optimisation: see the field's own note.
	if (not _pull and not _burst) or _current_row == null or _attempt_index != 1:
		world.step()
		return

	var row: FloorRow = _current_row
	var before: Vector2 = world.player.pos
	var life_before: int = world.player.stats.life
	world.step()

	if _burst:
		_record_burst(world, row, life_before)
	if not _pull:
		return

	row.pull_ticks += 1
	row.tiles_walked += before.distance_to(world.player.pos)

	var awake_now: int = 0
	var seen: Dictionary = {}
	for m: Monster in world.living_monsters():
		var id: int = m.get_instance_id()
		seen[id] = true
		var awake: bool = m.state != Monster.State.IDLE and m.state != Monster.State.RETURN
		if awake:
			awake_now += 1
		# A monster that leashes home and is woken a second time is two pulls.
		# That is what inflow means: the question is how often something starts
		# coming, not how many distinct monsters ever did.
		if awake and not _was_awake.get(id, false):
			row.pulls += 1
		_was_awake[id] = awake
	row.awake_sum += awake_now

	# Deaths are counted by disappearance from `living_monsters()`, not from
	# `target_died` on a combat event. Events are the wrong instrument: one death
	# can raise the flag on several of them (`_report_status_damage` emits one
	# event per damage type and puts `died` on each), and a kill whose final
	# damage rounds to a display tally of zero raises it on none. Counting the
	# list is exact, and it gives a free consistency check -- on a floor cleared
	# without dying, kills must equal the population.
	for id: int in _was_awake.keys():
		if not seen.has(id):
			row.kills += 1
			_was_awake.erase(id)


## One tick of `--burst`. Rolls damage taken over both windows and notes how much
## of the pool a burst cost.
##
## Only decreases count, so a respawn refilling the bar is not a negative hit.
## Both sums are maintained incrementally rather than by re-summing the ring,
## because this runs on every tick of every floor.
func _record_burst(world: World, row: FloorRow, life_before: int) -> void:
	var taken: int = maxi(0, life_before - world.player.stats.life)

	# The slot at `_ring_at` holds the value from LONG ticks ago and is about to
	# be overwritten, so it leaves the long window. The one leaving the short
	# window was written SHORT ticks ago. Written the long way round rather than
	# relying on LONG being exactly twice SHORT, which is true today and is not a
	# property either constant promises.
	var leaving_short: int = (_ring_at + BURST_LONG_TICKS - BURST_SHORT_TICKS) % BURST_LONG_TICKS
	_sum_long -= _dmg_ring[_ring_at]
	_sum_short -= _dmg_ring[leaving_short]
	_dmg_ring[_ring_at] = taken
	_sum_short += taken
	_sum_long += taken
	_ring_at = (_ring_at + 1) % BURST_LONG_TICKS

	row.burst_ticks += 1
	row.damage_total += taken
	# Only while the bar was not already empty: a respawn refills to full, and
	# counting that as recovery would report the Kestrel as the best-healing class
	# in the game on the strength of dying most.
	if life_before > 0:
		row.healed_total += maxi(0, world.player.stats.life - life_before)
	if world.player.stats.life >= world.player.stats.max_life:
		row.full_ticks += 1
	# Against the pool as it stands, not as it started: a burst worth half the bar
	# at level 3 and a quarter of it at level 9 is not the same event, and the
	# whole point is what a burst costs relative to what there is to lose.
	var pool: float = maxf(float(world.player.stats.max_life), 1.0)
	row.worst_short = maxf(row.worst_short, float(_sum_short) / pool)
	row.worst_long = maxf(row.worst_long, float(_sum_long) / pool)

	if not world.player.is_alive():
		return
	var left: float = world.player.stats.life_fraction()
	if left < LOW_LIFE:
		row.low_ticks += 1
	if left < CRITICAL_LIFE:
		row.critical_ticks += 1


## One combat tick of `--crowd`: every monster whose own attack reaches the
## character right now, ranged included -- an archer at its preferred range is
## attacking as surely as a brute at the bot's elbow -- and every monster awake
## and on its way.
func _sample_crowd(world: World, row: FloorRow) -> void:
	var in_reach: int = 0
	var engaged: int = 0
	for m: Monster in world.living_monsters():
		if m.state == Monster.State.IDLE or m.state == Monster.State.RETURN:
			continue
		engaged += 1
		# The sim's own predicate, not a re-derived one: `in_attack_range` is
		# what decides whether the swing actually happens, and a probe that
		# measures reach its own way can disagree with the fight it is watching.
		if m.in_attack_range(world.player):
			in_reach += 1
	row.crowd_ticks += 1
	row.in_reach_sum += in_reach
	row.engaged_sum += engaged
	if in_reach >= SWARMED_AT:
		row.swarmed_ticks += 1


## Walks away from the centre of the crowd, fanning to either side when the
## direct line out is into a wall. Same shape as `_order_step_out`, for the same
## reason: rooms have corners and the straight way out is often blocked.
func _order_back_off(world: World, crowd: Array[Monster]) -> bool:
	var hero: Hero = world.player
	var centre := Vector2.ZERO
	for m: Monster in crowd:
		centre += m.pos
	centre /= float(crowd.size())

	var away: Vector2 = hero.pos - centre
	if away.length_squared() < 0.0001:
		# Standing exactly on the pack's centre. Every direction is as good as
		# every other, and a fixed choice keeps the run reproducible.
		away = Vector2(1.0, 0.0)
	away = away.normalized()

	var exit_tile: Vector2i = world.level.exit if world.level != null else Vector2i(-1, -1)
	var here: Vector2i = hero.tile()
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.2, -2.2]:
		var goal: Vector2 = hero.pos + away.rotated(turn) * KITE_STEP
		var tile := Vector2i(roundi(goal.x), roundi(goal.y))
		if tile == here:
			continue
		# `World.step` descends the moment the player stands on the stairs, and
		# `_attempt_floor` scores that as "walked out" and counts the floor as
		# cleared. A bot that backed into the exit would therefore report floors
		# it never fought as wins, which is the one failure that would make
		# these numbers worse than having none.
		if tile == exit_tile or _walk_crosses(hero.pos, goal, exit_tile):
			continue
		if world.request_move(tile):
			return true
	return false


## True when walking from `from_pos` to `to_pos` would put the bot on `tile`.
##
## Sampled along the straight line, while the actual retreat follows an A* path
## that may bend around a wall — so this is a filter, not a guarantee, and the
## "walked out" outcome stays in `_attempt_floor` to catch what it misses. It is
## worth having anyway: the retreat is three tiles and mostly straight, so the
## overwhelming majority of the exposure is on this line.
func _walk_crosses(from_pos: Vector2, to_pos: Vector2, tile: Vector2i) -> bool:
	if tile.x < 0:
		return false
	var steps: int = maxi(2, ceili(from_pos.distance_to(to_pos) * 2.0))
	for i: int in range(steps + 1):
		var at: Vector2 = from_pos.lerp(to_pos, float(i) / float(steps))
		if Vector2i(roundi(at.x), roundi(at.y)) == tile:
			return true
	return false


## Picks who to fight, staying with the current target until it dies or another
## is closer by more than TARGET_SWITCH_MARGIN.
func _choose_target(world: World) -> Monster:
	var nearest: Monster = _nearest_monster(world)
	if _current_target == null or not _current_target.is_alive():
		return nearest
	# Never walk past something already within reach. Commitment without this
	# exception means crossing a room to a chosen target while an adjacent monster
	# lands free hits, which costs the fragile classes most: it put the Kestrel's
	# floor 1 from 48.6s and no deaths to 86.5s and 0.67, taking more damage to
	# deal the same.
	if not world.player.in_attack_range(_current_target):
		var in_reach: Monster = _nearest_in_attack_range(world)
		if in_reach != null:
			return in_reach
	if nearest == null or nearest == _current_target:
		return _current_target
	var here: Vector2 = world.player.pos
	var gain: float = here.distance_to(_current_target.pos) - here.distance_to(nearest.pos)
	return nearest if gain > TARGET_SWITCH_MARGIN else _current_target


## The closest monster the player could swing at without moving, or null.
func _nearest_in_attack_range(world: World) -> Monster:
	var best: Monster = null
	var best_distance: float = INF
	var here: Vector2 = world.player.pos
	for m: Monster in world.living_monsters():
		if not world.player.in_attack_range(m):
			continue
		var distance: float = here.distance_to(m.pos)
		if distance < best_distance:
			best_distance = distance
			best = m
	return best


func _nearest_monster(world: World) -> Monster:
	var best: Monster = null
	var best_distance: float = INF
	var here: Vector2 = world.player.pos
	for m: Monster in world.living_monsters():
		var distance: float = here.distance_to(m.pos)
		if distance < best_distance:
			best_distance = distance
			best = m
	return best


## Life comes back from exactly three things: levelling up, dying, and a Mending
## shrine. There are no potions. So a hurt character walking to a shrine is not
## the bot being clever — it is the only recovery in the game, and a probe that
## ignored it would report a difficulty no player would actually face.
func _take_a_shrine_if_hurt(world: World) -> void:
	if world.player.stats.life_fraction() > SHRINE_LIFE_THRESHOLD:
		return
	var level: Level = world.level
	if level == null:
		return
	for piece: SetPiece in level.set_pieces:
		if piece.kind != SetPiece.Kind.SHRINE or piece.used:
			continue
		if ShrineRules.boon_for(piece.focus) != ShrineRules.Boon.MENDING:
			continue
		if _refused_loot.has(piece.focus):
			continue
		if not _walk_to(world, piece.focus):
			# Same memo as the drops: a shrine behind a wall stays behind it,
			# and re-pathing to it every scan is how this probe spent most of
			# its time.
			_refused_loot[piece.focus] = true
		return


## Healing draughts (2026-11-16). The bot drinks the moment a draught would not
## be wasted on overheal past a small margin -- below 1 - heal - 0.1 of its pool
## -- which is how a player who is watching their orb uses them.
const DRINK_BELOW: float = 1.0 - Hero.POTION_HEAL_FRACTION - 0.1


func _drink_if_hurt(world: World) -> void:
	if world.player.stats.life_fraction() < DRINK_BELOW:
		var _healed: int = world.drink_potion()


## Before each attempt, buys the belt full with whatever gold there is, as a
## player passing the trader in town would. The bot never walks to town, so
## this stands in for the trip.
func _stock_up(world: World) -> void:
	while world.vendor.sell_potion(world.player) == "":
		pass


func _use_skill_if_ready(world: World, target: Monster) -> void:
	var skill: Skill = world.player.selected_active()
	if skill == null or not world.player.can_use_skill(skill):
		return
	var _used: bool = world.use_skill(target)


# --- walking ------------------------------------------------------------------

## Ticks to walk the route the actor has just been handed, plus a margin.
##
## Measured, not assumed. The walk to the stairs is the longest one on the floor
## by construction — `_place_stairs` puts the entrance and exit in the two rooms
## furthest apart — so a *flat* budget expires as a function of two things that
## have nothing to do with difficulty: how big the floor is, and how fast the
## class walks. At the old 12 seconds the Warden's 4.3 tiles/s bought 51.6 tiles
## against the Kestrel's 61.2, and the probe reported "could not reach the
## stairs" on **depth 1** of seed 90210 for the two slower classes while the
## Kestrel crossed the same map and carried on to depth 5. That reads in the
## table as a difficulty cliff and is nothing of the kind.
##
## The route is a smoothed waypoint list, so its polyline length is the real
## distance to cover; `TRAVEL_SAFETY` covers being interrupted along it.
func _travel_budget(actor: Actor) -> int:
	var length: float = 0.0
	var from: Vector2 = actor.pos
	for waypoint: Vector2i in actor.remaining_path():
		length += from.distance_to(Vector2(waypoint))
		from = Vector2(waypoint)
	var speed: float = maxf(actor.speed, MIN_BUDGET_SPEED)
	var seconds: float = length / speed * TRAVEL_SAFETY
	return TRAVEL_GRACE_TICKS + ceili(seconds * float(World.TICK_RATE))

## Walks to `tile`, stepping the world as it goes. Returns false if the bot
## cannot get there, which on a generated floor usually means a drop landed
## somewhere the pathfinder will not go.
##
## Also gives up the moment the floor changes underneath it. `World.step()`
## descends by itself the tick the player stands on the stairs, and it returns
## the player to town by itself when they die — in both cases the tile being
## walked to belongs to a level that no longer exists.
func _walk_to(world: World, tile: Vector2i, budget_ticks: int = 0) -> bool:
	if world.player.tile() == tile:
		return true
	if not world.request_move(tile):
		return false
	# A budget of 0 means "measure the route you just got". Callers with a
	# distance ceiling of their own (a loot detour) pass their own instead.
	var budget: int = budget_ticks if budget_ticks > 0 else _travel_budget(world.player)
	var depth_before: int = world.depth
	var deadline: int = world.tick + budget
	while world.tick < deadline:
		if _out_of_time():
			return false
		_step(world)
		if world.depth != depth_before or not world.player.is_alive():
			return false
		if world.player.tile() == tile:
			return true
		# Re-issued only once the actor has actually stopped, never on a timer.
		# A successful `request_move` costs ~8.5 ms on a 56x56 floor — A* plus a
		# line-of-sight smoothing pass that is quadratic in path length — and
		# re-issuing it every 24 ticks made pathfinding, not simulation, the
		# entire cost of this probe.
		if not world.player.is_moving():
			if not world.request_move(tile):
				return false
	return false


## Takes the stairs. There is no `world.descend()` call here on purpose:
## `World.step()` descends on its own the tick the player reaches the exit, and
## calling it as well silently skips a floor — which is exactly what an earlier
## version of this probe did, reporting depth 2 numbers under depth 1 and
## "could not reach the stairs" on every seed.
func _descend(world: World) -> bool:
	var level: Level = world.level
	if level == null or level.exit.x < 0:
		return false
	var depth_before: int = world.depth
	if not world.request_move(level.exit):
		return false
	var deadline: int = world.tick + _travel_budget(world.player)
	while world.tick < deadline:
		if _out_of_time():
			return false
		_step(world)
		if world.depth > depth_before:
			return true
		if not world.player.is_alive():
			return false
		if not world.player.is_moving():
			if not world.request_move(level.exit):
				return false
	return false


# --- loot ---------------------------------------------------------------------

## Walks over what dropped and wears anything that is an improvement. Returns
## how many pieces were equipped.
func _loot_and_gear_up(world: World, row: FloorRow) -> int:
	# A copy, because collecting mutates world.ground as the bot walks over it.
	var drops: Array[GroundItem] = world.ground.duplicate()
	var reached: int = 0
	for drop: GroundItem in drops:
		if reached >= 8:
			break
		if not _walk_to(world, drop.tile, LOOT_DETOUR_TICKS * 2):
			continue
		reached += 1
		# Standing on it is not taking it. `World._collect_drops` leaves an item
		# where it lies when `Inventory.add` refuses it, and refuses silently —
		# so the bot walks the detour, picks up nothing, and the only trace is a
		# `worn` column that quietly goes to zero.
		if not drop.is_gold() and world.ground.has(drop):
			row.left_behind += 1

	var equipped: int = _wear_upgrades(world.player, row)
	# `row.depth` and `row.run_seed` are filled in by `_run_descent` *after*
	# `_play_floor` returns, so both are still 0 here. Ask the world instead.
	if _gear and not _gear_dumped and world.depth >= GEAR_DUMP_DEPTH 			and _current_seed == _seeds[0]:
		_gear_dumped = true
		_dump_gear_choice(world.player, world.depth, _current_seed)
	return equipped


## Wears everything in the bag that beats what is already on. Returns how many
## pieces changed.
##
## Repeated until nothing improves: a ring picked up second can beat one
## equipped first, and a single pass would leave the better one in the bag.
func _wear_upgrades(hero: Hero, row: FloorRow = null) -> int:
	var equipped: int = 0
	var improving: bool = true
	var passes: int = 0
	while improving:
		passes += 1
		if passes > MAX_EQUIP_PASSES:
			# A hill climb on a strictly increasing score cannot cycle, so if
			# this ever fires the score is not the pure function of the worn set
			# that it is supposed to be. Reported rather than silently capped.
			push_warning("bench_balance: equip loop hit %d passes" % MAX_EQUIP_PASSES)
			break
		improving = false
		for item: Item in _bag_items(hero.inventory):
			if item.is_gem():
				continue
			if row != null:
				row.gear_tried += 1
			if _try_equip(hero, item, row):
				equipped += 1
				improving = true
				break
	return equipped


## Highest item level in the equipped set.
func _best_worn_ilvl(hero: Hero) -> float:
	var best: int = 0
	for position: int in range(Equipment.POSITION_COUNT):
		var item: Item = hero.equipment.get_item(position as Equipment.Position)
		if item != null:
			best = maxi(best, item.item_level)
	return float(best)


## Highest item level sitting unused in the bag. Gems are left out because
## `_wear_upgrades` never considers them.
func _best_bag_ilvl(inventory: Inventory) -> float:
	var best: int = 0
	for item: Item in _bag_items(inventory):
		if not item.is_gem():
			best = maxi(best, item.item_level)
	return float(best)


## Cells the bag has actually got something in. `Inventory` exposes a count of
## items, but items are 1x1 up to 2x4, so a count says very little about whether
## anything else will fit.
func _cells_used(inventory: Inventory) -> int:
	var used: int = 0
	for item: Item in _bag_items(inventory):
		var size: Vector2i = item.grid_size()
		used += size.x * size.y
	return used


## Prints what the bot is wearing against everything it is carrying and
## refusing to wear, with the score change each swap would cause.
##
## `worse` sitting equal to `tried` on every floor says only that nothing won.
## It cannot tell a bag of genuine sidegrades — which is what an ARPG mostly
## drops, and no fault at all — from a scoring function that is structurally
## blind to a whole category of upgrade. The margin is what separates those.
func _dump_gear_choice(hero: Hero, depth: int, run_seed: int) -> void:
	print("")
	print("  --- gear at depth %d, seed %d ---" % [depth, run_seed])
	print("  worn:")
	for position: int in range(Equipment.POSITION_COUNT):
		var item: Item = hero.equipment.get_item(position as Equipment.Position)
		if item != null:
			print("    %-28s ilvl %2d  %s"
				% [item.display_name(), item.item_level, Item.rarity_name(item.rarity)])

	var base: float = _score(hero)
	print("  score now: %.1f" % base)

	var lines: Array[String] = []
	var deltas: Array[float] = []
	for item: Item in _bag_items(hero.inventory):
		if item.is_gem():
			continue
		var worn_before: Array[Item] = []
		for position: int in range(Equipment.POSITION_COUNT):
			worn_before.append(hero.equipment.get_item(position as Equipment.Position))
		if not hero.equip_from_inventory(item):
			lines.append("    %-28s ilvl %2d  refused (no room to displace)"
				% [item.display_name(), item.item_level])
			deltas.append(-INF)
			continue
		var after: float = _score(hero)
		_restore_worn(hero, worn_before, item)
		lines.append("    %-28s ilvl %2d  %+6.1f%%"
			% [item.display_name(), item.item_level, 100.0 * (after / maxf(base, 0.001) - 1.0)])
		deltas.append(after / maxf(base, 0.001) - 1.0)

	# Best first: the question is what the *closest* rejection looks like.
	var order: Array[int] = []
	for i: int in range(lines.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return deltas[a] > deltas[b])
	print("  carried, and refused (best first):")
	var shown: int = 0
	for i: int in order:
		print(lines[i])
		shown += 1
		if shown >= 8:
			break
	print("")


func _bag_items(inventory: Inventory) -> Array[Item]:
	var out: Array[Item] = []
	for y: int in range(inventory.height):
		for x: int in range(inventory.width):
			var item: Item = inventory.item_at(Vector2i(x, y))
			if item != null and not out.has(item):
				out.append(item)
	return out


## Equips `item` if it scores better than what is worn, and puts the old one
## back if it does not. `Hero.recompute()` is the only thing that knows how a
## statline is built, so the comparison asks it rather than reimplementing it.
func _try_equip(hero: Hero, item: Item, row: FloorRow = null) -> bool:
	var before: float = _score(hero)
	# The whole worn set, so a rejected trial can be undone exactly. Taking the
	# trial item back off is *not* enough: equipping displaces whatever was in
	# that slot into the bag, and an earlier version of this left the slot empty
	# on revert. An empty slot then made the displaced item look like an upgrade
	# on the next pass, which made it an upgrade forever — the hill climb cycled
	# instead of terminating, and the probe hung.
	var worn_before: Array[Item] = []
	for position: int in range(Equipment.POSITION_COUNT):
		worn_before.append(hero.equipment.get_item(position as Equipment.Position))

	# An empty slot is never better than a filled one, so a piece that fills one
	# is taken even when the score does not move. Without this the character
	# walks the whole descent with an empty ring finger: a plain Common ring
	# rolls nothing the score can see, comes out at exactly +0.0%, and a
	# strictly-greater test refuses it.
	#
	# Only ever for an empty slot. Accepting a sidegrade into an occupied one
	# would let the hill climb swap two equal items back and forth forever,
	# which is precisely what MAX_EQUIP_PASSES exists to catch.
	var fills_empty_slot: bool = false
	for position: Equipment.Position in Equipment.positions_for(item):
		if not hero.equipment.is_occupied(position):
			fills_empty_slot = true
			break

	if not hero.equip_from_inventory(item):
		# Refused outright rather than judged. The usual reason is a full bag:
		# `Hero._equip_into` will not displace what is worn when the displaced
		# piece has nowhere to go, so a bag with no room stops the character
		# upgrading even when the upgrade is in its hands.
		if row != null:
			row.gear_refused += 1
		return false
	var after: float = _score(hero)
	if after > before or (fills_empty_slot and after >= before):
		return true

	if row != null:
		row.gear_worse += 1
	_restore_worn(hero, worn_before, item)
	return false


## Puts the equipment back exactly as `worn_before` describes it, after a trial
## that did not pay off. `item` is the piece that was tried and must end up in
## the bag.
func _restore_worn(hero: Hero, worn_before: Array[Item], item: Item) -> void:
	for position: int in range(Equipment.POSITION_COUNT):
		if hero.equipment.get_item(position as Equipment.Position) == item:
			var _off: bool = hero.unequip_to_inventory(position as Equipment.Position)
			break

	# Anything that was worn before and is now sitting in the bag goes back on.
	# Re-equipping finds the slot that was just vacated, which is the one it
	# came out of -- including for the two ring positions, because the other
	# ring is still worn and only one candidate slot is free.
	for previous: Item in worn_before:
		if previous == null or previous == item:
			continue
		if hero.inventory.has(previous):
			var _back: bool = hero.equip_from_inventory(previous)


## How good this character is, as one number.
##
## Damage per second times effective life. A product rather than a sum, because
## the two are multiplicative in practice — twice the damage and twice the life
## both double how long a fight can be survived — and because summing them needs
## a unit conversion between damage and life that would be pure invention.
##
## This follows `Damage.resolve` step for step rather than reading `hero.attack`
## and stopping there, and that is the whole point. `Hero._build_attack` puts
## only the *weapon's* base damage and the haste-adjusted cooldown into
## `hero.attack`; flat added damage and the damage multiplier are applied later,
## inside the pipeline. A score built from `hero.attack` alone is therefore
## structurally blind to whole categories of affix — every FLAT_* roll, every
## DAMAGE_PERCENT roll, every RESIST_* roll, and Might's contribution to melee
## damage — which is to say most of what an item is *for* past the first few
## floors.
##
## That blindness is measurable and it was large. Under the old score the bot
## picked an item up, tried it, and rejected it: at depth 7 on seed 20260813 the
## Warden was carrying an item level 6 ring and wearing an item level 3 one, and
## scored the swap at exactly +0.0%. `worse` sat equal to `tried` on every floor
## from 5 down, and the `worn` column read 0.0 for the rest of the descent.
func _score(hero: Hero) -> float:
	var attack: AttackSpec = hero.attack
	var stats: Stats = hero.stats
	var swings_per_second: float = float(World.TICK_RATE) / float(maxi(attack.cooldown_ticks, 1))
	var crit: float = 1.0 + stats.crit_chance * (stats.crit_multiplier - 1.0)

	# Step 1 and 2: the weapon roll plus flat added of the swing's own type.
	var average: float = float(attack.min_damage + attack.max_damage) * 0.5
	var per_swing: float = average + float(stats.get_flat_added(attack.type))
	# `World._apply_elemental_riders` lands one extra hit per swing for every
	# non-physical type with flat damage on it, so they count too — with a zero
	# base roll, which is exactly what the rider spec carries.
	for type: int in range(Damage.TYPE_COUNT):
		var damage_type: Damage.Type = type as Damage.Type
		if damage_type == attack.type:
			continue
		per_swing += float(stats.get_flat_added(damage_type))

	# Step 3 and 4: the additive percentage bucket, applied once, then crit.
	var dps: float = per_swing * stats.damage_multiplier * crit * swings_per_second
	dps += _skill_dps(hero, crit)

	# Step 5, from the other side: armour stops physical, resistance stops the
	# rest. Weighted by how the damage actually arrives rather than by a guess —
	# `_damage_type_mix` reads the monster table, so the weights follow the
	# content instead of needing to be maintained alongside it.
	var taken: float = 0.0
	for type: int in range(Damage.TYPE_COUNT):
		var damage_type: Damage.Type = type as Damage.Type
		var reduction: float = Damage.physical_reduction(stats.armor) 			if damage_type == Damage.Type.PHYSICAL 			else Damage.resistance_reduction(stats.get_resistance(damage_type))
		taken += _damage_mix[type] * (1.0 - reduction)
	var effective_life: float = float(stats.max_life) / maxf(taken, 0.01)

	return dps * pow(effective_life, SCORE_LIFE_WEIGHT)


## Damage per second from the skill the bot actually casts, which
## `_use_skill_if_ready` fires the moment it is off cooldown and affordable.
##
## Not an embellishment. `World.use_skill` builds its spec from
## `player.attack.min_damage` scaled by the skill's percentage, so weapon base
## damage drives the skill as well as the swing — worth more, for a class that
## leans on skills, than a flat roll that only ever adds a fixed amount. Scoring
## basic attacks alone therefore undervalues a weapon for exactly the class that
## needs it most, and it showed: making the swing model faithful while leaving
## this out took the Emberwright from 80 floors across twelve seeds to 71, and
## its deepest from 14 to 11, while the Warden improved.
##
## Mana is deliberately ignored. The bot casts on cooldown and regenerates
## between fights, so a mana cost it can always pay is not a difference between
## two items.
func _skill_dps(hero: Hero, crit: float) -> float:
	var skill: Skill = hero.selected_active()
	if skill == null or not skill.is_active():
		return 0.0
	var rank: int = hero.skills.rank_of(skill.id) if hero.skills != null else 1
	var multiplier: float = skill.damage_percent_at(rank) / 100.0
	if multiplier <= 0.0:
		return 0.0

	var attack: AttackSpec = hero.attack
	var average: float = float(attack.min_damage + attack.max_damage) * 0.5 * multiplier
	# The skill's own damage type is what `Damage.resolve` adds flat damage of,
	# so a fire skill is what a FLAT_FIRE roll actually feeds.
	var per_cast: float = average + float(hero.stats.get_flat_added(skill.damage_type))
	var casts_per_second: float = float(World.TICK_RATE) / float(maxi(skill.cooldown_ticks, 1))

	# An area skill hits everything inside its radius. Counted as a modest
	# multiple rather than a measured pack size: the true number depends on how
	# the floor is laid out, and inventing a large one here would make every
	# area skill look like the only stat worth having.
	var targets: float = 1.0
	if skill.radius_tiles > 0.0:
		targets = 1.0 + minf(skill.radius_tiles, 3.0) * 0.5

	return per_cast * hero.stats.damage_multiplier * crit * casts_per_second * targets


# --- spending points ----------------------------------------------------------

## The bot's build, such as it is: everything into the class's highest starting
## attribute, and every skill point into the shallowest skill it can afford.
##
## Deliberately dumb. A probe whose numbers depend on a clever build is
## measuring the build.
func _spend_points(hero: Hero) -> void:
	while hero.attribute_points > 0:
		if not hero.spend_attribute_point(_primary_attribute(hero)):
			break
	while hero.skill_points > 0:
		var skill: Skill = _shallowest_available(hero)
		if skill == null or not hero.spend_skill_point(skill):
			break


func _primary_attribute(hero: Hero) -> StatKey.Key:
	var definition: ClassDef = hero.class_def
	if definition == null:
		return StatKey.Key.MIGHT
	var best: StatKey.Key = StatKey.Key.MIGHT
	var best_value: int = definition.start_might
	if definition.start_agility > best_value:
		best = StatKey.Key.AGILITY
		best_value = definition.start_agility
	if definition.start_focus > best_value:
		best = StatKey.Key.FOCUS
		best_value = definition.start_focus
	if definition.start_vigor > best_value:
		best = StatKey.Key.VIGOR
	return best


func _shallowest_available(hero: Hero) -> Skill:
	if hero.skills == null or hero.class_def == null:
		return null
	var best: Skill = null
	for skill: Skill in ClassTables.table().skills_for(hero.class_def.id):
		if not hero.skills.can_allocate(skill, hero.skill_points):
			continue
		if best == null or skill.row < best.row:
			best = skill
		elif _spread and skill.row == best.row \
				and hero.skills.rank_of(skill.id) < hero.skills.rank_of(best.id):
			best = skill
	return best


# --- reporting ----------------------------------------------------------------

func _print_depth_row(depth: int, bucket: Array[FloorRow]) -> void:
	var count: float = float(bucket.size())
	var seconds: float = 0.0
	var level: float = 0.0
	var deaths: float = 0.0
	var lowest: float = 0.0
	var dps: float = 0.0
	var taken: float = 0.0
	var monsters: float = 0.0
	var worn: float = 0.0
	var abandoned: int = 0
	for row: FloorRow in bucket:
		seconds += row.seconds()
		level += float(row.level)
		deaths += float(row.deaths)
		lowest += row.lowest_life
		dps += row.dps()
		taken += row.taken_per_second()
		monsters += float(row.monsters)
		worn += float(row.equipped)
		if not row.cleared:
			abandoned += 1

	# Every distinct ending other than a clean clear, so an abandoned floor says
	# what happened rather than only that something did.
	var endings := PackedStringArray()
	for row: FloorRow in bucket:
		if row.ended != "cleared" and not endings.has(row.ended):
			endings.append(row.ended)

	print("%5d  %3d  %7.1fs%s  %6.2f  %7.0f%%  %6.1f  %6.1f  %5.1f  %4.1f  %s" % [
		depth,
		roundi(level / count),
		seconds / count,
		"*" if abandoned > 0 else " ",
		deaths / count,
		(lowest / count) * 100.0,
		dps / count,
		taken / count,
		monsters / count,
		worn / count,
		", ".join(endings),
	])


## Where `took/s` comes from. One row per depth, weighted by combat ticks:
## attackers in reach on an average tick, monsters awake, share of ticks with
## SWARMED_AT or more in reach, swings landed per second of combat, the mean
## swing, the share of damage that was not a swing at all, and the dodge chance
## the character ended the floor with.
##
## The product of `swings/s` and `mean hit` is damage taken per second of
## combat, and `other%` is the rest of it. That is the whole point: two classes
## can bleed at the same rate because one is hit twice as often or because each
## hit is twice as big, and those have opposite fixes.
func _print_crowd_table(rows: Array[FloorRow], max_depth: int) -> void:
	print("")
	print("  crowd  in reach  awake   swarmed  swings/s  mean hit  other  dodge")
	print("  -----  --------  ------  -------  --------  --------  -----  -----")
	for depth: int in range(1, max_depth + 1):
		var ticks: int = 0
		var in_reach: int = 0
		var engaged: int = 0
		var swarmed: int = 0
		var hits: int = 0
		var hit_damage: int = 0
		var other_damage: int = 0
		var dodge: float = 0.0
		var floors: int = 0
		for row: FloorRow in rows:
			if row.depth != depth:
				continue
			floors += 1
			ticks += row.crowd_ticks
			in_reach += row.in_reach_sum
			engaged += row.engaged_sum
			swarmed += row.swarmed_ticks
			hits += row.hits_taken
			hit_damage += row.hit_damage
			other_damage += row.other_damage
			dodge += row.dodge_chance
		if ticks == 0:
			continue
		var t: float = float(ticks)
		var total_damage: float = maxf(float(hit_damage + other_damage), 1.0)
		print("  %5d  %8.2f  %6.2f  %6.1f%%  %8.2f  %8.1f  %4.1f%%  %4.1f%%" % [
			depth,
			float(in_reach) / t,
			float(engaged) / t,
			100.0 * float(swarmed) / t,
			float(hits) / (t / float(World.TICK_RATE)),
			float(hit_damage) / maxf(float(hits), 1.0),
			100.0 * float(other_damage) / total_damage,
			100.0 * dodge / float(floors),
		])
	_print_crowd_summary("every floor", rows, max_depth, 0)
	_print_crowd_summary("cleared only", rows, max_depth, 1)
	_print_crowd_summary("clean clears", rows, max_depth, 2)


## The same narrowing `_print_pull_summary` documents, over first attempts only
## for the same reason. `every floor` is the unbiased line; the two below it are
## survivorship views kept as a cross-check, not as the answer.
func _print_crowd_summary(label: String, rows: Array[FloorRow], max_depth: int,
		mode: int) -> void:
	var ticks: int = 0
	var in_reach: int = 0
	var engaged: int = 0
	var swarmed: int = 0
	var hits: int = 0
	var hit_damage: int = 0
	var other_damage: int = 0
	var dodge: float = 0.0
	var floors: int = 0
	for row: FloorRow in rows:
		if row.depth > max_depth or row.crowd_ticks == 0:
			continue
		if mode >= 1 and not row.cleared:
			continue
		if mode >= 2 and row.deaths > 0:
			continue
		floors += 1
		ticks += row.crowd_ticks
		in_reach += row.in_reach_sum
		engaged += row.engaged_sum
		swarmed += row.swarmed_ticks
		hits += row.hits_taken
		hit_damage += row.hit_damage
		other_damage += row.other_damage
		dodge += row.dodge_chance
	if ticks == 0:
		print("  %-12s  (no floors)" % label)
		return
	var t: float = float(ticks)
	var mean_dodge: float = dodge / float(floors)
	var landed: float = float(hits) / (t / float(World.TICK_RATE))
	var mean_hit: float = float(hit_damage) / maxf(float(hits), 1.0)
	print("  %-12s  %8.2f  %6.2f  %6.1f%%  %8.2f  %8.1f  %4.1f%%  %4.1f%%  (%d floors)" % [
		label,
		float(in_reach) / t,
		float(engaged) / t,
		100.0 * float(swarmed) / t,
		landed,
		mean_hit,
		100.0 * float(other_damage) / maxf(float(hit_damage + other_damage), 1.0),
		100.0 * mean_dodge,
		floors,
	])
	# Gross swings divides the dodge back out, and damage per second of combat is
	# what the whole table is decomposing. Printed rather than left to be derived,
	# because deriving it by hand from two rounded columns is how a 1.3x becomes
	# a 1.5x.
	print("  %-12s  gross swings/s %5.2f   dmg/s from swings %5.2f   +other %5.2f" % [
		"",
		landed / maxf(1.0 - mean_dodge, 0.01),
		landed * mean_hit,
		float(other_damage) / (t / float(World.TICK_RATE)),
	])


## What a death actually looks like, as opposed to what an average floor costs.
##
## `worst 1s` and `worst 2s` are the heaviest damage taken in any window of that
## length on a floor, as a share of the life pool at the time, averaged over
## floors; `p-worst` is the worst single window seen anywhere. A value at or above
## 1.0 means a full-health character can be taken from full to dead inside the
## window, which no average can tell you.
##
## `<25%` and `<10%` are the share of ticks spent below those fractions of the
## pool: how much of a floor is played in a state an ordinary burst would end.
## These are the columns that turned out to order the death rate -- burst severity
## does not.
##
## First attempts only, like the rest of the diagnostics.
func _print_burst_table(rows: Array[FloorRow], max_depth: int) -> void:
	print("")
	print("  burst  worst 1s  worst 2s  p-worst 2s   <25%    <10%")
	print("  -----  --------  --------  ----------  ------  ------")
	for depth: int in range(1, max_depth + 1):
		var ticks: int = 0
		var short_sum: float = 0.0
		var long_sum: float = 0.0
		var peak: float = 0.0
		var low: int = 0
		var critical: int = 0
		var floors: int = 0
		for row: FloorRow in rows:
			if row.depth != depth or row.burst_ticks == 0:
				continue
			floors += 1
			ticks += row.burst_ticks
			short_sum += row.worst_short
			long_sum += row.worst_long
			peak = maxf(peak, row.worst_long)
			low += row.low_ticks
			critical += row.critical_ticks
		if floors == 0:
			continue
		print("  %5d  %7.1f%%  %7.1f%%  %9.1f%%  %5.1f%%  %5.1f%%" % [
			depth,
			100.0 * short_sum / float(floors),
			100.0 * long_sum / float(floors),
			100.0 * peak,
			100.0 * float(low) / float(ticks),
			100.0 * float(critical) / float(ticks),
		])
	_print_burst_summary("every floor", rows, max_depth)


## Depths 1..max rolled into one line, plus the two figures that only make sense
## across the whole run: how many floors had a two-second window costing more
## than half the pool, and how many had one that could have killed from full.
func _print_burst_summary(label: String, rows: Array[FloorRow], max_depth: int) -> void:
	var ticks: int = 0
	var short_sum: float = 0.0
	var long_sum: float = 0.0
	var peak: float = 0.0
	var low: int = 0
	var critical: int = 0
	var floors: int = 0
	var over_half: int = 0
	var lethal: int = 0
	var damage: int = 0
	var healed: int = 0
	var full: int = 0
	var pool: float = 0.0
	for row: FloorRow in rows:
		if row.depth > max_depth or row.burst_ticks == 0:
			continue
		floors += 1
		ticks += row.burst_ticks
		short_sum += row.worst_short
		long_sum += row.worst_long
		peak = maxf(peak, row.worst_long)
		low += row.low_ticks
		critical += row.critical_ticks
		damage += row.damage_total
		healed += row.healed_total
		full += row.full_ticks
		pool += float(row.max_life)
		if row.worst_long >= 0.5:
			over_half += 1
		if row.worst_long >= 1.0:
			lethal += 1
	if floors == 0:
		print("  %-12s  (no floors)" % label)
		return
	var f: float = float(floors)
	print("  %-12s  %7.1f%%  %7.1f%%  %9.1f%%  %5.1f%%  %5.1f%%   (%d floors)" % [
		label,
		100.0 * short_sum / f,
		100.0 * long_sum / f,
		100.0 * peak,
		100.0 * float(low) / float(ticks),
		100.0 * float(critical) / float(ticks),
		floors,
	])
	print("  %-12s  floors with a 2s window over half the pool %5.1f%%   lethal from full %5.1f%%" % [
		"",
		100.0 * float(over_half) / f,
		100.0 * float(lethal) / f,
	])
	var seconds: float = float(ticks) / float(World.TICK_RATE)
	var drain: float = float(damage - healed) / seconds
	# `net drain` is NOT clean and must not be quoted as though it were. A death
	# puts a whole pool into `took` with no matching entry in `regen`, because the
	# respawn refill is deliberately excluded -- so for a class that dies often the
	# figure is partly a restatement of the death rate it is being read to explain.
	# `at full` and `regen below full` have no such problem: use those.
	print("  %-12s  took/s %5.2f   regen/s %5.2f   net drain/s %5.2f (incl deaths)   at full %4.1f%%   %s" % [
		"",
		float(damage) / seconds,
		float(healed) / seconds,
		drain,
		100.0 * float(full) / float(ticks),
		("%.0fs to empty the pool at that net" % (float(pool) / f / maxf(drain, 0.01))) 			if drain > 0.0 else "ends floors topped up",
	])
	# The figure to actually read. Regeneration does nothing at full life, so the
	# realised healing rate is the total spread over the ticks where it could do
	# something -- and that is a property of the class, not of how often it died.
	var below_full: float = float(ticks - full) / float(World.TICK_RATE)
	print("  %-12s  regen below full %5.2f/s   (nominal is max_life x pct, so it rises with the pool)" % [
		"",
		float(healed) / maxf(below_full, 0.01),
	])


## Why `awake` differs between classes. `--crowd` established that one class
## fights more monsters at once than another and that it is not standing in a
## worse place; this says whether that stock is filled faster or drained slower.
##
## `awake` is monsters awake on an average tick. `pulls/min` is how often one
## wakes, and `per 100t` is the same inflow per hundred tiles walked -- the two
## come apart exactly when a class covers ground at a different speed, which is
## the whole question. `awake s` is the stock over the inflow: how long the
## average monster stays awake. That is *not* the same as how long it takes to
## kill one -- a monster that loses the player and leashes home stops being
## awake without dying, and the gap between `pulls/min` and `kills/min` is
## exactly how much of the draining is going home rather than falling over.
##
## Every tick counts here, not just combat ticks, because a floor is mostly
## walking and that is where the waking happens.
##
## The trailing lines roll depths 1..max into one figure, once over everything
## and once over cleared floors only. That second line defuses a confound rather
## than adding detail: a cleared floor ends with a walk across an emptied level
## to the stairs, and those are tiles that *cannot* pull anything because there
## is nothing left to pull. A class that clears fewer floors does less of that
## walking, so its `per 100t` rises for a reason that has nothing to do with the
## class. Compare the cleared-only lines before calling a `per 100t` difference
## real.
func _print_pull_table(rows: Array[FloorRow], max_depth: int) -> void:
	print("")
	print("  pull   tiles/s  pulls/min  per 100t  awake  awake s  kills/min")
	print("  -----  -------  ---------  --------  -----  -------  ---------")
	for depth: int in range(1, max_depth + 1):
		var ticks: int = 0
		var tiles: float = 0.0
		var pulls: int = 0
		var awake_sum: int = 0
		var kills: int = 0
		for row: FloorRow in rows:
			if row.depth != depth:
				continue
			ticks += row.pull_ticks
			tiles += row.tiles_walked
			pulls += row.pulls
			awake_sum += row.awake_sum
			kills += row.kills
		if ticks == 0:
			continue
		var seconds: float = float(ticks) / float(World.TICK_RATE)
		var p: float = maxf(float(pulls), 1.0)
		print("  %5d  %7.2f  %9.2f  %8.2f  %5.2f  %7.1f  %9.2f" % [
			depth,
			tiles / seconds,
			float(pulls) / (seconds / 60.0),
			100.0 * float(pulls) / maxf(tiles, 1.0),
			float(awake_sum) / float(ticks),
			(float(awake_sum) / float(World.TICK_RATE)) / p,
			float(kills) / (seconds / 60.0),
		])

	_print_pull_summary("every floor", rows, max_depth, 0)
	_print_pull_summary("cleared only", rows, max_depth, 1)
	_print_pull_summary("clean clears", rows, max_depth, 2)


## Depths 1..max_depth rolled into one line. Weighted by ticks, so it is the
## figure the table would report if every depth were one row -- not an average of
## averages, which would let a ten-second floor count as much as a two-minute one.
##
## Every figure here covers the **first attempt** at each floor and nothing else;
## `_attempt_index` explains why at length. `mode` then narrows which floors count:
##
##   0  every floor, whatever became of it. This is the unbiased set and the one
##      to read -- one attempt per floor, kept regardless of outcome.
##   1  cleared floors only. Drops the abandoned ones, which is survivorship: it
##      removes exactly the floors where the class was in trouble.
##   2  cleared with no deaths. More of the same bias, and the narrowest sample.
##
## 1 and 2 are kept because a clean floor is the only place `pulls/mob` has an
## exact expected value -- on a floor cleared without dying it must be 1.0 plus
## whatever the casters summoned, which is a free check that the counters are
## right. They are not the numbers to quote.
func _print_pull_summary(label: String, rows: Array[FloorRow], max_depth: int,
		mode: int) -> void:
	var ticks: int = 0
	var tiles: float = 0.0
	var pulls: int = 0
	var awake_sum: int = 0
	var kills: int = 0
	var mobs: int = 0
	var floors: int = 0
	for row: FloorRow in rows:
		if row.depth > max_depth or row.pull_ticks == 0:
			continue
		if mode >= 1 and not row.cleared:
			continue
		if mode >= 2 and row.deaths > 0:
			continue
		floors += 1
		ticks += row.pull_ticks
		tiles += row.tiles_walked
		pulls += row.pulls
		awake_sum += row.awake_sum
		kills += row.kills
		mobs += row.monsters
	if ticks == 0:
		print("  %-12s  (no floors)" % label)
		return
	var seconds: float = float(ticks) / float(World.TICK_RATE)
	var f: float = float(floors)
	print("  %-12s  %7.2f  %9.2f  %8.2f  %5.2f  %7.1f  %9.2f   (%d floors)" % [
		label,
		tiles / seconds,
		float(pulls) / (seconds / 60.0),
		100.0 * float(pulls) / maxf(tiles, 1.0),
		float(awake_sum) / float(ticks),
		(float(awake_sum) / float(World.TICK_RATE)) / maxf(float(pulls), 1.0),
		float(kills) / (seconds / 60.0),
		floors,
	])
	# Per floor rather than per tile or per second, which is the only way to see
	# that `per 100t` is mostly a statement about how much walking a floor took.
	# The seeds and depths are shared, so a cleared floor at a given seed and
	# depth is the *same generated floor* for every class and holds the same
	# monsters -- so `pulls/mob` above 1.0 is re-pulls and nothing else.
	print("  %-12s  tiles/fl %6.1f   pulls/fl %5.1f   mobs/fl %4.1f   pulls/mob %4.2f   sec/fl %5.1f" % [
		"",
		tiles / f,
		float(pulls) / f,
		float(mobs) / f,
		float(pulls) / maxf(float(mobs), 1.0),
		seconds / f,
	])


## Why the `worn` column dies. One row per depth: how much of the bag is spoken
## for, how many drops were walked to and left on the floor because nothing else
## would fit, and how many upgrades actually went on.
func _print_gear_table(rows: Array[FloorRow], max_depth: int) -> void:
	_first_depth_power = 0.0
	print("")
	print("  gear   bag items  bag cells   left  tried  refused  worse  worn  best ilvl worn/bag   power  vs mobs")
	print("  -----  ---------  ----------  ----  -----  -------  -----  ----  ------------------  ------  -------")
	for depth: int in range(1, max_depth + 1):
		var bucket: Array[FloorRow] = []
		for row: FloorRow in rows:
			if row.depth == depth:
				bucket.append(row)
		if bucket.is_empty():
			continue
		var count: float = float(bucket.size())
		var items: float = 0.0
		var cells: float = 0.0
		var left: float = 0.0
		var worn: float = 0.0
		var tried: float = 0.0
		var refused: float = 0.0
		var worse: float = 0.0
		var worn_ilvl: float = 0.0
		var bag_ilvl: float = 0.0
		var power: float = 0.0
		var capacity: int = Inventory.DEFAULT_WIDTH * Inventory.DEFAULT_HEIGHT
		for row: FloorRow in bucket:
			items += float(row.bag_items)
			cells += float(row.bag_cells)
			left += float(row.left_behind)
			worn += float(row.equipped)
			tried += float(row.gear_tried)
			refused += float(row.gear_refused)
			worse += float(row.gear_worse)
			worn_ilvl += row.worn_ilvl
			bag_ilvl += row.bag_ilvl
			power += row.power
		# A monster's life and damage both scale per tier, so what the character
		# has to keep up with is roughly the product. Shown as a multiple of
		# depth 1 alongside the character's own, because "power went up" means
		# nothing on its own -- the only question is whether it went up as fast.
		var tier: float = float(depth - 1)
		var mobs: float = (1.0 + Monster.LIFE_PER_TIER * tier) 			* (1.0 + Monster.DAMAGE_PER_TIER * tier)
		if _first_depth_power <= 0.0:
			_first_depth_power = power / count
		print("  %5d  %9.1f  %4.1f/%-5d  %4.1f  %5.1f  %7.1f  %5.1f  %4.1f  %5.1f /%5.1f  %5.1fx  %5.1fx" % [
			depth, items / count, cells / count, capacity, left / count,
			tried / count, refused / count, worse / count, worn / count,
			worn_ilvl / count, bag_ilvl / count,
			(power / count) / maxf(_first_depth_power, 0.001), mobs])


func _summarise(definition: ClassDef, rows: Array[FloorRow]) -> ClassSummary:
	var summary := ClassSummary.new()
	summary.display_name = definition.display_name
	summary.floors = rows.size()
	var total_ticks: int = 0
	# The deepest floor each seed reached, so a median can be taken over descents
	# rather than over floors.
	var deepest_by_seed: Dictionary[int, int] = {}
	for row: FloorRow in rows:
		summary.deaths += row.deaths
		if not row.cleared:
			summary.abandoned += 1
		total_ticks += row.ticks
		summary.deepest = maxi(summary.deepest, row.depth)
		# Indexed rather than `.get()`, which returns Variant even on a typed
		# dictionary and will not pass the unsafe-argument warnings.
		var prior: int = deepest_by_seed[row.run_seed] 			if deepest_by_seed.has(row.run_seed) else 0
		deepest_by_seed[row.run_seed] = maxi(prior, row.depth)
	for seed_stop: int in deepest_by_seed.values():
		summary.stopped_at.append(seed_stop)
	summary.minutes = float(total_ticks) / float(World.TICK_RATE) / 60.0
	# The highest level anything reached, not the last row's — rows are appended
	# seed by seed, so "last" was whichever seed happened to die shallowest, and
	# the column read as though nobody ever levelled.
	for row: FloorRow in rows:
		summary.final_level = maxi(summary.final_level, row.level)
	return summary


func _print_comparison(summaries: Array[ClassSummary]) -> void:
	print("=========================================================================")
	print("THE THREE CLASSES SIDE BY SIDE")
	print("=========================================================================")
	print("")
	print("class         floors  deaths  abandoned  median  on boss  deepest  end lvl  minutes")
	print("------------  ------  ------  ---------  ------  -------  -------  -------  -------")
	for summary: ClassSummary in summaries:
		print("%-12s  %6d  %6d  %9d  %6.1f  %6.0f%%  %7d  %7d  %7.1f" % [
			summary.display_name, summary.floors, summary.deaths,
			summary.abandoned, summary.median_stop(),
			100.0 * summary.boss_stop_share(),
			summary.deepest, summary.final_level, summary.minutes,
		])
	print("")
	print("`median` is the depth the median descent stopped at, and is the column to")
	print("compare classes on. `deepest` is a maximum over the seeds, so it reports the")
	print("luckiest run: 16 against 11 once hid two classes whose medians were both 8.")
	print("`on boss` is the share of descents that ended on a depth divisible by")
	print("BossRules.FLOORS_PER_BOSS (%d). A class stopped by bosses has run out of the"
		% BossRules.FLOORS_PER_BOSS)
	print("game's hardest set piece; a class stopped on ordinary floors never got there,")
	print("and those two ceilings do not have the same fix.")
	print("")
	@warning_ignore("integer_division")
	var timeout_seconds: int = _clear_timeout_ticks / World.TICK_RATE
	if _ran_out_of_time:
		@warning_ignore("integer_division")
		var budget_seconds: int = WALL_CLOCK_BUDGET_MS / 1000
		print("!! The %ds wall-clock budget ran out. The tables above are"
			% budget_seconds)
		print("!! truncated and the totals are not comparable between classes.")
		print("")
	print("A floor marked * above was abandoned on the timeout (%d ticks = %ds)"
		% [_clear_timeout_ticks, timeout_seconds])
	print("rather than cleared. `deaths` counts respawns, which cost %d%% of the"
		% roundi(World.DEATH_XP_PENALTY * 100.0))
	print("experience into the current level and drop the character back to town.")


## Everything known about a floor at the moment it was called a stalemate.
##
## The table above reports *that* a floor stalled; a quarter of them do, and
## no number in the row says why. This prints the state a human would ask for:
## where the bot is, what it was chasing, and — for every monster still alive —
## whether the pathfinder can even get there. A monster the bot cannot route to
## is a generator or leash problem; one it can route to but never closes on is a
## chase problem; one it reaches and cannot hurt is a balance problem. Those
## three want completely different fixes, which is why guessing between them is
## not good enough.
func _explain_stalemate(world: World, target: Monster, holding_off: bool) -> void:
	var alive: Array[Monster] = world.living_monsters()
	print("")
	print("  --- stalemate at depth %d, tick %d ---" % [world.depth, world.tick])
	print("    player at %s, %.0f%% life, %d monsters left" % [
		str(world.player.tile()), world.player.stats.life_fraction() * 100.0, alive.size()])
	if target != null:
		print("    chasing %s at %s, %.1f tiles away, closest ever %.1f" % [
			target.full_name(), str(target.tile()),
			world.player.pos.distance_to(target.pos), _closest_approach])
		var route: Array[Vector2i] = PathFinder.find_path(
			world.grid, world.player.tile(), target.tile())
		var held: Monster = world.current_target()
		print("    player %s, route to it %d waypoints, %d target switches since progress" % [
			"moving" if world.player.is_moving() else "STOPPED",
			route.size(), _switches_since_progress])
		print("    world's order: %s | player has %d waypoints left | holding_off=%s | dodging=%s" % [
			"NONE" if held == null else held.full_name(),
			world.player.remaining_path().size(), str(holding_off), str(_dodging)])

	var unreachable: int = 0
	for m: Monster in alive:
		var path: Array[Vector2i] = PathFinder.find_path(
			world.grid, world.player.tile(), m.tile())
		var routed: String = "%d steps" % path.size()
		if path.is_empty():
			routed = "NO PATH"
			unreachable += 1
		print("      %-22s %-9s at %-9s pos%-16s %5.1f away  %3.0f%% life  %s%s" % [
			m.full_name(), m.state_name(), str(m.tile()), str(m.pos),
			world.player.pos.distance_to(m.pos),
			m.stats.life_fraction() * 100.0, routed,
			"" if world.grid.is_walkable(m.tile()) else "  ON A WALL TILE"])
	if unreachable > 0:
		print("    >>> %d of %d unreachable by PathFinder" % [unreachable, alive.size()])
	print("")
