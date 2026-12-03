class_name SoundDirector
extends RefCounted
## Decides what the game should sound like on each tick, from the World's state.
##
## The simulation never learns that sound exists (ARPG_SPEC.md section 3). It
## already publishes nearly everything worth hearing for the view to draw:
## `events`, `picked_up`, `levels_gained`, `shrine_taken`. The rest -- a death,
## a drop, a boss starting its wind-up, a monster noticing the player -- is read
## off by comparing this tick's state with the last one's, which is also how the
## view would have to learn it.
##
## Node-free so the mapping and the throttling are tested headlessly; nothing
## here can be checked by ear in CI, and "the wrong sound" or "forty sounds at
## once" are the two ways this goes wrong.

## Most sounds started on one tick. A cleave into a pack lands a hit, a rider
## per element and a death per victim on the same tick, and stacking them all is
## louder and muddier than any of them alone.
const MAX_CUES_PER_TICK: int = 6

## Indexed by `Damage.Type`.
const HIT_CUES: Array[StringName] = [
	&"hit_physical", &"hit_fire", &"hit_cold", &"hit_lightning", &"hit_poison"]
## A physical blow from an empty hand. Every weapon in the game is a blade or a
## rod, so armed is the clank of `hit_physical` and unarmed is a fist into meat.
const PUNCH_CUE: StringName = &"hit_punch"
const RIDER_CUES: Array[StringName] = [
	&"rider_physical", &"rider_fire", &"rider_cold", &"rider_lightning", &"rider_poison"]

var _intervals: SoundBank
var _bound: bool = false
var _level: Level = null
var _depth: int = -1
var _deaths: int = 0
## Keyed by instance id. A monster is tracked from the tick it is first seen
## alive, so summoned minions join without sounding as if they had died.
var _alive: Dictionary[int, Monster] = {}
var _was_idle: Dictionary[int, bool] = {}
var _was_telegraphing: Dictionary[int, bool] = {}
var _ground: Dictionary[int, bool] = {}
var _last_played: Dictionary[StringName, int] = {}
var _cues_this_tick: int = 0
var _tick: int = -1
## Whether the player's last observed swing was with a weapon. Kept rather than
## passed, so a skill's events handed over between ticks are voiced the same.
var _armed: bool = true

## Tiles walked since the last footfall. One footfall per half of Gait's stride,
## so the steps heard land with the steps drawn.
const FOOTSTEP_TILES: float = Gait.STRIDE_TILES * 0.5
## A move longer than this in one tick is a teleport (a respawn, a portal), not
## a walk, and makes no footsteps.
const TELEPORT_TILES: float = 1.0
const FOOTSTEP_CUE: StringName = &"footstep"
var _walked: float = 0.0


## `bank` supplies each sound's minimum interval. Null means no intervals, which
## is what a test of the mapping alone wants.
func _init(bank: SoundBank = null) -> void:
	_intervals = bank


## The sounds this tick of `world` should make. Call once per step, after it.
func observe(world: World) -> Array[SoundCue]:
	_begin_tick(world.tick)
	var wanted: Array[SoundCue] = []

	if not _bound or world.level != _level or world.depth != _depth:
		# A new floor. Everything on it is new, and none of it should sound as
		# if it had just dropped or just died -- the vault's gold would ring
		# out the moment the stairs were taken.
		if _bound:
			wanted.append(SoundCue.new(&"town" if world.in_town() else &"descend"))
		_snapshot(world)
		return _admit_all(wanted)

	if world.player_deaths > _deaths:
		wanted.append(SoundCue.new(&"player_death", world.player.pos))
	_deaths = world.player_deaths

	_armed = world.player.equipment.main_hand_weapon() != null
	wanted.append_array(cues_for_events(world.events))
	_read_monsters(world, wanted)
	_read_ground(world, wanted)

	for drop: GroundItem in world.picked_up:
		wanted.append(SoundCue.new(
			&"pickup_gold" if drop.is_gold() else &"pickup_item", Vector2(drop.tile)))
	if world.levels_gained > 0:
		wanted.append(SoundCue.new(&"level_up"))
	if world.shrine_taken != "":
		wanted.append(SoundCue.new(&"shrine", world.player.pos))
	# Last, so that under the per-tick cap a footstep is the first thing to go.
	if _footfall(world.player):
		wanted.append(SoundCue.new(FOOTSTEP_CUE, world.player.pos))
	return _admit_all(wanted)


## Only the player's feet. Forty monsters' footsteps would be a drum roll that
## says nothing; the player's say "you are moving" and nothing else does.
func _footfall(player: Actor) -> bool:
	var step: float = player.pos.distance_to(player.previous_pos)
	if step > TELEPORT_TILES:
		_walked = 0.0
		return false
	_walked += step
	if _walked < FOOTSTEP_TILES:
		return false
	_walked = fmod(_walked, FOOTSTEP_TILES)
	return true


## Sounds for a batch of combat events. Public because a skill is cast between
## ticks: its hits are appended to `World.events` and wiped by the next `step()`
## before `observe` could see them, so main.gd hands them over directly.
func cues_for_events(events: Array[CombatEvent]) -> Array[SoundCue]:
	var out: Array[SoundCue] = []
	for event: CombatEvent in events:
		var type: int = event.result.type
		match event.kind:
			CombatEvent.Kind.SWING:
				if event.target_was_player:
					out.append(SoundCue.new(&"hurt", event.at))
				else:
					var hit: StringName = HIT_CUES[type]
					if type == Damage.Type.PHYSICAL and not _armed:
						hit = PUNCH_CUE
					out.append(SoundCue.new(hit, event.at))
					# The creature's own yelp, so a blow that lands is heard
					# landing on *something* (the owner, 2026-11-16).
					out.append(SoundCue.new(&"monster_hurt", event.at))
					if event.result.was_critical:
						out.append(SoundCue.new(&"crit", event.at))
			CombatEvent.Kind.RIDER:
				out.append(SoundCue.new(RIDER_CUES[type], event.at))
			CombatEvent.Kind.STATUS:
				# Damage over time on a monster is already shown as numbers and
				# is not news. On the player it is: it is the one way to be
				# hurt with nothing in reach.
				if event.target_was_player:
					out.append(SoundCue.new(RIDER_CUES[type], event.at))
	return out


## Whether physical hits are voiced as a weapon's clank or a fist's punch.
## `observe` sets it from the main hand each tick; tests set it directly.
func set_armed(armed: bool) -> void:
	_armed = armed


## Admits a cue raised outside `observe` -- a cast, a refusal -- under the same
## throttle, so a held key cannot machine-gun a sound.
func admit(cue_id: StringName, tick: int) -> bool:
	_begin_tick(tick)
	return _admit(cue_id)


func _read_monsters(world: World, wanted: Array[SoundCue]) -> void:
	var now: Dictionary[int, Monster] = {}
	for m: Monster in world.living_monsters():
		var key: int = m.get_instance_id()
		now[key] = m
		var idle: bool = m.state == Monster.State.IDLE
		if _was_idle.get(key, idle) and not idle:
			wanted.append(SoundCue.new(&"aggro", m.pos))
		_was_idle[key] = idle
		var winding: bool = m.is_telegraphing()
		var was_winding: bool = _was_telegraphing.get(key, false)
		if winding and not was_winding:
			wanted.append(SoundCue.new(&"telegraph", m.pos))
		elif was_winding and not winding:
			wanted.append(SoundCue.new(&"special", m.pos))
		_was_telegraphing[key] = winding
		# A boss raising its ordinary swing (2026-11-18): the tick it starts.
		if m.is_boss() and m.windup_ticks == BossRules.SWING_WINDUP_TICKS:
			wanted.append(SoundCue.new(&"windup", m.pos))
	if world.swings_dodged > 0:
		wanted.append(SoundCue.new(&"whiff", world.player.pos))

	# Counted by disappearance, never by `target_died` on an event: one death
	# flags several events (CLAUDE.md), and that would be several death sounds.
	for key: int in _alive:
		if not now.has(key):
			var gone: Monster = _alive[key]
			wanted.append(SoundCue.new(
				&"boss_death" if gone.is_boss() else &"monster_death", gone.pos))
			_was_idle.erase(key)
			_was_telegraphing.erase(key)
	_alive = now


func _read_ground(world: World, wanted: Array[SoundCue]) -> void:
	var now: Dictionary[int, bool] = {}
	for drop: GroundItem in world.ground:
		var key: int = drop.get_instance_id()
		now[key] = true
		if not _ground.has(key):
			wanted.append(SoundCue.new(drop_cue(drop), Vector2(drop.tile)))
	_ground = now


## Rarer drops sound rarer. It is the one sound a player listens for.
static func drop_cue(drop: GroundItem) -> StringName:
	if drop.is_gold():
		return &"drop_gold"
	match drop.rarity():
		Item.Rarity.LEGENDARY:
			return &"drop_legendary"
		Item.Rarity.RARE:
			return &"drop_rare"
	return &"drop_item"


func _snapshot(world: World) -> void:
	_bound = true
	_level = world.level
	_depth = world.depth
	_deaths = world.player_deaths
	_walked = 0.0
	_alive = {}
	_was_idle = {}
	_was_telegraphing = {}
	for m: Monster in world.living_monsters():
		var key: int = m.get_instance_id()
		_alive[key] = m
		_was_idle[key] = m.state == Monster.State.IDLE
		_was_telegraphing[key] = m.is_telegraphing()
	_ground = {}
	for drop: GroundItem in world.ground:
		_ground[drop.get_instance_id()] = true


func _begin_tick(tick: int) -> void:
	if tick != _tick:
		_tick = tick
		_cues_this_tick = 0


func _admit_all(wanted: Array[SoundCue]) -> Array[SoundCue]:
	var out: Array[SoundCue] = []
	for cue: SoundCue in wanted:
		if _admit(cue.id):
			out.append(cue)
	return out


## One play per sound per tick, no closer together than the patch allows, and
## no more than `MAX_CUES_PER_TICK` of anything. First come first served, which
## is why `observe` lists the player's own death and hurt before the crowd's.
func _admit(cue_id: StringName) -> bool:
	if _cues_this_tick >= MAX_CUES_PER_TICK:
		return false
	var interval: int = maxi(1, _intervals.interval_of(cue_id) if _intervals != null else 0)
	if _last_played.has(cue_id) and _tick - _last_played[cue_id] < interval:
		return false
	_last_played[cue_id] = _tick
	_cues_this_tick += 1
	return true
