class_name SoundVoice
extends Resource
## One oscillator in a sound: a waveform swept between two pitches under a
## percussive envelope. A `SoundPatch` layers a few of these.
##
## ARPG_SPEC.md section 1 forbids downloaded assets, so every sound in the game
## is built from these numbers at startup by `Synth`, the same way the
## placeholder art is built from polygons.

enum Wave {
	SINE,
	SQUARE,
	SAW,
	TRIANGLE,
	NOISE,
}

@export var wave: Wave = Wave.SINE

## Pitch at the start and end of the voice, in Hz. The sweep is exponential, so
## halving the pitch sounds like one even fall rather than a slide that lingers
## at the top. Ignored for pure noise except as the lowpass's tracking pitch.
@export var freq_start: float = 440.0
@export var freq_end: float = 440.0

## Seconds of silence before the voice starts, so one patch can be a short
## sequence (a two-note level-up chime) rather than a single blip.
@export var delay: float = 0.0
@export var duration: float = 0.2

## Seconds to rise from silence to full. Even a percussive sound needs a few
## milliseconds here, or the first sample is a step and the speaker clicks.
@export var attack: float = 0.004

## Shape of the fall from full to silence across the rest of the voice:
## the envelope is (1 - t)^decay_power. 1 is a straight fade, higher is a
## sharper pluck that dies early.
@export var decay_power: float = 2.0

## 0 is the pure waveform, 1 is pure noise. Hits want a little of both: the
## tone says what kind of hit it was, the noise says it was an impact.
@export_range(0.0, 1.0) var noise_mix: float = 0.0

## One-pole lowpass cutoff in Hz, 0 for none. Noise without a lowpass is hiss;
## with one at a few hundred Hz it is a thud.
@export var lowpass_hz: float = 0.0

## Where the lowpass ends up by the end of the voice, in Hz; 0 holds it at
## `lowpass_hz`. A filter falling from bright to dull over a few dozen
## milliseconds is the difference between an impact ("thwack") and a snare
## drum ("tss"): static lowpassed noise is exactly how a snare is synthesized.
@export var lowpass_end_hz: float = 0.0

## Pitch wobble, in Hz and in semitones. Zero for almost everything.
@export var vibrato_hz: float = 0.0
@export var vibrato_semitones: float = 0.0

## Linear amplitude, 0 to 1. Voices are summed, so a patch's voices should add
## up to no more than about 1 at their peaks.
@export var gain: float = 0.5


## When this voice falls silent, from the start of the patch.
func end_time() -> float:
	return delay + duration
