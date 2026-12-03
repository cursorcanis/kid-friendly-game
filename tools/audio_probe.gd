extends SceneTree
## Is the music actually sounding? Opens the menu, then the game on a scratch
## world, in a real window with the real audio driver, and prints what the bed
## player is doing in each. The owner reported hearing no music (2026-11-15).
##
##   godot --path . --script res://tools/audio_probe.gd

var _frames: int = 0
var _stage: int = 0


func _initialize() -> void:
	var _err: Error = change_scene_to_file("res://scenes/main_menu.tscn")


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 420 or _frames == 900:
		_report("menu" if _stage == 0 else "game")
		if _stage == 0:
			_stage = 1
			GameStart.request(World.create_game(2, &"warden"), true)
			var _err: Error = change_scene_to_file("res://scenes/main.tscn")
		else:
			return true
	return false


func _report(where: String) -> void:
	print("== %s  driver=%s  mix=%d Hz  device=%s" % [where, AudioServer.get_driver_name(),
		int(AudioServer.get_mix_rate()), AudioServer.output_device])
	for i: int in range(AudioServer.bus_count):
		print("  bus %s  %.1f dB  mute=%s  peak L %.1f dB" % [AudioServer.get_bus_name(i),
			AudioServer.get_bus_volume_db(i), AudioServer.is_bus_mute(i),
			AudioServer.get_bus_peak_volume_left_db(i, 0)])
	for node: Node in root.find_children("*", "AudioStreamPlayer", true, false):
		var player: AudioStreamPlayer = node as AudioStreamPlayer
		if player.bus == &"Ambience":
			print("  bed: playing=%s stream=%s at %.2fs  %.1f dB  under %s" % [player.playing,
				player.stream.resource_path if player.stream != null else "none",
				player.get_playback_position(), player.volume_db, player.get_parent().get_path()])
