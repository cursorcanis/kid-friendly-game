extends GutTest
## The town's two panels — the stash and the vendor's shop — driven by clicks.
## ARPG_SPEC.md section 4.5.
##
## `Vendor` and `Inventory` have been tested since Phase 4; what had never been
## exercised is the step in front of them, where a press becomes a point and a
## point becomes a shelf row. NOTES.md called that "the least-proven code in the
## phase" and it was: both panels hit-tested the *live cursor* rather than the
## event's own position. That is the pause menu's Phase 7 bug, still shipping in
## the only two panels no test had ever clicked — and invisible to a human,
## because a human's cursor really is sitting on the thing they just clicked.
##
## So these aim from somewhere the cursor is not. Measured against the panels as
## they were: the eight that move an item or trade one fail, and the remaining
## five — geometry and guards — pass either way, which is what makes them worth
## keeping rather than misleading.


const PANEL_SIZE := Vector2(880.0, 500.0)

## Where main.tscn puts both panels is irrelevant to the hit-test, but the size
## is not: the grid origins are measured from the panel's own top-left, so a
## panel sized differently from the real one is a different panel.


func _bases() -> ItemBaseTable:
	return LootTables.bases()


func _affixes() -> AffixTable:
	return LootTables.affixes()


func _item(base_id: StringName, level: int = 1) -> Item:
	return Item.new(_bases().find(base_id), level)


## A 1x1 ring — the smallest footprint, so it fits any grid these tests build.
func _ring() -> Item:
	return _item(&"copper_band")


func _hero() -> Hero:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	return hero


func _stash() -> Inventory:
	return Inventory.new(World.STASH_WIDTH, World.STASH_HEIGHT)


func _stocked_vendor() -> Vendor:
	var vendor := Vendor.new()
	assert_true(vendor.restock(1337, 0, 6, _bases(), _affixes()),
		"setup failed: the shelf did not stock")
	assert_gt(vendor.stock.size(), 0, "setup failed: the shelf stocked nothing")
	return vendor


func _stash_panel(hero: Hero, stash: Inventory, origin := Vector2.ZERO) -> StashPanel:
	var panel := StashPanel.new()
	panel.position = origin
	panel.size = PANEL_SIZE
	add_child_autofree(panel)
	panel.bind(hero, stash)
	panel.open()
	return panel


func _vendor_panel(hero: Hero, vendor: Vendor, origin := Vector2.ZERO) -> VendorPanel:
	var panel := VendorPanel.new()
	panel.position = origin
	panel.size = PANEL_SIZE
	add_child_autofree(panel)
	panel.bind(hero, vendor)
	panel.open()
	return panel


## Centre of one grid cell, asked of the same arithmetic the panel draws with.
func _cell_centre(origin: Vector2, cell: Vector2i) -> Vector2:
	return ItemGridView.cell_rect(origin, cell, Vector2i(1, 1)).get_center()


func _mouse(point: Vector2, pressed: bool = true) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	return event


# --- the stash (section 4.5) -------------------------------------------------

func test_clicking_a_bag_item_sends_it_to_the_stash() -> void:
	var hero: Hero = _hero()
	var stash: Inventory = _stash()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash)

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))

	assert_false(hero.inventory.has(ring), "the ring is still in the bag")
	assert_true(stash.has(ring), "the ring never reached the stash")


func test_clicking_a_stash_item_sends_it_back_to_the_bag() -> void:
	var hero: Hero = _hero()
	var stash: Inventory = _stash()
	var ring: Item = _ring()
	assert_true(stash.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash)

	panel._gui_input(_mouse(_cell_centre(panel._stash_origin(), Vector2i(0, 0))))

	assert_false(stash.has(ring), "the ring is still in the stash")
	assert_true(hero.inventory.has(ring), "the ring never reached the bag")


## The two grids sit side by side in one panel, and the click that moves an item
## one way is the same click that moves it the other. A panel that measured the
## stash column from the wrong origin would move an item out and then straight
## back in, which looks exactly like a click that did nothing.
func test_the_two_columns_do_not_overlap() -> void:
	var hero: Hero = _hero()
	var panel: StashPanel = _stash_panel(hero, _stash())
	var bag_far_corner: Vector2 = _cell_centre(
		panel._bag_origin(), Vector2i(hero.inventory.width - 1, 0))
	assert_lt(bag_far_corner.x, panel._stash_origin().x,
		"the bag's last column reaches into the stash's first")


## A refusal has to be *said*. A click that silently does nothing is the same
## experience as a broken panel.
func test_a_full_destination_refuses_and_says_why() -> void:
	var hero: Hero = _hero()
	# A one-cell stash with a ring already in it has no room for a second.
	var stash := Inventory.new(1, 1)
	assert_true(stash.add(_ring()), "setup failed")
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash)

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))

	assert_true(hero.inventory.has(ring), "the ring left a bag it could not leave")
	assert_eq(stash.item_count(), 1, "the full stash took it anyway")
	assert_string_contains(panel._refusal, "full", "the refusal was not reported")


func test_a_click_on_an_empty_cell_moves_nothing() -> void:
	var hero: Hero = _hero()
	var stash: Inventory = _stash()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash)

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(4, 3))))

	assert_true(hero.inventory.has(ring), "an empty cell moved an item elsewhere")
	assert_eq(stash.item_count(), 0, "the stash gained something from an empty cell")


## `main.gd` hides the panel rather than unbinding it, so a stale click that
## arrives after it closes must not still trade.
func test_a_closed_panel_ignores_clicks() -> void:
	var hero: Hero = _hero()
	var stash: Inventory = _stash()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash)
	panel.close()

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))

	assert_true(hero.inventory.has(ring), "a closed panel moved an item")


# --- the vendor (section 4.5) ------------------------------------------------

func test_clicking_a_shelf_row_buys_that_item() -> void:
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	var wanted: Item = vendor.stock[0]
	var price: int = Vendor.sell_price(wanted)
	hero.add_gold(price)
	var panel: VendorPanel = _vendor_panel(hero, vendor)

	panel._gui_input(_mouse(panel._row_rect(0).get_center()))

	assert_true(hero.inventory.has(wanted), "the purchase never reached the bag")
	assert_false(vendor.stock.has(wanted), "the item is still on the shelf")
	assert_eq(hero.gold, 0, "the wrong amount of gold changed hands")


func test_clicking_the_draught_row_buys_one_for_the_belt() -> void:
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	hero.add_gold(Vendor.POTION_PRICE)
	var before: int = hero.potions
	var panel: VendorPanel = _vendor_panel(hero, vendor)
	assert_true(Rect2(Vector2.ZERO, panel.size).encloses(panel._potion_rect()), "the row is off the panel")

	panel._gui_input(_mouse(panel._potion_rect().get_center()))

	assert_eq(hero.potions, before + 1, "no draught reached the belt")
	assert_eq(hero.gold, 0)
	assert_eq(vendor.stock.size(), Vendor.STOCK_SIZE, "a shelf item was bought instead")


func test_a_shelf_click_with_no_gold_is_refused_and_reported() -> void:
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	var wanted: Item = vendor.stock[0]
	var panel: VendorPanel = _vendor_panel(hero, vendor)
	assert_eq(hero.gold, 0, "setup failed: the fixture should be broke")

	panel._gui_input(_mouse(panel._row_rect(0).get_center()))

	assert_true(vendor.stock.has(wanted), "a pauper walked off with the item")
	assert_false(hero.inventory.has(wanted), "the item reached the bag unpaid for")
	assert_string_contains(panel._message, "gold", "the refusal was not reported")


func test_clicking_a_bag_item_sells_it() -> void:
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	var junk: Item = _ring()
	assert_true(hero.inventory.place(junk, Vector2i(0, 0)), "setup failed")
	var paid: int = Vendor.buy_price(junk)
	var panel: VendorPanel = _vendor_panel(hero, vendor)

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))

	assert_false(hero.inventory.has(junk), "the item is still in the bag")
	assert_eq(hero.gold, paid, "the sale paid the wrong amount")
	assert_string_contains(panel._message, "sold", "the sale was not reported")


## Worn gear is not in the bag, so the shop cannot reach it. Pinned because the
## panel's comment claims it and nothing else checks: a bag hit-test that read
## the equipment grid would sell the weapon out of the player's hands.
func test_the_shop_cannot_sell_what_is_being_worn() -> void:
	var hero: Hero = _hero()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.place(cap, Vector2i(0, 0)), "setup failed")
	assert_true(hero.equip_from_inventory(cap), "setup failed: the cap was not worn")
	var panel: VendorPanel = _vendor_panel(hero, _stocked_vendor())

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))

	assert_eq(hero.equipment.get_item(Equipment.Position.HEAD), cap,
		"the vendor bought the hat off the player's head")
	assert_eq(hero.gold, 0, "something was sold")


## Where the rows are drawn and where they are hit-tested are two functions, and
## the shelf is the one grid in the game that `ItemGridView` does not lay out.
func test_every_shelf_row_hit_tests_to_itself() -> void:
	var vendor: Vendor = _stocked_vendor()
	var panel: VendorPanel = _vendor_panel(_hero(), vendor)

	for row: int in range(vendor.stock.size()):
		assert_eq(panel._row_under(panel._row_rect(row).get_center()), row,
			"row %d does not hit-test to itself" % row)
	assert_eq(panel._row_under(Vector2(4.0, 4.0)), -1,
		"the header counts as a shelf row")
	assert_eq(panel._row_under(_cell_centre(panel._bag_origin(), Vector2i(0, 0))), -1,
		"a point in the bag counts as a shelf row")


# --- the whole path, through a real Viewport ---------------------------------
#
# Everything above hands the panel its events directly, which proves the panel
# reads the position it is given. It does not prove Godot gives it one: routing
# picks the control under the point and converts into that control's local
# space, and a panel that is right about local coordinates can still never be
# handed any. `push_input` is that routing, and it runs headlessly.

## The headless root viewport starts at 64x64; points outside it reach nothing.
const ROOT_SIZE := Vector2i(1280, 720)

## ...and even then only the left half delivers — see test_inventory.gd, where
## the limit was measured. Aiming past it produces an event that never arrives,
## which reads as a panel that ignored a click it was never sent.
const DELIVERABLE_X: float = 640.0

## Deliberately not (0,0): at the origin, local and viewport coordinates are the
## same number and the conversion under test is the identity.
const PANEL_ORIGIN := Vector2(60.0, 40.0)


func _push_click(point: Vector2) -> void:
	assert_lte(point.x, DELIVERABLE_X,
		"%s is past the headless input limit; the event would vanish and the " % str(point)
		+ "failure would look like a panel that ignored it")
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		get_tree().root.push_input(event)


func test_a_stash_click_routed_by_the_viewport_reaches_the_panel() -> void:
	get_tree().root.size = ROOT_SIZE
	var hero: Hero = _hero()
	var stash: Inventory = _stash()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash, PANEL_ORIGIN)
	await wait_physics_frames(2)

	_push_click(PANEL_ORIGIN + _cell_centre(panel._bag_origin(), Vector2i(0, 0)))
	await wait_physics_frames(2)

	assert_true(stash.has(ring),
		"a click routed through the viewport did not reach the stash panel")


func test_a_shelf_click_routed_by_the_viewport_reaches_the_panel() -> void:
	get_tree().root.size = ROOT_SIZE
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	var wanted: Item = vendor.stock[0]
	hero.add_gold(Vendor.sell_price(wanted))
	var panel: VendorPanel = _vendor_panel(hero, vendor, PANEL_ORIGIN)
	await wait_physics_frames(2)

	_push_click(PANEL_ORIGIN + panel._row_rect(0).get_center())
	await wait_physics_frames(2)

	assert_true(hero.inventory.has(wanted),
		"a click routed through the viewport did not reach the vendor panel")


# --- sound -------------------------------------------------------------------

## What each panel asked main.gd to play. A lambda appending to an array is
## fine here: it captures the array, which is the same object every call.
func _heard(panel: Control) -> Array[StringName]:
	var heard: Array[StringName] = []
	var _err: int = panel.connect(&"sound_requested",
		func(cue: StringName) -> void: heard.append(cue))
	return heard


func test_a_purchase_and_a_refusal_sound_different() -> void:
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	hero.add_gold(Vendor.sell_price(vendor.stock[0]))
	var panel: VendorPanel = _vendor_panel(hero, vendor)
	var heard: Array[StringName] = _heard(panel)

	panel._gui_input(_mouse(panel._row_rect(0).get_center()))
	panel._gui_input(_mouse(panel._row_rect(0).get_center()))

	assert_eq(heard, [&"coins", &"refuse"] as Array[StringName])


func test_a_sale_clinks() -> void:
	var hero: Hero = _hero()
	var vendor: Vendor = _stocked_vendor()
	assert_true(hero.inventory.place(_ring(), Vector2i(0, 0)), "setup failed")
	var panel: VendorPanel = _vendor_panel(hero, vendor)
	var heard: Array[StringName] = _heard(panel)

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))

	assert_eq(heard, [&"coins"] as Array[StringName])


func test_a_stash_move_is_heard_and_a_full_stash_refuses() -> void:
	var hero: Hero = _hero()
	var stash := Inventory.new(1, 1)
	assert_true(stash.place(_ring(), Vector2i(0, 0)), "setup failed")
	assert_true(hero.inventory.place(_ring(), Vector2i(0, 0)), "setup failed")
	var panel: StashPanel = _stash_panel(hero, stash)
	var heard: Array[StringName] = _heard(panel)

	panel._gui_input(_mouse(_cell_centre(panel._bag_origin(), Vector2i(0, 0))))
	assert_eq(heard, [&"refuse"] as Array[StringName], "the 1x1 stash is full")

	panel._gui_input(_mouse(_cell_centre(panel._stash_origin(), Vector2i(0, 0))))
	assert_eq(heard, [&"refuse", &"item_place"] as Array[StringName])
