extends GutTest
## Phase 8: generated sound. Headless, and nothing here is listened to.
##
## What can go wrong with generated audio without anyone hearing it in CI: a cue
## the director emits that the bank never defines (silence), a click at the
## start of a sound or at a loop point, a patch that clips, and forty sounds on
## one tick. Those are what these pin. Whether a sound is any *good* is a
## question for a person with speakers.

const ALL_CUES: Array[StringName] = [
	&"crit", &"hurt", &"hit_punch", &"aggro", &"telegraph", &"special",
	&"monster_death", &"boss_death", &"player_death",
	&"drop_gold", &"drop_item", &"drop_rare", &"drop_legendary",
	&"pickup_gold", &"pickup_item", &"level_up", &"shrine", &"descend", &"town",
	&"cast", &"drink", &"monster_hurt", &"windup", &"whiff", &"refuse", &"ui_open", &"ui_close",
	&"ui_click", &"coins", &"item_place", &"equip", &"footstep",
	&"ambience_rooms", &"ambience_cavern", &"ambience_town",
]


func _bank() -> SoundBank:
	return SoundBank.load_default()


func _arena() -> World:
	var grid := TileGrid.new(20, 20, TileGrid.Cell.FLOOR)
	var world := World.new(99, grid, Vector2i(5, 5))
	world.add_monster(Monster.make_shambler(Vector2i(6, 5)))
	return world


func _ids(cues: Array[SoundCue]) -> Array[StringName]:
	var out: Array[StringName] = []
	for cue: SoundCue in cues:
		out.append(cue.id)
	return out


# --- the bank ----------------------------------------------------------------

func test_every_cue_the_game_can_raise_is_in_the_bank() -> void:
	var bank: SoundBank = _bank()
	var wanted: Array[StringName] = ALL_CUES.duplicate()
	wanted.append_array(SoundDirector.HIT_CUES)
	wanted.append_array(SoundDirector.RIDER_CUES)
	for cue_id: StringName in wanted:
		assert_true(bank.has(cue_id), "no sound for cue %s: it would play as silence" % cue_id)


func test_a_cue_for_every_damage_type() -> void:
	assert_eq(SoundDirector.HIT_CUES.size(), Damage.TYPE_COUNT)
	assert_eq(SoundDirector.RIDER_CUES.size(), Damage.TYPE_COUNT)


func test_ids_are_unique() -> void:
	var seen: Dictionary[StringName, bool] = {}
	for patch: SoundPatch in _bank().patches:
		assert_false(seen.has(patch.id), "%s is defined twice; find() returns the first" % patch.id)
		seen[patch.id] = true


func test_the_buses_named_by_the_bank_exist() -> void:
	AudioView.ensure_buses()
	for patch: SoundPatch in _bank().patches:
		assert_ne(AudioServer.get_bus_index(patch.bus), -1,
			"%s plays on bus %s, which does not exist" % [patch.id, patch.bus])


# --- rendering ---------------------------------------------------------------

func test_every_patch_renders_audible_unclipped_and_without_a_click() -> void:
	var one_shot_ms: int = 0
	var loop_ms: int = 0
	for patch: SoundPatch in _bank().patches:
		var started: int = Time.get_ticks_msec()
		var samples: PackedFloat32Array = Synth.render(patch)
		if patch.loop:
			loop_ms += Time.get_ticks_msec() - started
		else:
			one_shot_ms += Time.get_ticks_msec() - started
		assert_gt(samples.size(), 0, "%s rendered nothing" % patch.id)
		var peak: float = 0.0
		for s: float in samples:
			peak = maxf(peak, absf(s))
		assert_lte(peak, Synth.CEILING, "%s clips" % patch.id)
		assert_gt(peak, 0.02, "%s is too quiet to hear" % patch.id)
		if not patch.loop:
			# A sound that starts or ends on a step clicks, however quiet it is.
			assert_lt(absf(samples[0]), 0.05, "%s starts with a click" % patch.id)
			assert_lt(absf(samples[samples.size() - 1]), 0.05, "%s ends with a click" % patch.id)
	gut.p("rendered one-shots in %d ms, loops in %d ms" % [one_shot_ms, loop_ms])


func test_a_one_shot_is_as_long_as_its_longest_voice() -> void:
	var patch: SoundPatch = _bank().find(&"level_up")
	var samples: PackedFloat32Array = Synth.render(patch)
	assert_eq(samples.size(), ceili(patch.length() * float(Synth.SAMPLE_RATE)))


func test_rendering_is_deterministic() -> void:
	var patch: SoundPatch = _bank().find(&"hit_physical")
	assert_eq(Synth.render(patch), Synth.render(patch), "noise should be seeded from the id")


func test_a_loop_runs_back_into_its_own_start() -> void:
	for patch: SoundPatch in _bank().patches:
		if not patch.loop:
			continue
		var samples: PackedFloat32Array = Synth.render(patch)
		var seam: float = absf(samples[samples.size() - 1] - samples[0])
		assert_lt(seam, 0.05, "%s steps by %.3f at its loop point" % [patch.id, seam])


func test_make_seamless_shortens_by_the_fade_and_keeps_the_tail_continuous() -> void:
	var ramp := PackedFloat32Array()
	for i: int in range(100):
		ramp.append(float(i) / 100.0)
	var looped: PackedFloat32Array = Synth.make_seamless(ramp, 20)
	assert_eq(looped.size(), 80)
	# The first sample of the loop is the one that followed the last.
	assert_almost_eq(looped[0], ramp[80], 0.0001)


func test_a_stream_holds_sixteen_bit_samples_and_loops_when_asked() -> void:
	var samples := PackedFloat32Array([0.0, 0.5, -0.5, 1.0])
	var stream: AudioStreamWAV = Synth.to_stream(samples, true)
	assert_eq(stream.data.size(), 8)
	assert_eq(stream.data.decode_s16(2), 16384)
	assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD)
	assert_eq(stream.loop_end, 4)
	assert_eq(Synth.to_stream(samples, false).loop_mode, AudioStreamWAV.LOOP_DISABLED)


# --- the director ------------------------------------------------------------

func test_the_first_look_at_a_world_is_silent() -> void:
	var world: World = _arena()
	world.ground.append(GroundItem.of_gold(10, Vector2i(3, 3), 0))
	assert_eq(SoundDirector.new().observe(world).size(), 0,
		"what is already on the floor did not just happen")


func test_a_kill_is_one_death_sound_however_many_events_it_flags() -> void:
	var world: World = _arena()
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(1)
	monster.aggro_radius = 0.0
	assert_true(world.request_attack(monster))
	var deaths: int = 0
	for _i: int in range(World.TICK_RATE):
		world.step()
		deaths += _ids(director.observe(world)).count(&"monster_death")
	assert_false(monster.is_alive(), "the monster should have died")
	assert_eq(deaths, 1)


func test_a_swing_on_a_monster_is_a_hit_and_on_the_player_is_hurt() -> void:
	var swing := DamageResult.new()
	swing.type = Damage.Type.FIRE
	var events: Array[CombatEvent] = [
		CombatEvent.new(Vector2.ZERO, swing, false, false, 1),
		CombatEvent.new(Vector2.ZERO, DamageResult.new(), false, true, 1),
		CombatEvent.new(Vector2.ZERO, swing, false, false, 1, CombatEvent.Kind.RIDER),
		CombatEvent.new(Vector2.ZERO, swing, false, false, 1, CombatEvent.Kind.STATUS),
	]
	var ids: Array[StringName] = _ids(SoundDirector.new().cues_for_events(events))
	assert_eq(ids, [&"hit_fire", &"monster_hurt", &"hurt", &"rider_fire"] as Array[StringName],
		"a burn ticking on a monster is shown, not heard")


func test_a_critical_adds_its_own_sound() -> void:
	var swing := DamageResult.new()
	swing.was_critical = true
	var events: Array[CombatEvent] = [CombatEvent.new(Vector2.ZERO, swing, false, false, 1)]
	assert_has(_ids(SoundDirector.new().cues_for_events(events)), &"crit")


func test_drops_and_pickups_are_heard_and_rarity_is_audible() -> void:
	var world: World = _arena()
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	var gold := GroundItem.of_gold(10, Vector2i(3, 3), 0)
	world.ground.append(gold)
	world.tick += 1
	assert_eq(_ids(director.observe(world)), [&"drop_gold"] as Array[StringName])
	world.ground.clear()
	world.picked_up.append(gold)
	world.tick += 1
	assert_eq(_ids(director.observe(world)), [&"pickup_gold"] as Array[StringName],
		"picking it up is not a second drop, and leaving the floor is not a sound")


func test_a_monster_noticing_the_player_growls_once() -> void:
	var world: World = _arena()
	var director := SoundDirector.new()
	var monster: Monster = world.monsters[0]
	monster.state = Monster.State.IDLE
	var _first: Array[SoundCue] = director.observe(world)
	monster.state = Monster.State.APPROACH
	world.tick += 1
	assert_eq(_ids(director.observe(world)), [&"aggro"] as Array[StringName])
	monster.state = Monster.State.ATTACK
	world.tick += 1
	assert_eq(director.observe(world).size(), 0, "already awake")


func test_a_wind_up_and_its_release_are_both_heard() -> void:
	var world: World = _arena()
	var director := SoundDirector.new()
	var monster: Monster = world.monsters[0]
	monster.state = Monster.State.ATTACK
	var _first: Array[SoundCue] = director.observe(world)
	monster.telegraph_ticks = 30
	world.tick += 1
	assert_eq(_ids(director.observe(world)), [&"telegraph"] as Array[StringName])
	monster.telegraph_ticks = 0
	world.tick += 1
	assert_eq(_ids(director.observe(world)), [&"special"] as Array[StringName])


func test_a_new_floor_is_one_sound_and_not_a_shower_of_drops() -> void:
	var world: World = World.create_game(1337)
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	assert_true(world.descend())
	world.step()
	assert_eq(_ids(director.observe(world)), [&"descend"] as Array[StringName],
		"vault gold and the new floor's monsters are not news")
	assert_true(world.return_to_town())
	world.step()
	assert_eq(_ids(director.observe(world)), [&"town"] as Array[StringName])


func test_the_same_sound_plays_once_a_tick_and_respects_its_interval() -> void:
	var bank: SoundBank = _bank()
	var director := SoundDirector.new(bank)
	var interval: int = bank.interval_of(&"hurt")
	assert_gt(interval, 1, "hurt should have an interval for this test to mean anything")
	assert_true(director.admit(&"hurt", 100))
	assert_false(director.admit(&"hurt", 100), "twice in one tick")
	assert_false(director.admit(&"hurt", 100 + interval - 1), "inside its interval")
	assert_true(director.admit(&"hurt", 100 + interval))


func test_one_tick_starts_at_most_a_handful_of_sounds() -> void:
	var director := SoundDirector.new()
	var admitted: int = 0
	for cue_id: StringName in ALL_CUES:
		if director.admit(cue_id, 7):
			admitted += 1
	assert_eq(admitted, SoundDirector.MAX_CUES_PER_TICK)
	assert_true(director.admit(&"hurt", 8), "the cap is per tick")


# --- why main.gd forwards a skill's events -----------------------------------

## A skill is cast from input, between ticks. Its hits go into `World.events`,
## and the next `step()` clears that list before anything reads it -- so a view
## that only drains events after stepping never sees a skill land. That was
## true of the floating numbers before Phase 8, and is why main.gd now hands
## the cast's own events to the views straight away.
func test_a_skills_hits_are_gone_after_the_next_step() -> void:
	var world: World = _arena()
	var monster: Monster = world.monsters[0]
	monster.stats = Stats.new(100000)
	monster.aggro_radius = 0.0
	var skill: Skill = null
	for candidate: Skill in ClassTables.table().skills_for(&"squire"):
		if candidate.is_active():
			skill = candidate
			break
	assert_not_null(skill)
	if world.player.skills.rank_of(skill.id) == 0:
		world.player.skills.grant(skill)
	var slot: int = -1
	for index: int in range(Hero.HOTBAR_SLOTS):
		if world.player.hotbar_skill(index) == skill:
			slot = index
	assert_ne(slot, -1, "granting the skill should put it on the bar")
	assert_true(world.player.select_slot(slot))
	var before: int = world.events.size()
	assert_true(world.use_skill(monster), "the cast was refused")
	assert_gt(world.events.size(), before, "the cast should have recorded its hit")
	world.step()
	for event: CombatEvent in world.events:
		assert_ne(event.tick, world.tick - 1, "a hit from the cast survived the step")


# --- volume ------------------------------------------------------------------

func test_the_volume_steps_down_to_off_and_wraps_to_full() -> void:
	var seen: Array[float] = []
	var level: float = 1.0
	for _i: int in range(AudioView.VOLUME_STEPS.size()):
		level = AudioView.next_volume_step(level)
		seen.append(level)
	assert_eq(seen, [0.75, 0.5, 0.25, 0.0, 1.0] as Array[float])


func test_the_sound_row_changes_the_master_volume() -> void:
	var before: float = AudioView.master_volume()
	var panel := OptionsPanel.new()
	panel.settings_path = ""
	add_child_autofree(panel)
	assert_true(panel.activate_row(OptionsPanel.Row.SOUND))
	assert_almost_eq(AudioView.master_volume(), AudioView.next_volume_step(before), 0.01)
	# Muting is a mute, not -80 dB: silent means silent.
	AudioView.set_master_volume(0.0)
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Master")))
	assert_eq(AudioView.master_volume(), 0.0)
	AudioView.set_master_volume(before)


# --- the filter sweep ---------------------------------------------------------

## Brightness of a stretch of samples: how much it changes from one sample to
## the next, relative to how loud it is. High frequencies change fast.
func _brightness(samples: PackedFloat32Array, from: int, to: int) -> float:
	var change: float = 0.0
	var level: float = 0.0
	for i: int in range(from + 1, to):
		change += absf(samples[i] - samples[i - 1])
		level += absf(samples[i])
	return change / maxf(level, 0.0001)


func _start_and_end_brightness(lowpass_end: float) -> Vector2:
	var voice := SoundVoice.new()
	voice.wave = SoundVoice.Wave.NOISE
	voice.duration = 0.5
	voice.decay_power = 0.0
	voice.lowpass_hz = 8000.0
	voice.lowpass_end_hz = lowpass_end
	var patch := SoundPatch.new()
	patch.id = &"sweep_probe"
	patch.voices = [voice] as Array[SoundVoice]
	var samples: PackedFloat32Array = Synth.render(patch)
	var quarter: int = int(float(samples.size()) / 4.0)
	return Vector2(_brightness(samples, 0, quarter),
		_brightness(samples, samples.size() - quarter, samples.size()))


## The sweep is what makes a hit a hit and not a snare drum, so it has to
## actually happen. Judged against a control rather than a fixed ratio: the
## brightness measure saturates at both ends, so what it can say reliably is
## that the held filter stays put and the falling one does not.
func test_a_falling_lowpass_makes_the_end_duller_than_the_start() -> void:
	var held: Vector2 = _start_and_end_brightness(0.0)
	var swept: Vector2 = _start_and_end_brightness(150.0)
	assert_gt(held.y, held.x * 0.8, "with the filter held, the end should be as bright as the start")
	assert_lt(swept.y, swept.x * 0.6,
		"start %.3f vs end %.3f: the filter did not sweep" % [swept.x, swept.y])


func test_every_hit_sweeps_its_filter() -> void:
	var bank: SoundBank = _bank()
	var hits: Array[StringName] = SoundDirector.HIT_CUES.duplicate()
	hits.append(SoundDirector.PUNCH_CUE)
	for cue_id: StringName in hits:
		var sweeps: bool = false
		for voice: SoundVoice in bank.find(cue_id).voices:
			if voice.lowpass_end_hz > 0.0 and voice.lowpass_end_hz < voice.lowpass_hz:
				sweeps = true
		assert_true(sweeps, "%s has no falling filter, so it will sound like a snare" % cue_id)


# --- blade or fist -----------------------------------------------------------

func _physical_swing() -> Array[CombatEvent]:
	return [CombatEvent.new(Vector2.ZERO, DamageResult.new(), false, false, 1)] as Array[CombatEvent]


func test_an_armed_swing_clanks_and_an_empty_hand_punches() -> void:
	var director := SoundDirector.new()
	assert_eq(_ids(director.cues_for_events(_physical_swing())), [&"hit_physical", &"monster_hurt"] as Array[StringName])
	director.set_armed(false)
	assert_eq(_ids(director.cues_for_events(_physical_swing())), [&"hit_punch", &"monster_hurt"] as Array[StringName])


func test_an_unarmed_elemental_hit_is_still_elemental() -> void:
	var director := SoundDirector.new()
	director.set_armed(false)
	var fire := DamageResult.new()
	fire.type = Damage.Type.FIRE
	var events: Array[CombatEvent] = [CombatEvent.new(Vector2.ZERO, fire, false, false, 1)]
	assert_eq(_ids(director.cues_for_events(events)), [&"hit_fire", &"monster_hurt"] as Array[StringName])


func test_the_director_reads_the_weapon_off_the_hero() -> void:
	var world: World = _arena()
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	var weapon: Item = world.player.equipment.main_hand_weapon()
	assert_not_null(weapon, "the arena hero should start armed")
	world.events = _physical_swing()
	world.tick += 1
	assert_has(_ids(director.observe(world)), &"hit_physical")
	var _off: Item = world.player.equipment.unequip(Equipment.Position.MAIN_HAND)
	world.events = _physical_swing()
	world.tick += 10
	assert_has(_ids(director.observe(world)), &"hit_punch")


# --- footsteps ---------------------------------------------------------------

func _walk_and_count(world: World, director: SoundDirector, ticks: int) -> int:
	var steps: int = 0
	for _i: int in range(ticks):
		world.step()
		steps += _ids(director.observe(world)).count(SoundDirector.FOOTSTEP_CUE)
	return steps


func test_footsteps_follow_the_distance_walked() -> void:
	var grid := TileGrid.new(30, 30, TileGrid.Cell.FLOOR)
	var world := World.new(99, grid, Vector2i(2, 2))
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	var start: Vector2 = world.player.pos
	assert_true(world.request_move(Vector2i(22, 2)))
	var steps: int = _walk_and_count(world, director, World.TICK_RATE * 6)
	var walked: float = world.player.pos.distance_to(start)
	assert_gt(walked, 15.0, "setup failed: the player did not walk")
	# A footfall per FOOTSTEP_TILES, give or take the one in progress.
	var expected: int = floori(walked / SoundDirector.FOOTSTEP_TILES)
	assert_almost_eq(steps, expected, 1, "%d steps over %.1f tiles" % [steps, walked])


func test_standing_still_makes_no_footsteps() -> void:
	var grid := TileGrid.new(10, 10, TileGrid.Cell.FLOOR)
	var world := World.new(99, grid, Vector2i(5, 5))
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	assert_eq(_walk_and_count(world, director, World.TICK_RATE * 2), 0)


func test_a_teleport_is_not_a_footstep() -> void:
	var grid := TileGrid.new(30, 30, TileGrid.Cell.FLOOR)
	var world := World.new(99, grid, Vector2i(2, 2))
	var director := SoundDirector.new()
	var _first: Array[SoundCue] = director.observe(world)
	world.player.previous_pos = world.player.pos
	world.player.pos = Vector2(20, 20)
	assert_false(_ids(director.observe(world)).has(SoundDirector.FOOTSTEP_CUE))


# --- the interface -----------------------------------------------------------

func test_every_bag_gesture_has_a_sound_and_a_cancel_is_silent() -> void:
	assert_eq(InventoryPanel.cue_for(ItemDrag.Result.EQUIPPED), &"equip")
	assert_eq(InventoryPanel.cue_for(ItemDrag.Result.UNEQUIPPED), &"equip")
	assert_eq(InventoryPanel.cue_for(ItemDrag.Result.SOCKETED), &"equip")
	assert_eq(InventoryPanel.cue_for(ItemDrag.Result.MOVED), &"item_place")
	assert_eq(InventoryPanel.cue_for(ItemDrag.Result.REFUSED), &"refuse")
	assert_eq(InventoryPanel.cue_for(ItemDrag.Result.NOTHING), &"",
		"putting an item back where it was is not an event")


# --- recorded music (resources/audio/music/) --------------------------------------

## Every floor kind's bed has the owner's recorded pick (2026-11-12): the town
## (also the main menu), room-and-corridor floors and caverns. A missing file
## falls back to the synthesized pad silently, so pin that each is there and loops.
func test_every_floor_bed_has_a_recorded_loop() -> void:
	for bed: StringName in [&"ambience_town", &"ambience_rooms", &"ambience_cavern", &"ambience_forest",
			&"ambience_desert", &"ambience_castle", &"ambience_mountain"]:
		var music: AudioStream = AudioView.music_for(bed)
		assert_not_null(music, "resources/audio/music/%s.ogg is missing or not imported" % bed)
		var ogg: AudioStreamOggVorbis = music as AudioStreamOggVorbis
		assert_not_null(ogg, "%s is Ogg Vorbis" % bed)
		if ogg != null:
			assert_true(ogg.loop, "%s must loop" % bed)
			assert_gt(ogg.get_length(), 30.0, "%s: a loop shorter than this repeats audibly" % bed)


func test_the_bed_names_match_the_floor_kinds() -> void:
	# AudioView picks "ambience_<kind_name>"; a renamed kind would orphan its music.
	var names: Array[String] = []
	for kind: int in [Level.Kind.TOWN, Level.Kind.ROOMS, Level.Kind.CAVERN, Level.Kind.FOREST, Level.Kind.DESERT,
			Level.Kind.CASTLE, Level.Kind.MOUNTAIN]:
		var level := Level.new(TileGrid.new(4, 4, TileGrid.Cell.FLOOR), 1)
		level.kind = kind as Level.Kind
		names.append(String(AudioView.bed_for(level)))
	assert_eq(names, ["ambience_town", "ambience_rooms", "ambience_cavern", "ambience_forest",
		"ambience_desert", "ambience_castle", "ambience_mountain"] as Array[String], "every floor kind plays its own music")


func test_a_bed_with_no_recording_keeps_its_pad() -> void:
	assert_null(AudioView.music_for(&""))
	assert_null(AudioView.music_for(&"ambience_no_such_floor"))


# --- combat channel and hit styles (2026-12-01) -------------------------------

func test_the_fighting_plays_on_the_combat_bus_and_the_music_does_not() -> void:
	var bank: SoundBank = _bank()
	for cue_id: StringName in [&"hit_physical", &"hit_punch", &"rider_fire", &"hurt", &"monster_death", &"crit"]:
		assert_eq(bank.find(cue_id).bus, &"Combat", "%s should be on the Combat bus" % cue_id)
	assert_eq(bank.find(&"footstep").bus, &"Sfx", "footsteps are not combat")


func test_every_hit_has_a_light_twin() -> void:
	var bank: SoundBank = _bank()
	var cues: Array[StringName] = [&"hit_punch"]
	cues.append_array(SoundDirector.HIT_CUES)
	cues.append_array(SoundDirector.RIDER_CUES)
	for cue_id: StringName in cues:
		assert_eq(AudioView.variant_id(cue_id, &"light", bank), StringName(String(cue_id) + "_light"),
			"%s has no light version" % cue_id)
		assert_eq(AudioView.variant_id(cue_id, &"heavy", bank), cue_id)
	assert_eq(AudioView.variant_id(&"footstep", &"light", bank), &"footstep", "no twin: plays itself")


# --- the Squire's cartoon voices (2026-12-04) ---------------------------------

func test_the_squire_hears_cartoon_hurts_and_defeats() -> void:
	var bank: SoundBank = _bank()
	for cue_id: StringName in [&"hurt", &"player_death", &"monster_hurt", &"monster_death", &"boss_death"]:
		var twin: StringName = StringName(String(cue_id) + "_kid")
		assert_eq(AudioView.kid_id(cue_id, true, bank), twin, "%s has no kid version" % cue_id)
		assert_eq(AudioView.kid_id(cue_id, false, bank), cue_id, "others hear the usual %s" % cue_id)
		assert_eq(bank.find(twin).bus, &"Combat", "%s should play on the Combat bus" % twin)
	assert_eq(AudioView.kid_id(&"footstep", true, bank), &"footstep", "no twin: plays itself")
