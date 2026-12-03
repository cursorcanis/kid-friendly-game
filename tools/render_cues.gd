extends SceneTree
## Writes chosen sound-bank cues to WAV files for listening outside the game
## (2026-11-25).
##
##   godot --headless --path . --script res://tools/render_cues.gd -- <out dir> <cue id> ...

func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out: String = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var bank: SoundBank = SoundBank.load_default()
	for i: int in range(1, args.size()):
		for patch: SoundPatch in bank.patches:
			if patch.id == StringName(args[i]):
				var stream: AudioStreamWAV = Synth.to_stream(Synth.render(patch), false)
				var _err: Error = stream.save_to_wav(out.path_join(args[i] + ".wav"))
				print("wrote ", args[i])
	quit()
