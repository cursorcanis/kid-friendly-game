extends GutTest
## Grid inventory, equipment, the stats gear grants, and ground drops.
## ARPG_SPEC.md sections 4.5 and 4.6.


func _bases() -> ItemBaseTable:
	return LootTables.bases()


func _affixes() -> AffixTable:
	return LootTables.affixes()


func _item(base_id: StringName, level: int = 1) -> Item:
	return Item.new(_bases().find(base_id), level)


## A 1x1 ring, the smallest footprint there is.
func _ring() -> Item:
	return _item(&"copper_band")


## A 2x3 weapon, the largest.
func _hatchet() -> Item:
	return _item(&"notched_hatchet")


# --- grid placement ----------------------------------------------------------

func test_an_item_occupies_every_cell_of_its_footprint() -> void:
	var bag := Inventory.new(10, 6)
	var hatchet: Item = _hatchet()
	assert_true(bag.place(hatchet, Vector2i(2, 1)), "placement refused")

	var size: Vector2i = hatchet.grid_size()
	assert_gt(size.x * size.y, 1, "fixture should be a multi-cell item")
	for y: int in range(1, 1 + size.y):
		for x: int in range(2, 2 + size.x):
			assert_eq(bag.item_at(Vector2i(x, y)), hatchet,
				"cell %s should be covered" % str(Vector2i(x, y)))
	assert_null(bag.item_at(Vector2i(1, 1)), "cell left of the item should be free")
	assert_null(bag.item_at(Vector2i(2 + size.x, 1)), "cell right of the item should be free")
	assert_eq(bag.free_cells(), bag.cell_count() - size.x * size.y, "wrong free cell count")


func test_items_cannot_overlap() -> void:
	var bag := Inventory.new(10, 6)
	assert_true(bag.place(_hatchet(), Vector2i(0, 0)), "first placement refused")
	assert_false(bag.place(_hatchet(), Vector2i(1, 1)), "overlapping placement allowed")
	assert_eq(bag.item_count(), 1, "the refused item was added anyway")


func test_an_item_cannot_hang_off_the_edge() -> void:
	var bag := Inventory.new(10, 6)
	var hatchet: Item = _hatchet()
	var size: Vector2i = hatchet.grid_size()
	assert_false(bag.place(hatchet, Vector2i(bag.width - size.x + 1, 0)),
		"item placed past the right edge")
	assert_false(bag.place(hatchet, Vector2i(0, bag.height - size.y + 1)),
		"item placed past the bottom edge")
	assert_false(bag.place(hatchet, Vector2i(-1, 0)), "item placed at a negative column")
	assert_eq(bag.item_count(), 0, "a refused placement still added the item")


func test_first_fit_fills_row_by_row() -> void:
	var bag := Inventory.new(4, 4)
	var a: Item = _ring()
	var b: Item = _ring()
	assert_true(bag.add(a), "first add refused")
	assert_true(bag.add(b), "second add refused")
	assert_eq(bag.position_of(a), Vector2i(0, 0), "first item should land top-left")
	assert_eq(bag.position_of(b), Vector2i(1, 0), "second item should land beside the first")


func test_a_full_bag_refuses_more() -> void:
	var bag := Inventory.new(2, 2)
	for _i: int in range(4):
		assert_true(bag.add(_ring()), "a 2x2 bag should hold four rings")
	assert_false(bag.can_add(_ring()), "a full bag reported room")
	assert_false(bag.add(_ring()), "a full bag accepted a fifth ring")
	assert_eq(bag.item_count(), 4, "the refused ring was added anyway")


## Cells store an index into `items`, so removing from the middle has to
## reindex. Patching the cells by hand is the kind of thing that works until the
## bag has three items in it.
func test_removing_a_middle_item_leaves_the_others_addressable() -> void:
	var bag := Inventory.new(6, 2)
	var a: Item = _ring()
	var b: Item = _ring()
	var c: Item = _ring()
	assert_true(bag.add(a) and bag.add(b) and bag.add(c), "setup failed")
	var c_position: Vector2i = bag.position_of(c)

	assert_true(bag.remove(b), "remove refused")
	assert_eq(bag.item_count(), 2, "wrong count after removal")
	assert_false(bag.has(b), "removed item still present")
	assert_eq(bag.item_at(bag.position_of(a)), a, "first item no longer addressable")
	assert_eq(bag.item_at(c_position), c, "last item points at the wrong entry")
	assert_null(bag.item_at(bag.position_of(b)), "removed item still occupies cells")


func test_moving_an_item_onto_itself_is_allowed() -> void:
	var bag := Inventory.new(10, 6)
	var hatchet: Item = _hatchet()
	assert_true(bag.place(hatchet, Vector2i(0, 0)), "placement refused")
	# Overlaps its own old footprint, which must not count as a collision.
	assert_true(bag.move(hatchet, Vector2i(1, 0)), "move onto own footprint refused")
	assert_eq(bag.position_of(hatchet), Vector2i(1, 0), "move did not take effect")


func test_a_move_that_collides_leaves_the_item_where_it_was() -> void:
	var bag := Inventory.new(10, 6)
	var hatchet: Item = _hatchet()
	var ring: Item = _ring()
	assert_true(bag.place(hatchet, Vector2i(0, 0)), "setup failed")
	assert_true(bag.place(ring, Vector2i(5, 0)), "setup failed")
	assert_false(bag.move(ring, Vector2i(0, 0)), "collided move was allowed")
	assert_eq(bag.position_of(ring), Vector2i(5, 0), "refused move still moved the item")


# --- equipment ---------------------------------------------------------------

func test_an_item_only_fits_its_own_slot() -> void:
	var gear := Equipment.new()
	var returned: Item = gear.equip_at(_hatchet(), Equipment.Position.HEAD)
	assert_not_null(returned, "a mismatched item should be handed straight back")
	assert_false(gear.is_occupied(Equipment.Position.HEAD), "mismatched item was worn")


## Section 4.5 gives the character two ring slots, and both take the same ring.
func test_two_rings_can_be_worn_at_once() -> void:
	var gear := Equipment.new()
	var left: Item = _ring()
	var right: Item = _ring()
	assert_null(gear.equip(left), "first ring displaced something")
	assert_null(gear.equip(right), "second ring should fill the other hand, not displace")
	assert_eq(gear.get_item(Equipment.Position.RING_LEFT), left, "left ring missing")
	assert_eq(gear.get_item(Equipment.Position.RING_RIGHT), right, "right ring missing")

	# A third ring has nowhere free and must displace, not vanish.
	var third: Item = _ring()
	var displaced: Item = gear.equip(third)
	assert_eq(displaced, left, "third ring should displace the first")
	assert_eq(gear.get_item(Equipment.Position.RING_LEFT), third, "third ring not worn")


func test_equipping_over_something_returns_it() -> void:
	var gear := Equipment.new()
	var first: Item = _hatchet()
	var second: Item = _hatchet()
	assert_null(gear.equip(first), "first weapon displaced something")
	assert_eq(gear.equip(second), first, "second weapon did not return the first")
	assert_eq(gear.main_hand_weapon(), second, "wrong weapon equipped")


# --- gear changes the character ---------------------------------------------

func test_equipping_armour_raises_armour_and_unequipping_restores_it() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var bare: int = hero.stats.armor

	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.add(cap), "setup failed")
	assert_true(hero.equip_from_inventory(cap), "equip refused")
	assert_eq(hero.stats.armor, bare + cap.base.armor, "armour did not rise")

	assert_true(hero.unequip_to_inventory(Equipment.Position.HEAD), "unequip refused")
	assert_eq(hero.stats.armor, bare, "armour did not return to base")


## Stats are rebuilt from base plus gear, never mutated in place. Mutating would
## compound: equip twice, unequip once, keep half the bonus forever.
func test_repeated_equip_cycles_do_not_compound() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var bare_armour: int = hero.stats.armor
	var bare_life: int = hero.stats.max_life

	var cap: Item = _item(&"riveted_cap")
	cap.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 12.0))
	assert_true(hero.inventory.add(cap), "setup failed")

	for _i: int in range(5):
		assert_true(hero.equip_from_inventory(cap), "equip refused")
		assert_true(hero.unequip_to_inventory(Equipment.Position.HEAD), "unequip refused")

	assert_eq(hero.stats.armor, bare_armour, "armour drifted across equip cycles")
	assert_eq(hero.stats.max_life, bare_life, "life drifted across equip cycles")


func test_life_is_carried_across_a_gear_change_and_clamped() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	hero.stats.apply_damage(40)
	var wounded: int = hero.stats.life

	var cap: Item = _item(&"riveted_cap")
	cap.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 15.0))
	assert_true(hero.inventory.add(cap), "setup failed")
	assert_true(hero.equip_from_inventory(cap), "equip refused")
	assert_eq(hero.stats.life, wounded, "equipping a life item should not heal")

	assert_true(hero.unequip_to_inventory(Equipment.Position.HEAD), "unequip refused")
	assert_lte(hero.stats.life, hero.stats.max_life, "life left above the new maximum")


func test_a_weapon_replaces_the_unarmed_attack() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var unarmed_max: int = hero.attack.max_damage

	var hatchet: Item = _hatchet()
	assert_true(hero.inventory.add(hatchet), "setup failed")
	assert_true(hero.equip_from_inventory(hatchet), "equip refused")
	assert_eq(hero.attack.max_damage, hatchet.base.damage_max, "weapon damage not applied")
	assert_gt(hero.attack.max_damage, unarmed_max, "the hatchet should beat a fist")
	assert_eq(hero.attack.cooldown_ticks, hatchet.base.attack_cooldown_ticks,
		"weapon cooldown not applied")


## Section 4.3: cooldowns are counted in ticks. Attack speed has to shorten the
## tick count, not become a rate in seconds somewhere.
func test_attack_speed_shortens_the_cooldown_in_ticks() -> void:
	var hero := Hero.new()
	var hatchet: Item = _hatchet()
	assert_true(hero.inventory.add(hatchet), "setup failed")
	assert_true(hero.equip_from_inventory(hatchet), "equip refused")
	var slow: int = hero.attack.cooldown_ticks

	var ring: Item = _ring()
	ring.rolls.append(AffixRoll.new(_affixes().find(&"attack_speed_1"), 9.0))
	assert_true(hero.inventory.add(ring), "setup failed")
	assert_true(hero.equip_from_inventory(ring), "equip refused")
	assert_lt(hero.attack.cooldown_ticks, slow, "attack speed did not shorten the cooldown")
	assert_gt(hero.attack.cooldown_ticks, 0, "cooldown fell to zero or below")


func test_percentage_affixes_convert_into_stats_fractions() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var base_crit: float = hero.stats.crit_chance

	var ring: Item = _ring()
	ring.rolls.append(AffixRoll.new(_affixes().find(&"crit_chance_1"), 3.0))
	assert_true(hero.inventory.add(ring), "setup failed")
	assert_true(hero.equip_from_inventory(ring), "equip refused")
	# +3% on the affix must land as +0.03 on Stats, which stores a fraction.
	assert_almost_eq(hero.stats.crit_chance, base_crit + 0.03, 0.0001,
		"a percentage affix did not convert to a fraction")


func test_movement_speed_affixes_change_speed() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var base_speed: float = hero.speed

	var boots: Item = _item(&"traveller_boots")
	boots.rolls.append(AffixRoll.new(_affixes().find(&"move_speed_1"), 8.0))
	assert_true(hero.inventory.add(boots), "setup failed")
	assert_true(hero.equip_from_inventory(boots), "equip refused")
	assert_almost_eq(hero.speed, base_speed * 1.08, 0.001, "movement speed not applied")


## Swapping a piece already in the bag always has room, because taking it out
## frees exactly the footprint the displaced piece needs — every base in a given
## slot is the same size. Worth pinning so a future base with an odd footprint
## turns this into a real case rather than a surprise.
func test_swapping_gear_out_of_the_bag_always_has_room() -> void:
	var hero := Hero.new()
	hero.inventory = Inventory.new(2, 2)
	hero.refresh_from_equipment()

	var worn: Item = _ring()
	assert_true(hero.inventory.add(worn), "setup failed")
	assert_true(hero.equip_from_inventory(worn), "setup failed")
	var second: Item = _ring()
	var _filled: Item = hero.equipment.equip_at(second, Equipment.Position.RING_RIGHT)

	var incoming: Item = _ring()
	assert_true(hero.inventory.add(incoming), "setup failed")
	while hero.inventory.can_add(_ring()):
		assert_true(hero.inventory.add(_ring()), "setup failed")

	assert_true(hero.equip_from_inventory(incoming), "a same-size swap was refused")
	assert_eq(hero.equipment.get_item(Equipment.Position.RING_LEFT), incoming,
		"the incoming ring was not worn")
	assert_true(hero.inventory.has(worn), "the displaced ring did not reach the bag")


## Swapping gear must never destroy an item. An item arriving from outside the
## bag — a future pick-up-and-wear, or a vendor purchase in Phase 7 — frees
## nothing, so a displaced piece needs net-new space and the swap has to be
## refused outright rather than eating either item.
func test_a_swap_with_nowhere_to_put_the_displaced_piece_is_refused() -> void:
	var hero := Hero.new()
	hero.inventory = Inventory.new(2, 2)

	var left: Item = _ring()
	var right: Item = _ring()
	var _a: Item = hero.equipment.equip_at(left, Equipment.Position.RING_LEFT)
	var _b: Item = hero.equipment.equip_at(right, Equipment.Position.RING_RIGHT)
	hero.refresh_from_equipment()

	while hero.inventory.can_add(_ring()):
		assert_true(hero.inventory.add(_ring()), "setup failed")
	var before: int = hero.inventory.item_count()

	# `incoming` is deliberately NOT in the bag.
	var incoming: Item = _ring()
	assert_false(hero.equip_from_inventory(incoming),
		"a swap with nowhere to put the displaced item was allowed")
	assert_eq(hero.equipment.get_item(Equipment.Position.RING_LEFT), left,
		"the worn ring was disturbed by a refused swap")
	assert_eq(hero.inventory.item_count(), before, "bag contents changed on a refused swap")
	assert_false(hero.inventory.has(incoming), "the refused item was stored anyway")


# --- tooltips ----------------------------------------------------------------
#
# Not a rendering test: ItemTooltip is a text builder with no Node in it, and
# the comparison is the part with real logic. Section 4.5 asks for tooltips
# showing rolled values and a comparison against the equipped item.

func test_a_tooltip_lists_every_rolled_value() -> void:
	var cap: Item = _item(&"riveted_cap", 12)
	cap.rarity = Item.Rarity.RARE
	cap.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 13.0))
	cap.rolls.append(AffixRoll.new(_affixes().find(&"res_fire_1"), 9.0))

	var text: String = ItemTooltip.build(cap)
	assert_string_contains(text, cap.display_name())
	assert_string_contains(text, "Rare")
	assert_string_contains(text, "ilvl 12")
	assert_string_contains(text, "+13")
	assert_string_contains(text, "Life")
	assert_string_contains(text, "+9%")
	assert_string_contains(text, "Fire Resistance")


func test_a_tooltip_against_an_empty_slot_says_so() -> void:
	var gear := Equipment.new()
	var text: String = ItemTooltip.build(_item(&"riveted_cap"), gear)
	assert_string_contains(text, "nothing equipped")


func test_a_tooltip_shows_the_difference_against_the_worn_item() -> void:
	var gear := Equipment.new()
	var worn: Item = _item(&"riveted_cap")
	worn.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 10.0))
	var _displaced: Item = gear.equip(worn)

	var candidate: Item = _item(&"riveted_cap")
	candidate.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 16.0))

	var text: String = ItemTooltip.compare(candidate, gear)
	assert_string_contains(text, "vs ")
	assert_string_contains(text, "+6")
	assert_string_contains(text, "Life")


## A new ring should be compared against the ring it would actually replace —
## the weaker of the two worn. Comparing against the stronger one would report a
## genuine upgrade as a downgrade.
func test_a_ring_is_compared_against_the_weaker_worn_ring() -> void:
	var gear := Equipment.new()
	var strong: Item = _ring()
	strong.rarity = Item.Rarity.RARE
	strong.rolls.append(AffixRoll.new(_affixes().find(&"life_2"), 30.0))
	var weak: Item = _ring()
	weak.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 8.0))

	var _a: Item = gear.equip_at(strong, Equipment.Position.RING_LEFT)
	var _b: Item = gear.equip_at(weak, Equipment.Position.RING_RIGHT)

	var candidate: Item = _ring()
	candidate.rolls.append(AffixRoll.new(_affixes().find(&"life_1"), 15.0))

	var text: String = ItemTooltip.compare(candidate, gear)
	assert_string_contains(text, weak.display_name())
	# +15 against the weak ring's +8 is an upgrade of 7.
	assert_string_contains(text, "+7")


func test_a_tooltip_compares_weapon_top_end_damage() -> void:
	var gear := Equipment.new()
	var worn: Item = _hatchet()
	var _displaced: Item = gear.equip(worn)

	var better: Item = _hatchet()
	better.rolls.append(AffixRoll.new(_affixes().find(&"phys_1"), 5.0))

	var text: String = ItemTooltip.compare(better, gear)
	assert_string_contains(text, "top-end damage")
	assert_string_contains(text, "+5")


func test_identical_items_compare_as_identical() -> void:
	var gear := Equipment.new()
	var worn: Item = _item(&"riveted_cap")
	var _displaced: Item = gear.equip(worn)
	var same: Item = _item(&"riveted_cap")
	assert_string_contains(ItemTooltip.compare(same, gear), "identical")


# --- drops -------------------------------------------------------------------

func _arena_world() -> World:
	var grid := TileGrid.new(20, 20, TileGrid.Cell.WALL)
	grid.fill_rect(Rect2i(0, 0, 20, 20), TileGrid.Cell.FLOOR)
	return World.new(4242, grid, Vector2i(5, 5))


func test_gold_is_collected_by_walking_over_it() -> void:
	var world: World = _arena_world()
	var before: int = world.player.gold
	world.ground.append(GroundItem.of_gold(37, Vector2i(8, 5), 0))

	assert_true(world.request_move(Vector2i(8, 5)), "move refused")
	world.step_many(World.TICK_RATE * 3)

	assert_eq(world.player.gold, before + 37, "gold was not picked up")
	assert_eq(world.ground.size(), 0, "the pile is still on the floor")


func test_items_are_collected_by_walking_over_them() -> void:
	var world: World = _arena_world()
	var ring: Item = _ring()
	world.ground.append(GroundItem.of_item(ring, Vector2i(8, 5), 0))

	assert_true(world.request_move(Vector2i(8, 5)), "move refused")
	world.step_many(World.TICK_RATE * 3)

	assert_true(world.player.inventory.has(ring), "the item never reached the bag")
	assert_eq(world.ground.size(), 0, "the item is still on the floor")


## A full bag must leave the item lying there rather than eating it.
func test_a_drop_that_does_not_fit_stays_on_the_floor() -> void:
	var world: World = _arena_world()
	world.player.inventory = Inventory.new(1, 1)
	assert_true(world.player.inventory.add(_ring()), "setup failed")

	var ring: Item = _ring()
	world.ground.append(GroundItem.of_item(ring, Vector2i(8, 5), 0))
	assert_true(world.request_move(Vector2i(8, 5)), "move refused")
	world.step_many(World.TICK_RATE * 3)

	assert_eq(world.ground.size(), 1, "the drop vanished into a full bag")
	assert_false(world.player.inventory.has(ring), "the drop was picked up anyway")


## A monster killed half a tile over a boundary rounds onto the wall beside it,
## and its loot used to land there: on a tile the player can never stand on, so
## it could never be picked up. Seen in play as a named drop lying against a wall
## that clicking did nothing to.
func test_a_kill_beside_a_wall_drops_its_loot_on_the_floor() -> void:
	var world: World = _arena_world()
	world.grid.set_cell(Vector2i(10, 5), TileGrid.Cell.WALL)
	var monster: Monster = Monster.make_shambler(Vector2i(9, 5), 5)
	monster.pos = Vector2(9.6, 5.0)
	monster.loot_bonus = 20.0
	assert_eq(monster.tile(), Vector2i(10, 5), "setup: the monster should round onto the wall")

	for i: int in range(50):
		world._roll_drops(monster)
	assert_gt(world.ground.size(), 0, "setup: no drops to check")
	for drop: GroundItem in world.ground:
		assert_true(world.grid.is_walkable(drop.tile),
			"a drop landed on a wall at %s, where it can never be picked up" % drop.tile)


func test_killing_monsters_eventually_drops_loot() -> void:
	var world: World = _arena_world()
	var drops: int = 0
	var rng := Rng.new(5)
	for i: int in range(400):
		var monster: Monster = Monster.make_shambler(Vector2i(9, 9), 5)
		var rolled: Array[GroundItem] = DropRoller.roll_drops(
			monster, world.bases, world.affixes, rng, i)
		drops += rolled.size()
	assert_gt(drops, 0, "400 kills produced no drops at all")


func test_a_rare_monster_drops_more_than_a_common_one() -> void:
	var world: World = _arena_world()
	assert_gt(_drop_total(world, 1.0, 1000), 0, "commons never dropped anything")
	assert_gt(_drop_total(world, 3.0, 1000), _drop_total(world, 1.0, 1000),
		"a rare monster's loot bonus did not increase its drops")


func _drop_total(world: World, luck: float, kills: int) -> int:
	var rng := Rng.new(88)
	var total: int = 0
	for i: int in range(kills):
		var monster: Monster = Monster.make_shambler(Vector2i(9, 9), 6)
		monster.loot_bonus = luck
		total += DropRoller.roll_drops(monster, world.bases, world.affixes, rng, i).size()
	return total


func test_descending_leaves_the_floor_behind() -> void:
	var world: World = World.create_dungeon(31, 1)
	var left: GroundItem = GroundItem.of_gold(10, world.player.tile(), 0)
	world.ground.append(left)
	assert_true(world.descend(), "descend refused")
	# The new floor may hold loot of its own (a stocked vault); what must not be
	# there is the drop from the floor above.
	assert_false(world.ground.has(left), "a drop followed the player down the stairs")


func test_the_player_starts_with_a_weapon() -> void:
	var world: World = World.create_dungeon(7, 1)
	assert_not_null(world.player.equipment.main_hand_weapon(),
		"the player should open with a weapon in hand")
	assert_gt(world.player.attack.max_damage, world.player.base_attack.max_damage,
		"the starting weapon should beat bare hands")


# --- dragging items around ---------------------------------------------------
#
# ItemDrag holds the whole press/move/release story and no Node, so these drive
# it directly against a real Hero with no scene tree. What InventoryPanel adds
# is the two grid origins — supplied here as constants — and the drawing.

## Far enough apart that no point can be inside both grids, which is what the
## panel's own layout guarantees at any bag width.
const BAG_ORIGIN := Vector2(14.0, 110.0)
const EQUIP_ORIGIN := Vector2(400.0, 110.0)


func _at(origin: Vector2, cell: Vector2i) -> Vector2:
	return ItemGridView.cell_rect(origin, cell, Vector2i(1, 1)).get_center()


func _bag_at(cell: Vector2i) -> Vector2:
	return _at(BAG_ORIGIN, cell)


func _slot_at(position: Equipment.Position) -> Vector2:
	return _at(EQUIP_ORIGIN, ItemGridView.equipment_cell(position))


func _drag_for(hero: Hero) -> ItemDrag:
	var drag := ItemDrag.new()
	drag.bind(hero, BAG_ORIGIN, EQUIP_ORIGIN)
	return drag


## Press, move, release — the whole gesture, so no test has to spell it out.
func _drag_from_to(drag: ItemDrag, from: Vector2, to: Vector2) -> ItemDrag.Result:
	assert_true(drag.press(from), "the press landed on nothing")
	drag.motion(to)
	assert_true(drag.is_dragging(), "the gesture never became a drag")
	return drag.release(to)


func test_dragging_an_item_across_the_bag_moves_it() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(0, 0)), _bag_at(Vector2i(5, 3))),
		ItemDrag.Result.MOVED, "the drop did not report a move")
	assert_eq(hero.inventory.position_of(ring), Vector2i(5, 3), "the ring did not move")


## The reason ItemDrag exists at all: Inventory.move() has had no caller since
## Phase 4 because nothing in the UI could name a destination cell.
func test_a_drag_is_the_only_thing_that_can_choose_a_cell() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.add(ring), "setup failed")
	var landed: Vector2i = hero.inventory.position_of(ring)
	assert_eq(landed, Vector2i(0, 0), "first_fit should take the corner")

	var drag: ItemDrag = _drag_for(hero)
	var _moved: ItemDrag.Result = _drag_from_to(
		drag, _bag_at(landed), _bag_at(Vector2i(9, 5)))
	assert_eq(hero.inventory.position_of(ring), Vector2i(9, 5),
		"the far corner is unreachable by any click")


## A press and release in the same place is still a click. Without the movement
## threshold every click becomes a drop onto the cell the item is already in,
## and clicking a helmet to wear it silently stops working.
func test_a_press_and_release_that_never_moved_still_equips() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.place(cap, Vector2i(0, 0)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	var point: Vector2 = _bag_at(Vector2i(0, 0))
	assert_true(drag.press(point), "the press landed on nothing")
	assert_false(drag.is_dragging(), "a press on its own is not a drag")
	assert_eq(drag.release(point), ItemDrag.Result.EQUIPPED, "the click did not equip")
	assert_eq(hero.equipment.get_item(Equipment.Position.HEAD), cap, "the cap is not worn")


## A tremor short of the threshold is still a click, not a drop.
func test_a_press_that_barely_moves_is_still_a_click() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.place(cap, Vector2i(0, 0)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	var point: Vector2 = _bag_at(Vector2i(0, 0))
	assert_true(drag.press(point), "the press landed on nothing")
	drag.motion(point + Vector2(ItemDrag.THRESHOLD - 1.0, 0.0))
	assert_false(drag.is_dragging(), "a sub-threshold wobble became a drag")
	assert_eq(drag.release(point), ItemDrag.Result.EQUIPPED, "the click did not equip")


## An item grabbed by its middle must land with that cell under the cursor. Drop
## it by its top-left instead and every item jumps up and left by its own size,
## which also makes it refuse near the top edge for no visible reason.
func test_an_item_keeps_the_grip_it_was_picked_up_by() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var hatchet: Item = _hatchet()
	assert_true(hero.inventory.place(hatchet, Vector2i(0, 0)), "setup failed")
	assert_eq(hatchet.grid_size(), Vector2i(2, 3), "fixture is not the 2x3 weapon")

	var drag: ItemDrag = _drag_for(hero)
	# Grabbed by its bottom-right cell, then dropped with the cursor on (4,4).
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(1, 2)), _bag_at(Vector2i(4, 4))),
		ItemDrag.Result.MOVED, "the drop did not report a move")
	assert_eq(hero.inventory.position_of(hatchet), Vector2i(3, 2),
		"the grabbed cell did not stay under the cursor")


func test_a_drop_onto_an_occupied_cell_leaves_the_item_where_it_was() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var moving: Item = _ring()
	var blocker: Item = _ring()
	assert_true(hero.inventory.place(moving, Vector2i(0, 0)), "setup failed")
	assert_true(hero.inventory.place(blocker, Vector2i(4, 4)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(0, 0)), _bag_at(Vector2i(4, 4))),
		ItemDrag.Result.REFUSED, "an overlapping drop was allowed")
	assert_eq(hero.inventory.position_of(moving), Vector2i(0, 0), "the ring did not go home")
	assert_eq(hero.inventory.position_of(blocker), Vector2i(4, 4), "the blocker moved")
	assert_ne(drag.message(), "", "a refusal that says nothing reads as a broken panel")


## The cursor is over the grid but the footprint hangs off the right edge. The
## 1x1 case cannot reach this — only an item wider than one cell can.
func test_a_footprint_that_hangs_off_the_edge_is_refused() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var hatchet: Item = _hatchet()
	assert_true(hero.inventory.place(hatchet, Vector2i(0, 0)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(0, 0)),
		_bag_at(Vector2i(hero.inventory.width - 1, 0))),
		ItemDrag.Result.REFUSED, "an item was placed half off the grid")
	assert_eq(hero.inventory.position_of(hatchet), Vector2i(0, 0), "the axe did not go home")


## Dropping outside both grids is a cancel, not an error — letting go somewhere
## harmless is how a player backs out of a drag they changed their mind about.
func test_a_drop_outside_the_grids_puts_the_item_back_without_complaining() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(2, 2)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(2, 2)), Vector2(4.0, 4.0)),
		ItemDrag.Result.NOTHING, "a drop on the chrome should be a quiet cancel")
	assert_eq(hero.inventory.position_of(ring), Vector2i(2, 2), "the ring did not go home")
	assert_eq(drag.message(), "", "backing out of a drag should not be reported as a refusal")


func test_dragging_a_worn_item_onto_a_cell_takes_it_off_there() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.add(cap), "setup failed")
	assert_true(hero.equip_from_inventory(cap), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _slot_at(Equipment.Position.HEAD), _bag_at(Vector2i(7, 4))),
		ItemDrag.Result.UNEQUIPPED, "the drop did not report an unequip")
	assert_eq(hero.inventory.position_of(cap), Vector2i(7, 4),
		"the cap did not land in the cell it was dropped on")
	assert_false(hero.equipment.is_occupied(Equipment.Position.HEAD), "the cap is still worn")


## Refused as a whole. Half-unequipping would leave the item gone from the slot
## and absent from the bag.
func test_an_unequip_onto_an_occupied_cell_leaves_the_item_worn() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.add(cap), "setup failed")
	assert_true(hero.equip_from_inventory(cap), "setup failed")
	var blocker: Item = _ring()
	assert_true(hero.inventory.place(blocker, Vector2i(7, 4)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _slot_at(Equipment.Position.HEAD), _bag_at(Vector2i(7, 4))),
		ItemDrag.Result.REFUSED, "the piece came off onto an occupied cell")
	assert_eq(hero.equipment.get_item(Equipment.Position.HEAD), cap, "the cap came off anyway")
	assert_false(hero.inventory.has(cap), "the cap is both worn and in the bag")


## The capability a click cannot express: with both fingers full,
## `equip_from_inventory` always displaces the left ring, so the right one is
## unreplaceable by clicking.
func test_a_drag_onto_the_right_ring_replaces_that_ring() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var left: Item = _ring()
	var right: Item = _ring()
	var _l: Item = hero.equipment.equip_at(left, Equipment.Position.RING_LEFT)
	var _r: Item = hero.equipment.equip_at(right, Equipment.Position.RING_RIGHT)
	var incoming: Item = _ring()
	assert_true(hero.inventory.place(incoming, Vector2i(0, 0)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(0, 0)),
		_slot_at(Equipment.Position.RING_RIGHT)),
		ItemDrag.Result.EQUIPPED, "the drop did not report an equip")
	assert_eq(hero.equipment.get_item(Equipment.Position.RING_RIGHT), incoming,
		"the dropped-on finger was not the one that changed")
	assert_eq(hero.equipment.get_item(Equipment.Position.RING_LEFT), left,
		"the other finger was disturbed")
	assert_true(hero.inventory.has(right), "the displaced ring did not reach the bag")


## Dropping a helmet on the boot slot is a miss, not an instruction to wear it
## on the feet.
func test_a_drop_onto_a_slot_the_item_does_not_belong_in_is_refused() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.place(cap, Vector2i(0, 0)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_eq(_drag_from_to(drag, _bag_at(Vector2i(0, 0)),
		_slot_at(Equipment.Position.MAIN_HAND)),
		ItemDrag.Result.REFUSED, "a helmet was worn in the weapon hand")
	assert_true(hero.inventory.has(cap), "the cap left the bag anyway")
	assert_false(hero.equipment.is_occupied(Equipment.Position.MAIN_HAND), "the cap was worn")


## Every piece of state derived from input in this project needs a reset path
## that is not "wait for the matching button-up" — Phase 1 lost an afternoon to
## a mouse latch that had no other exit and a focus change that ate the release.
func test_a_cancelled_drag_puts_the_item_back() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(1, 1)), "setup failed")

	var drag: ItemDrag = _drag_for(hero)
	assert_true(drag.press(_bag_at(Vector2i(1, 1))), "the press landed on nothing")
	drag.motion(_bag_at(Vector2i(6, 3)))
	assert_true(drag.is_dragging(), "the gesture never became a drag")

	drag.cancel()
	assert_false(drag.is_dragging(), "the drag survived being cancelled")
	assert_null(drag.held_item(), "a cancelled drag is still holding something")
	assert_eq(drag.release(_bag_at(Vector2i(6, 3))), ItemDrag.Result.NOTHING,
		"a release after a cancel did something")
	assert_eq(hero.inventory.position_of(ring), Vector2i(1, 1), "the ring moved anyway")


func test_a_press_on_an_empty_cell_grabs_nothing() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var drag: ItemDrag = _drag_for(hero)
	assert_false(drag.press(_bag_at(Vector2i(3, 3))), "an empty cell was grabbed")
	assert_false(drag.press(_slot_at(Equipment.Position.HEAD)), "an empty slot was grabbed")
	assert_eq(drag.release(_bag_at(Vector2i(0, 0))), ItemDrag.Result.NOTHING,
		"releasing a press that grabbed nothing did something")


# --- the geometry both the drag and the drawing read -------------------------

## A point in the 2px seam between two cells belongs to the cell above and left
## of it rather than to nothing. A drop refused because the cursor was two
## pixels into a seam reads as the panel ignoring the player.
func test_a_point_in_the_seam_belongs_to_a_cell() -> void:
	var origin := Vector2.ZERO
	assert_eq(ItemGridView.cell_under(origin, Vector2(ItemGridView.CELL + 1.0, 1.0)),
		Vector2i(0, 0), "a seam point should not fall between cells")
	assert_eq(ItemGridView.cell_under(origin,
		Vector2(ItemGridView.CELL + ItemGridView.CELL_GAP + 1.0, 1.0)),
		Vector2i(1, 0), "the cell past the seam is the next one")


## Off the grid comes back negative rather than clamped, so a caller can tell
## "outside" from "the first cell".
func test_a_point_before_the_grid_reports_a_negative_cell() -> void:
	var cell: Vector2i = ItemGridView.cell_under(Vector2(100.0, 100.0), Vector2(90.0, 90.0))
	assert_lt(cell.x, 0, "a point left of the grid should be negative")
	assert_lt(cell.y, 0, "a point above the grid should be negative")


## The equipment layout moved from the panel into ItemGridView so the drag's
## hit-test and the panel's drawing read one copy of it. Two slots sharing a
## cell would make one of them unclickable.
func test_every_worn_position_has_its_own_cell() -> void:
	var seen: Array[Vector2i] = []
	for slot: int in range(Equipment.POSITION_COUNT):
		var cell: Vector2i = ItemGridView.equipment_cell(slot as Equipment.Position)
		assert_false(seen.has(cell), "%s shares a cell with an earlier slot" % [
			Equipment.position_name(slot as Equipment.Position)])
		seen.append(cell)
		assert_eq(ItemGridView.equipment_position_under(EQUIP_ORIGIN, _at(EQUIP_ORIGIN, cell)),
			slot, "the hit-test disagrees with the layout")


# --- the panel that drives the drag ------------------------------------------
#
# ItemDrag holds the behaviour, but the panel is where a press turns into a
# point, and that translation is exactly where the pause menu's Phase 7 bug
# lived: it hit-tested the live cursor instead of the event's own position, so
# every click was declined and fell through to the game as a move order.
#
# `InventoryPanel.new()` works because the tooltip is built in _ready() rather
# than authored into main.tscn.

func _panel(hero: Hero) -> InventoryPanel:
	var panel := InventoryPanel.new()
	# Sized like the rect main.tscn gives it, so the grid origins — and hence
	# every point below — are the ones the player would be clicking.
	panel.size = Vector2(700.0, 440.0)
	add_child_autofree(panel)
	panel.bind(hero)
	panel.toggle()
	return panel


func _mouse(point: Vector2, pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	return event


## The panel's own bag geometry, so the test aims where the panel draws rather
## than at a second copy of the arithmetic.
func _panel_bag_at(cell: Vector2i) -> Vector2:
	return _at(Vector2(14.0, 110.0), cell)


func test_the_panel_reads_the_press_position_from_the_event() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: InventoryPanel = _panel(hero)

	# The cursor is nowhere near either point — which is the whole test. Reading
	# `get_local_mouse_position()` here would grab nothing and move nothing.
	panel._gui_input(_mouse(_panel_bag_at(Vector2i(0, 0)), true))
	panel._drag.motion(_panel_bag_at(Vector2i(6, 2)))
	panel._gui_input(_mouse(_panel_bag_at(Vector2i(6, 2)), false))

	assert_eq(hero.inventory.position_of(ring), Vector2i(6, 2),
		"the panel did not carry the press through to a move")


func test_the_panel_still_equips_on_a_plain_click() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.place(cap, Vector2i(0, 0)), "setup failed")
	var panel: InventoryPanel = _panel(hero)

	var point: Vector2 = _panel_bag_at(Vector2i(0, 0))
	panel._gui_input(_mouse(point, true))
	panel._gui_input(_mouse(point, false))
	assert_eq(hero.equipment.get_item(Equipment.Position.HEAD), cap,
		"a click that never moved stopped equipping")


## Closing the bag mid-drag has to put the item down. Reopening it to find a
## drag still live, with a button that came up long ago, is the same class of
## stuck-input bug as Phase 1's hold-to-move latch.
func test_closing_the_panel_ends_any_drag_in_progress() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: InventoryPanel = _panel(hero)

	panel._gui_input(_mouse(_panel_bag_at(Vector2i(0, 0)), true))
	panel._drag.motion(_panel_bag_at(Vector2i(5, 5)))
	assert_true(panel._drag.is_dragging(), "setup failed: no drag to interrupt")

	panel.toggle()
	assert_false(panel._drag.is_dragging(), "the drag outlived the panel closing")
	assert_eq(hero.inventory.position_of(ring), Vector2i(0, 0), "the ring moved anyway")


func test_the_panel_builds_its_own_tooltip() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var panel: InventoryPanel = _panel(hero)
	var tooltip: PanelContainer = panel.get_node_or_null("Tooltip") as PanelContainer
	assert_not_null(tooltip, "the panel did not build a tooltip")
	assert_false(tooltip.visible, "the tooltip should start hidden")
	# It sits over the grid, so a press aimed at an item must reach the item.
	assert_eq(tooltip.mouse_filter, Control.MOUSE_FILTER_IGNORE,
		"the tooltip would swallow presses meant for the item under it")


# --- the whole path, through a real Viewport ---------------------------------
#
# Everything above hands the panel its events directly. That skips the part the
# driver actually exercises: Godot deciding which control is under a point,
# converting to that control's local space, and routing the rest of the gesture
# to whoever took the press. A drag in the real game did nothing while a click
# at the same coordinates worked, and none of the tests above could have seen
# it — they are all downstream of the routing.
#
# `push_input` on the root viewport is that routing, and it runs headlessly.

## The headless root viewport starts at 64x64. Points outside it never reach any
## control, so it has to be sized before anything is pushed.
const ROOT_SIZE := Vector2i(1280, 720)

## ...and even then, only the left half of it delivers. Measured, not guessed:
## at a root width of 1280, pushed presses land up to x=640 and are dropped from
## x=700 on, while y is fine to at least 600. Whatever the cause inside the
## dummy display server, the failure mode is the dangerous one — the event
## simply never arrives, so a test aimed past the limit asserts against a panel
## that was never touched and blames the panel. `_push_*` refuses instead.
const DELIVERABLE_X: float = 640.0

## So the panel sits far enough left that its right-hand column — the equipment
## slots, at local x 400..434 — still lands inside that. Deliberately not (0,0):
## a panel at the origin would make local and viewport coordinates identical and
## test nothing about the conversion between them.
const PANEL_ORIGIN := Vector2(100.0, 60.0)


func _panel_in_tree(hero: Hero) -> InventoryPanel:
	get_tree().root.size = ROOT_SIZE

	var panel := InventoryPanel.new()
	panel.position = PANEL_ORIGIN
	panel.size = Vector2(700.0, 440.0)
	add_child_autofree(panel)
	panel.bind(hero)
	panel.toggle()
	return panel


## Bag cell centre in *viewport* coordinates, the space push_input works in.
func _screen_bag_at(cell: Vector2i) -> Vector2:
	return PANEL_ORIGIN + _at(Vector2(14.0, 110.0), cell)


func _screen_slot_at(position: Equipment.Position) -> Vector2:
	return PANEL_ORIGIN + _at(Vector2(400.0, 110.0), ItemGridView.equipment_cell(position))


## Fails rather than pushing an event the viewport will silently drop.
func _assert_deliverable(point: Vector2) -> void:
	assert_lte(point.x, DELIVERABLE_X,
		"%s is past the headless input limit; the event would vanish and the " % str(point)
		+ "failure would look like a panel that ignored it")


func _push_button(point: Vector2, pressed: bool) -> void:
	_assert_deliverable(point)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = point
	get_tree().root.push_input(event)


func _push_motion(point: Vector2) -> void:
	_assert_deliverable(point)
	var event := InputEventMouseMotion.new()
	event.position = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	get_tree().root.push_input(event)


func test_a_click_routed_by_the_viewport_reaches_the_panel() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var cap: Item = _item(&"riveted_cap")
	assert_true(hero.inventory.place(cap, Vector2i(0, 0)), "setup failed")
	var _panel_node: InventoryPanel = _panel_in_tree(hero)
	await wait_frames(2)

	var point: Vector2 = _screen_bag_at(Vector2i(0, 0))
	_push_button(point, true)
	_push_button(point, false)
	await wait_frames(2)

	assert_eq(hero.equipment.get_item(Equipment.Position.HEAD), cap,
		"a click routed through the viewport did not reach the panel")


## The case the driver could not do. Distinct from the direct-call tests above
## because the motion has to be *delivered* to the panel by the viewport, which
## only happens because the press gave it mouse focus.
func test_a_drag_routed_by_the_viewport_moves_the_item() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: InventoryPanel = _panel_in_tree(hero)
	await wait_frames(2)

	_push_button(_screen_bag_at(Vector2i(0, 0)), true)
	await wait_frames(1)
	_push_motion(_screen_bag_at(Vector2i(3, 1)))
	await wait_frames(1)
	assert_true(panel._drag.is_dragging(),
		"the motion never reached the panel, so the press never became a drag")

	_push_motion(_screen_bag_at(Vector2i(6, 4)))
	await wait_frames(1)
	_push_button(_screen_bag_at(Vector2i(6, 4)), false)
	await wait_frames(2)

	assert_eq(hero.inventory.position_of(ring), Vector2i(6, 4),
		"the drag did not land the item where it was released")


## Dragging a worn piece into a chosen cell, end to end — the exact gesture the
## screenshot driver failed to perform.
func test_a_drag_out_of_a_worn_slot_routed_by_the_viewport() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var hatchet: Item = _hatchet()
	assert_true(hero.inventory.add(hatchet), "setup failed")
	assert_true(hero.equip_from_inventory(hatchet), "setup failed")
	var panel: InventoryPanel = _panel_in_tree(hero)
	await wait_frames(2)

	_push_button(_screen_slot_at(Equipment.Position.MAIN_HAND), true)
	await wait_frames(1)
	_push_motion(_screen_bag_at(Vector2i(2, 1)))
	await wait_frames(1)
	assert_true(panel._drag.is_dragging(), "the press on the worn slot never became a drag")
	assert_eq(panel._drag.held_item(), hatchet, "the wrong item was picked up")

	_push_button(_screen_bag_at(Vector2i(2, 1)), false)
	await wait_frames(2)

	assert_false(hero.equipment.is_occupied(Equipment.Position.MAIN_HAND),
		"the weapon is still worn")
	assert_eq(hero.inventory.position_of(hatchet), Vector2i(2, 1),
		"the weapon did not land in the cell it was dropped on")


## Escape closes panels by assigning `visible`, not by calling toggle(), so the
## drag's reset has to hang off the visibility change or the most obvious way
## out of a drag leaves one live.
func test_hiding_the_panel_from_outside_still_ends_the_drag() -> void:
	var hero := Hero.new()
	hero.refresh_from_equipment()
	var ring: Item = _ring()
	assert_true(hero.inventory.place(ring, Vector2i(0, 0)), "setup failed")
	var panel: InventoryPanel = _panel_in_tree(hero)
	await wait_frames(2)

	_push_button(_screen_bag_at(Vector2i(0, 0)), true)
	await wait_frames(1)
	_push_motion(_screen_bag_at(Vector2i(4, 2)))
	await wait_frames(1)
	assert_true(panel._drag.is_dragging(), "setup failed: no drag to interrupt")

	panel.visible = false
	await wait_frames(1)
	assert_false(panel._drag.is_dragging(), "the drag survived the panel being hidden")
	assert_eq(hero.inventory.position_of(ring), Vector2i(0, 0), "the ring moved anyway")
