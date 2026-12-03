class_name OptionsPanel
extends PanelContainer
## The pause menu. ARPG_SPEC.md section 4.9: save, load, and options.
##
## Built from real `Button`s inside a `VBoxContainer`, per section 4.8's "using
## containers rather than absolute positions". It used to draw its own rows and
## hit-test them by hand, which cost a genuine bug: the hit test read the live
## cursor rather than the click's position, so a click on a row was declined and
## fell through to main.gd as a move order — the row did nothing *and* the
## character walked off with the menu still open. A Button cannot have that bug,
## because it does not do its own hit-testing.
##
## Display settings are applied here, because a window mode is not a simulation
## fact and nothing under `scripts/sim/` should ever learn what a window is.
## Saving and quitting are *not* done here — those are announced as signals and
## main.gd carries them out, since it is the node that owns the `World`.
##
## Opening this panel does not pause the tick. There is no multiplayer and no
## timer to game, and a menu that freezes the world means the player can open it
## mid-swing to escape a hit. It does drop the click-to-move latch, which main.gd
## handles when it opens the panel.

signal save_requested
signal quit_requested
signal main_menu_requested
## The hit style was changed, so a sample hit can be played.
signal hit_style_changed

const HEADING_COLOR := Color(0.92, 0.92, 0.96)
const SUBTLE_COLOR := Color(0.62, 0.62, 0.70)
const VALUE_COLOR := Color(0.98, 0.82, 0.35)
const NOTE_COLOR := Color(0.55, 0.85, 0.65)

const ROW_MIN_WIDTH: float = 300.0
const KEY_COLUMN_WIDTH: float = 96.0

## The rows, in the order they appear. Still an enum, because `_row_label` and
## the button carrying each row have to agree — but there is no longer a
## separate hit-test that can fall out of step with either.
## MUSIC, COMBAT, EFFECTS and HIT_STYLE (2026-12-01, owner: "have a settings
## menu where you can choose how loud and what types of sounds should be heard").
enum Row { RESUME, SAVE, FULLSCREEN, VSYNC, SOUND, MUSIC, COMBAT, EFFECTS, HIT_STYLE, MAIN_MENU, QUIT }
const ROW_COUNT: int = 11

## Every binding the game listens for, printed rather than remapped. Remapping
## needs a capture widget and a conflict check, and section 4.8's requirement is
## that inputs go through named actions — which they now all do, including the
## mouse; this panel is where the player finds out what those actions are bound
## to.
##
## Each row names the *action* and the key is read back out of the InputMap,
## never typed in here. A hand-written key label is a second source of truth for
## a binding that already lives in project.godot, and the two drifted the first
## time it was tried: this panel promised "F5 save" while `save_game` was bound
## to 4194332, which is KEY_F1, not KEY_F5. The player pressed the advertised
## key, nothing was written, and nothing anywhere reported a problem.
const ACTION_ROWS: Array[String] = [
	"use_skill|cast the armed skill",
	"drink_potion|drink a healing draught",
	"hotbar_1|arm the first skill on the bar (2, 3, 4 for the rest)",
	"toggle_inventory|bag",
	"toggle_character|character sheet",
	"interact|use the stash or trader you are standing at",
	"toggle_minimap|minimap",
	"save_game|save the game",
	"toggle_options|this menu",
]

## The mouse is a named action now like everything else, but it carries a button
## rather than a key, so `key_label` has nothing to report for it.
const MOUSE_ROW: String = "move, or attack what is under the cursor"

## Where a changed display or sound setting is written. Tests point it at a
## file of their own (the verify hook runs suites concurrently); empty means do
## not persist at all.
var settings_path: String = Settings.PATH

var _buttons: Array[Button] = []
var _note_label: Label = null


func _ready() -> void:
	visible = false
	_build()


# --- construction -------------------------------------------------------------

func _build() -> void:
	var margin := MarginContainer.new()
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 18)
	add_child(margin)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 34)
	margin.add_child(columns)

	columns.add_child(_build_menu_column())
	columns.add_child(_build_controls_column())


func _build_menu_column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)

	column.add_child(_label("Paused", 22, HEADING_COLOR))
	column.add_child(_label("the world keeps running while this is open", 12, SUBTLE_COLOR))

	for index: int in range(ROW_COUNT):
		var button := Button.new()
		button.name = "Row%d" % index
		button.custom_minimum_size = Vector2(ROW_MIN_WIDTH, 34.0)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		# Not focusable: Escape closes this panel, and a focused button would
		# also swallow the Space bar.
		button.focus_mode = Control.FOCUS_NONE
		# `bind` rather than a lambda closing over `index`: a lambda captures the
		# variable, so every button would end up activating the last row.
		button.pressed.connect(_activate.bind(index as Row))
		column.add_child(button)
		_buttons.append(button)

	_note_label = _label("", 13, NOTE_COLOR)
	column.add_child(_note_label)

	_refresh_labels()
	return column


func _build_controls_column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	column.add_child(_label("Controls", 15, HEADING_COLOR))

	column.add_child(_control_row("left click / hold", MOUSE_ROW))
	for row: String in ACTION_ROWS:
		var parts: PackedStringArray = row.split("|")
		column.add_child(_control_row(key_label(parts[0]), parts[1]))
	return column


## One "key — what it does" line, as two labels in a row rather than two
## `draw_string` calls at hand-computed x offsets.
func _control_row(key: String, description: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var key_text: Label = _label(key, 13, VALUE_COLOR)
	key_text.custom_minimum_size = Vector2(KEY_COLUMN_WIDTH, 0.0)
	row.add_child(key_text)
	row.add_child(_label(description, 13, SUBTLE_COLOR))
	return row


func _label(text: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", font_size)
	return label


# --- state --------------------------------------------------------------------

func open() -> void:
	visible = true
	if _note_label != null:
		_note_label.text = ""
	_refresh_labels()


func close() -> void:
	visible = false


func toggle() -> void:
	if visible:
		close()
	else:
		open()


## Shown under the menu after main.gd has actually written the file, so the
## confirmation reports what happened rather than what was requested.
func report(message: String) -> void:
	if _note_label != null:
		_note_label.text = message


## Row labels carry a live value for the two toggles, so they are rebuilt
## whenever one is flipped rather than being written once.
func _refresh_labels() -> void:
	for index: int in range(_buttons.size()):
		var row: Row = index as Row
		var value: String = _row_value(row)
		_buttons[index].text = _row_label(row) if value == "" \
			else "%s      %s" % [_row_label(row), value]


func _activate(row: Row) -> void:
	match row:
		Row.RESUME:
			close()
		Row.SAVE:
			save_requested.emit()
		Row.FULLSCREEN:
			_set_fullscreen(not _is_fullscreen())
		Row.VSYNC:
			_set_vsync(not _is_vsync())
		Row.SOUND:
			# Steps down and wraps, so one button reaches every level and "off".
			AudioView.set_master_volume(AudioView.next_volume_step(AudioView.master_volume()))
		Row.MUSIC:
			_step_bus(&"Ambience", AudioView.LOUD_VOLUME_STEPS)
		Row.COMBAT:
			_step_bus(&"Combat", AudioView.LOUD_VOLUME_STEPS)
		Row.EFFECTS:
			_step_bus(&"Sfx", AudioView.VOLUME_STEPS)
		Row.HIT_STYLE:
			var at: int = AudioView.HIT_STYLES.find(AudioView.hit_style)
			AudioView.hit_style = AudioView.HIT_STYLES[(at + 1) % AudioView.HIT_STYLES.size()]
			# Let the player hear what they picked.
			hit_style_changed.emit()
		Row.MAIN_MENU:
			# Saves on the way out, like Quit does. Going back to try another
			# class should not be how a character gets lost.
			main_menu_requested.emit()
		Row.QUIT:
			# main.gd saves before it closes the window. Losing a run to the
			# quit button is a bug report, not a design.
			quit_requested.emit()
	if row in [Row.FULLSCREEN, Row.VSYNC, Row.SOUND, Row.MUSIC, Row.COMBAT, Row.EFFECTS, Row.HIT_STYLE]:
		_persist()
	_refresh_labels()


## Steps one bus down through `steps`, wrapping from off to the loudest.
func _step_bus(bus: StringName, steps: Array[float]) -> void:
	AudioView.set_bus_volume(bus, AudioView.next_step(AudioView.bus_volume(bus), steps))


## Written the moment a setting changes rather than on quit: a crash, or the
## window's [X] during a profiling run, should not lose the choice.
func _persist() -> void:
	if settings_path == "":
		return
	var _ok: bool = Settings.capture().save_to(settings_path)


static func _row_label(row: Row) -> String:
	match row:
		Row.RESUME: return "Resume"
		Row.SAVE: return "Save game"
		Row.FULLSCREEN: return "Fullscreen"
		Row.VSYNC: return "V-Sync"
		Row.SOUND: return "Master volume"
		Row.MUSIC: return "Music"
		Row.COMBAT: return "Combat sounds"
		Row.EFFECTS: return "Other effects"
		Row.HIT_STYLE: return "Hit sounds"
		Row.MAIN_MENU: return "Save and exit to menu"
		Row.QUIT: return "Save and quit"
	return ""


func _row_value(row: Row) -> String:
	match row:
		Row.FULLSCREEN: return "on" if _is_fullscreen() else "off"
		Row.VSYNC: return "on" if _is_vsync() else "off"
		Row.SOUND: return _percent(AudioView.master_volume())
		Row.MUSIC: return _percent(AudioView.bus_volume(&"Ambience"))
		Row.COMBAT: return _percent(AudioView.bus_volume(&"Combat"))
		Row.EFFECTS: return _percent(AudioView.bus_volume(&"Sfx"))
		Row.HIT_STYLE: return String(AudioView.hit_style)
	return ""


static func _percent(volume: float) -> String:
	return "off" if volume <= 0.0 else "%d%%" % roundi(volume * 100.0)


## Activates a row by name, for tests and for any future keyboard navigation.
## Out of range is refused rather than clamped.
func activate_row(row: int) -> bool:
	if row < 0 or row >= ROW_COUNT:
		return false
	_activate(row as Row)
	return true


# --- display settings --------------------------------------------------------

func _is_fullscreen() -> bool:
	var mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
		or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


func _set_fullscreen(on: bool) -> void:
	DisplayServer.window_set_mode(
		DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)


func _is_vsync() -> bool:
	return DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED


func _set_vsync(on: bool) -> void:
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED)


## The key `action` is bound to, as the player would name it, read from the
## InputMap so it cannot disagree with what the game listens for. Physical
## keycodes are what project.godot binds (that is what makes the bindings
## layout-independent), so the label comes from `physical_keycode`.
static func key_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "(unbound)"
	for event: InputEvent in InputMap.action_get_events(action):
		var key := event as InputEventKey
		if key != null and key.physical_keycode != KEY_NONE:
			return OS.get_keycode_string(key.physical_keycode)
	return "(unbound)"
