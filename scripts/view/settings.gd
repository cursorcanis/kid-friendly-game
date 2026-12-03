class_name Settings
extends RefCounted
## The player's preferences: fullscreen, V-Sync and volume, kept in
## `user://settings.cfg` so they survive a restart.
##
## Separate from the save game on purpose. A save is a character -- deleting it
## to start over must not also reset the volume -- and a preference is not
## simulation state, so nothing under `scripts/sim/` should carry it.
##
## The value half (`to_config`, `from_config`, `load_from`, `save_to`) touches no
## engine singleton and is tested headlessly. `apply()` and `capture()` are the
## only places that talk to `DisplayServer` and `AudioServer`.

const PATH: String = "user://settings.cfg"
const SECTION: String = "settings"

var fullscreen: bool = false
var vsync: bool = true
## Linear, 0..1. Kept on one of `AudioView.VOLUME_STEPS` by the options panel,
## but any value in range loads.
var volume: float = 1.0
## Per-bus volumes, linear (2026-12-01): music (the Ambience bus), the fighting
## (Combat) and every other sound effect (Sfx). Music and combat go to 1.5.
var music_volume: float = 1.0
var combat_volume: float = 1.0
var effects_volume: float = 1.0
## `AudioView.HIT_STYLES`: the heavy hits or the lighter ones they replaced.
var hit_style: StringName = &"heavy"

## Applied once per process. Both the main menu and the game call
## `apply_saved_once()`, so whichever scene a launch reaches first wins and the
## second is a no-op -- re-applying would undo a `--novsync` the game set after.
static var _applied: bool = false


func to_config() -> ConfigFile:
	var config := ConfigFile.new()
	config.set_value(SECTION, "fullscreen", fullscreen)
	config.set_value(SECTION, "vsync", vsync)
	config.set_value(SECTION, "volume", volume)
	config.set_value(SECTION, "music_volume", music_volume)
	config.set_value(SECTION, "combat_volume", combat_volume)
	config.set_value(SECTION, "effects_volume", effects_volume)
	config.set_value(SECTION, "hit_style", String(hit_style))
	return config


## A missing or mistyped key keeps its default rather than failing the load. A
## settings file is hand-editable, and a typo in it must not cost the rest.
static func from_config(config: ConfigFile) -> Settings:
	var settings := Settings.new()
	settings.fullscreen = _read_bool(config, "fullscreen", settings.fullscreen)
	settings.vsync = _read_bool(config, "vsync", settings.vsync)
	settings.volume = clampf(_read_float(config, "volume", settings.volume), 0.0, 1.0)
	settings.music_volume = clampf(_read_float(config, "music_volume", settings.music_volume), 0.0, 1.5)
	settings.combat_volume = clampf(_read_float(config, "combat_volume", settings.combat_volume), 0.0, 1.5)
	settings.effects_volume = clampf(_read_float(config, "effects_volume", settings.effects_volume), 0.0, 1.0)
	var style: Variant = config.get_value(SECTION, "hit_style", "heavy")
	if style is String:
		var named: String = style
		if AudioView.HIT_STYLES.has(StringName(named)):
			settings.hit_style = StringName(named)
	return settings


# Through a typed local, as SaveGame does: unsafe_* is an error in this project,
# so a Variant cannot be cast directly.
static func _read_bool(config: ConfigFile, key: String, fallback: bool) -> bool:
	var raw: Variant = config.get_value(SECTION, key, fallback)
	if raw is bool:
		var typed: bool = raw
		return typed
	return fallback


static func _read_float(config: ConfigFile, key: String, fallback: float) -> float:
	var raw: Variant = config.get_value(SECTION, key, fallback)
	if raw is float:
		var typed: float = raw
		return typed
	if raw is int:
		var as_int: int = raw
		return float(as_int)
	return fallback


## Defaults when there is no file, or one that will not parse.
static func load_from(path: String) -> Settings:
	var config := ConfigFile.new()
	if not FileAccess.file_exists(path) or config.load(path) != OK:
		return Settings.new()
	return from_config(config)


func save_to(path: String) -> bool:
	return to_config().save(path) == OK


# --- the engine side ----------------------------------------------------------

## The settings as the engine currently has them.
static func capture() -> Settings:
	var settings := Settings.new()
	var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	settings.fullscreen = mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
		or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	settings.vsync = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	settings.volume = AudioView.master_volume()
	settings.music_volume = AudioView.bus_volume(&"Ambience")
	settings.combat_volume = AudioView.bus_volume(&"Combat")
	settings.effects_volume = AudioView.bus_volume(&"Sfx")
	settings.hit_style = AudioView.hit_style
	return settings


func apply() -> void:
	AudioView.ensure_buses()
	AudioView.set_master_volume(volume)
	AudioView.set_bus_volume(&"Ambience", music_volume)
	AudioView.set_bus_volume(&"Combat", combat_volume)
	AudioView.set_bus_volume(&"Sfx", effects_volume)
	AudioView.hit_style = hit_style
	# A headless run has no window to resize, and asking anyway prints noise.
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)


static func apply_saved_once() -> void:
	if _applied:
		return
	_applied = true
	load_from(PATH).apply()
