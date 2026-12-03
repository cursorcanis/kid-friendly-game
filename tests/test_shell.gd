extends GutTest
## Phase 7. ARPG_SPEC.md section 4.3 (death drops to town), 4.5 (stash, vendor),
## 4.8 (minimap from explored tiles) and 4.9 (versioned JSON save/load).

## Per process, not a constant. The verify hook starts a suite per edit, so two
## quick edits run two suites at once, and with one shared path one suite's
## `after_each` deleted the other's file between its save and its load -- a
## null load that reads exactly like a save regression.
var TEST_SAVE: String = "user://test_savegame_%d.json" % OS.get_process_id()


func after_each() -> void:
	SaveGame.delete_save(TEST_SAVE)


func _bases() -> ItemBaseTable:
	return LootTables.bases()


func _affixes() -> AffixTable:
	return LootTables.affixes()


# --- the town hub -------------------------------------------------------------

func test_a_new_game_starts_in_town() -> void:
	var world: World = World.create_game(4242)
	assert_true(world.in_town(), "a new game should start in town")
	assert_eq(world.depth, TownGen.TOWN_DEPTH, "town should be depth 0")
	assert_eq(world.player.tile(), TownGen.SPAWN, "player is not on the town spawn")
	assert_true(world.grid.is_walkable(world.player.tile()), "town spawn is a wall")


func test_town_is_safe() -> void:
	var world: World = World.create_game(4242)
	assert_eq(world.monsters.size(), 0, "town should hold no monsters")
	world.step_many(World.TICK_RATE * 3)
	assert_eq(world.player.stats.life, world.player.stats.max_life,
		"something hurt the player in town")


func test_town_fixtures_are_reachable_and_distinct() -> void:
	var town: Level = TownGen.build()
	for tile: Vector2i in [TownGen.SPAWN, TownGen.PORTAL]:
		assert_true(town.grid.is_walkable(tile), "%s is not walkable" % str(tile))
	# The stash and vendor lean against blocks, so their own tile may be solid —
	# what matters is that the player can stand next to them.
	for fixture: Vector2i in [town.stash_tile, town.vendor_tile]:
		var reachable: bool = false
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				if town.grid.is_walkable(fixture + Vector2i(dx, dy)):
					reachable = true
		assert_true(reachable, "fixture %s has no walkable neighbour" % str(fixture))
	assert_ne(town.stash_tile, town.vendor_tile, "stash and vendor are on one tile")


func test_the_portal_is_reachable_from_the_town_spawn() -> void:
	var town: Level = TownGen.build()
	var path: Array[Vector2i] = PathFinder.find_path(town.grid, TownGen.SPAWN, TownGen.PORTAL)
	assert_gt(path.size(), 0, "the player cannot walk from the spawn to the portal")


func test_walking_into_the_portal_enters_the_dungeon() -> void:
	var world: World = World.create_game(4242)
	assert_true(world.request_move(TownGen.PORTAL), "move to the portal refused")
	for _i: int in range(World.TICK_RATE * 20):
		world.step()
		if not world.in_town():
			break
	assert_false(world.in_town(), "never left town")
	assert_eq(world.depth, 1, "the portal should lead to floor 1")


## "Always" only until death started remembering where you were — see the
## return-trip tests below. On a character that has never died the portal still
## leads to floor 1, which is what a new game means.
func test_leaving_town_goes_to_floor_one_on_a_fresh_character() -> void:
	var world: World = World.create_game(99)
	assert_eq(world.return_depth, 0, "a new game should owe no return trip")
	assert_true(world.descend(), "descend refused")
	assert_eq(world.depth, 1, "town should lead to floor 1, not floor 0 or 2")
	assert_false(world.in_town(), "still in town after descending")


# --- death drops to town (section 4.3) ---------------------------------------

func test_dying_returns_the_player_to_town_with_their_items() -> void:
	var world: World = World.create_dungeon(31337, 3)
	var carried := Item.new(_bases().find(&"copper_band"), 3)
	assert_true(world.player.inventory.add(carried), "bag refused the fixture item")
	world.player.add_gold(250)

	world.player.stats.apply_damage(world.player.stats.max_life)
	world.step_many(World.RESPAWN_DELAY_TICKS + 4)

	assert_true(world.in_town(), "death did not return the player to town")
	assert_true(world.player.is_alive(), "player never respawned")
	assert_true(world.player.inventory.has(carried), "death took the player's items")
	assert_eq(world.player.gold, 250, "death took the player's gold")


# --- death costs the floor, not the whole descent ----------------------------

## Kills the player where they stand and runs out the respawn.
func _die_on_this_floor(world: World) -> void:
	world.player.stats.apply_damage(world.player.stats.max_life)
	world.step_many(World.RESPAWN_DELAY_TICKS + 4)
	assert_true(world.in_town(), "death did not return the player to town")


func test_dying_deep_sends_the_stairs_back_to_the_same_floor() -> void:
	# The whole point. Before this, dying on floor 9 meant walking down nine
	# floors again, which is a far larger penalty than section 4.3's percentage
	# of experience and got worse the further the player had gone.
	var world: World = World.create_dungeon(31337, 9)
	assert_eq(world.depth, 9, "fixture did not start deep")

	_die_on_this_floor(world)
	assert_eq(world.return_depth, 9, "the world forgot which floor the player fell on")

	assert_true(world.descend(), "descend refused")
	assert_eq(world.depth, 9, "the portal sent the player back to the beginning")
	assert_false(world.in_town(), "still in town after taking the portal")


func test_the_return_trip_is_owed_once_and_then_goes_deeper() -> void:
	# Otherwise the portal is a permanent bookmark and the stairs stop meaning
	# "down" — a player could farm one floor forever without descending.
	var world: World = World.create_dungeon(31337, 5)
	_die_on_this_floor(world)

	assert_true(world.descend(), "descend refused")
	assert_eq(world.depth, 5, "the return trip did not go back to floor 5")
	assert_eq(world.return_depth, 0, "the return trip was not consumed")

	assert_true(world.descend(), "descend refused")
	assert_eq(world.depth, 6, "descending from the returned-to floor did not go deeper")


func test_dying_shallower_than_the_deepest_floor_returns_to_where_you_were() -> void:
	# `deepest_depth` is the obvious field to reuse and the wrong one: a player
	# who reached 7, came back and died on 4 has been *to* 7, but is *on* 4, and
	# sending them to 7 would hand out progress that dying is not supposed to.
	var world: World = World.create_dungeon(4242, 7)
	# Set by hand: `create_dungeon` drops the player onto a floor without walking
	# them there, and only `descend()` advances `deepest_depth`. Standing on 7
	# having been to 7 is the state this test is about.
	world.deepest_depth = 7

	world.load_level(Dungeon.generate(world.get_seed(), 4))
	_die_on_this_floor(world)

	assert_eq(world.deepest_depth, 7, "the deepest floor reached should not move")
	assert_eq(world.return_depth, 4, "the return trip should be where the player died")
	assert_true(world.descend(), "descend refused")
	assert_eq(world.depth, 4, "death promoted the player to their deepest floor")


func test_dying_twice_returns_to_the_more_recent_floor() -> void:
	var world: World = World.create_dungeon(31337, 3)
	_die_on_this_floor(world)
	assert_true(world.descend(), "descend refused")
	assert_true(world.descend(), "descend refused")
	assert_eq(world.depth, 4, "fixture did not reach floor 4")

	_die_on_this_floor(world)
	assert_eq(world.return_depth, 4, "the second death kept the first death's floor")


func test_the_return_trip_survives_a_save_and_reload() -> void:
	# Dying and quitting must not charge the penalty twice.
	var world: World = World.create_dungeon(31337, 6)
	_die_on_this_floor(world)
	assert_true(SaveGame.save(world, TEST_SAVE), "save refused")

	var loaded: World = SaveGame.load_game(TEST_SAVE)
	assert_not_null(loaded, "save did not load")
	assert_eq(loaded.return_depth, 6, "the reloaded world forgot the return trip")
	assert_true(loaded.descend(), "descend refused")
	assert_eq(loaded.depth, 6, "the reloaded portal went back to the beginning")


## The world still has to work without a town — Phase 1 and 2's tests all build
## a hand-authored grid, which has no levels at all.
func test_a_hand_authored_world_still_respawns_in_place() -> void:
	var grid := TileGrid.new(20, 20, TileGrid.Cell.FLOOR)
	var world := World.new(7, grid, Vector2i(5, 5))
	world.player.pos = Vector2(12, 12)
	world.player.stats.apply_damage(world.player.stats.max_life)
	world.step_many(World.RESPAWN_DELAY_TICKS + 4)
	assert_true(world.player.is_alive(), "never respawned")
	assert_eq(world.player.tile(), Vector2i(5, 5), "should respawn on its own spawn tile")


# --- the stash (section 4.5) -------------------------------------------------

func test_the_stash_is_bigger_than_the_bag_and_survives_descending() -> void:
	var world: World = World.create_game(4242)
	assert_gt(world.stash.cell_count(), world.player.inventory.cell_count(),
		"the stash should hold more than the bag")

	var stored := Item.new(_bases().find(&"bone_charm"), 1)
	assert_true(world.stash.add(stored), "stash refused the item")
	assert_true(world.descend(), "descend refused")
	assert_true(world.stash.has(stored), "the stash lost its contents on descending")


# --- the vendor (section 4.5) ------------------------------------------------

func test_the_vendor_opens_with_stock() -> void:
	var world: World = World.create_game(4242)
	assert_gt(world.vendor.stock.size(), 0, "the shop is empty before any descent")


func test_the_vendor_pays_less_than_it_charges() -> void:
	var item := Item.new(_bases().find(&"broad_cleaver"), 10)
	item.rarity = Item.Rarity.RARE
	assert_lt(Vendor.buy_price(item), Vendor.sell_price(item),
		"the vendor would be a gold press")
	assert_gt(Vendor.buy_price(item), 0, "the vendor pays nothing")


func test_buying_moves_the_item_and_the_gold() -> void:
	var world: World = World.create_game(4242)
	var wanted: Item = world.vendor.stock[0]
	var price: int = Vendor.sell_price(wanted)
	world.player.add_gold(price + 100)
	var gold_before: int = world.player.gold

	assert_eq(world.vendor.sell_to(world.player, 0), "", "the sale was refused")
	assert_true(world.player.inventory.has(wanted), "the item never arrived")
	assert_eq(world.player.gold, gold_before - price, "the wrong amount of gold moved")
	assert_false(world.vendor.stock.has(wanted), "the item is still on the shelf")


func test_buying_without_the_gold_is_refused() -> void:
	var world: World = World.create_game(4242)
	world.player.gold = 0
	var shelf_before: int = world.vendor.stock.size()
	var refusal: String = world.vendor.sell_to(world.player, 0)
	assert_ne(refusal, "", "a sale with no gold was allowed")
	assert_eq(world.vendor.stock.size(), shelf_before, "the shelf changed anyway")


func test_selling_removes_the_item_and_pays() -> void:
	var world: World = World.create_game(4242)
	var junk := Item.new(_bases().find(&"corded_belt"), 2)
	assert_true(world.player.inventory.add(junk), "bag refused the fixture item")
	var gold_before: int = world.player.gold

	assert_eq(world.vendor.buy_from(world.player, junk), "", "the vendor refused to buy")
	assert_false(world.player.inventory.has(junk), "the item is still in the bag")
	assert_eq(world.player.gold, gold_before + Vendor.buy_price(junk), "wrong payment")


## Restocking on every visit would make the shop a slot machine — you re-roll
## until what you want appears, and nothing on the shelf ever matters.
func test_stock_rotates_on_a_schedule_not_on_every_visit() -> void:
	var world: World = World.create_game(4242)
	var opening: Array[Item] = world.vendor.stock.duplicate()

	assert_false(world.vendor.restock(4242, 0, 1, _bases(), _affixes()),
		"restocking twice in one rotation should be a no-op")
	assert_eq(world.vendor.stock.size(), opening.size(), "the shelf changed anyway")

	var later: int = Vendor.DESCENTS_PER_ROTATION
	assert_true(world.vendor.restock(4242, later, 5, _bases(), _affixes()),
		"the shelf never rotated")


func test_stock_is_reproducible_for_a_seed_and_rotation() -> void:
	var a := Vendor.new()
	var b := Vendor.new()
	var _ra: bool = a.restock(777, 6, 4, _bases(), _affixes())
	var _rb: bool = b.restock(777, 6, 4, _bases(), _affixes())
	assert_eq(a.stock.size(), b.stock.size(), "stock sizes diverged")
	for i: int in range(a.stock.size()):
		assert_eq(a.stock[i].base.id, b.stock[i].base.id,
			"shelf slot %d diverged for one seed and rotation" % i)


# --- the minimap (section 4.8) -----------------------------------------------

func test_the_map_fills_in_as_the_floor_is_walked() -> void:
	var world: World = World.create_dungeon(20260810, 1)
	var at_start: int = world.explored_count()
	assert_gt(at_start, 0, "the entrance should be visible on arrival")

	assert_true(world.request_move(world.level.exit), "move refused")
	world.step_many(World.TICK_RATE * 8)
	assert_gt(world.explored_count(), at_start, "walking revealed nothing")


func test_a_new_floor_starts_unexplored() -> void:
	var world: World = World.create_dungeon(20260810, 1)
	assert_true(world.request_move(world.level.exit), "move refused")
	world.step_many(World.TICK_RATE * 8)
	var before: int = world.explored_count()

	assert_true(world.descend(), "descend refused")
	assert_lt(world.explored_count(), before,
		"the new floor arrived already explored")
	assert_true(world.is_explored(world.player.tile()),
		"the tile the player is standing on should be explored")


# --- save and load (section 4.9) ---------------------------------------------

func test_a_save_round_trips_the_character() -> void:
	var world: World = World.create_game(31337)
	var _gained: int = world.player.gain_experience(LevelCurve.total_xp_for(7) + 30)
	world.player.add_gold(1234)
	world.player.attribute_points = 12
	assert_true(world.player.spend_attribute_point(StatKey.Key.MIGHT), "spend refused")

	assert_true(SaveGame.save(world, TEST_SAVE), "saving failed")
	var loaded: World = SaveGame.load_game(TEST_SAVE)
	assert_not_null(loaded, "the save did not load")
	if loaded == null:
		return

	assert_eq(loaded.get_seed(), world.get_seed(), "seed did not survive")
	assert_eq(loaded.player.level, world.player.level, "level did not survive")
	assert_eq(loaded.player.experience, world.player.experience, "experience did not survive")
	assert_eq(loaded.player.gold, world.player.gold, "gold did not survive")
	assert_eq(loaded.player.allocated_attributes.might,
		world.player.allocated_attributes.might, "attributes did not survive")
	assert_eq(loaded.player.stats.max_life, world.player.stats.max_life,
		"the rebuilt character has different stats")


func test_a_save_round_trips_items_and_where_they_sit() -> void:
	var world: World = World.create_game(31337)
	var rng := Rng.new(5)
	for _i: int in range(4):
		var rolled: Item = LootGen.roll_item(_bases(), _affixes(), 12, rng, 6.0)
		if rolled != null:
			var _added: bool = world.player.inventory.add(rolled)
	var stashed: Item = LootGen.roll_item(_bases(), _affixes(), 12, rng, 6.0)
	if stashed != null:
		var _s: bool = world.stash.add(stashed)

	var bag_before: int = world.player.inventory.item_count()
	var names_before: Array[String] = []
	for item: Item in world.player.inventory.items:
		names_before.append(item.display_name())
	var positions_before: Array[Vector2i] = world.player.inventory.positions.duplicate()

	assert_true(SaveGame.save(world, TEST_SAVE), "saving failed")
	var loaded: World = SaveGame.load_game(TEST_SAVE)
	assert_not_null(loaded, "the save did not load")
	if loaded == null:
		return

	assert_eq(loaded.player.inventory.item_count(), bag_before, "item count changed")
	assert_eq(loaded.stash.item_count(), world.stash.item_count(), "the stash changed")
	for i: int in range(loaded.player.inventory.items.size()):
		assert_eq(loaded.player.inventory.items[i].display_name(), names_before[i],
			"item %d came back different" % i)
		assert_eq(loaded.player.inventory.positions[i], positions_before[i],
			"item %d moved in the bag" % i)


func test_a_save_round_trips_equipment_and_its_stats() -> void:
	var world: World = World.create_game(31337)
	var armour := Item.new(_bases().find(&"quilted_jerkin"), 8)
	armour.sockets = 1
	var _e: bool = world.player.equip_from_inventory(armour)
	var gem := Item.new(_bases().find(&"ironheart_shard"), 8)
	var _a: bool = world.player.inventory.add(gem)
	var _s: bool = world.player.socket_gem(gem)
	var armour_before: int = world.player.stats.armor

	assert_true(SaveGame.save(world, TEST_SAVE), "saving failed")
	var loaded: World = SaveGame.load_game(TEST_SAVE)
	assert_not_null(loaded, "the save did not load")
	if loaded == null:
		return
	assert_eq(loaded.player.stats.armor, armour_before,
		"equipment or its socketed gem did not survive the round trip")


func test_a_save_round_trips_skill_ranks() -> void:
	var world: World = World.create_game(31337)
	var ironskin: Skill = world.classes.find_skill(&"s_tough_cookie")
	world.player.skill_points = 3
	for _i: int in range(3):
		var _spent: bool = world.player.spend_skill_point(ironskin)

	assert_true(SaveGame.save(world, TEST_SAVE), "saving failed")
	var loaded: World = SaveGame.load_game(TEST_SAVE)
	assert_not_null(loaded, "the save did not load")
	if loaded == null:
		return
	assert_eq(loaded.player.skills.rank_of(&"s_tough_cookie"), 3, "skill ranks did not survive")


func test_the_floor_is_regenerated_from_the_seed_not_stored() -> void:
	var world: World = World.create_dungeon(20260810, 5)
	var entrance_before: Vector2i = world.level.entrance
	assert_true(SaveGame.save(world, TEST_SAVE), "saving failed")

	var loaded: World = SaveGame.load_game(TEST_SAVE)
	assert_not_null(loaded, "the save did not load")
	if loaded == null:
		return
	assert_eq(loaded.depth, 5, "came back on the wrong floor")
	assert_eq(loaded.level.entrance, entrance_before,
		"the regenerated floor is not the floor that was saved")


## Section 4.9 asks for a versioned format with a migration path. A version 1
## save predates the town, so it has no stash and no vendor rotation.
func test_an_old_save_migrates_forward() -> void:
	var old := {
		"version": SaveGame.VERSION_INITIAL,
		"seed": 555,
		"depth": 3,
		"class_id": "warden",
		"character": {"level": 4, "experience": 400, "gold": 90},
		"inventory": {"width": 10, "height": 6, "items": []},
		"equipment": {},
	}
	var migrated: Dictionary = SaveGame.migrate(old)
	var migrated_version: int = migrated.get("version", -1)
	var migrated_deepest: int = migrated.get("deepest_depth", -1)
	assert_eq(migrated_version, SaveGame.CURRENT_VERSION, "did not migrate to current")
	assert_true(migrated.has("stash"), "migration did not add a stash")
	assert_true(migrated.has("vendor_rotation"), "migration did not add the vendor")
	assert_eq(migrated_deepest, 3, "deepest depth should fall back to the depth")

	var restored: World = SaveGame.restore(migrated)
	assert_not_null(restored, "a migrated save did not restore")
	if restored != null:
		assert_eq(restored.player.level, 4, "the migrated character is wrong")


## A save file is untrusted input (section 4.9). None of these should crash, and
## none should produce a character better than the rules allow.
func test_a_corrupt_or_edited_save_is_survived() -> void:
	assert_null(SaveGame.restore({}), "an empty save should not restore")
	assert_null(SaveGame.restore({"version": 2}), "a save with no seed should not restore")

	var edited := {
		"version": SaveGame.CURRENT_VERSION,
		"seed": 42,
		"depth": 1,
		"class_id": "warden",
		"character": {
			"level": 9999, "experience": -50, "gold": -10,
			"skills": {"w_ironskin": 9999, "does_not_exist": 3},
		},
		"inventory": {"items": [
			{"base": "no_such_base", "rarity": 3, "item_level": 5},
			{"base": "quilted_jerkin", "rarity": 99, "item_level": 5, "sockets": 99},
		]},
		"equipment": {"0": {"base": "notched_hatchet", "item_level": 5}},
	}
	var world: World = SaveGame.restore(edited)
	assert_not_null(world, "an edited save should still load, just sanely")
	if world == null:
		return

	assert_lte(world.player.level, LevelCurve.MAX_LEVEL, "level exceeded the cap")
	assert_gte(world.player.experience, 0, "negative experience survived")
	assert_gte(world.player.gold, 0, "negative gold survived")
	var ironskin: Skill = world.classes.find_skill(&"s_tough_cookie")
	assert_lte(world.player.skills.rank_of(&"s_tough_cookie"), ironskin.max_rank,
		"a skill went past its maximum rank")
	# The unknown base is dropped; the real one survives with sockets clamped.
	assert_eq(world.player.inventory.item_count(), 1, "the unknown base was not dropped")
	var jerkin: Item = world.player.inventory.items[0]
	assert_lte(jerkin.sockets, jerkin.base.max_sockets, "sockets exceeded the base's maximum")
	# A hatchet is a main-hand item, and position 0 is the head slot.
	assert_null(world.player.equipment.get_item(Equipment.Position.HEAD),
		"a weapon was equipped on the head")


func test_loading_with_no_save_file_returns_null() -> void:
	SaveGame.delete_save(TEST_SAVE)
	assert_false(SaveGame.has_save(TEST_SAVE), "the fixture save should be gone")
	assert_null(SaveGame.load_game(TEST_SAVE), "loading nothing should return null")

# --- the controls list ---------------------------------------------------------
#
# The options panel is where a player finds out which key does what, so a row
# that names a key the game does not listen for is a bug the player pays for and
# nothing else reports. These pin the panel to the actual InputMap.

func test_every_advertised_control_names_a_real_bound_action() -> void:
	for row: String in OptionsPanel.ACTION_ROWS:
		var parts: PackedStringArray = row.split("|")
		assert_eq(parts.size(), 2, "malformed control row: %s" % row)
		var action: String = parts[0]
		assert_true(InputMap.has_action(action),
			"the options panel advertises '%s', which is not an action" % action)
		assert_ne(OptionsPanel.key_label(action), "(unbound)",
			"action '%s' is advertised but bound to no key" % action)


func _options_panel() -> OptionsPanel:
	var panel := OptionsPanel.new()
	panel.settings_path = ""
	add_child_autofree(panel)
	panel.open()
	return panel


func test_activating_exit_to_menu_asks_for_the_menu_and_nothing_else() -> void:
	# Driven through activate_row rather than by clicking, because the rows are
	# real Buttons now and Button's own hit-testing is Godot's to test, not
	# this project's. What is worth pinning is that row N raises request N --
	# the enum and the labels are still hand-kept and can still drift.
	var panel: OptionsPanel = _options_panel()
	var fired: Array[String] = []
	panel.main_menu_requested.connect(func() -> void: fired.append("menu"))
	panel.save_requested.connect(func() -> void: fired.append("save"))
	panel.quit_requested.connect(func() -> void: fired.append("quit"))

	assert_true(panel.activate_row(OptionsPanel.Row.MAIN_MENU), "the row should exist")
	assert_eq(fired.size(), 1, "exactly one request should have been raised")
	if fired.size() == 1:
		assert_eq(fired[0], "menu", "the wrong row was activated")
	assert_true(panel.visible, "exit to menu should leave the panel up; main.gd changes scene")


func test_each_pause_row_raises_only_its_own_request() -> void:
	var panel: OptionsPanel = _options_panel()
	var fired: Array[String] = []
	panel.save_requested.connect(func() -> void: fired.append("save"))
	panel.main_menu_requested.connect(func() -> void: fired.append("menu"))
	panel.quit_requested.connect(func() -> void: fired.append("quit"))

	var _a: bool = panel.activate_row(OptionsPanel.Row.SAVE)
	var _b: bool = panel.activate_row(OptionsPanel.Row.QUIT)
	assert_eq(fired.size(), 2, "expected one signal per activated row")
	if fired.size() == 2:
		assert_eq(fired[0], "save", "the Save row raised the wrong request")
		assert_eq(fired[1], "quit", "the Quit row raised the wrong request")


func test_resume_closes_the_pause_menu() -> void:
	var panel: OptionsPanel = _options_panel()
	assert_true(panel.visible, "the panel should be open to begin with")
	var _ok: bool = panel.activate_row(OptionsPanel.Row.RESUME)
	assert_false(panel.visible, "Resume should close the panel")


func test_a_row_that_is_not_there_is_refused() -> void:
	var panel: OptionsPanel = _options_panel()
	var fired: int = 0
	panel.save_requested.connect(func() -> void: fired += 1)
	panel.main_menu_requested.connect(func() -> void: fired += 1)
	panel.quit_requested.connect(func() -> void: fired += 1)

	assert_false(panel.activate_row(-1), "a negative row should be refused")
	assert_false(panel.activate_row(OptionsPanel.ROW_COUNT), "a row past the end should be refused")
	assert_eq(fired, 0, "an out-of-range row raised a request")
	assert_true(panel.visible, "a refused row should not close the panel")


func test_the_pause_menu_is_built_from_real_buttons() -> void:
	# Section 4.8 asks for Control nodes in containers rather than absolute
	# positions. This panel used to draw its own rows and hit-test them against
	# the live cursor, which declined real clicks and let them fall through to
	# the game as move orders. A Button cannot have that bug.
	var panel: OptionsPanel = _options_panel()
	var buttons: int = 0
	for node: Node in _descendants(panel):
		if node is Button:
			buttons += 1
	assert_eq(buttons, OptionsPanel.ROW_COUNT, "expected one Button per row")

	var containers: int = 0
	for node: Node in _descendants(panel):
		if node is BoxContainer or node is MarginContainer:
			containers += 1
	assert_gt(containers, 0, "the panel should lay itself out with containers")


func _descendants(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	for child: Node in node.get_children():
		out.append(child)
		out.append_array(_descendants(child))
	return out


func test_every_pause_menu_row_is_drawn_and_labelled() -> void:
	# ROW_COUNT drives how many Buttons get built, and it is a hand-kept count of
	# an enum. Too few and a row simply is not there; too many and the extra
	# button carries an empty label and does nothing when pressed. Both look
	# like a UI that "just doesn\'t work", and neither raises anything.
	assert_eq(OptionsPanel.ROW_COUNT, OptionsPanel.Row.size(),
		"ROW_COUNT and the Row enum have drifted")
	for i: int in range(OptionsPanel.ROW_COUNT):
		assert_ne(OptionsPanel._row_label(i as OptionsPanel.Row), "",
			"pause menu row %d has no label" % i)


func test_the_mouse_goes_through_a_named_action() -> void:
	# Section 4.8: "all input goes through named actions, never hardcoded".
	# The mouse was the last hold-out, carried from Phase 1 to the UI pass.
	assert_true(InputMap.has_action("primary_action"), "primary_action is not bound")
	var found: bool = false
	for event: InputEvent in InputMap.action_get_events("primary_action"):
		var button := event as InputEventMouseButton
		if button != null and button.button_index == MOUSE_BUTTON_LEFT:
			found = true
	assert_true(found, "primary_action should carry the left mouse button")


func test_there_is_a_hotbar_action_for_every_slot() -> void:
	# The bar draws Hero.HOTBAR_SLOTS slots and main.gd polls one action per
	# slot. A slot with no action is a slot the player cannot reach, and it
	# looks exactly like a slot that is empty.
	for slot: int in range(Hero.HOTBAR_SLOTS):
		var action: String = "hotbar_%d" % (slot + 1)
		assert_true(InputMap.has_action(action), "%s is not bound" % action)
		assert_ne(OptionsPanel.key_label(action), "(unbound)",
			"%s exists but carries no key" % action)


func test_hotbar_keys_are_the_digits_in_order() -> void:
	# Bound by physical keycode, which serialises as a bare integer -- the same
	# trap that put save_game on F1 while the panel advertised F5.
	for slot: int in range(Hero.HOTBAR_SLOTS):
		assert_eq(OptionsPanel.key_label("hotbar_%d" % (slot + 1)), str(slot + 1),
			"hotbar slot %d is not on its own digit" % (slot + 1))


func test_save_is_bound_to_the_key_the_panel_advertises() -> void:
	# The regression that produced this test: save_game carried 4194332 (KEY_F1)
	# while the panel's hand-written text promised F5, so the advertised key
	# saved nothing and an undocumented one saved silently.
	assert_eq(OptionsPanel.key_label("save_game"), "F5",
		"save is not on F5; the controls list and project.godot have drifted")


func test_no_two_actions_share_a_key() -> void:
	# Two actions on one key means pressing it does both, and the panel would
	# still describe each of them as if it were alone.
	var seen := {}
	for row: String in OptionsPanel.ACTION_ROWS:
		var action: String = row.split("|")[0]
		var label: String = OptionsPanel.key_label(action)
		assert_false(seen.has(label),
			"'%s' is bound to both %s and %s" % [label, seen.get(label, ""), action])
		seen[label] = action
