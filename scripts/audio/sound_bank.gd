class_name SoundBank
extends Resource
## Every sound in the game, as one data file. See `SoundPatch`.

const DEFAULT_PATH: String = "res://resources/audio/sound_bank.tres"

@export var patches: Array[SoundPatch] = []


static func load_default() -> SoundBank:
	return load(DEFAULT_PATH) as SoundBank


func find(patch_id: StringName) -> SoundPatch:
	for patch: SoundPatch in patches:
		if patch != null and patch.id == patch_id:
			return patch
	return null


func has(patch_id: StringName) -> bool:
	return find(patch_id) != null


## How many ticks must separate two plays of `patch_id`. Unknown ids are 0, so
## a typo is heard as a missing sound rather than as a crash.
func interval_of(patch_id: StringName) -> int:
	var patch: SoundPatch = find(patch_id)
	return patch.min_interval_ticks if patch != null else 0
