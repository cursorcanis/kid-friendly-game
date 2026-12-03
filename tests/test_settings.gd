extends GutTest
## Settings persistence: fullscreen, V-Sync and volume survive a restart.

## Per process: the verify hook runs suites concurrently.
var TEST_PATH: String = "user://test_settings_%d.cfg" % OS.get_process_id()


func after_each() -> void:
	if FileAccess.file_exists(TEST_PATH):
		var _err: Error = DirAccess.remove_absolute(TEST_PATH)


func test_a_missing_file_gives_the_defaults() -> void:
	var settings: Settings = Settings.load_from(TEST_PATH)
	assert_false(settings.fullscreen)
	assert_true(settings.vsync)
	assert_eq(settings.volume, 1.0)


func test_settings_round_trip_through_the_file() -> void:
	var settings := Settings.new()
	settings.fullscreen = true
	settings.vsync = false
	settings.volume = 0.25
	assert_true(settings.save_to(TEST_PATH))

	var back: Settings = Settings.load_from(TEST_PATH)
	assert_true(back.fullscreen)
	assert_false(back.vsync)
	assert_almost_eq(back.volume, 0.25, 0.0001)


func test_a_bad_value_keeps_its_default_and_spares_the_rest() -> void:
	var config := ConfigFile.new()
	config.set_value(Settings.SECTION, "fullscreen", "yes please")
	config.set_value(Settings.SECTION, "vsync", false)
	config.set_value(Settings.SECTION, "volume", 7)
	var settings: Settings = Settings.from_config(config)
	assert_false(settings.fullscreen, "a string is not a bool; keep the default")
	assert_false(settings.vsync, "a good key next to a bad one still loads")
	assert_eq(settings.volume, 1.0, "out-of-range volume clamps")


func test_the_sound_row_writes_the_new_volume() -> void:
	var before: float = AudioView.master_volume()
	var panel := OptionsPanel.new()
	panel.settings_path = TEST_PATH
	add_child_autofree(panel)
	assert_true(panel.activate_row(OptionsPanel.Row.SOUND))

	var saved: Settings = Settings.load_from(TEST_PATH)
	assert_almost_eq(saved.volume, AudioView.next_volume_step(before), 0.01)
	AudioView.set_master_volume(before)


func test_applying_restores_the_volume() -> void:
	var before: float = AudioView.master_volume()
	var settings := Settings.new()
	settings.volume = 0.5
	settings.apply()
	assert_almost_eq(AudioView.master_volume(), 0.5, 0.01)
	settings.volume = 0.0
	settings.apply()
	assert_eq(AudioView.master_volume(), 0.0)
	AudioView.set_master_volume(before)


func test_rows_that_change_nothing_persistent_write_nothing() -> void:
	var panel := OptionsPanel.new()
	panel.settings_path = TEST_PATH
	add_child_autofree(panel)
	var _ok: bool = panel.activate_row(OptionsPanel.Row.RESUME)
	assert_false(FileAccess.file_exists(TEST_PATH))


# --- per-channel volumes and hit style (2026-12-01) ---------------------------

func test_channel_volumes_and_hit_style_round_trip() -> void:
	var settings := Settings.new()
	settings.music_volume = 1.25
	settings.combat_volume = 0.5
	settings.effects_volume = 0.75
	settings.hit_style = &"light"
	assert_true(settings.save_to(TEST_PATH))
	var back: Settings = Settings.load_from(TEST_PATH)
	assert_almost_eq(back.music_volume, 1.25, 0.0001)
	assert_almost_eq(back.combat_volume, 0.5, 0.0001)
	assert_almost_eq(back.effects_volume, 0.75, 0.0001)
	assert_eq(back.hit_style, &"light")


func test_an_unknown_hit_style_keeps_the_heavy_hits() -> void:
	var config := ConfigFile.new()
	config.set_value(Settings.SECTION, "hit_style", "squeaky")
	config.set_value(Settings.SECTION, "music_volume", 9.0)
	var settings: Settings = Settings.from_config(config)
	assert_eq(settings.hit_style, &"heavy")
	assert_eq(settings.music_volume, 1.5, "music clamps at its loudest step")


func test_applying_sets_each_channel() -> void:
	var settings := Settings.new()
	settings.music_volume = 1.5
	settings.combat_volume = 0.25
	settings.effects_volume = 0.0
	settings.hit_style = &"light"
	settings.apply()
	assert_almost_eq(AudioView.bus_volume(&"Ambience"), 1.5, 0.01)
	assert_almost_eq(AudioView.bus_volume(&"Combat"), 0.25, 0.01)
	assert_eq(AudioView.bus_volume(&"Sfx"), 0.0, "off mutes the channel")
	assert_eq(AudioView.hit_style, &"light")
	Settings.new().apply()   # back to the defaults


func test_the_combat_row_steps_down_wraps_and_saves() -> void:
	AudioView.set_bus_volume(&"Combat", 1.0)
	var panel := OptionsPanel.new()
	panel.settings_path = TEST_PATH
	add_child_autofree(panel)
	assert_true(panel.activate_row(OptionsPanel.Row.COMBAT))
	assert_almost_eq(AudioView.bus_volume(&"Combat"), 0.75, 0.01)
	assert_almost_eq(Settings.load_from(TEST_PATH).combat_volume, 0.75, 0.01)
	AudioView.set_bus_volume(&"Combat", 0.0)
	assert_true(panel.activate_row(OptionsPanel.Row.COMBAT))
	assert_almost_eq(AudioView.bus_volume(&"Combat"), 1.5, 0.01, "from off it wraps to the loudest")
	Settings.new().apply()


func test_the_hit_style_row_cycles_and_saves() -> void:
	AudioView.hit_style = &"heavy"
	var panel := OptionsPanel.new()
	panel.settings_path = TEST_PATH
	add_child_autofree(panel)
	assert_true(panel.activate_row(OptionsPanel.Row.HIT_STYLE))
	assert_eq(AudioView.hit_style, &"light")
	assert_eq(Settings.load_from(TEST_PATH).hit_style, &"light")
	assert_true(panel.activate_row(OptionsPanel.Row.HIT_STYLE))
	assert_eq(AudioView.hit_style, &"heavy")


func test_the_longer_pause_menu_still_fits_the_window() -> void:
	var panel := OptionsPanel.new()
	panel.settings_path = ""
	add_child_autofree(panel)
	await wait_process_frames(2)
	var needed: Vector2 = panel.get_combined_minimum_size()
	assert_lte(needed.y, 700.0, "the pause menu is taller than a 720 px window")
	gut.p("pause menu needs %s" % needed)
