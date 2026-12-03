class_name SoundPatch
extends Resource
## One named sound: a few layered `SoundVoice`s and how the game may play them.
##
## The id is what `SoundDirector` emits and what `AudioView` looks up, so a cue
## is never a file path. Content data, per ARPG_SPEC.md section 3, so it lives in
## `resources/audio/sound_bank.tres` rather than in code.

@export var id: StringName = &""
@export var voices: Array[SoundVoice] = []

## Applied on the player, on top of each voice's gain. The place to balance one
## sound against another without re-voicing it.
@export var volume_db: float = 0.0

## Each play is pitched by a random factor in [1 - jitter, 1 + jitter]. A crowd
## of identical swings is the most artificial thing a game can sound like; a few
## percent of spread is enough to stop it.
@export var pitch_jitter: float = 0.0

## The fewest simulation ticks between two plays of this sound. Twelve monsters
## dying to one cleave are one death sound, not twelve stacked to clipping.
@export var min_interval_ticks: int = 0

## True for a sound that comes from somewhere on the floor and should pan and
## fade with distance. False for anything about the player themselves or the
## interface, which should be heard the same wherever the camera is.
@export var spatial: bool = true

## A looped bed rather than a one-shot: the floor's ambience. Rendered with its
## tail crossfaded into its head so the loop point does not click.
@export var loop: bool = false

## Which mixer bus it plays on. `AudioView` creates the buses.
@export var bus: StringName = &"Sfx"


## Length of the rendered sound in seconds.
func length() -> float:
	var longest: float = 0.0
	for voice: SoundVoice in voices:
		if voice != null:
			longest = maxf(longest, voice.end_time())
	return longest
