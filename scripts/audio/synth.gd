class_name Synth
extends RefCounted
## Renders a `SoundPatch` into samples, and samples into a playable stream.
##
## Pure arithmetic over arrays, so it runs in a headless test: a test can render
## a patch and assert it is the right length, never clips, starts and ends at
## silence, and loops without a step. None of that can be heard in CI, and all of
## it is how a generated sound goes wrong.
##
## Mono at 22.05 kHz. Every sound here is a short synthetic effect with nothing
## worth keeping above 11 kHz, and half the rate is half the startup render.

const SAMPLE_RATE: int = 22050

## Peak the summed voices are clamped to. Clamping rather than normalising, so a
## patch that was voiced quiet stays quiet.
const CEILING: float = 0.95

## How much of a looped bed's tail is folded back over its head.
const LOOP_CROSSFADE: float = 0.25


## Samples in [-1, 1] for `patch`. Noise is seeded from the patch's id, so the
## same patch always renders the same samples.
static func render(patch: SoundPatch) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var count: int = ceili(patch.length() * float(SAMPLE_RATE))
	if count <= 0:
		return out
	out.resize(count)
	out.fill(0.0)
	var noise := Rng.new(seed_for(patch.id))
	for voice: SoundVoice in patch.voices:
		if voice != null:
			_add_voice(out, voice, noise)
	for i: int in range(count):
		out[i] = clampf(out[i], -CEILING, CEILING)
	if patch.loop:
		out = make_seamless(out, ceili(LOOP_CROSSFADE * float(SAMPLE_RATE)))
	return out


static func _add_voice(out: PackedFloat32Array, voice: SoundVoice, noise: Rng) -> void:
	var rate: float = float(SAMPLE_RATE)
	var first: int = floori(voice.delay * rate)
	var length: int = mini(ceili(voice.duration * rate), out.size() - first)
	if length <= 0:
		return
	# Everything per-sample is hoisted out of the loop or stepped incrementally.
	# GDScript charges for every call on a hot path (CLAUDE.md), and the first
	# version of this loop -- an exp() for the pitch and a property read per
	# field per sample -- took nearly four seconds to render the bank.
	var attack_samples: float = maxf(1.0, voice.attack * rate)
	var inv_length: float = 1.0 / float(length)
	var freq: float = maxf(voice.freq_start, 1.0)
	# An exponential sweep is a constant ratio per sample.
	var sweep: float = pow(maxf(voice.freq_end, 1.0) / freq, inv_length)
	# The cutoff is swept like the pitch, by a constant ratio per sample, and the
	# one-pole coefficient is the cheap w / (1 + w) form rather than an exp()
	# per sample. Close enough for a filter nobody is tuning by ear to 1 Hz.
	var filtering: bool = voice.lowpass_hz > 0.0
	var cutoff: float = maxf(voice.lowpass_hz, 1.0)
	var cutoff_end: float = voice.lowpass_end_hz if voice.lowpass_end_hz > 0.0 else cutoff
	var cutoff_sweep: float = pow(cutoff_end / cutoff, inv_length)
	var omega_scale: float = TAU / rate
	var wave: SoundVoice.Wave = voice.wave
	var mix: float = voice.noise_mix if wave != SoundVoice.Wave.NOISE else 0.0
	var decay: float = voice.decay_power
	var gain: float = voice.gain
	var vibrato: bool = voice.vibrato_semitones != 0.0
	var vibrato_step: float = TAU * voice.vibrato_hz / rate
	var vibrato_depth: float = voice.vibrato_semitones / 12.0
	var inv_rate: float = 1.0 / rate
	var phase: float = 0.0
	var filtered: float = 0.0

	for i: int in range(length):
		var step: float = freq
		if vibrato:
			step *= pow(2.0, vibrato_depth * sin(vibrato_step * float(i)))
		phase += step * inv_rate
		phase -= floorf(phase)
		freq *= sweep

		var sample: float
		match wave:
			SoundVoice.Wave.SINE:
				sample = sin(TAU * phase)
			SoundVoice.Wave.SQUARE:
				sample = 1.0 if phase < 0.5 else -1.0
			SoundVoice.Wave.SAW:
				sample = phase * 2.0 - 1.0
			SoundVoice.Wave.TRIANGLE:
				sample = 1.0 - 4.0 * absf(phase - 0.5)
			_:
				sample = noise.next_float() * 2.0 - 1.0
		if mix > 0.0:
			sample += (noise.next_float() * 2.0 - 1.0 - sample) * mix
		if filtering:
			var w: float = cutoff * omega_scale
			filtered += w / (1.0 + w) * (sample - filtered)
			sample = filtered
			cutoff *= cutoff_sweep

		var envelope: float = gain
		if decay != 0.0:
			envelope *= pow(1.0 - float(i) * inv_length, decay)
		if float(i) < attack_samples:
			envelope *= float(i) / attack_samples
		out[first + i] += sample * envelope


## Folds the last `fade` samples over the first `fade` and drops them, so the
## end of the buffer runs straight into its start. Without it a looped bed
## clicks once per loop, which is the one artefact everybody hears.
static func make_seamless(samples: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var fade_len: int = mini(fade, int(float(samples.size()) / 2.0))
	if fade_len <= 0:
		return samples
	var body: int = samples.size() - fade_len
	var out: PackedFloat32Array = samples.slice(0, body)
	for i: int in range(fade_len):
		var w: float = float(i) / float(fade_len)
		out[i] = samples[i] * w + samples[body + i] * (1.0 - w)
	return out


## 16-bit PCM in a stream Godot can play. Loop points are the whole buffer.
static func to_stream(samples: PackedFloat32Array, looped: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		bytes.encode_s16(i * 2, clampi(roundi(samples[i] * 32767.0), -32768, 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	if looped:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = samples.size()
	return stream


## FNV-1a over the id. Not `String.hash()`, whose output is an engine detail;
## this way a patch renders the same samples on every machine and version.
static func seed_for(patch_id: StringName) -> int:
	var h: int = 2166136261
	for byte: int in String(patch_id).to_utf8_buffer():
		h = ((h ^ byte) * 16777619) & 0xFFFFFFFF
	return h
