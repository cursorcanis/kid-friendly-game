class_name MainMenu
extends Control
## The title screen and character select. ARPG_SPEC.md section 4.4 asks for
## three classes with genuinely different playstyles; until this existed all
## three were authored and only Warden was reachable, because `class_id` never
## moved off its default.
##
## Drawn immediate-mode like every other panel in the shell, for the same reason
## (section 1: no third-party assets, and the project has no theme). The one
## real Control is the seed field, because capturing typed text by hand is a
## worse idea than using the widget built for it.
##
## The look (2026-11-15, the owner: "clean and ornate", like the game, not
## square boxes): `Ornate` plates with cut corners and gilt trim, a serif face,
## the chosen class standing in an alcove on the right as a large cut of its
## own painted figure, and embers rising over a dark ground. The geometry the
## tests and the driver click on -- cards, buttons -- did not move.
##
## Nothing here is simulation. The menu builds a `World` through the same
## `World.create_game` / `SaveGame.load_game` the game has always used, parks it
## on `GameStart`, and changes scene.

const GAME_SCENE: String = "res://scenes/main.tscn"
## Where this screen lives, so main.gd's "exit to menu" does not repeat the path.
const MENU_SCENE: String = "res://scenes/main_menu.tscn"

const PAD: float = 44.0
const TITLE_Y: float = 86.0

## The widest a card gets. With four classes (the Squire, 2026-12-03) they
## narrow to share the room left of the alcove: see `card_w()`.
const CARD_W: float = 250.0
const CARD_H: float = 118.0
const CARD_GAP: float = 18.0
const CARDS_Y: float = 192.0

const BUTTON_W: float = 210.0
const BUTTON_H: float = 44.0
const BUTTON_GAP: float = 14.0
const REROLL_W: float = 168.0
## Vertical space held open under Begin for the overwrite warning.
const WARNING_ROOM: float = 46.0

const SEED_W: float = 168.0
const SEED_H: float = 32.0

const BG_COLOR := Color(0.05, 0.05, 0.07)
const PANEL_COLOR := Color(0.10, 0.10, 0.13)
const CARD_COLOR := Color(0.13, 0.13, 0.17)
const CARD_HOVER := Color(0.19, 0.19, 0.25)
const CARD_CHOSEN := Color(0.24, 0.23, 0.16)
const BORDER_COLOR := Color(0.42, 0.40, 0.48)
const CHOSEN_BORDER := Color(0.98, 0.82, 0.35)
const HEADING_COLOR := Color(0.92, 0.92, 0.96)
const SUBTLE_COLOR := Color(0.62, 0.62, 0.70)
const VALUE_COLOR := Color(0.98, 0.82, 0.35)
const WARN_COLOR := Color(0.95, 0.60, 0.42)
const DISABLED_COLOR := Color(0.38, 0.38, 0.44)

## The buttons down the left, in draw order. An enum rather than an array of
## callables so the hit-test and the draw loop cannot fall out of step —
## OptionsPanel learned that one first.
enum Action { CONTINUE, BEGIN, REROLL, QUIT }
const ACTION_COUNT: int = 4

## Set once in _ready(). Null only if the class table failed to load, which
## would break far more than this screen.
var _classes: ClassTable = null
var _chosen: int = 0
var _hovered_card: int = -1
var _hovered_button: int = -1

## What Continue would resume, read once on open. Null when there is no save, or
## when the file on disk is unreadable — the two look the same to the player and
## should, because the only useful thing to say about either is "no save".
var _slots: Dictionary[StringName, SaveGame.Summary] = {}

var _seed_field: LineEdit = null

## Seconds this screen has been up; drives the embers and the alcove's glow.
var _time: float = 0.0
## The large figure of each class for the alcove, by class id. A class without
## one leaves the alcove empty rather than failing.
var _portraits: Dictionary[StringName, ActorSprite] = {}
var _glow: GradientTexture2D = null

## The alcove the chosen class stands in, right of the cards.
const ALCOVE := Rect2(872.0, 150.0, 364.0, 482.0)
const EMBERS: int = 46


## Authored into main_menu.tscn rather than made here, so a menu built with
## `MainMenu.new()` in a test does not start rendering the sound bank. The
## render it starts is shared with the game; see AudioView.
var _audio: AudioView = null


func _ready() -> void:
	KidStyle.install()
	Settings.apply_saved_once()
	_audio = get_node_or_null("AudioView") as AudioView
	if _audio != null:
		# The town's bed: the menu is the last thing seen before the town.
		_audio.play_bed(&"ambience_town")
	_classes = ClassTables.table()
	# One save per class (2026-11-23). Any pre-slot save moves into its slot.
	SaveGame.migrate_legacy()
	_slots = SaveGame.slots()
	# Opening on the class played most recently is the right guess far more
	# often than opening on the first card.
	var latest: StringName = SaveGame.latest_class()
	_chosen = _index_of(latest) if latest != &"" else 0

	_build_seed_field()

	# A profiling run cannot click Begin, and neither can `--quit-after`. Both
	# want the game the way it booted before this screen existed, so they skip
	# straight past it and let GameStart.take() fall back.
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.has("--skip-menu") or args.has("--profile"):
		if _audio != null:
			# Gone before it starts rendering; the game starts its own.
			remove_child(_audio)
			_audio.free()
			_audio = null
		call_deferred("_open_game")


func _build_seed_field() -> void:
	_seed_field = LineEdit.new()
	_seed_field.name = "SeedField"
	_seed_field.text = str(GameStart.DEFAULT_SEED)
	_seed_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_field.max_length = 18
	_seed_field.size = Vector2(SEED_W, SEED_H)
	_seed_field.tooltip_text = "The same seed always generates the same dungeon."
	# corner_detail 1 turns a rounded corner into a single cut, matching the
	# plates drawn round it.
	for state: String in ["normal", "focus", "read_only"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.05, 0.045, 0.05, 0.95)
		box.border_color = Ornate.GILT if state == "focus" else Ornate.GILT_DIM
		box.set_border_width_all(1)
		box.set_corner_radius_all(6)
		box.corner_detail = 1
		_seed_field.add_theme_stylebox_override(state, box)
	_seed_field.add_theme_color_override("font_color", Ornate.GILT_BRIGHT)
	_seed_field.add_theme_font_override("font", Ornate.serif())
	_seed_field.add_theme_font_size_override("font_size", 16)
	add_child(_seed_field)
	_place_seed_field()


# --- what the save says -------------------------------------------------------

## The save of the class whose card is chosen, or null.
func _current_save() -> SaveGame.Summary:
	return _slots.get(chosen_class_id(), null)


func _has_save() -> bool:
	return _current_save() != null


## "Kestrel   level 12   depth 7", for the line beside Continue.
func _saved_summary() -> String:
	var saved: SaveGame.Summary = _current_save()
	var chosen: ClassDef = _class_at(_chosen)
	if saved == null:
		return "no saved %s yet" % (chosen.display_name if chosen != null else "character")
	return "%s   level %d   %s" % [
		chosen.display_name if chosen != null else "?", saved.level, _where(saved)]


static func _where(saved: SaveGame.Summary) -> String:
	return "in town" if saved.depth <= 0 else "depth %d" % saved.depth


# --- the class list -----------------------------------------------------------

func class_count() -> int:
	return _classes.classes.size() if _classes != null else 0


func _class_at(index: int) -> ClassDef:
	if _classes == null or index < 0 or index >= _classes.classes.size():
		return null
	return _classes.classes[index]


func _index_of(id: StringName) -> int:
	for i: int in range(class_count()):
		var definition: ClassDef = _class_at(i)
		if definition != null and definition.id == id:
			return i
	return 0


func chosen_class_id() -> StringName:
	var definition: ClassDef = _class_at(_chosen)
	return definition.id if definition != null else ClassTables.DEFAULT_CLASS


## Selects a card. Out-of-range is ignored rather than clamped: a caller asking
## for a class that is not there has a bug, and silently handing it a different
## class is how that bug reaches the player as a wrong statline.
func choose(index: int) -> void:
	if index < 0 or index >= class_count():
		return
	_chosen = index
	queue_redraw()


## The seed typed into the field. Anything that is not a whole number falls back
## to the default rather than to 0 — an empty field meaning "seed 0" is a
## perfectly good dungeon nobody asked for, and the player would have no way to
## tell that from the one they thought they typed.
func chosen_seed() -> int:
	if _seed_field == null:
		return GameStart.DEFAULT_SEED
	var text: String = _seed_field.text.strip_edges()
	return text.to_int() if text.is_valid_int() else GameStart.DEFAULT_SEED


# --- geometry -----------------------------------------------------------------

func _card_rect(index: int) -> Rect2:
	# One hero, one friendly name card under the title.
	return Rect2(Vector2(PAD + float(index) * (card_w() + CARD_GAP), CARDS_Y), Vector2(card_w(), CARD_H))


func card_w() -> float:
	return 470.0


func _cards_bottom() -> float:
	return CARDS_Y + CARD_H


func _button_rect(action: Action) -> Rect2:
	var top: float = _cards_bottom() + 34.0
	match action:
		Action.BEGIN:
			return Rect2(Vector2(PAD, top), Vector2(300.0, 76.0))
		Action.CONTINUE:
			return Rect2(Vector2(PAD, top + 76.0 + 40.0), Vector2(300.0, 62.0))
		Action.QUIT:
			return Rect2(Vector2(PAD, top + 76.0 + 40.0 + 62.0 + 22.0), Vector2(170.0, 48.0))
		Action.REROLL:
			# Seeds are a grown-up's detail: no button for them on this screen.
			return Rect2()
	return Rect2()


func _place_seed_field() -> void:
	if _seed_field == null:
		return
	# Kept so the seed still works (and is tested), but never shown.
	_seed_field.visible = false


func _enabled(action: Action) -> bool:
	return _has_save() if action == Action.CONTINUE else true


func _card_under(point: Vector2) -> int:
	for i: int in range(class_count()):
		if _card_rect(i).has_point(point):
			return i
	return -1


func _button_under(point: Vector2) -> int:
	for i: int in range(ACTION_COUNT):
		if _button_rect(i as Action).has_point(point):
			return i
	return -1


# --- input --------------------------------------------------------------------

func _process(delta: float) -> void:
	var point: Vector2 = get_local_mouse_position()
	_hovered_card = _card_under(point)
	_hovered_button = _button_under(point)
	# Every frame: the embers drift. The screen is a few hundred draw calls.
	_time += delta
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var click := event as InputEventMouseButton
	if not click.is_action_pressed("primary_action"):
		return

	# The click's own position rather than the cursor's. See the same note in
	# options_panel.gd: a synthetic click carries a position but does not
	# guarantee the cursor is standing on it when the event is handled.
	var point: Vector2 = click.position
	var card: int = _card_under(point)
	if card >= 0:
		accept_event()
		choose(card)
		_click_sound()
		return

	var button: int = _button_under(point)
	if button >= 0 and _enabled(button as Action):
		accept_event()
		_click_sound()
		_activate(button as Action)


func _click_sound() -> void:
	if _audio != null:
		_audio.play_cue(&"ui_click")


func _activate(action: Action) -> void:
	match action:
		Action.CONTINUE:
			# Loaded fresh rather than reusing the dictionary read at open, so a
			# save written by another copy of the game is not silently ignored.
			var restored: World = SaveGame.load_game(SaveGame.path_for(chosen_class_id()))
			if restored == null:
				# The file was there when the menu opened and is not usable now.
				# Re-read so Continue greys itself out rather than doing nothing.
				_slots = SaveGame.slots()
				queue_redraw()
				return
			GameStart.request(restored)
			_open_game()
		Action.BEGIN:
			GameStart.request(World.create_game(chosen_seed(), chosen_class_id()))
			_open_game()
		Action.REROLL:
			if _seed_field != null:
				_seed_field.text = str(randi())
			queue_redraw()
		Action.QUIT:
					get_tree().quit()


func _open_game() -> void:
	var error: Error = get_tree().change_scene_to_file(GAME_SCENE)
	if error != OK:
		push_error("could not open %s: %d" % [GAME_SCENE, error])


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_place_seed_field()


# --- drawing ------------------------------------------------------------------
# A storybook morning (2026-12-04, the owner: "a completely kid friendly UI/UX"):
# a sunny sky with drifting clouds over green hills, a big bouncy title in a
# rounded font, the Squire standing on his hill, and fat rounded buttons.

const SKY_TOP := Color(0.42, 0.74, 0.98)
const SKY_LOW := Color(0.80, 0.93, 1.0)
const HILL_BACK := Color(0.55, 0.82, 0.45)
const HILL_FRONT := Color(0.42, 0.74, 0.34)
const SUN := Color(1.0, 0.86, 0.30)
const INK := Color(0.20, 0.22, 0.38)
const TITLE_COLOURS: Array[Color] = [Color(0.98, 0.42, 0.36), Color(1.0, 0.66, 0.20), Color(0.98, 0.82, 0.20),
	Color(0.40, 0.78, 0.36), Color(0.30, 0.62, 0.96), Color(0.64, 0.46, 0.92)]
const PLAY_COLOUR := Color(0.36, 0.76, 0.32)
const KEEP_COLOUR := Color(0.30, 0.58, 0.96)
const QUIT_COLOUR := Color(0.96, 0.52, 0.48)
const OFF_COLOUR := Color(0.74, 0.76, 0.82)

var _round_font: Font = null


func _font(weight: int = 600) -> Font:
	if _round_font == null:
		var base: FontFile = load("res://resources/fonts/Fredoka.ttf") as FontFile
		if base == null:
			return ThemeDB.fallback_font
		var variation := FontVariation.new()
		variation.base_font = base
		var tag: int = TextServerManager.get_primary_interface().name_to_tag("wght")
		variation.variation_opentype = {tag: weight}
		_round_font = variation
	return _round_font


func _draw() -> void:
	_draw_sky()
	var font: Font = _font()
	if font == null:
		return
	_draw_title(font)
	for i: int in range(class_count()):
		_draw_card(font, i)
	_draw_hero()
	for action: int in [Action.BEGIN, Action.CONTINUE, Action.QUIT]:
		_draw_button(font, action as Action)
	_draw_continue_detail(font)
	_draw_overwrite_warning(font)


func _draw_sky() -> void:
	draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0.0), size, Vector2(0.0, size.y)]),
		PackedColorArray([SKY_TOP, SKY_TOP, SKY_LOW, SKY_LOW]))
	# The sun, top right, with slowly turning rays and a smile.
	var sun := Vector2(size.x - 120.0, 104.0)
	for i: int in range(12):
		var a: float = _time * 0.25 + float(i) * TAU / 12.0
		var tip: Vector2 = sun + Vector2(cos(a), sin(a)) * 86.0
		var left: Vector2 = sun + Vector2(cos(a - 0.12), sin(a - 0.12)) * 58.0
		var right: Vector2 = sun + Vector2(cos(a + 0.12), sin(a + 0.12)) * 58.0
		draw_colored_polygon(PackedVector2Array([left, tip, right]), Color(SUN, 0.75))
	draw_circle(sun, 54.0, SUN)
	draw_circle(sun + Vector2(-17.0, -8.0), 5.0, INK)
	draw_circle(sun + Vector2(17.0, -8.0), 5.0, INK)
	draw_arc(sun + Vector2(0.0, 6.0), 20.0, 0.35, PI - 0.35, 16, INK, 4.0, true)
	draw_circle(sun + Vector2(-30.0, 10.0), 7.0, Color(1.0, 0.55, 0.45, 0.45))
	draw_circle(sun + Vector2(30.0, 10.0), 7.0, Color(1.0, 0.55, 0.45, 0.45))
	# Clouds drifting across, each a bunch of white puffs.
	for c: int in range(5):
		var speed: float = 10.0 + float(c) * 4.0
		var x: float = fposmod(float(c) * 290.0 + _time * speed, size.x + 300.0) - 150.0
		var y: float = 60.0 + float((c * 53) % 170)
		var k: float = 0.8 + float(c % 3) * 0.25
		for puff: Vector3 in [Vector3(0.0, 0.0, 30.0), Vector3(32.0, -12.0, 36.0), Vector3(66.0, 0.0, 28.0),
				Vector3(34.0, 10.0, 30.0)]:
			draw_circle(Vector2(x + puff.x * k, y + puff.y * k), puff.z * k, Color(1.0, 1.0, 1.0, 0.92))
	# Two rolling hills, the back one paler, with a few flowers on the front one.
	_hill(size.y - 170.0, 70.0, 0.006, 0.0, HILL_BACK)
	_hill(size.y - 110.0, 50.0, 0.009, 1.7, HILL_FRONT)
	for f: int in range(18):
		var fx: float = fposmod(float(f) * 137.0, size.x)
		var fy: float = size.y - 60.0 + float((f * 29) % 45)
		var petal: Color = TITLE_COLOURS[f % TITLE_COLOURS.size()]
		for petal_i: int in range(5):
			var a: float = float(petal_i) * TAU / 5.0 + _time * 0.3
			draw_circle(Vector2(fx, fy) + Vector2(cos(a), sin(a)) * 5.0, 4.0, petal)
		draw_circle(Vector2(fx, fy), 3.5, Color(1.0, 0.92, 0.4))


func _hill(base: float, height: float, freq: float, phase: float, colour: Color) -> void:
	var points := PackedVector2Array()
	points.append(Vector2(0.0, size.y))
	var x: float = 0.0
	while x <= size.x + 20.0:
		points.append(Vector2(x, base - height * (0.5 + 0.5 * sin(x * freq + phase))))
		x += 20.0
	points.append(Vector2(size.x, size.y))
	draw_colored_polygon(points, colour)


## "The Squire's / Adventure!": each letter its own colour, bobbing in a wave.
func _draw_title(font: Font) -> void:
	var lines: Array[String] = ["The Squire's", "Adventure!"]
	for row: int in range(lines.size()):
		var x: float = PAD
		var y: float = TITLE_Y + float(row) * 66.0
		var text: String = lines[row]
		for i: int in range(text.length()):
			var ch: String = text.substr(i, 1)
			var bob: float = sin(_time * 2.4 + float(i) * 0.45 + float(row)) * 4.0
			var colour: Color = TITLE_COLOURS[(i + row * 3) % TITLE_COLOURS.size()]
			var at := Vector2(x, y + bob)
			# A thick white outline, then the letter: reads on any sky.
			for o: Vector2 in [Vector2(-3, 0), Vector2(3, 0), Vector2(0, -3), Vector2(0, 3),
					Vector2(-2, -2), Vector2(2, 2), Vector2(-2, 2), Vector2(2, -2)]:
				draw_string(font, at + o, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 60, Color.WHITE)
			draw_string(font, at + Vector2(0.0, 4.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 60, Color(INK, 0.25))
			draw_string(font, at, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 60, colour)
			x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 60).x


func _rounded(rect: Rect2, fill: Color, border: Color, radius: int, width: int) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	box.anti_aliasing = true
	box.shadow_color = Color(0.1, 0.15, 0.3, 0.18)
	box.shadow_size = 6
	box.shadow_offset = Vector2(0.0, 4.0)
	draw_style_box(box, rect)


func _draw_card(font: Font, index: int) -> void:
	var definition: ClassDef = _class_at(index)
	if definition == null:
		return
	var rect: Rect2 = _card_rect(index)
	_rounded(rect, Color(1.0, 1.0, 1.0, 0.92), Color(1.0, 0.82, 0.30), 26, 4)
	var left: Vector2 = rect.position + Vector2(22.0, 0.0)
	draw_string(font, left + Vector2(0.0, 44.0), "Meet " + definition.display_name + "!",
		HORIZONTAL_ALIGNMENT_LEFT, card_w() - 44.0, 30, INK)
	draw_multiline_string(font, left + Vector2(0.0, 76.0), definition.tagline,
		HORIZONTAL_ALIGNMENT_LEFT, card_w() - 44.0, 17, 2, Color(INK, 0.8))


func _portrait(id: StringName) -> ActorSprite:
	if not _portraits.has(id):
		_portraits[id] = ActorSprite.for_id(StringName("portrait_" + String(id)))
	return _portraits[id]


## The Squire on his own little hill, bobbing as if he can't wait to go.
func _draw_hero() -> void:
	var shown: ClassDef = _class_at(_chosen)
	if shown == null:
		return
	var floor_at := Vector2(ALCOVE.get_center().x, ALCOVE.end.y - 40.0)
	draw_set_transform(floor_at, 0.0, Vector2(1.0, 0.32))
	draw_circle(Vector2.ZERO, 150.0, Color(0.36, 0.70, 0.30))
	draw_circle(Vector2.ZERO, 70.0, Color(0.0, 0.0, 0.0, 0.18))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var figure: ActorSprite = _portrait(shown.id)
	if figure != null and figure.front != null:
		var hop: float = absf(sin(_time * 2.2)) * 10.0
		draw_texture(figure.front, floor_at - figure.front_feet - Vector2(0.0, hop))


func _draw_button(font: Font, action: Action) -> void:
	var rect: Rect2 = _button_rect(action)
	if rect.size == Vector2.ZERO:
		return
	var on: bool = _enabled(action)
	var hovered: bool = on and int(action) == _hovered_button
	var colour: Color = PLAY_COLOUR
	if action == Action.CONTINUE:
		colour = KEEP_COLOUR
	elif action == Action.QUIT:
		colour = QUIT_COLOUR
	if not on:
		colour = OFF_COLOUR
	var grow: float = 4.0 if hovered else 0.0
	var shown: Rect2 = rect.grow(grow)
	_rounded(shown, colour.lightened(0.12) if hovered else colour, colour.darkened(0.25),
		int(shown.size.y * 0.5), 4)
	var label: String = _button_label(action)
	var font_size: int = 34 if action == Action.BEGIN else (26 if action == Action.CONTINUE else 22)
	var width: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := Vector2(shown.get_center().x - width * 0.5, shown.get_center().y + float(font_size) * 0.36)
	draw_string(font, at + Vector2(0.0, 2.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
		Color(0.0, 0.0, 0.0, 0.18))
	draw_string(font, at, label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)


static func _button_label(action: Action) -> String:
	match action:
		Action.CONTINUE: return "Keep Playing"
		Action.BEGIN: return "Play!"
		Action.REROLL: return "New world"
		Action.QUIT: return "Bye for now"
	return ""


func _draw_continue_detail(font: Font) -> void:
	var rect: Rect2 = _button_rect(Action.CONTINUE)
	var text: String = _saved_summary() if _has_save() else "no adventure saved yet"
	draw_string(font, Vector2(rect.end.x + 18.0, rect.get_center().y + 7.0), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 19, INK if _has_save() else Color(INK, 0.55))


## Starting over replaces the saved adventure the next time the game saves.
func _draw_overwrite_warning(font: Font) -> void:
	if not _has_save():
		return
	var rect: Rect2 = _button_rect(Action.BEGIN)
	draw_string(font, Vector2(rect.end.x + 18.0, rect.get_center().y + 6.0),
		"starts a brand new adventure", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(INK, 0.7))
