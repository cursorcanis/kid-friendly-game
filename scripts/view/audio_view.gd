class_name AudioView
extends Node2D
## Plays what `SoundDirector` asks for. The only node in the game that makes a
## sound.
##
## Owns the mixer buses, the rendered streams and a fixed pool of players. A
## pool rather than a node per sound, for the same reason entities are not
## nodes (ARPG_SPEC.md section 3): a fight starts dozens of sounds a second, and
## a player that is created, played and freed for each is churn for nothing.

## Buses below Master. Created here at runtime rather than in a bus layout file,
## so the game cannot be shipped with a layout that lacks one.
## Combat (2026-12-01) carries every hit, hurt cry and death, so the options
## menu can turn the fighting down apart from the music.
const BUSES: Array[StringName] = [&"Sfx", &"Ui", &"Ambience", &"Combat"]

## Positioned players for sounds from the floor, and flat ones for sounds about
## the player or the interface. More than this many at once is a mush anyway,
## and the director caps a tick at six.
const SPATIAL_VOICES: int = 16
const FLAT_VOICES: int = 6

## How far away a sound can still be heard, in pixels. About a screen and a
## half: a fight just off screen should be audible, the far side of the floor
## should not.
const HEARING_PX: float = 1100.0

## Pitch jitter is presentation, not simulation, so it has its own generator and
## never touches the World's.
var _jitter: Rng = Rng.new(0x5EED)

var _bank: SoundBank
var _director: SoundDirector
var _spatial: Array[AudioStreamPlayer2D] = []
var _flat: Array[AudioStreamPlayer] = []
var _next_spatial: int = 0
var _next_flat: int = 0
var _bed: AudioStreamPlayer
var _bed_id: StringName = &""
var _tick: int = 0

## Rendering the bank takes a couple of seconds of GDScript arithmetic -- most of
## it the ambience loops -- which would be a couple of seconds of frozen window.
## It runs on worker threads instead, one-shots first, and each batch is handed
## over when it finishes. Until then a cue for a sound not yet rendered is simply
## not heard.
##
## **Once per process, not once per scene.** The streams and the batches still
## rendering are static, so the main menu starts the render and the game picks
## up whatever is done, rather than throwing it away and paying for it again on
## Begin. The thread runs a method of its own `Batch` rather than of this node,
## for the same reason: a thread bound to a node would be left running a method
## of a freed object if the menu closed mid-render.
##
## **A `Thread` per batch, not `WorkerThreadPool`.** With the pool, a windowed
## run with the menu open intermittently (3 runs in 9) logged "Invalid Task ID"
## every frame from about 2.5 s in: the id was gone from the pool's table while
## the batch was still waiting on it, and nothing here had waited on it. The
## cause was not found. A thread the batch owns has no shared table to lose.
##
## A thread still running when the *engine* shuts down crashes it (exit
## 0xC0000005, measured with `--quit-after 400`), and nothing tells a node
## leaving the tree whether that is a scene change or the end of the process.
## So `_exit_tree` waits for the render either way. That costs a menu closed in
## its first couple of seconds the rest of the render -- which the game would
## otherwise have spent silent -- and the menu frees its AudioView before the
## render starts when it is skipping straight to the game.
##
## Each thread writes only into its own batch, which the main thread does not
## read until the thread has been joined.
class Batch:
	var thread: Thread = Thread.new()
	var patches: Array[SoundPatch] = []
	var streams: Dictionary[StringName, AudioStreamWAV] = {}

	## Runs on a worker thread. Touches nothing but this batch.
	func render() -> void:
		for patch: SoundPatch in patches:
			streams[patch.id] = Synth.to_stream(Synth.render(patch), patch.loop)

static var _streams: Dictionary[StringName, AudioStreamWAV] = {}
static var _pending: Array[Batch] = []
static var _render_started: bool = false


func _ready() -> void:
	ensure_buses()
	_bank = SoundBank.load_default()
	_director = SoundDirector.new(_bank)
	# Deferred, so a parent that frees this node in its own _ready -- the menu
	# when it is skipping to the game -- never starts a render it would then
	# have to wait out.
	_start_render.call_deferred()

	for _i: int in range(SPATIAL_VOICES):
		var voice := AudioStreamPlayer2D.new()
		voice.max_distance = HEARING_PX
		add_child(voice)
		_spatial.append(voice)
	for _i: int in range(FLAT_VOICES):
		var voice := AudioStreamPlayer.new()
		add_child(voice)
		_flat.append(voice)
	_bed = AudioStreamPlayer.new()
	_bed.bus = &"Ambience"
	add_child(_bed)


func _start_render() -> void:
	if _render_started:
		return
	_render_started = true
	var one_shots: Array[SoundPatch] = []
	var beds: Array[SoundPatch] = []
	for patch: SoundPatch in _bank.patches:
		(beds if patch.loop else one_shots).append(patch)
	_render_later(one_shots)
	_render_later(beds)


static func _render_later(patches: Array[SoundPatch]) -> void:
	var batch := Batch.new()
	batch.patches = patches
	var _err: Error = batch.thread.start(batch.render, Thread.PRIORITY_LOW)
	_pending.append(batch)


func _process(_delta: float) -> void:
	if _pending.is_empty():
		return
	var index: int = 0
	var arrived: bool = false
	while index < _pending.size():
		var batch: Batch = _pending[index]
		if batch.thread.is_alive():
			index += 1
			continue
		# Already joined if the previous scene's AudioView waited it out.
		if batch.thread.is_started():
			batch.thread.wait_to_finish()
		_streams.merge(batch.streams, true)
		_pending.remove_at(index)
		arrived = true
	if arrived and not _bed.playing:
		# The bed may have been asked for before it existed.
		var wanted: StringName = _bed_id
		_bed_id = &""
		play_bed(wanted)


## Every player is also stopped and emptied. A sound still playing at quit is
## held by the audio server past the node's death, and Godot reports it as two
## leaked instances (the stream and its playback) -- intermittently, since it
## depends on whether anything happened to be sounding at the moment of exit.
func _exit_tree() -> void:
	# Joined here but left pending: the next AudioView's _process merges it.
	for batch: Batch in _pending:
		if batch.thread.is_started():
			batch.thread.wait_to_finish()
	for voice: AudioStreamPlayer2D in _spatial:
		voice.stop()
		voice.stream = null
	for voice: AudioStreamPlayer in _flat:
		voice.stop()
		voice.stream = null
	if _bed != null:
		_bed.stop()
		_bed.stream = null


## Call once per tick, after `World.step()`.
func listen(world: World) -> void:
	_tick = world.tick
	kid_voices = KidSkins.applies(world.class_id)
	_set_bed(world)
	for cue: SoundCue in _director.observe(world):
		_play(cue)


## A skill's hits, which `World.step()` would otherwise wipe unheard. See
## `SoundDirector.cues_for_events`.
func hear_events(events: Array[CombatEvent]) -> void:
	for cue: SoundCue in _director.cues_for_events(events):
		if _director.admit(cue.id, _tick):
			_play(cue)


## A sound raised by the interface or by an order rather than by the world.
func play_cue(cue_id: StringName) -> void:
	if _director.admit(cue_id, _tick):
		_play(SoundCue.new(cue_id))


func _play(request: SoundCue) -> void:
	var patch: SoundPatch = _bank.find(kid_id(variant_id(request.id, hit_style, _bank), kid_voices, _bank))
	if patch == null or not _streams.has(patch.id):
		return
	var pitch: float = 1.0 + _jitter.next_range_f(-patch.pitch_jitter, patch.pitch_jitter) \
		if patch.pitch_jitter > 0.0 else 1.0
	if patch.spatial:
		var voice: AudioStreamPlayer2D = _spatial[_next_spatial]
		_next_spatial = (_next_spatial + 1) % _spatial.size()
		voice.position = Iso.tile_to_world_f(request.at)
		voice.stream = _streams[patch.id]
		voice.bus = patch.bus
		voice.volume_db = patch.volume_db
		voice.pitch_scale = pitch
		voice.play()
	else:
		# Same five lines as above: the two player types share these properties
		# but no base class that declares them.
		var voice: AudioStreamPlayer = _flat[_next_flat]
		_next_flat = (_next_flat + 1) % _flat.size()
		voice.stream = _streams[patch.id]
		voice.bus = patch.bus
		voice.volume_db = patch.volume_db
		voice.pitch_scale = pitch
		voice.play()


## The floor's ambient bed, changed only when the kind of floor changes so that
## walking down a run of room-and-corridor floors does not restart it each time.
func _set_bed(world: World) -> void:
	var wanted: StringName = &""
	if world.level != null:
		wanted = bed_for(world.level)
	play_bed(wanted)


## The bed a floor plays: `ambience_<kind>`. Outdoor floors (2026-11-14) have
## no music of their own yet, so until `ambience_forest` / `ambience_desert`
## exist they borrow the town theme, the one outdoor piece there is, rather
## than falling silent: a bed id with neither a recording nor a patch plays
## nothing.
static func bed_for(level: Level) -> StringName:
	var own: StringName = StringName("ambience_%s" % level.kind_name())
	if level.is_outdoors() and AudioView.music_for(own) == null:
		return &"ambience_town"
	# A castle without its recording borrows the dungeon's rather than falling
	# silent. Castle and mountain got their own themes on 2026-11-26 (owner's
	# picks 3001 and 3002), so these fallbacks only matter if a file goes missing.
	if level.kind == Level.Kind.CASTLE and AudioView.music_for(own) == null:
		return &"ambience_rooms"
	return own


## Recorded music that stands in for a synthesized bed of the same id:
## `resources/audio/music/<bed id>.ogg`, a seamless loop made by
## `tools/music_loop.py` from an ACE-Step piece (`tools/comfy_music.py`). The
## owner asked for a real soundtrack for the start of the game (2026-11-12); a
## bed with no file here keeps its synthesized pad.
const MUSIC_DIR: String = "res://resources/audio/music/"

## Recorded music sits a little under the hits and footsteps. It was -9 dB
## until the owner reported hearing no music at all (2026-11-15): the loops
## average -17 dB, so at -9 they played at a mean of -26 dB, which laptop
## speakers all but lose. `tools/audio_probe.gd` showed the bed playing the
## whole time -- it was level, not a fault.
const MUSIC_DB: float = -3.0


## The recorded loop for a bed id, or null when there is none.
static func music_for(bed: StringName) -> AudioStream:
	if bed == &"":
		return null
	var path: String = MUSIC_DIR + String(bed) + ".ogg"
	if not ResourceLoader.exists(path):
		return null
	var stream: AudioStreamOggVorbis = load(path) as AudioStreamOggVorbis
	if stream != null:
		stream.loop = true
	return stream


## Starts a looping bed by id, or stops it for `&""`. A no-op when that bed is
## already the one chosen. Public for the main menu, which has no World to read
## a floor kind from.
func play_bed(wanted: StringName) -> void:
	if wanted == _bed_id:
		return
	_bed_id = wanted
	_bed.stop()
	var music: AudioStream = AudioView.music_for(wanted)
	if music != null:
		_bed.stream = music
		_bed.volume_db = MUSIC_DB
		_bed.play()
	elif _streams.has(wanted):
		var patch: SoundPatch = _bank.find(wanted)
		_bed.stream = _streams[wanted]
		_bed.volume_db = patch.volume_db
		_bed.play()


static func ensure_buses() -> void:
	for bus_name: StringName in BUSES:
		if AudioServer.get_bus_index(bus_name) != -1:
			continue
		AudioServer.add_bus()
		var index: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, &"Master")


# --- volume, for the options panel -------------------------------------------

## Which hits play: the heavy sword hits, or the lighter ones they replaced
## (`<id>_light` in the bank). Set from Settings.
const HIT_STYLES: Array[StringName] = [&"heavy", &"light"]
static var hit_style: StringName = &"heavy"


## The bank id to play for `cue_id` in `style`: its `_light` twin when the light
## hits are chosen and the bank has one, otherwise the cue itself.
static func variant_id(cue_id: StringName, style: StringName, bank: SoundBank) -> StringName:
	if style == &"light":
		var light: StringName = StringName(String(cue_id) + "_light")
		if bank != null and bank.has(light):
			return light
	return cue_id


## True while the Squire is played: hurt cries and defeats play their silly
## cartoon `<id>_kid` twins (owner, 2026-12-04: "make the sounds more
## child-like or silly cartoon defeat noise").
static var kid_voices: bool = false


## `cue_id`'s `_kid` twin when `kid` is on and the bank has one.
static func kid_id(cue_id: StringName, kid: bool, bank: SoundBank) -> StringName:
	if kid:
		var twin: StringName = StringName(String(cue_id) + "_kid")
		if bank != null and bank.has(twin):
			return twin
	return cue_id


## Steps for the music and combat buses, which may also go above where they
## started (owner: "louder ambient sound or louder ... hit sounds").
const LOUD_VOLUME_STEPS: Array[float] = [1.5, 1.25, 1.0, 0.75, 0.5, 0.25, 0.0]


static func bus_volume(bus: StringName) -> float:
	var index: int = AudioServer.get_bus_index(bus)
	if index == -1 or AudioServer.is_bus_mute(index):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(index))


static func set_bus_volume(bus: StringName, linear: float) -> void:
	ensure_buses()
	var index: int = AudioServer.get_bus_index(bus)
	AudioServer.set_bus_mute(index, linear <= 0.0)
	if linear > 0.0:
		AudioServer.set_bus_volume_db(index, linear_to_db(linear))


## The next step down in `steps`, wrapping from silent back to the loudest.
static func next_step(current: float, steps: Array[float]) -> float:
	for step: float in steps:
		if step < current - 0.01:
			return step
	return steps[0]


## The steps the options panel cycles through, as linear volume.
const VOLUME_STEPS: Array[float] = [1.0, 0.75, 0.5, 0.25, 0.0]


static func master_volume() -> float:
	var index: int = AudioServer.get_bus_index(&"Master")
	if AudioServer.is_bus_mute(index):
		return 0.0
	return db_to_linear(AudioServer.get_bus_volume_db(index))


static func set_master_volume(linear: float) -> void:
	var index: int = AudioServer.get_bus_index(&"Master")
	AudioServer.set_bus_mute(index, linear <= 0.0)
	if linear > 0.0:
		AudioServer.set_bus_volume_db(index, linear_to_db(linear))


## The next step down from the current volume, wrapping from silent to full.
static func next_volume_step(current: float) -> float:
	for step: float in VOLUME_STEPS:
		if step < current - 0.01:
			return step
	return VOLUME_STEPS[0]
