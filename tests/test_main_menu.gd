extends GutTest
## The main menu and character select. ARPG_SPEC.md section 4.4 wants three
## classes with genuinely different playstyles, and until this screen existed
## only one of the three was reachable.
##
## Most of what matters here is not the drawing — it is that a chosen class
## actually reaches the `Hero`, and survives a save and a load. That last part
## was broken for the whole time it could not be observed.

## Per process, for the reason given in test_shell.gd.
var TEST_SAVE: String = "user://test_menu_savegame_%d.json" % OS.get_process_id()


func after_each() -> void:
	SaveGame.delete_save(TEST_SAVE)
	# A world parked by one test and never collected would be handed to the
	# next one, which would then pass or fail for the wrong reason.
	GameStart.clear()


func _class_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for definition: ClassDef in ClassTables.table().classes:
		out.append(definition.id)
	return out


# --- the class actually reaches the hero --------------------------------------

func test_every_class_card_fits_left_of_the_alcove() -> void:
	# The menu draws one card per entry. It had room for three; since the Squire
	# (2026-12-03) the cards narrow to share the space, and must not run into
	# the portrait alcove on the right.
	assert_eq(ClassTables.table().classes.size(), 1, "the kid-safe copy has one hero, the Squire")
	var menu: MainMenu = _menu()
	var last: Rect2 = menu._card_rect(menu.class_count() - 1)
	assert_lt(last.end.x, MainMenu.ALCOVE.position.x, "the last card runs into the alcove")
	assert_gte(menu.card_w(), 180.0, "cards too narrow for their text")


func test_creating_a_game_as_each_class_builds_that_class() -> void:
	# The bug this pins is the one that made the menu worth building: class_id
	# was a plain var read once during _init, so anything that set it afterwards
	# left a Warden claiming to be something else.
	for id: StringName in _class_ids():
		var world: World = World.create_game(99, id)
		var definition: ClassDef = ClassTables.table().find_class(id)
		assert_eq(world.class_id, id, "world forgot which class it was made as")
		assert_not_null(world.player.class_def, "%s has no class definition" % id)
		assert_eq(world.player.class_def.id, id, "hero is the wrong class")
		assert_eq(world.player.display_name, definition.display_name, "wrong name")
		assert_eq(world.player.skills.class_id, id, "skill tree belongs to another class")


func test_each_class_opens_with_its_own_statline_and_gear() -> void:
	# A class that differs only in name is not a playstyle. These are the three
	# things set_class and _give_starting_gear derive from the definition, and
	# together they are what makes the choice mean anything.
	for id: StringName in _class_ids():
		var definition: ClassDef = ClassTables.table().find_class(id)
		var world: World = World.create_game(99, id)
		var hero: Hero = world.player

		# The statline as the definition writes it, before anything derives from
		# it. `hero.max_mana` is deliberately not checked against `base_mana`:
		# recompute() adds the Focus contribution, so an Emberwright opens on
		# 104 mana from a base of 80 and comparing the two asserts that
		# attributes do nothing.
		assert_eq(hero.base_stats.max_life, definition.base_life, "%s base life" % id)
		assert_eq(hero.base_stats.armor, definition.base_armor, "%s base armour" % id)
		assert_almost_eq(hero.base_speed, definition.base_speed, 0.001, "%s base speed" % id)
		assert_gte(hero.max_mana, definition.base_mana,
			"%s should have at least its class's base mana" % id)

		var weapon: Item = hero.equipment.main_hand_weapon()
		assert_not_null(weapon, "%s started with no weapon" % id)
		if weapon != null:
			assert_eq(weapon.base.id, definition.starting_weapon_id,
				"%s got another class's weapon" % id)

		assert_gt(hero.skills.rank_of(definition.starting_skill_id), 0,
			"%s should open with %s at rank 1" % [id, definition.starting_skill_id])


func test_an_unknown_class_falls_back_and_says_so() -> void:
	# A hand-edited save, or a class removed from the table between versions.
	# The character has to be playable, and class_id has to describe what was
	# actually built -- otherwise the next save writes the unknown id straight
	# back out and the sheet claims a class the statline is not.
	var world: World = World.create_game(99, &"necrolinguist")
	assert_not_null(world.player.class_def, "an unknown class should still make a hero")
	assert_eq(world.class_id, world.player.class_def.id,
		"class_id should be corrected to the class that was built")
	assert_true(_class_ids().has(world.class_id), "fell back to a class not in the table")


# --- the class survives a save and a load -------------------------------------

func test_a_saved_class_comes_back_as_itself() -> void:
	# The regression that was invisible while Warden was the only reachable
	# class: restore() built the world before applying class_id, so every
	# character came back a Warden. Checked for all three rather than one,
	# because passing for Warden is exactly what the broken version did.
	for id: StringName in _class_ids():
		var world: World = World.create_game(7, id)
		assert_true(SaveGame.save(world, TEST_SAVE), "could not write the save")

		var loaded: World = SaveGame.load_game(TEST_SAVE)
		assert_not_null(loaded, "save did not load back")
		if loaded == null:
			continue
		assert_eq(loaded.class_id, id, "loaded world is the wrong class")
		assert_eq(loaded.player.class_def.id, id, "loaded hero is the wrong class")
		assert_eq(loaded.player.skills.class_id, id, "loaded skill tree is the wrong class")
		assert_eq(loaded.player.base_stats.max_life, world.player.base_stats.max_life,
			"loaded %s has another class's life" % id)
		SaveGame.delete_save(TEST_SAVE)


func test_peek_returns_null_when_there_is_nothing_to_continue() -> void:
	# What the menu greys the Continue button on. A missing file and a file that
	# is not a save have to look the same, because "no save" is the only useful
	# thing the screen can say about either.
	#
	# Not tested with malformed JSON on purpose: JSON.parse_string pushes an
	# engine error on bad input, which GUT reports as a failed test even though
	# load_dict handles it exactly as intended. That path is covered at the
	# dictionary level by test_shell.gd::test_a_corrupt_or_edited_save_is_survived.
	SaveGame.delete_save(TEST_SAVE)
	assert_null(SaveGame.peek(TEST_SAVE), "there is no save to peek at")

	var file: FileAccess = FileAccess.open(TEST_SAVE, FileAccess.WRITE)
	assert_not_null(file, "could not write the stand-in save")
	if file != null:
		file.store_string('{"version": 2, "not": "a save"}')
		file.close()
	assert_null(SaveGame.peek(TEST_SAVE), "a file with no seed is not a save")


# --- the hand-off to main.tscn ------------------------------------------------


func test_taking_without_a_request_boots_the_way_it_always_did() -> void:
	# The fallback is not dead code: launching main.tscn directly, --skip-menu
	# and every profiling run take it. With no save it is a new game in town.
	GameStart.clear()
	var world: World = GameStart.take()
	assert_not_null(world, "the fallback must always produce a world")
	assert_not_null(world.player, "the fallback world has no player")


# --- the menu itself ----------------------------------------------------------

func _menu() -> MainMenu:
	var menu := MainMenu.new()
	# Sized like the window it is drawn in, so the hit-test rectangles are the
	# ones the player would actually be clicking.
	menu.size = Vector2(1280.0, 720.0)
	add_child_autofree(menu)
	return menu


func test_the_menu_offers_every_class_in_the_table() -> void:
	var menu: MainMenu = _menu()
	assert_eq(menu.class_count(), ClassTables.table().classes.size(),
		"a class in the table with no card cannot be picked")


func test_choosing_a_card_changes_the_class_the_menu_would_start() -> void:
	var menu: MainMenu = _menu()
	for i: int in range(menu.class_count()):
		menu.choose(i)
		assert_eq(menu.chosen_class_id(), ClassTables.table().classes[i].id,
			"card %d starts the wrong class" % i)


func test_choosing_a_card_that_is_not_there_is_ignored() -> void:
	var menu: MainMenu = _menu()
	menu.choose(1)
	var before: StringName = menu.chosen_class_id()
	menu.choose(-1)
	menu.choose(menu.class_count())
	menu.choose(999)
	assert_eq(menu.chosen_class_id(), before,
		"an out-of-range choice should leave the selection alone")


func _click_at(point: Vector2) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = point
	return event


func test_clicking_a_card_selects_that_class() -> void:
	# The same fix as the pause menu: the hit-test reads the event's position,
	# not the live cursor, so a click can be delivered without a mouse and the
	# card under the click is the card that gets chosen.
	var menu: MainMenu = _menu()
	for i: int in range(menu.class_count()):
		var centre: Vector2 = menu._card_rect(i).get_center()
		menu._gui_input(_click_at(centre))
		assert_eq(menu.chosen_class_id(), ClassTables.table().classes[i].id,
			"the click at %s chose the wrong class" % str(centre))


func test_clicking_between_the_cards_selects_nothing() -> void:
	# The gap is real space, and a click landing in it must not snap to a
	# neighbour -- picking a class by accident is not recoverable once Begin is
	# pressed and the character is written.
	var menu: MainMenu = _menu()
	menu.choose(0)
	var first: Rect2 = menu._card_rect(0)
	var gap := Vector2(first.end.x + MainMenu.CARD_GAP * 0.5, first.get_center().y)
	menu._gui_input(_click_at(gap))
	assert_eq(menu.chosen_class_id(), ClassTables.table().classes[0].id,
		"a click in the gap between cards changed the selection")


func test_the_seed_field_defaults_to_the_seed_the_game_always_used() -> void:
	var menu: MainMenu = _menu()
	assert_eq(menu.chosen_seed(), GameStart.DEFAULT_SEED,
		"an untouched menu should start the same game a bare launch does")


func test_a_typed_seed_is_the_seed_the_world_is_built_on() -> void:
	var menu: MainMenu = _menu()
	var field: LineEdit = menu.get_node("SeedField") as LineEdit
	assert_not_null(field, "the menu should own a seed field")
	if field == null:
		return
	field.text = "  90210 "
	assert_eq(menu.chosen_seed(), 90210, "surrounding space should not change the seed")

	# Section 7's whole reproducibility claim rests on this reaching the RNG.
	var world: World = World.create_game(menu.chosen_seed(), menu.chosen_class_id())
	assert_eq(world.get_seed(), 90210, "the typed seed did not reach the world")


func test_a_seed_that_is_not_a_number_falls_back_rather_than_meaning_zero() -> void:
	# Seed 0 is a perfectly good dungeon nobody asked for, and the player would
	# have no way to tell it from the one they thought they typed.
	var menu: MainMenu = _menu()
	var field: LineEdit = menu.get_node("SeedField") as LineEdit
	if field == null:
		return
	for text: String in ["", "   ", "abc", "12.5", "-", "7f"]:
		field.text = text
		assert_eq(menu.chosen_seed(), GameStart.DEFAULT_SEED,
			"%s should not have been accepted as a seed" % [text])


func test_a_negative_seed_is_accepted() -> void:
	# is_valid_int() allows a leading sign, and Rng takes any 64-bit value, so
	# there is no reason to reject one -- but it is easy to break by tightening
	# the parse later.
	var menu: MainMenu = _menu()
	var field: LineEdit = menu.get_node("SeedField") as LineEdit
	if field == null:
		return
	field.text = "-4242"
	assert_eq(menu.chosen_seed(), -4242, "a negative seed should be usable")


## The recording tools stage throwaway characters; one was once saved over the
## owner's real game when its window was closed (2026-11-14).
func test_a_scratch_world_is_marked_so_it_is_never_saved() -> void:
	GameStart.request(World.create_game(5, &"squire"), true)
	var _w: World = GameStart.take()
	assert_true(GameStart.took_scratch(), "a scratch world must say so")
	GameStart.request(World.create_game(5, &"squire"))
	var _v: World = GameStart.take()
	assert_false(GameStart.took_scratch(), "a menu-chosen world is the player's own")
	GameStart.clear()



# --- one save per class (2026-11-23) -------------------------------------------

func _with_slot_dir(dir: String) -> String:
	var old: String = SaveGame.slot_dir
	SaveGame.slot_dir = dir
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	return old


func _clear_slots(dir: String) -> void:
	for id: StringName in [&"squire"]:
		SaveGame.delete_save("%ssave_%s.json" % [dir, String(id)])


func test_a_newer_old_style_save_wins_over_an_older_slot() -> void:
	var dir: String = "user://test_newer_%d/" % OS.get_process_id()
	var old: String = _with_slot_dir(dir)
	assert_true(SaveGame.save(World.create_game(44, &"squire")))
	OS.delay_msec(1100)  # file times are whole seconds
	var legacy: String = dir + "savegame.json"
	assert_true(SaveGame.save(World.create_game(55, &"squire"), legacy))
	SaveGame.migrate_legacy(legacy)
	var summary: SaveGame.Summary = SaveGame.peek(SaveGame.path_for(&"squire"))
	assert_eq(summary.world_seed, 55, "the newer progress was set aside")
	assert_true(FileAccess.file_exists(SaveGame.path_for(&"squire") + ".old"), "the older save was lost")
	SaveGame.delete_save(SaveGame.path_for(&"squire") + ".old")
	_clear_slots(dir)
	SaveGame.slot_dir = old
